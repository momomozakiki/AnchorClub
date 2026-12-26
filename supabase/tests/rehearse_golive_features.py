"""Going live with steps 017 to 020 on a copy at step 016, run by rehearse_golive_features.sh."""
import json, os, subprocess, time, uuid

from local_project import PIN, PW, Person, check, finish, sql, step

STEPS = [("017_feature_switches", "features_list", 6), ("018_member_companies", "companies_list", 4), ("019_club_rewards", "rewards_list", 6), ("020_introductions_deals", "introductions_me", 5)]
key = lambda: str(uuid.uuid4())
lines = lambda out: [x for x in out.splitlines() if "|" in x]


def after(tag):
    """The older website or app against this state, when the caller gave a command for it."""
    if os.environ.get("AFTER_STEP"):
        r = subprocess.run(os.environ["AFTER_STEP"], shell=True, env=os.environ | {"TAG": tag}, capture_output=True, text=True)
        check(f"{tag}: the command after the step ran", r.returncode == 0, (r.stdout + r.stderr)[-600:])


dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Person("admin@demo.test", "Admin Two", "is_admin")
amy = Person("amy@demo.test", "Amy Three")
ben = Person("ben@demo.test", "Ben Four")
for p in (dev, admin, amy, ben):
    assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
dev.rpc("points_sa_stock", target=admin.id, amount=1000, reason="Stock for the counter", pin=PIN, idem_key=key())
for p in (amy, ben):
    assert dev.rpc("points_admin_adjust", target=p.id, amount=500, reason="Typed before the steps", pin=PIN, idem_key=key())["ok"]
admin.post("news_posts", {"title": "Before the steps", "body": "Still here."})
sql("-c", "insert into public.promo_codes (code, description, discount_type, discount_value) values ('BEFORE10', 'From before the steps', 'percentage', 10)")
sql("-c", "update public.point_settings set actions_per_minute = 600")

# What must not change: every account, every balance, every line of history, the news and the promo codes.
KEEP = {"profiles": "to_jsonb(t)", "point_accounts": "to_jsonb(t)", "point_ledger": "to_jsonb(t)", "news_posts": "to_jsonb(t)", "promo_codes": "to_jsonb(t)", "promo_redemptions": "to_jsonb(t)", "site_settings": "to_jsonb(t)",
        "member_changes": "to_jsonb(t)", "point_pins": "to_jsonb(t)"}
data = lambda: {t: sql("-c", f"select md5(coalesce(string_agg(x, '|' order by x), '')) from (select {e}::text x from public.{t} t) y") for t, e in KEEP.items()}
grid = lambda: sql("-c", "select md5(string_agg(role || perm || granted, '|' order by role, perm)) from public.role_permissions r where perm in (select key from public.permission_keys where sort in (select sort from public.permission_keys)) and perm = any (string_to_array('" + ",".join(old_perms) + "', ','))")
funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
rules = lambda: sql("-c", "select string_agg(concat_ws(' ', tablename, policyname, cmd, qual, with_check), E'\\n' order by tablename, policyname) from pg_policies where schemaname = 'public'")
perms = lambda: {p.id: set(p.rpc("my_permissions")) for p in (dev, admin, amy, ben)}
audit = lambda: dev.rpc("points_admin_audit")

old_perms = sql("-c", "select key from public.permission_keys order by 1").split()
start, start_grid, start_funcs, start_rules, start_perms = data(), grid(), funcs(), rules(), perms()
check("the copy starts at step 016, with 28 permissions and no switches", len(old_perms) == 28 and sql("-c", "select to_regclass('public.features') is null") == "t", len(old_perms))
after("016")
start = data()

had = start_perms
for name, fn, ok_lines in STEPS:
    t0 = time.time()
    out = step(f"supabase/migrations/{name}.sql", dev, fn)
    n = name[:3]
    check(f"{n}: its own check says OK on all {ok_lines} lines", len(lines(out)) == ok_lines and all("OK" in x for x in lines(out)), out)
    check(f"{n}: accounts, points, history, news, promo codes and settings are exactly as before", data() == start, [t for t, v in data().items() if v != start[t]])
    check(f"{n}: the permissions somebody had stay, for everybody", grid() == start_grid and all(had[p] <= now for p, now in perms().items()))
    check(f"{n}: every switch is on, and the points add up", all(f["on"] for f in dev.rpc("features_list")["features"]) and audit()["balanced"] is True)
    print(f"     {n} took {time.time() - t0:.1f} s until the API knew it")
    had = perms()
    after(n)
    start = data()

check("after all four: 40 permissions and 8 switches", int(sql("-c", "select count(*) from public.permission_keys")) == 40 and len(dev.rpc("features_list")["features"]) == 8)

# The ways back, newest first.
for name, *_ in reversed(STEPS):
    out = sql("-1", "-f", f"supabase/undo/{name}.sql")
    time.sleep(0.7)
    check(f"way back of {name[:3]}: accounts and points as before, and everybody can still log in and look", data() == start and amy.rpc("points_my")["ok"] and audit()["balanced"] is True, out)
    after("undo" + name[:3])
    start = data()
check("after every way back: the same permissions for everybody, and the same row rules as at 016", perms() == start_perms and rules() == start_rules)
now = funcs()
changed = sorted(f for f in start_funcs if now.get(f) != start_funcs[f])
# 019 keeps its repair of "Pause all transfers", and its check of the totals goes on counting used points.
check("and the same functions, except the repaired ones that stay on purpose", set(changed) <= {"points_admin_set_settings(jsonb)", "points_admin_audit()"}, changed)
for name, fn, ok_lines in STEPS:
    out = step(f"supabase/migrations/{name}.sql", dev, fn)
    check(f"{name[:3]} again after the ways back: OK", len(lines(out)) == ok_lines and all("OK" in x for x in lines(out)) and data() == start, out)
finish()
