"""Going live with steps 021 to 025 on a copy at step 020, run by rehearse_golive_stages.sh."""
import json, os, subprocess, time, uuid

from local_project import PIN, PW, Person, check, finish, sql, step

STEPS = [("021_safety_fixes", "points_my", 4), ("022_two_step_login", "two_step_me", 6), ("023_chat", "chat_care_me", 5), ("024_chat_care", "chat_care_me", 5), ("025_chat_alerts", "chat_alerts_state", 6)]
key = lambda: str(uuid.uuid4())
lines = lambda out: [x for x in out.splitlines() if "|" in x]
dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Person("admin@demo.test", "Admin Two", "is_admin")
amy, ben = Person("amy@demo.test", "Amy Three"), Person("ben@demo.test", "Ben Four")
people = (dev, admin, amy, ben)
for p in people:
    assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
sql("-c", "update public.point_settings set actions_per_minute = 600")
dev.rpc("points_sa_stock", target=admin.id, amount=1000, reason="Stock for the counter", pin=PIN, idem_key=key())
sql("-c", "insert into public.promo_codes (code, description, discount_type, discount_value) values ('BEFORE10', 'From before', 'percentage', 10)")

site_n = 0
def site(tag):
    """The website that is live now, against this state."""
    global site_n
    site_n += 1
    r = subprocess.run(["bun", "supabase/tests/site_calls.ts", f"n{site_n}"], capture_output=True, text=True, env=os.environ | {"PW": PW, "PIN": PIN})
    if r.returncode or not r.stdout.strip():
        check(f"{tag}: the website of before ran", False, (r.stdout + r.stderr)[-600:])
        return {}
    return json.loads(r.stdout.strip().splitlines()[-1])


# How an answer looks: its fields, and whether it was refused. The rows themselves grow from run to run.
def shape(x):
    if isinstance(x, dict): return {k: shape(v) for k, v in x.items()}
    if isinstance(x, list): return [shape(x[0])] if x else []
    return x if isinstance(x, str) and x.startswith("REFUSED") else type(x).__name__


def same(a, b):
    """b has everything that a had. An empty list says nothing, and a field that was empty may be filled."""
    if isinstance(a, dict) and isinstance(b, dict): return all(k in b and same(v, b[k]) for k, v in a.items())
    if isinstance(a, list) and isinstance(b, list): return not a or not b or same(a[0], b[0])
    return a == b or "NoneType" in (a, b) and not any(str(x).startswith("REFUSED") for x in (a, b))


tables = sql("-c", "select relname from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' order by 1").split()
SKIP = {"features", "permission_keys", "role_permissions"}      # these get new rows, and are looked at by themselves
cols = {t: sql("-c", f"select string_agg(quote_ident(attname), ', ' order by attnum) from pg_attribute where attrelid = 'public.{t}'::regclass and attnum > 0 and not attisdropped") for t in tables}
data = lambda: {t: sql("-c", f"select count(*) || md5(coalesce(string_agg(x::text, '|' order by x::text), '')) from (select {cols[t]} from public.{t}) x") for t in tables if t not in SKIP}
logins = lambda: sql("-c", "select md5(string_agg(id::text || email || encrypted_password, '|' order by id)) from auth.users")
calls = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, pg_get_function_arguments(p.oid) || ' > ' || pg_get_function_result(p.oid) || has_function_privilege('authenticated', p.oid, 'execute') || has_function_privilege('anon', p.oid, 'execute') from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f' and proname !~ '^_'").splitlines())
funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
rules = lambda: sql("-c", "select string_agg(concat_ws(' ', tablename, policyname, cmd, qual, with_check), E'\\n' order by tablename, policyname) from pg_policies where schemaname = 'public'")
grants = lambda: sql("-c", "select string_agg(role || perm || granted, '|' order by role, perm) from public.role_permissions")
perms = lambda: {p.id: set(p.rpc("my_permissions")) for p in people}
balanced = lambda: dev.rpc("points_admin_audit")["balanced"] is True

open_to_all = lambda: sql("-c", "select string_agg(p.oid::regprocedure::text, ', ' order by 1) from pg_proc p where pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')")
no_guard = lambda: sql("-c", "select string_agg(x, ', ') from (select relname::text x from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity union all select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and prosecdef and not coalesce(array_to_string(proconfig, ',') like '%search_path=%', false)) y")

first = shape(site("020"))
refused = {k: v for k, v in first.items() if isinstance(v, str) and v.startswith("REFUSED")}
check(f"the copy starts at step 020, and the live website's {len(first)} questions and changes work on it", len(first) > 80 and sql("-c", "select count(*) from public.permission_keys") == "40"
      and not [k for k in refused if k.startswith("dev") or k == "register"], refused)
visitor = open_to_all()
start, users, api, was_funcs, was_rules, was_grants, was_perms = data(), logins(), calls(), funcs(), rules(), grants(), perms()
had = was_perms
for name, fn, ok_lines in STEPS:
    n = name[:3]
    out = step(f"supabase/migrations/{name}.sql", dev, fn)
    check(f"{n}: its own check says OK on all {ok_lines} lines", len(lines(out)) == ok_lines and all("OK" in x for x in lines(out)), out)
    now = data()
    check(f"{n}: every row of the {len(now)} tables, and every login, is exactly as before", now == start and logins() == users, [t for t in now if now[t] != start[t]])
    check(f"{n}: the permissions somebody had stay, every old call is still there for the app, and the points add up", all(had[p] <= x for p, x in perms().items()) and api.items() <= calls().items() and balanced(),
          [k for k in api if calls().get(k) != api[k]])
    had = perms()
    now = shape(site(n))
    odd = {k: (first[k], now.get(k)) for k in first if k not in now or not same(first[k], now[k])}
    check(f"{n}: the live website goes on working", not odd, odd)
    start, users = data(), logins()

check("after all five: 44 permissions, 11 switches, all on", sql("-c", "select count(*) from public.permission_keys") == "44" and [f["on"] for f in dev.rpc("features_list")["features"]] == [True] * 11, dev.rpc("features_list"))
check("a visitor may call exactly what they could before; every table has its row rules, every strong function its fixed path", open_to_all() == visitor and not no_guard(), (visitor, open_to_all(), no_guard()))
# Not Amy: she changed her password above, which ended this older login, and chat asks for a living one.
opens = ben.rpc("chat_phone_add", phone=key(), phone_name="P")
check("chat opens for a member, and two-step login locks nobody out who hasn't set it up", opens["ok"] and "points.topup" in dev.rpc("my_permissions"), (opens, dev.rpc("my_permissions")))
start = data()
for name, *_ in reversed(STEPS):
    n = name[:3]
    out = sql("-1", "-f", f"supabase/undo/{name}.sql")
    time.sleep(0.7)
    now = data()
    check(f"way back of {n}: every line OK, and every row is as before", (not lines(out) or all("OK" in x for x in lines(out))) and now == start and logins() == users and balanced(), (out, [t for t in now if now[t] != start[t]]))
now = shape(site("back"))
odd = {k: (first[k], now.get(k)) for k in first if k not in now or not same(first[k], now[k])}
check("after every way back: the live website works", not odd, odd)
check("the same permissions and row rules as at 020", perms() == was_perms and grants() == was_grants and rules() == was_rules)
now = funcs()
check("and the same functions", all(now.get(f) == h for f, h in was_funcs.items()), [f for f, h in was_funcs.items() if now.get(f) != h])
left = sorted(set(now) - set(was_funcs))
check("nothing new is left that somebody could call", not [f for f in left if not f.startswith("_")], left)
start = data()
for name, fn, ok_lines in STEPS:
    out = step(f"supabase/migrations/{name}.sql", dev, fn)
    check(f"{name[:3]} again after the ways back: OK", len(lines(out)) == ok_lines and all("OK" in x for x in lines(out)) and data() == start, out)
finish()
