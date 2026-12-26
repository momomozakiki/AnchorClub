"""The safety fixes (step 021), run by run_safety_tests.sh on a throwaway local project."""
import json, re, uuid
from concurrent.futures import ThreadPoolExecutor

from local_project import AUTH, PIN, PW, REST, Person, check, finish, http, own, sql, step

STEP = "supabase/migrations/021_safety_fixes.sql"
UNDO = "supabase/undo/021_safety_fixes.sql"
TEMP = "Temp-pass-9876"
key = lambda: str(uuid.uuid4())

dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Person("admin@demo.test", "Admin Two", "is_admin")
amy = Person("amy@demo.test", "Amy Three")
ben = Person("ben@demo.test", "Ben Four")
everyone = [dev, admin, amy, ben]
sql("-c", "update public.point_settings set actions_per_minute = 600")
for p in everyone:
    assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
reason = dev.rpc("point_reasons_list")["reasons"][0]["label"]
for p in (amy, ben):
    assert dev.rpc("points_admin_adjust", target=p.id, amount=500, reason=reason, pin=PIN, idem_key=key())["ok"]
admin.post("news_posts", {"title": "A post", "body": "Only for members."})
sql("-c", "insert into public.promo_codes (code, description, discount_type, discount_value) values ('SAFE10', 'x', 'percentage', 10)")
promo = sql("-c", "select id from public.promo_codes")


def reset(p):
    """What the admin-reset-password Edge Function does, in its order (it needs Supabase's own servers, so it can't run here)."""
    sql("-c", f"update public.profiles set must_change_password = true where id = '{p.id}'",
        "-c", f"update auth.users set encrypted_password = extensions.crypt('{TEMP}', extensions.gen_salt('bf', 10)) where id = '{p.id}'",
        "-c", f"select public.record_password_reset('{p.id}'), public.end_member_sessions('{p.id}')")


def login(p, password):
    s, r = http("POST", AUTH + "/token?grant_type=password", {"email": sql("-c", f"select email from auth.users where id = '{p.id}'"), "password": password})
    if s == 200:
        p.token = r["access_token"]
    return s == 200


# --- The hole, before the step ------------------------------------------------------------------------------------------
reset(amy)
assert login(amy, TEMP)
r = amy.rpc("points_create_gift", amount=1, note=None, for_member_no=None, pin=PIN, idem_key=key())
check("before the step, a temporary password can send points: this is what it closes", r["ok"] is True, r)
gift, gift_id = r["qr"], r["code_id"]

funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
grants = lambda: sql("-c", "select string_agg(concat_ws(' ', p.oid::regprocedure, p.proacl), E'\\n' order by p.oid::regprocedure::text) from pg_proc p where pronamespace = 'public'::regnamespace and proname <> '_new_password_due'")
TABLES = sql("-c", "select string_agg(tablename, ' ' order by tablename) from pg_tables where schemaname = 'public'").split()
SKIP = {"point_rate", "point_ops"}  # counters and one-time keys, which hold nothing of anybody
data = lambda skip=(): {t: sql("-c", f"select md5(coalesce(string_agg(x, '|' order by x), '')) from (select to_jsonb(t)::text x from public.{t} t) y") for t in TABLES if t not in SKIP and t not in skip}
before, start_funcs, start_grants = data(), funcs(), grants()

out = step(STEP, dev, "features_list")
check("the check at the end says OK for every line", out.count("OK") == 4 and "AGAIN" not in out, out)
check("the step itself changes no member, point, setting or line", data() == before, [t for t, v in data().items() if v != before[t]])
check("nobody gets a new right, and nobody loses one", grants() == start_grants)
changed = {f.split("(")[0] for f, d in funcs().items() if start_funcs.get(f) != d}
check("only the functions it names changed", changed == {"_new_password_due", "_role_of", "is_admin", "is_super_admin", "is_approved_member", "_pt_actor_check", "points_cancel", "points_set_pin", "points_my",
      "reward_use_now", "set_card_design", "guard_profile_columns", "log_member_change", "set_display_name"}, changed)
check("nobody can call the inner question", http("POST", f"{REST}/rpc/_new_password_due", {"member": ben.id}, amy.token)[0] in (401, 403, 404))

# --- With a temporary password: every function the API offers, one after another -----------------------------------------------
OPEN = {"finish_password_change"}                        # the way out
READS = {"points_my", "my_permissions", "my_role", "my_element", "has_perm", "is_admin", "is_super_admin", "is_developer", "is_approved_member",
         "introductions_me", "rewards_me", "_promo_for_me", "companies_waiting", "reward_claims_recent", "permissions_grid", "my_companies"}  # answered with nothing in them, checked below
callable_ = [x.split("\t") for x in sql("-F", "\t", "-c", """select p.proname, coalesce((select string_agg(n || ':' || format_type(t, null), ',' order by i) from unnest(p.proargnames[1:p.pronargs], p.proargtypes::oid[]) with ordinality a(n, t, i)), '')
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute') order by 1""").splitlines()]
VALUE = {"uuid": lambda n: gift_id if n == "code_id" else ben.id if n == "target" else key(), "bigint": lambda n: 5, "integer": lambda n: 1, "boolean": lambda n: True, "jsonb": lambda n: {}, "date": lambda n: "2026-12-26",
         "text": lambda n: {"pin": PIN, "new_pin": "739154", "password": TEMP, "code": gift, "new_name": "Not Amy", "new_design": "clean_white", "reason": reason, "decision": "approve", "k": "points.send",
                            "feature_key": "news", "new_nationality": "MY"}.get(n, "x words"),
         "member_status": lambda n: "rejected", "membership_type": lambda n: "fire"}


def args(spec):
    out = {}
    for a in filter(None, spec.split(",")):
        n, t = a.split(":", 1)
        out[n] = [] if t.endswith("[]") else VALUE[t.replace("public.", "")](n)
    return out


check("every function the API offers is tried", len(callable_) > 60, len(callable_))
now, loud, quiet = data(), [], {}
for name, spec in callable_:
    if name in OPEN:
        continue
    s, r = http("POST", f"{REST}/rpc/{name}", args(spec), amy.token)
    # Admin functions of before 009 raise (P0001) instead of answering. Any other error means the test called it wrongly.
    if s >= 400 and r.get("code") == "P0001" or s == 200 and isinstance(r, dict) and r.get("ok") is False:
        continue
    quiet[name] = r
    if name not in READS:
        loud.append((name, s, r))
check("with a temporary password, every function refuses or has nothing to say", not loud, loud)
check("and nothing changed in any table", data() == now, [t for t, v in data().items() if v != now[t]])
check("no role, no permission, no staff list", quiet.get("my_role") is None and quiet["my_permissions"] == [] and quiet["has_perm"] is False and quiet["is_approved_member"] is False and quiet["is_admin"] is False and quiet["_promo_for_me"] is False, quiet)
check("nothing waits for them and no counter is open", all(not quiet[f].get(k) for f in ("introductions_me", "rewards_me") if f in quiet for k in ("counter", "open", "any", "deals", "introductions")), {f: quiet.get(f) for f in ("introductions_me", "rewards_me")})
r = amy.rpc("points_my")
check("they still read their own balance, and the app hears that points can't be used", (r["ok"], r["balance"], r["can_use"], r["permissions"]) == (True, 499, False, []), r)
for f, a in {"points_create_gift": dict(amount=1, note=None, for_member_no=None, pin=PIN, idem_key=key()), "points_create_request": dict(amount=1, note=None, idem_key=key()), "points_claim": dict(code=gift, idem_key=key()),
             "points_pay": dict(code=gift, pin=PIN, idem_key=key()), "points_cancel": dict(code_id=gift_id), "points_set_pin": dict(password=TEMP, new_pin="739154"), "reward_use_now": dict(target=key()),
             "set_display_name": dict(new_name="Ben Four"), "set_card_design": dict(new_design="clean_white")}.items():
    r = amy.rpc(f, **a)
    check(f"{f}: refused, and says what to do", r.get("error") == "not_allowed" and "own password first" in r["message"], r)

# --- With a temporary password: the tables ---------------------------------------------------------------------------------------------
check("their own profile can be read, or the screen couldn't ask for the new password", len(amy.get("profiles?select=must_change_password")) == 1 and amy.get("profiles")[0]["must_change_password"] is True)
s, r = http("PATCH", f"{REST}/profiles?id=eq.{amy.id}", {"phone": "+65 9999 9999"}, amy.token)
check("their phone number can't be changed", s >= 400 and "own password first" in r["message"], (s, r))
check("the flag can't be taken off by hand", http("PATCH", f"{REST}/profiles?id=eq.{amy.id}", {"must_change_password": False}, amy.token)[0] >= 400)
check("no news and no promo codes", amy.get("news_posts") == [] and amy.get("promo_codes") == [])
check("no promo code can be redeemed", amy.post("promo_redemptions", {"user_id": amy.id, "promo_id": promo})[0] >= 400)
check("nothing of anybody else can be read", len(amy.get("point_ledger")) >= 1 and all(x["member_id"] == amy.id for x in amy.get("point_ledger")) and len(amy.get("point_accounts")) == 1 and amy.get("member_changes") == [])

# --- Others go on ----------------------------------------------------------------------------------------------------------------------------
check("a Send code made before the reset can still be collected", ben.rpc("points_claim", code=gift, idem_key=key())["ok"] is True)
check("others can still send them points", ben.rpc("points_create_gift", amount=1, note=None, for_member_no=int(sql("-c", f"select member_no from public.profiles where id = '{amy.id}'")), pin=PIN, idem_key=key())["ok"] is True)

# --- The way out -----------------------------------------------------------------------------------------------------------------------------
s, r = http("POST", f"{REST}/rpc/finish_password_change", {}, amy.token)
check("saying it is changed, without changing it: refused", s >= 400 and "new password" in r["message"] and amy.rpc("points_my")["can_use"] is False, (s, r))
s, r = http("PUT", AUTH + "/user", {"password": TEMP}, amy.token)
check("the same password again: refused by the login service", s == 422, (s, r))
s, _ = http("PUT", AUTH + "/user", {"password": "My-own-pass-55"}, amy.token)
check("a new password alone isn't enough yet, the app tells the database next", s == 200 and amy.rpc("points_my")["can_use"] is False)
http("POST", f"{REST}/rpc/finish_password_change", {}, amy.token)
r = amy.rpc("points_my")
check("with a password of their own everything is back", r["can_use"] is True and "points.send" in r["permissions"] and len(amy.get("news_posts")) == 1 and amy.rpc("rewards_list")["ok"], r)
check("points move again", amy.rpc("points_create_gift", amount=1, note=None, for_member_no=None, pin=PIN, idem_key=key())["ok"] is True)
check("the change log says so", [x["new_value"] for x in dev.get("member_changes?field=eq.password&order=id.desc")][0] == "changed")

# --- Staff with a temporary password (only the owner can make one, in Supabase) --------------------------------------------------------------------
for p, want in ((admin, "admin"), (dev, "developer")):
    reset(p); assert login(p, TEMP)
    check(f"{want} with a temporary password: no staff right at all", p.rpc("my_permissions") == [] and p.rpc("is_admin") is False and p.rpc("is_super_admin") is False and len(p.get("profiles")) == 1 and p.rpc("features_list")["ok"] is False
          and p.rpc("points_sa_stock", target=admin.id, amount=1, reason="Try it", pin=PIN, idem_key=key())["ok"] is False)
    assert http("PUT", AUTH + "/user", {"password": PW}, p.token)[0] == 200
    http("POST", f"{REST}/rpc/finish_password_change", {}, p.token)
    check(f"{want} again after choosing their own", p.rpc("my_role") == want and len(p.get("profiles")) == 4)

# --- Name changes ------------------------------------------------------------------------------------------------------------------------------------
log = lambda f, p: [(x["old_value"], x["new_value"], x["changed_by"]) for x in dev.get(f"member_changes?field=eq.{f}&member_id=eq.{p.id}&order=id")]
ben.rpc("set_display_name", new_name="Benny")
ben.rpc("set_display_name", new_name="Benny")
ben.rpc("set_display_name", new_name="Ben T")
ben.rpc("set_display_name", new_name="")
check("each new display name is one line, with the old one and who did it", log("display_name", ben) == [(None, "Benny", ben.id), ("Benny", "Ben T", ben.id), ("Ben T", None, ben.id)], log("display_name", ben))
sql("-c", f"update public.profiles set name = 'Ben Forsyth' where id = '{ben.id}'")
check("a registered name changed in Supabase is a line too", log("name", ben) == [("Ben Four", "Ben Forsyth", None)], log("name", ben))
check("only staff with the permission read them", ben.get("member_changes") == [] and len(admin.get("member_changes?field=eq.name")) == 1)
r = [ben.rpc("set_display_name", new_name=f"Ben {n}") for n in range(8)]
check("10 changes in 24 hours, then no more, and the last one stays", [x["ok"] for x in r] == [True] * 7 + [False] and r[-1]["error"] == "too_many" and ben.get("profiles")[0]["display_name"] == "Ben 6", r)
check("saving the same name again is always fine", ben.rpc("set_display_name", new_name="Ben 6")["ok"] is True)
sql("-c", f"update public.member_changes set changed_at = now() - interval '25 hours' where member_id = '{ben.id}' and field = 'display_name'")
with ThreadPoolExecutor(12) as pool:
    r = list(pool.map(lambda n: ben.rpc("set_display_name", new_name=f"At once {n}"), range(20)))
check("20 at the same moment: still 10", sum(x["ok"] for x in r) == 10 and len(log("display_name", ben)) == 20, (sum(x["ok"] for x in r), len(log("display_name", ben))))
new = Person("new@demo.test", "New Five")
check("joining is one line, as before", [x["field"] for x in dev.get(f"member_changes?member_id=eq.{new.id}&order=id")] == ["joined", "status"])
check("a phone number can still be changed", http("PATCH", f"{REST}/profiles?id=eq.{new.id}", {"phone": "+65 8222 2222"}, new.token)[0] == 200)

# --- Running files again, and the way back -----------------------------------------------------------------------------------------------------------------
kept = data()
check("running 021 again changes nothing", "AGAIN" not in step(STEP, dev, "features_list") and data() == kept)
step("supabase/migrations/016_member_card.sql", dev, "features_list")
check("known trap: 016 run again puts back its display name, and 021's check says so", "RUN 021 AGAIN" in sql("-c", open(STEP, encoding="utf-8").read().split("-- The check: every line must say OK. It only reads.")[1]))
check("and 021 run again mends it", "AGAIN" not in step(STEP, dev, "features_list") and data() == kept)
out = sql("-1", "-f", UNDO)
check("the way back: its check says OK", out.count("OK") == 2 and "AGAIN" not in out, out)
check("the way back: every function is as before 021", {f: d for f, d in funcs().items()} == start_funcs, [f for f in start_funcs if funcs().get(f) != start_funcs[f]])
check("the way back: rights as before, and nothing lost", grants() == start_grants and data() == kept)
check("the way back can be run twice", "AGAIN" not in sql("-1", "-f", UNDO))
check("021 after it: OK", "AGAIN" not in step(STEP, dev, "features_list") and data() == kept)
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
