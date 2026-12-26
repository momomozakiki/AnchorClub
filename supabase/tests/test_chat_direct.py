"""The club chat and one to one (step 030), run by run_chat_direct_tests.sh on a throwaway local project."""
import json, time
from concurrent.futures import ThreadPoolExecutor

from chat_phone import Phone, key
from local_project import check, finish, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/030_chat_direct.sql", "supabase/undo/030_chat_direct.sql"
with ThreadPoolExecutor(6) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin"),
        ("gallen@demo.test", "Gallen Tan", "is_admin"), ("farah@demo.test", "Farah Lim", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six")]))
dev, boss, gallen, farah, amy, bob, mei = people
for p in people: p.rpc("chat_agree", rev=1)
FAST = lambda: sql("-c", "delete from public.chat_rate")
D, S, G, F, A, B, M = (Phone(p) for p in people)
group = key()
assert gallen.rpc("chat_open", chat=group, name="Tea circle", colour=0, who="all", people=[amy.id, bob.id, farah.id])["ok"]
G.say(group, "Before the step"); F.pull()
defs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
def shape():
    return sql("-c", "select table_name, column_name, data_type from information_schema.columns where table_schema = 'public' order by 1, 2") + sql("-c", "select conname, pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace order by 1, 2") + sql("-c", "select tgrelid::regclass, tgname from pg_trigger where not tgisinternal order by 1, 2") + sql("-c", "select key, granted from public.permission_keys k join public.role_permissions r on r.perm = k.key order by 1, r.role") + sql("-c", "select key from public.features order by 1")
start, before = defs(), shape()
inside = lambda c: set(sql("-c", f"select p.name from public.chat_people m join public.profiles p on p.id = m.person_id where m.chat_id = '{c}' and m.left_at is null").splitlines())

out = step(STEP, dev, "chat_care_me")
check("the check at the end says OK for every line", out.count("OK") == 5 and "AGAIN" not in out, out)
check("only the eight functions changed", {f.split("(")[0] for f, h in start.items() if defs().get(f) != h} == {"_chat_info", "_chat_runs", "_chat_why_not", "chat_leave", "chat_people_find", "chat_groups_list", "_chat_care", "chat_removals"}, {f for f, h in start.items() if defs().get(f) != h})
time.sleep(1); A.pull(); B.pull(); G.pull()
check("groups are as before", A.words(group) == ["Before the step"] and A.chats[group]["info"]["name"] == "Tea circle" and G.say(group, "After")["ok"])
c = A.pull()["care"]["talk"]
check("the phones hear that it is on, and who may write to one person", c == {"on": True, "may": False, "wipe": []} and G.pull()["care"]["talk"]["may"] is True, c)

# --- The club chat
i = key()
r = amy.rpc("chat_club", chat=i)
check("a member opens it", r == {"ok": True, "id": i}, r)
check("everybody who may answer is in it", inside(i) == {"Amy Four", "Dev One", "Boss Two", "Gallen Tan", "Farah Lim"}, inside(i))
A.pull(); G.pull()
check("she sees it as The club, staff see her name", A.chats[i]["info"]["name"] == "The club" and G.chats[i]["info"]["name"] == "Amy Four" and A.chats[i]["info"]["sort"] == "club")
line = [m["body"] for m in A.msgs.values() if m["chat"] == i]
check("the first line says who reads it", line == ["Everybody on the club's staff can read this chat and answer in it"], line)
check("again, also from the second phone at once: the same one", amy.rpc("chat_club", chat=key())["id"] == i)
with ThreadPoolExecutor(6) as pool:
    ids = list(pool.map(lambda _: bob.rpc("chat_club", chat=key()), range(6)))
check("six tries at the same moment make one", len({x.get("id") for x in ids if x["ok"]}) == 1 and sql("-c", f"select count(*) from public.chats where sort = 'club' and with_id = '{bob.id}'").strip() == "1", ids)
A.say(i, "When do you open?"); F.pull(); S.pull()
check("all staff get it", F.words(i) == ["When do you open?"] and S.words(i) == ["When do you open?"])
F.say(i, "At nine"); A.pull(); G.pull()
check("one answers, she and the others see it", A.words(i)[-1] == "At nine" and G.words(i)[-1] == "At nine")
bc = ids[0]["id"]
B.pull()
check("nobody else sees it: not another member, not by its id", i not in B.pull()["chats"] and bob.rpc("chat_push", chat=i, id=key(), body="x", salt="0" * 32)["error"] == "not_found" and bob.rpc("chat_seen", chat=i)["ok"] is False)
check("staff don't open one", gallen.rpc("chat_club", chat=key())["error"] == "staff")
check("nobody leaves it, and nobody runs it", amy.rpc("chat_leave", chat=i)["error"] == "club" and gallen.rpc("chat_leave", chat=i)["error"] == "club"
      and all(gallen.rpc(f, **a)["ok"] is False for f, a in (("chat_edit", dict(chat=i, name="xx", colour=0, who="all")), ("chat_add", dict(chat=i, people=[bob.id])), ("chat_remove", dict(chat=i, person=amy.id)), ("chat_close", dict(chat=i, shut=True)), ("chat_hand_over", dict(chat=i, person=farah.id)), ("chat_picture", dict(chat=i, id=key(), picture="QUJD")))))
check("bob is still not in amy's", "Bob Five" not in inside(i))
FAST()

# --- Staff come and go
sql("-c", f"update public.profiles set is_admin = true where id = '{mei.id}'")
check("somebody new on the staff comes into every club chat", "Mei Six" in inside(i) and "Mei Six" in inside(bc))
M.pull(); A.say(i, "Hello Mei"); M.pull()
check("and sees from now on", M.words(i) == ["Hello Mei"])
sql("-c", f"update public.profiles set is_admin = false where id = '{mei.id}'")
r = M.pull()
check("not staff any more: out at once, and their phone is told to drop it", "Mei Six" not in inside(i) and set(r["care"]["talk"]["wipe"]) == {i, bc} and i not in [c["id"] for c in r["chats"]], r["care"]["talk"])
A.say(i, "Is Mei gone?"); M.pull()
check("nothing more reaches them", M.words(i) == ["Hello Mei"])
A.pull()
check("the member isn't told who left the staff", not any("Mei" in (m.get("body") or "") for m in A.msgs.values() if m["kind"] == "system"))
check("and doesn't see them in the chat", "Mei Six" not in [p["name"] for p in A.chats[i]["info"]["people"]])
sql("-c", f"update public.profiles set is_admin = true where id = '{mei.id}'")
check("back on the staff: in again, nothing to drop", M.pull()["care"]["talk"]["wipe"] == [] and "Mei Six" in inside(i))
sql("-c", f"update public.profiles set status = 'rejected' where id = '{mei.id}'")
check("rejected: told where chat is shut", set(mei.rpc("chat_removals", phone=M.id, after=0)["wipe"]) == {i, bc})
sql("-c", f"update public.profiles set status = 'approved', is_admin = false where id = '{mei.id}'")
check("the club can choose that they keep it", gallen.rpc("chat_staff_keep", keep=True)["ok"] is False and boss.rpc("chat_staff_keep") == {"ok": True, "keep": False} and boss.rpc("chat_staff_keep", keep=True)["keep"] is True)
sql("-c", f"update public.profiles set is_admin = true where id = '{mei.id}'"); M.pull()
sql("-c", f"update public.profiles set is_admin = false where id = '{mei.id}'"); r = M.pull()
check("then it stays, and nothing more comes", r["care"]["talk"]["wipe"] == [] and next(c for c in r["chats"] if c["id"] == i)["state"] == "removed")
boss.rpc("chat_staff_keep", keep=False)

# --- The box in Permissions
FAST()
r = boss.rpc("permissions_save", changes=[{"role": "admin", "key": "chat.direct", "on": False}], reason="A test")
check("a Super Admin unticks the box on the website", r.get("ok") is True, r)
sql("-c", "update public.role_permissions set granted = false where role = 'admin' and perm = 'chat.direct'")
check("unticked for admins: they are out, the others stay", inside(i) == {"Amy Four", "Dev One", "Boss Two"}, inside(i))
check("and the database refuses them", G.say(i, "x")["ok"] is False and gallen.rpc("chat_direct", chat=key(), person=amy.id)["ok"] is False)
sql("-c", "update public.role_permissions set granted = true where role = 'admin' and perm = 'chat.direct'")
check("ticked again: back in", {"Gallen Tan", "Farah Lim"} <= inside(i))

# --- One to one
FAST(); j = key()
check("a member can't", amy.rpc("chat_direct", chat=key(), person=bob.id)["ok"] is False and amy.rpc("chat_people_find")["ok"] is False)
r = gallen.rpc("chat_direct", chat=j, person=amy.id)
check("staff write to one person", r == {"ok": True, "id": j}, r)
A.pull(); G.pull()
check("each sees the other's name", A.chats[j]["info"]["name"] == "Gallen Tan" and G.chats[j]["info"]["name"] == "Amy Four" and inside(j) == {"Amy Four", "Gallen Tan"})
G.say(j, "Your card is ready"); A.pull(); A.say(j, "Thank you"); G.pull()
check("both write", A.words(j) == ["Your card is ready"] and G.words(j)[-1] == "Thank you" or G.words(j) == ["Thank you"])
check("other staff don't see it, a Super Admin neither (D2)", j not in str(F.pull()["chats"]) and j not in str(S.pull()["chats"]) and boss.rpc("chat_push", chat=j, id=key(), body="x", salt="0" * 32)["ok"] is False)
check("nor on the website's list", j not in json.dumps(boss.rpc("chat_groups_list")) and i not in json.dumps(boss.rpc("chat_groups_list")) and group in json.dumps(boss.rpc("chat_groups_list")))
check("a second one with the same person is the same", gallen.rpc("chat_direct", chat=key(), person=amy.id)["id"] == j)
check("not with oneself, not with a stranger", gallen.rpc("chat_direct", chat=key(), person=gallen.id)["error"] == "self" and gallen.rpc("chat_direct", chat=key(), person=key())["error"] == "not_found")
s = key()
check("two staff: one chat, whoever starts", gallen.rpc("chat_direct", chat=s, person=farah.id)["id"] == s and farah.rpc("chat_direct", chat=key(), person=gallen.id)["id"] == s)
sql("-c", "update public.role_permissions set granted = false where role = 'admin' and perm = 'chat.direct'")
check("unticked: neither can write, nothing is lost", G.say(j, "x")["error"] == "not_allowed" and A.say(j, "x")["error"] == "not_allowed" and inside(j) == {"Amy Four", "Gallen Tan"})
sql("-c", "update public.role_permissions set granted = true where role = 'admin' and perm = 'chat.direct'")
check("ticked again: it goes on", A.say(j, "Still there?")["ok"])
FAST()
check("she leaves: closed for both", amy.rpc("chat_leave", chat=j)["ok"] and G.say(j, "Hello?")["error"] == "closed")
r = gallen.rpc("chat_direct", chat=key(), person=amy.id)
check("and he can't pull her back", r["error"] == "they_left", r)
k = key(); gallen.rpc("chat_direct", chat=k, person=bob.id); gallen.rpc("chat_leave", chat=k)
check("he left himself: he can open it again", gallen.rpc("chat_direct", chat=key(), person=bob.id)["id"] == k and inside(k) == {"Gallen Tan", "Bob Five"} and G.pull()["ok"] and G.say(k, "Back")["ok"])
sql("-c", f"insert into public.chats (id, name, colour, who, sort, with_id, opened_by) select gen_random_uuid(), 'x1', 0, 'all', 'direct', p.id, '{farah.id}' from public.profiles p cross join generate_series(1, 1) where p.id not in ('{farah.id}', '{gallen.id}')")
check("a report from one to one goes to staff as always", (lambda m: bob.rpc("chat_report", id=key(), chat=k, message=m["id"], reason="rude", note="", items=[{"id": m["id"], "body": m["body"], "salt": m["salt"]}])["ok"])(G.say(k, "Something rude")) and len(boss.rpc("chat_reports_list")["reports"]) == 1 and gallen.rpc("chat_reports_list")["reports"] == [])

# --- Staff who leave the staff, and accounts that go
sql("-c", f"update public.profiles set is_admin = false where id = '{gallen.id}'")
r = G.pull()
check("his chats with members close and go from his phone, the one with staff stays", inside(k) == {"Bob Five"} and k in r["care"]["talk"]["wipe"] and B.say(k, "x")["error"] == "closed" and inside(s) == {"Gallen Tan", "Farah Lim"}, r["care"]["talk"])
check("he can still answer there, and start nothing", G.say(s, "Bye")["ok"] and gallen.rpc("chat_direct", chat=key(), person=mei.id)["ok"] is False)
sql("-c", f"update public.profiles set is_admin = true where id = '{gallen.id}'")
sql("-c", f"delete from auth.users where id = '{bob.id}'")
check("an account is deleted: its club chat goes here, the others go on", sql("-c", f"select count(*) from public.chats where id = '{bc}'").strip() == "0" and A.say(i, "Still fine")["ok"])

# --- The switch
FAST()
check("off: nobody writes there, groups go on", dev.set("chat_direct", False)["ok"] and A.say(i, "x")["error"] == "off" and amy.rpc("chat_club", chat=key())["error"] == "off" and gallen.rpc("chat_direct", chat=key(), person=mei.id)["ok"] is False
      and farah.rpc("chat_push", chat=group, id=key(), body="Group", salt="0" * 32)["ok"] and A.pull()["care"]["talk"]["on"] is False)
check("on: as if nothing had happened", dev.set("chat_direct", True)["ok"] and A.say(i, "Back")["ok"] and {"Gallen Tan", "Farah Lim"} <= inside(i))

# --- Back and forth
sql("-1", "-f", STEP)
tail = open(STEP).read().split("-- The check:")[1].split("\n", 1)[1]
check("running 030 again changes nothing", "AGAIN" not in sql("-c", tail) and A.say(i, "Again")["ok"])
sql("-1", "-f", "supabase/migrations/023_chat.sql")
check("after 023 the check of 030 would say so", "RUN 030 AGAIN" in sql("-c", tail))
for f in ("024_chat_care", "025_chat_alerts", "027_chat_trial", "028_chat_files", "029_chat_voice"): sql("-1", "-f", f"supabase/migrations/{f}.sql")
sql("-1", "-f", STEP); sql("-1", "-f", UNDO)
now = defs()
check("the way back is exactly what was there", now == start, [f for f in set(now) | set(start) if now.get(f) != start.get(f)])
check("tables, triggers, permissions and switches too", shape() == before)
time.sleep(1); FAST()
check("groups go on", farah.rpc("chat_push", chat=group, id=key(), body="After the way back", salt="0" * 32)["ok"])
finish()
