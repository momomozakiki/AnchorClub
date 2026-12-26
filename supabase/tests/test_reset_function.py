"""The admin-reset-password Edge Function, run by run_reset_function_tests.sh with Supabase's own program."""
import os

from local_project import AUTH, PW, check, finish, http, sql
from two_step_people import Staff

URL = f"http://127.0.0.1:{os.environ['GATE_PORT']}/functions/v1/admin-reset-password"
dev = Staff("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Staff("admin@demo.test", "Admin Two", "is_admin")
amy = Staff("amy@demo.test", "Amy Three")
ben = Staff("ben@demo.test", "Ben Four")
reset = lambda who, whom: http("POST", URL, {"memberId": getattr(whom, "id", whom)}, who and who.token)

s, r = reset(None, amy)
check("without a login: refused", s == 401, (s, r))
check("a member can't reset anybody", reset(ben, amy)[0] == 403)
check("nobody resets an admin, or themselves, or somebody who isn't there", [reset(dev, x)[0] for x in (admin, dev, "nonsense", "00000000-0000-4000-8000-000000000000")] == [400, 400, 400, 404])
old = amy.token
s, r = reset(admin, amy)
check("an admin resets a member's password", s == 200 and len(r["password"]) == 14 and r["loggedOut"] == "yes", (s, r))
temp = r["password"]
check("the old password no longer works, the temporary one does", amy.login(PW).token is None and amy.login(temp).token is not None)
check("the temporary one opens nothing", amy.rpc("points_my")["can_use"] is False and amy.rpc("my_permissions") == [])
s, r = http("POST", dev.rest("rpc/finish_password_change"), {}, amy.token)
check("saying it is changed without changing it: refused", s >= 400 and "new password" in r["message"], (s, r))
http("PUT", AUTH + "/user", {"password": "My-own-pass-55"}, amy.token)
http("POST", dev.rest("rpc/finish_password_change"), {}, amy.token)
check("their own one opens everything again", amy.rpc("points_my")["can_use"] is True)
log = dev.get("member_changes?field=eq.password&order=id")
check("the log has the reset, by whom, and the change; the password is nowhere", [(x["new_value"], x["changed_by_email"]) for x in log] == [("reset", "admin@demo.test"), ("changed", "amy@demo.test")] and temp not in sql("-c", "select string_agg(to_jsonb(m)::text, '') from public.member_changes m"))
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "members.reset_password", "on": False}], reason="Try it")
check("without the permission: refused", reset(admin, amy)[0] == 403)
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "members.reset_password", "on": True}], reason="Back")

# Two-step login: the function must ask whether THIS login typed the code.
assert admin.set_up()[0] == 200
check("an admin logged in with the code can reset", reset(admin, amy)[0] == 200)
thief = Staff.also(admin).login()
s, r = reset(thief, amy)
check("with the admin's password alone: refused, and it says why", s == 403 and "code" in r["error"], (s, r))
assert dev.set_up()[0] == 200 and dev.rpc("two_step_codes_new")["ok"] and dev.rpc("two_step_require", turn_on=True, reason="All staff")["ok"]
new = Staff("new@demo.test", "New Admin", "is_admin")
check("required for all: an admin who hasn't set it up can't reset", reset(new, amy)[0] == 403 and new.set_up()[0] == 200 and reset(new, amy)[0] == 200)
finish()
