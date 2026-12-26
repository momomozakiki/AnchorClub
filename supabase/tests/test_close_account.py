"""Asking for an account to be deleted (step 032), run by run_close_account_tests.sh on a throwaway local project."""
import json, uuid
from concurrent.futures import ThreadPoolExecutor

from chat_phone import Phone, key
from local_project import AUTH, PIN, PW, REST, check, finish, http, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/032_close_account.sql", "supabase/undo/032_close_account.sql"
with ThreadPoolExecutor(6) as pool:
    dev, boss, admin, zed, amy, bob = pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin"),
        ("admin@demo.test", "Admin Three", "is_admin"), ("zed@demo.test", "Zed Zulkifli"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five")])
card = lambda p: int(sql("-c", f"select member_no from public.profiles where id = '{p.id}'"))
def shape():
    return sql("-c", "select table_name, column_name, data_type from information_schema.columns where table_schema = 'public' order by 1, 2") + sql("-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f' order by p.oid::regprocedure::text") + sql("-c", "select key, granted from public.permission_keys k join public.role_permissions r on r.perm = k.key order by 1, r.role") + sql("-c", "select key from public.features order by 1")
before = shape()

out = step(STEP, dev, "account_close_me")
check("the check at the end says OK for every line", out.count("OK") == 4 and "AGAIN" not in out, out)
check("only Super Admins get the permission", "members.delete" in boss.rpc("my_permissions") and "members.delete" not in admin.rpc("my_permissions") + zed.rpc("my_permissions"))
check("a member can't be given it", dev.rpc("permissions_save", changes=[{"role": "member", "key": "members.delete", "on": True}], reason="Try")["error"] == "locked")
F = ["account_close_me", "account_close_ask", "account_close_stop", "account_closings_list"]
check("a visitor can't call anything", all(http("POST", f"{REST}/rpc/{f}", {})[0] in (401, 403, 404) for f in F) and http("POST", f"{REST}/rpc/account_close_do", {"member": zed.id, "card": 1})[0] in (401, 403, 404))
check("nobody reads or writes the tables", all(http(m, REST + t, b, p.token)[0] in (401, 403) for t in ("/account_closings", "/accounts_closed") for p in (zed, dev) for m, b in (("GET", None), ("POST", {}))))

# --- A member with a life in the club
for p in (dev, zed): assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
reason = dev.rpc("point_reasons_list")["reasons"][0]["label"]
give = lambda n, why: dev.rpc("points_admin_adjust", target=zed.id, amount=n, reason=why, pin=PIN, idem_key=str(uuid.uuid4()))
assert give(50, reason)["ok"]
c = zed.rpc("company_save", target=None, content={"name": "Zed Works", "fields": ["other"], "about": "A company for the tests.", "services": [{"name": "Work"}], "whatsapp": "+65 8111 1111"})
assert c.get("id"), c
for p in (admin, zed, amy): p.rpc("chat_agree", rev=1)
G, Z, A = Phone(admin), Phone(zed), Phone(amy)
g = key(); assert admin.rpc("chat_open", chat=g, name="Tea circle", colour=0, who="all", people=[zed.id, amy.id])["ok"]
Z.pull(); Z.say(g, "Hello from me"); A.pull(); zed.rpc("chat_club", chat=key())

# --- Asking
r = zed.rpc("account_close_me")
check("before asking", (r["on"], r["asked"], r["points"], r["staff"]) == (True, None, 50, False), r)
r = zed.rpc("account_close_ask", note="  Moving\n away ")
check("asked", r["ok"] and r["asked"] and r["from"] > r["asked"], r)
first = r["asked"]
check("asking again doesn't start again", zed.rpc("account_close_ask")["asked"] == first)
check("nothing is deleted by asking", zed.rpc("chat_seen", chat=g)["ok"] and Z.say(g, "Still here")["ok"])
check("staff can't ask for their own", admin.rpc("account_close_ask")["error"] == "staff" and dev.rpc("account_close_ask")["error"] == "staff")
check("a long note is refused", amy.rpc("account_close_ask", note="x" * 301)["error"] == "not_valid" and amy.rpc("account_close_me")["asked"] is None)
sql("-c", f"update public.profiles set status = 'pending' where id = '{bob.id}'")
check("somebody who still waits for approval may ask too", bob.rpc("account_close_ask")["ok"] and bob.rpc("account_close_stop")["asked"] is None)
sql("-c", f"update public.profiles set status = 'approved' where id = '{bob.id}'")
check("admins and members don't see the list", admin.rpc("account_closings_list")["error"] == "not_admin" and zed.rpc("account_closings_list")["error"] == "not_admin")
l = boss.rpc("account_closings_list")["asked"]
check("a Super Admin does, with what is in the way", len(l) == 1 and (l[0]["name"], l[0]["card"], l[0]["note"], l[0]["ready"], l[0]["points"]) == ("Zed Zulkifli", card(zed), "Moving away", False, 50), l)

# --- Deleting
do = lambda p=boss, m=zed, n=None: p.rpc("account_close_do", member=m.id, card=n if n is not None else card(m))
check("not before 7 days", do()["error"] == "too_early")
sql("-c", "update public.account_closings set asked_at = now() - interval '6 days 23 hours'"); check("nor an hour before", do()["error"] == "too_early")
sql("-c", "update public.account_closings set asked_at = now() - interval '7 days 1 minute'")
check("not by an admin, a member, or the wrong card number", do(admin)["error"] == "not_admin" and do(zed)["error"] == "not_admin" and do(n=99999999)["error"] == "not_valid" and boss.rpc("account_close_do", member=zed.id, card=None)["error"] == "not_valid")
check("not somebody who didn't ask, nor somebody who isn't there", do(m=amy)["error"] == "not_found" and boss.rpc("account_close_do", member=key(), card=1)["error"] == "not_found")
check("not with points", do()["error"] == "points")
zed.rpc("points_create_gift", amount=20, note=None, for_member_no=None, pin=PIN, idem_key=str(uuid.uuid4()))
opened = sql("-c", f"select count(*) from public.point_codes where creator_id = '{zed.id}' and kind = 'gift' and status = 'open'")
check("nor with an open Send code", opened == "1" and do()["error"] == "code" and boss.rpc("account_closings_list")["asked"][0]["code"] is True, opened)
for i in sql("-c", f"select id from public.point_codes where creator_id = '{zed.id}' and status = 'open'").splitlines(): dev.rpc("points_admin_cancel_code", code_id=i)
r = give(-50, "They gave them back"); check("the points are taken back first", r["ok"], r)
sql("-c", f"update public.profiles set is_admin = true where id = '{zed.id}'"); check("nor when they came to the staff meanwhile", do()["error"] == "staff")
sql("-c", f"update public.profiles set is_admin = false where id = '{zed.id}'")
check("taken back in time: not any more", zed.rpc("account_close_stop")["asked"] is None and do()["error"] == "not_found")
zed.rpc("account_close_ask"); sql("-c", "update public.account_closings set asked_at = now() - interval '8 days'")
no, others = card(zed), sql("-c", f"select md5(string_agg(p::text, ',' order by p.id)) from public.profiles p where id <> '{zed.id}'")
with ThreadPoolExecutor(3) as pool: many = [x.get("error", "ok") for x in pool.map(lambda _: boss.rpc("account_close_do", member=zed.id, card=no), range(3))]
check("deleted, once, also when pressed three times", sorted(many) == ["not_found", "not_found", "ok"], many)
check("the login is gone", "access_token" not in http("POST", AUTH + "/token?grant_type=password", {"email": "zed@demo.test", "password": PW})[1] and sql("-c", "select count(*) from auth.users where email = 'zed@demo.test'") == "0")
check("their old login does nothing any more", zed.rpc("account_close_me")["ok"] is False and zed.rpc("chat_pull", phone=Z.id, have=[])["ok"] is False)
check("everybody else is as before", sql("-c", f"select md5(string_agg(p::text, ',' order by p.id)) from public.profiles p") == others)
left = {}
for t in sql("-c", "select tablename from pg_tables where schemaname = 'public'").splitlines():
    rows = sql("-c", f'select coalesce(string_agg(x::text, chr(10)), \'\') from public."{t}" x')
    for w in ("zed@demo.test", "Zed Zulkifli", "8111 1111", "Zed Works", "Moving away", "Hello from me", "Still here"):
        if w in rows and not (w == "8111 1111" and t == "profiles"): left.setdefault(t, set()).add(w)
check("nothing about them is left but the lists that stay on purpose: points, chat's log, and a line that still waits for a phone", all(found <= {"point_ledger": {"zed@demo.test"}, "chat_log": {"Zed Zulkifli"}, "chat_waiting": {"Zed Zulkifli"}}.get(t, set()) for t, found in left.items()), left)
check("the club has the card number and who did it, no name", boss.rpc("account_closings_list")["closed"][0]["card"] == no and boss.rpc("account_closings_list")["closed"][0]["by"] == "boss@demo.test" and boss.rpc("account_closings_list")["asked"] == [])
check("the points still add up", dev.rpc("points_admin_audit")["balanced"] is True, dev.rpc("points_admin_audit"))
A.pull(); G.pull()
check("chat goes on for the others", A.say(g, "Bye")["ok"] and "Zed Zulkifli" not in json.dumps(A.chats[g]["info"]))
check("the same email can join again as somebody new", "user" in http("POST", AUTH + "/signup", {"email": "zed@demo.test", "password": PW, "data": {"name": "Zed Again", "phone": "+65 8111 1111", "nationality": "SG", "consent": True}})[1])

# --- The switch, and back
amy.rpc("account_close_ask")
check("off: no new request, the one there can be taken back and is still in the list", dev.set("close_account", False)["ok"] and bob.rpc("account_close_ask")["error"] == "off" and bob.rpc("account_close_me")["on"] is False
      and len(boss.rpc("account_closings_list")["asked"]) == 1 and amy.rpc("account_close_stop")["asked"] is None and dev.set("close_account", True)["ok"])
sql("-1", "-f", STEP); check("running 032 again changes nothing", boss.rpc("account_closings_list")["closed"][0]["card"] == no)
sql("-1", "-f", UNDO)
check("the way back is exactly what was there", shape() == before)
finish()
