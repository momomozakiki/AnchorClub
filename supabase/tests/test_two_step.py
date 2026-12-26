"""Two-step login for staff (step 022), run by run_two_step_tests.sh on a throwaway local project with Supabase's own login service."""
import base64, json, time, uuid
from concurrent.futures import ThreadPoolExecutor

from local_project import AUTH, PIN, PW, REST, check, finish, http, own, sql, step
from two_step_people import Staff, totp

STEP = "supabase/migrations/022_two_step_login.sql"
UNDO = "supabase/undo/022_two_step_login.sql"
key = lambda: str(uuid.uuid4())


dev = Staff("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
boss = Staff("boss@demo.test", "Boss Two", "is_admin is_super_admin")
admin = Staff("admin@demo.test", "Admin Three", "is_admin")
amy = Staff("amy@demo.test", "Amy Four")
everyone = [dev, boss, admin, amy]
sql("-c", "update public.point_settings set actions_per_minute = 600")
TABLES = [t for t in sql("-c", "select string_agg(tablename, ' ' order by tablename) from pg_tables where schemaname = 'public'").split() if t not in ("point_rate", "features")]
data = lambda: {t: sql("-c", f"select md5(coalesce(string_agg(x, '|' order by x), '')) from (select to_jsonb(t)::text x from public.{t} t) y") for t in TABLES}
funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
perms = lambda: {p.id: p.rpc("my_permissions") for p in everyone}
before, start_funcs, start_perms = data(), funcs(), perms()

# --- The step itself: nobody notices anything ------------------------------------------------------------------------------------
out = step(STEP, dev, "two_step_me")
check("the check at the end says OK for every line", out.count("OK") == 6 and "AGAIN" not in out and "STOP" not in out, out)
check("nobody is locked out by the step: everybody has exactly the permissions of before, with the login of before", perms() == start_perms and [p.rpc("my_role") for p in everyone] == ["developer", "super_admin", "admin", "member"])
check("no member, point or setting changed", data() == before, [t for t, v in data().items() if v != before[t]])
check("it is on, and not required", dev.me() | {"phones": 0} == {"ok": True, "staff": True, "on": True, "required": False, "set_up": False, "done": False, "due": None, "codes_left": 0, "phones": 0}, dev.me())
check("a member hears only that it isn't for them", amy.me() == {"ok": True, "staff": False})
check("its switch is with the others", [f["on"] for f in dev.rpc("features_list")["features"] if f["key"] == "two_step"] == [True])
for t in ("two_step_settings", "staff_two_step", "staff_recovery_codes"):
    check(f"{t}: nobody reads or writes it directly", all(http("GET", f"{REST}/{t}", token=p.token)[0] in (401, 403) for p in (dev, amy)) and http("POST", f"{REST}/{t}", {}, dev.token)[0] in (401, 403))
check("nobody can call the inner functions, and visitors none at all", all(http("POST", f"{REST}/rpc/{f}", a, dev.token)[0] in (401, 403, 404) for f, a in {"_second_step_done": {"member": dev.id}, "_second_step_due": {"member": dev.id}, "_two_step_set_up": {"member": dev.id},
      "_is_staff_account": {"member": dev.id}, "_two_step_log": {"member": dev.id, "what": "off", "reason": None}}.items()) and http("POST", f"{REST}/rpc/two_step_me", {})[0] in (401, 403))

# --- Turning "required" on too early ---------------------------------------------------------------------------------------------------
check("it can't be required before the one who does it has set it up", dev.rpc("two_step_require", turn_on=True, reason="All staff")["error"] == "set_up_first")
check("no recovery codes without the second step", dev.rpc("two_step_codes_new")["error"] == "not_allowed")
check("an admin and a member can't open or change it", all(p.rpc("two_step_staff")["error"] == "not_admin" and p.rpc("two_step_require", turn_on=True, reason="Because")["error"] == "not_admin" and p.rpc("two_step_help", target=boss.id, reason="Because")["error"] == "not_admin" for p in (admin, amy)))

# --- Setting it up --------------------------------------------------------------------------------------------------------------------------
dev_phone_app = Staff.also(dev).login()
old_token = dev.token
s, r = dev.set_up("Dev's phone")
check("the Developer scans the QR code and types the first code", s == 200, r)
check("this login has the second step", dev.me()["done"] is True and dev.me()["due"] is None and dev.rpc("my_role") == "developer")
check("recovery codes can't be made mandatory by forgetting them: required asks for them first", dev.rpc("two_step_require", turn_on=True, reason="All staff")["error"] == "codes_first")
codes = dev.rpc("two_step_codes_new")["codes"]
check("ten recovery codes, all different", len(set(codes)) == 10 and all(len(c) == 9 and c[4] == "-" for c in codes), codes)
check("the database keeps only fingerprints", not any(c.replace("-", "") in sql("-c", "select string_agg(code_hash, ' ') from public.staff_recovery_codes") for c in codes) and dev.me()["codes_left"] == 10)
check("the change log has one line, without a secret", [(x["field"], x["new_value"], x["old_value"]) for x in dev.get("member_changes?field=eq.two_step")] == [("two_step", "set_up", None)])

# --- A stolen password --------------------------------------------------------------------------------------------------------------------------
thief = Staff.also(dev).login()
check("the password alone still logs in, as a member", thief.token and thief.rpc("my_role") == "member" and thief.me()["due"] == "code")
staff_only = {"features_list": {}, "permissions_grid": {}, "two_step_staff": {}, "points_admin_audit": {}, "deals_all": {}, "introductions_all": {}, "companies_to_check": {}, "rewards_manage": {},
              "feature_set": {"feature_key": "two_step", "turn_on": False, "reason": "Thief"}, "two_step_require": {"turn_on": False, "reason": "Thief"}, "two_step_help": {"target": boss.id, "reason": "Thief"}, "two_step_codes_new": {},
              "points_sa_stock": {"target": admin.id, "amount": 5, "reason": "Thief", "pin": PIN, "idem_key": key()}, "points_admin_adjust": {"target": amy.id, "amount": 5, "reason": "Joined the club", "pin": PIN, "idem_key": key()},
              "permissions_save": {"changes": [{"role": "member", "key": "points.send", "on": False}], "reason": "Thief"}, "two_step_remove": {"factor_id": next(iter(dev.phones))}}
r = {f: thief.rpc(f, **a) for f, a in staff_only.items()}
check("every staff function refuses", all(x["ok"] is False for x in r.values()), {f: x for f, x in r.items() if x.get("ok")})
check("and the older ones, which raise", all(http("POST", f"{REST}/rpc/{f}", a, thief.token)[0] >= 400 for f, a in {"set_member_admin": {"target": amy.id, "make_admin": True}, "set_member_status": {"target": amy.id, "new_status": "rejected"},
      "set_member_type": {"target": amy.id, "new_type": "fire"}, "admin_email_status": {}}.items()))
check("they see their own row of each table and nothing else", len(thief.get("profiles")) == 1 and thief.get("member_changes") == [] and thief.get("permission_changes") == [] and len(thief.get("point_accounts")) == 1 and thief.post("news_posts", {"title": "x", "body": "y"})[0] >= 400
      and http("PATCH", f"{REST}/site_settings?id=eq.true", {"whatsapp_number": "6500000000"}, thief.token)[1] in ([], None))
check("the app hears 'member' too", (lambda m: (m["is_admin"], m["is_super_admin"], m["is_developer"], m["role"]))(thief.rpc("points_my")) == (False, False, False, "member"))
s, r = http("PUT", AUTH + "/user", {"password": "Thief-pass-1234"}, thief.token)
check("the login service refuses a new password without the code", s >= 400, (s, r))
s, r = http("DELETE", f"{AUTH}/factors/{next(iter(dev.phones))}", None, thief.token)
check("and refuses to remove the authenticator", s >= 400, (s, r))
s, r = thief.set_up("Thief's phone")
check("and refuses a second authenticator", s >= 400, (s, r))
dev.phones = dict(list(dev.phones.items())[:1])
check("a wrong code is refused", thief.code(digits="000000" if totp(next(iter(dev.phones.values()))) != "000000" else "111111")[0] >= 400 and thief.rpc("my_role") == "member")
forged = old_token.split(".")
claims = json.loads(base64.urlsafe_b64decode(forged[1] + "==")) | {"aal": "aal2"}
forged[1] = base64.urlsafe_b64encode(json.dumps(claims).encode()).decode().rstrip("=")
check("a token changed by hand is refused", http("POST", f"{REST}/rpc/my_role", {}, ".".join(forged))[0] == 401)
check("the owner's login on another phone from before also lost its staff rights", dev_phone_app.rpc("my_role") == "member")

# --- Logging in with it ------------------------------------------------------------------------------------------------------------------------------
again = Staff.also(dev).login()
check("password and code: everything is back", again.code()[0] == 200 and again.rpc("my_role") == "developer" and again.rpc("my_permissions") == start_perms[dev.id])
s, r = http("POST", AUTH + "/token?grant_type=refresh_token", {"refresh_token": again.refresh})
again.token = r["access_token"]
check("it stays so when the login renews itself, so the code is typed once for each login", s == 200 and again.rpc("my_role") == "developer")
s, r = http("PUT", AUTH + "/user", {"password": "Dev-new-pass-55"}, again.token)
check("with the code the password can be changed", s == 200, (s, r))
http("PUT", AUTH + "/user", {"password": PW}, again.token)

# --- Required for everybody ----------------------------------------------------------------------------------------------------------------------------
dev = again
boss_before = boss.token
check("now it can be required", dev.rpc("two_step_require", turn_on=True, reason="All staff")["ok"] is True and dev.me()["required"] is True)
check("whoever turned it on is still in", dev.rpc("my_role") == "developer" and dev.rpc("features_list")["ok"] is True)
check("staff without it are members until they set it up", (boss.rpc("my_role"), boss.me()["due"], admin.rpc("my_role"), admin.me()["due"]) == ("member", "set_up", "member", "set_up"))
check("members notice nothing", amy.rpc("my_permissions") == start_perms[amy.id])
check("they set it up with their password alone, and are staff again", boss.login().set_up("Boss phone")[0] == 200 and boss.rpc("my_role") == "super_admin" and boss.rpc("my_permissions") == start_perms[boss.id])
boss_codes = boss.rpc("two_step_codes_new")["codes"]
check("the last phone can't be removed while it is required", boss.rpc("two_step_remove", factor_id=next(iter(boss.phones)))["error"] == "required")
r = dev.rpc("two_step_staff")
check("the page shows who has it", [(x["name"], x["role"], x["set_up"], x["codes_left"], x["can_help"]) for x in r["staff"]] == [("Dev One", "developer", True, 10, False), ("Boss Two", "super_admin", True, 10, True), ("Admin Three", "admin", False, 0, False)], r)
check("an admin who was given the switches can't turn this one", dev.rpc("permissions_save", changes=[{"role": "admin", "key": "features.manage", "on": True}], reason="Try")["ok"] and admin.login().set_up("Admin phone")[0] == 200 and admin.rpc("two_step_codes_new")["ok"]
      and admin.rpc("feature_set", feature_key="news", turn_on=True, reason="Fine")["ok"] and admin.rpc("feature_set", feature_key="two_step", turn_on=False, reason="Try it")["error"] == "not_admin")

# --- Way back 1: a recovery code ----------------------------------------------------------------------------------------------------------------------------
lost = Staff.also(dev).login()
check("wrong codes are refused, and the fifth is written down", [lost.rpc("two_step_recover", code=c)["error"] for c in ("ABCD-EFGH", "", "x", boss_codes[0], "2222-2222")] == ["wrong_code"] * 5 and len(dev.get("member_changes?field=eq.two_step&new_value=eq.wrong_codes")) == 1)
check("then a pause, also for a right one", lost.rpc("two_step_recover", code=codes[0])["error"] == "too_fast")
sql("-c", "update public.staff_two_step set tries_from = now() - interval '16 minutes'")
r = lost.rpc("two_step_recover", code=" " + codes[0].lower().replace("-", " "))
check("after it a recovery code works, also typed in small letters", r == {"ok": True, "codes_left": 9}, r)
check("the lost phone's logins lost their staff rights at once, although their tokens still live", dev.rpc("my_role") == "member" and dev.me()["done"] is False)
check("the recovery code alone gives no staff rights: set it up again first", lost.rpc("my_role") == "member" and lost.me()["due"] == "set_up")
lost.phones = {}
check("a new phone, and everything is back", lost.set_up("Dev's new phone")[0] == 200 and lost.rpc("my_role") == "developer" and lost.me()["codes_left"] == 9)
dev = lost
check("a code works once", Staff.also(dev).login().rpc("two_step_recover", code=codes[0])["error"] == "wrong_code")
two = [Staff.also(boss).login() for _ in range(2)]
with ThreadPoolExecutor(2) as pool:
    r = list(pool.map(lambda p: p.rpc("two_step_recover", code=boss_codes[1])["ok"], two))
check("the same code twice at the same moment: once", sorted(r) == [False, True], r)
boss = Staff.also(boss).login(); boss.phones = {}
assert boss.set_up("Boss phone 2")[0] == 200

# --- Way back 2: somebody else helps ------------------------------------------------------------------------------------------------------------------------------
check("a Super Admin can't help the Developer or themselves", boss.rpc("two_step_help", target=dev.id, reason="Lost it")["error"] == "not_allowed" and boss.rpc("two_step_help", target=boss.id, reason="Lost it")["error"] == "self")
check("helping needs a reason", boss.rpc("two_step_help", target=admin.id, reason=" ")["error"] == "bad_reason")
admin_old = Staff.also(admin); admin_old.token = admin.token
check("a Super Admin helps an admin", boss.rpc("two_step_help", target=admin.id, reason="Phone stolen, called on video")["ok"] is True and admin_old.rpc("my_role") == "member")
admin.phones = {}
check("the admin logs in with the password and sets it up again", admin.login().me()["due"] == "set_up" and admin.set_up("New phone")[0] == 200 and admin.rpc("my_role") == "admin")
check("the change log says who helped and why", [(x["old_value"], x["changed_by_email"]) for x in dev.get("member_changes?field=eq.two_step&new_value=eq.helped")] == [("Phone stolen, called on video", "boss@demo.test")])
check("the Developer helps a Super Admin", dev.rpc("two_step_help", target=boss.id, reason="Lost the phone")["ok"] is True)
boss.phones = {}
assert boss.login().set_up("Boss phone 3")[0] == 200

# --- Way back 3: the owner, in Supabase, when nobody is left ------------------------------------------------------------------------------------------------------------------
rescue = lambda f, email=None: sql("-c", (open(f"supabase/rescue/{f}.sql", encoding="utf-8").read()).replace("TYPE THE EMAIL HERE", email or "TYPE THE EMAIL HERE"))
gone = Staff.also(dev).login()
check("everything lost: the password gives a member", gone.rpc("my_role") == "member")
check("the file says so when the email is forgotten or wrong", "NOBODY" in rescue("two_step_one_person") and "NOBODY" in rescue("two_step_one_person", "nobody@demo.test") and gone.me()["due"] == "code")
out = rescue("two_step_one_person", " DEV@demo.test ")
check("one person's rescue, as the SQL Editor runs it", "Dev One: OK" in out, out)
gone.login(); gone.phones = {}
check("they log in with the password and set it up on a new phone", gone.me()["due"] == "set_up" and gone.set_up("Rescue phone")[0] == 200 and gone.rpc("my_role") == "developer")
check("the others weren't touched", boss.rpc("my_role") == "super_admin" and admin.rpc("my_role") == "admin")
dev = gone
alone = Staff.also(dev).login()
out = rescue("two_step_off")
check("the big rescue: off for everybody, and the password alone is enough at once", "OK, off for everybody" in out and alone.rpc("my_role") == "developer" and Staff.also(boss).login().rpc("my_role") == "super_admin", out)
check("both are in the log", dev.rpc("features_list")["features"][-1]["reason"] == "Rescue in the SQL Editor" and len(dev.get("member_changes?field=eq.two_step&changed_by_email=eq.Supabase")) == 1)
check("turned on again, it asks again", alone.rpc("feature_set", feature_key="two_step", turn_on=True, reason="Found the phone")["ok"] is True and alone.rpc("my_role") == "member" and dev.rpc("my_role") == "developer")

# --- A second phone, removing one, and stopping -------------------------------------------------------------------------------------------------------------------------------------
check("a second phone can be added while logged in with the code", dev.set_up("Tablet")[0] == 200 and len(dev.me()["phones"]) == 2)
first, second = list(dev.phones)
check("either one works", all((lambda p: p.code(f)[0] == 200 and p.rpc("my_role") == "developer")(Staff.also(dev).login()) for f in (first, second)))
assert dev.login().code(second)[0] == 200
check("the old one can be removed, and doesn't work any more", dev.rpc("two_step_remove", factor_id=first) == {"ok": True, "left": 1} and Staff.also(dev).login().code(first)[0] >= 400 and dev.rpc("my_role") == "developer")
check("nobody removes somebody else's", dev.rpc("two_step_remove", factor_id=next(iter(boss.phones)))["error"] == "not_found")
check("no longer required", dev.rpc("two_step_require", turn_on=False, reason="Only who wants")["ok"] is True)
check("then one can stop using it", dev.rpc("two_step_remove", factor_id=second)["left"] == 0 and dev.me()["codes_left"] == 0 and Staff.also(dev).login().rpc("my_role") == "developer")
check("who still has it is still asked", Staff.also(boss).login().rpc("my_role") == "member")
dev.phones = {}
assert dev.login().set_up("Again")[0] == 200 and dev.rpc("two_step_codes_new")["ok"]

# --- Other edges ----------------------------------------------------------------------------------------------------------------------------------------------------------------------
check("a member who sets up an authenticator by hand gets nothing from it", amy.set_up("Mine")[0] == 200 and amy.rpc("my_role") == "member" and amy.me() == {"ok": True, "staff": False} and amy.rpc("two_step_codes_new")["ok"] is False)
check("made admin later, their login with the code counts", dev.rpc("set_member_admin", target=amy.id, make_admin=True) is None and amy.rpc("my_role") == "admin" and Staff.also(amy).login().rpc("my_role") == "member")
out_everywhere = Staff.also(boss).login(); out_everywhere.code()
http("POST", AUTH + "/logout?scope=global", {}, out_everywhere.token)
check("Log out everywhere ends staff rights at once, not after an hour", out_everywhere.rpc("my_role") == "member")
boss.login(); boss.code()
check("a rejected admin has nothing left", dev.rpc("set_member_status", target=amy.id, new_status="rejected") is None and amy.rpc("my_role") is None and amy.me() == {"ok": True, "staff": False})
check("the reset function's question: the key of the server can't speak for staff who have a second step", sql("-c", f"select public.member_has_perm('{boss.id}', 'members.reset_password')") == "f")
check("asked as the caller, with their own login, it answers right", boss.rpc("has_perm", k="members.reset_password") is True and Staff.also(boss).login().rpc("has_perm", k="members.reset_password") is False)

# A temporary password for somebody with an authenticator app: Supabase wants the code before the new password.
temp = "Temp-pass-9876"
def reset(p):
    sql("-c", f"update auth.users set encrypted_password = extensions.crypt('{temp}', extensions.gen_salt('bf')) where id = '{p.id}'")
    sql("-c", f"update public.profiles set must_change_password = true where id = '{p.id}'")
reset(boss)
fresh = Staff.also(boss).login(temp)
check("a temporary password: no role yet, and the site knows that the code comes first", fresh.rpc("my_role") is None and fresh.me()["staff"] is True and fresh.me()["due"] == "code")
check("the login service refuses the new password until then", http("PUT", AUTH + "/user", {"password": PW}, fresh.token)[0] >= 400)
check("code, then new password, and everything is back", fresh.code()[0] == 200 and http("PUT", AUTH + "/user", {"password": PW}, fresh.token)[0] == 200 and fresh.rpc("finish_password_change") is None and fresh.rpc("my_role") == "super_admin", fresh.rpc("my_role"))
spare = fresh.rpc("two_step_codes_new")["codes"]
reset(boss)
fresh = Staff.also(boss).login(temp)
check("a temporary password and a lost phone: a recovery code opens the way to the new password", fresh.rpc("two_step_recover", code=spare[0])["ok"] is True and http("PUT", AUTH + "/user", {"password": PW}, fresh.token)[0] == 200 and fresh.rpc("finish_password_change") is None and fresh.me()["due"] == "set_up")
boss.phones = {}
check("then they set it up again", boss.login().set_up("New one")[0] == 200 and boss.rpc("my_role") == "super_admin" and boss.rpc("two_step_codes_new")["ok"])
# No longer staff: a member with a password, like the others.
ex = admin
assert ex.login().code()[0] == 200 if ex.phones else ex.login().set_up("Ex")[0] == 200
assert ex.rpc("two_step_codes_new")["ok"]
check("whoever stops being staff keeps nothing that asks for a code", dev.rpc("set_member_admin", target=ex.id, make_admin=False) is None and sql("-c", f"select (select count(*) from auth.mfa_factors where user_id = '{ex.id}') + (select count(*) from public.staff_recovery_codes where member_id = '{ex.id}')") == "0")
check("they change their password as every member does", http("PUT", AUTH + "/user", {"password": PW + "x"}, Staff.also(ex).login().token)[0] == 200 and http("PUT", AUTH + "/user", {"password": PW}, Staff.also(ex).login(PW + "x").token)[0] == 200)

# --- Running files again, and the way back --------------------------------------------------------------------------------------------------------------------------------------------------
snap = lambda: json.dumps([dev.rpc("two_step_staff"), dev.me(), sql("-c", "select md5(string_agg(code_hash, '' order by id)) from public.staff_recovery_codes")], sort_keys=True)
dev.rpc("two_step_require", turn_on=True, reason="Again")
kept = snap()
check("running 022 again keeps codes, phones and settings", "AGAIN" not in step(STEP, dev, "two_step_me") and snap() == kept)
step("supabase/migrations/021_safety_fixes.sql", dev, "two_step_me")
check("known trap: 021 run again stops asking for the code, and 022's check says so", Staff.also(dev).login().rpc("my_role") == "developer" and "RUN 022 AGAIN" in sql("-c", open(STEP, encoding="utf-8").read().split("-- The check: every line must say OK. It only reads.")[1]))
check("and 022 run again mends it", "AGAIN" not in step(STEP, dev, "two_step_me") and snap() == kept and Staff.also(dev).login().rpc("my_role") == "member")
out = sql("-1", "-f", UNDO)
time.sleep(1)
alone = Staff.also(dev).login()
check("the way back: the password alone is enough again, and the functions are gone", out.count("OK") == 2 and "AGAIN" not in out and alone.rpc("my_role") == "developer" and http("POST", f"{REST}/rpc/two_step_me", {}, dev.token)[0] == 404, out)
check("the way back: every function is as before 022", funcs() == start_funcs, [f for f in start_funcs if funcs().get(f) != start_funcs[f]])
check("the way back can be run twice", "AGAIN" not in sql("-1", "-f", UNDO))
check("022 after it: the same phones, codes and setting", "AGAIN" not in step(STEP, dev, "two_step_me") and snap() == kept)
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
