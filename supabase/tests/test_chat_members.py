"""Members who write to each other (step 033), run by run_chat_members_tests.sh on a throwaway local project."""
import time
from concurrent.futures import ThreadPoolExecutor

from chat_phone import Phone, key
from local_project import check, finish, own, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/033_chat_members.sql", "supabase/undo/033_chat_members.sql"
with ThreadPoolExecutor(6) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin"),
        ("gallen@demo.test", "Gallen Tan", "is_admin"), ("farah@demo.test", "Farah Lim", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six"), ("zoe@demo.test", "Zoe Seven")]))
dev, boss, gallen, farah, amy, bob, mei, zoe = people
for p in people: p.rpc("chat_agree", rev=1)
FAST = lambda: sql("-c", "delete from public.chat_rate")
G, F, A, B, M = (Phone(p) for p in (gallen, farah, amy, bob, mei))                       # dev, boss and zoe never opened chat
start_chat = lambda p, who, **k: p.rpc("chat_direct", chat=k.get("id") or key(), person=who.id)
flag = lambda who, name, on: sql("-c", f"update public.profiles set {name} = {on} where id = '{who.id}'")
box = lambda role, perm, on: sql("-c", f"update public.role_permissions set granted = {on} where role = '{role}' and perm = '{perm}'")
inside = lambda c: set(sql("-c", f"select p.name from public.chat_people m join public.profiles p on p.id = m.person_id where m.chat_id = '{c}' and m.left_at is null").splitlines())
staff_of = lambda c: sql("-c", f"select p.name from public.chats k join public.profiles p on p.id = k.staff_id where k.id = '{c}'")
seen = lambda p, **k: {x["name"]: x for x in p.rpc("chat_people_find", **k).get("people", [])}
defs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
def shape():
    return sql("-c", "select table_name, column_name, data_type from information_schema.columns where table_schema = 'public' order by 1, 2") + sql("-c", "select conname, pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace order by 1, 2") + sql("-c", "select tgrelid::regclass, tgname from pg_trigger where not tgisinternal order by 1, 2") + sql("-c", "select key, granted from public.permission_keys k join public.role_permissions r on r.perm = k.key order by 1, r.role") + sql("-c", "select key from public.features order by 1") + sql("-c", "select proname, proacl::text from pg_proc where pronamespace = 'public'::regnamespace and proname like '%chat%' order by 1, 2")

# --- What was there before
old, duo, club = key(), key(), key()
assert start_chat(gallen, amy, id=old)["ok"] and start_chat(gallen, farah, id=duo)["ok"] and amy.rpc("chat_club", chat=club)["ok"]
G.say(old, "Before the step"); A.pull()
lost = key(); start_chat(gallen, zoe, id=lost); r = G.say(lost, "Hello Zoe"); G.pull(); Z = Phone(zoe); Z.pull()
check("before: words to somebody without chat were gone, and nobody was told", r["ok"] and Z.words(lost) == [] and Z.gaps == 0)
sql("-c", f"delete from public.chat_phones where person_id = '{zoe.id}'")
check("before: a member couldn't", start_chat(amy, bob)["ok"] is False and amy.rpc("chat_people_find")["ok"] is False)
start, before = defs(), shape()

out = step(STEP, dev, "chat_care_me")
check("the check at the end says OK for every line", out.count("OK") == 4 and "AGAIN" not in out, out)
changed = {f.split("(")[0] for f, h in start.items() if defs().get(f) != h}
check("only the five functions changed", changed == {"_chat_talk_care", "_chat_staff_sync", "chat_direct", "_chat_why_not", "chat_people_find"}, changed)
check("schema.sql says the same", own(open(STEP).read()) in open("supabase/schema.sql").read())
check("the chats that were there know who is staff in them", staff_of(old) == "Gallen Tan" and staff_of(duo) == "Gallen Tan")
time.sleep(1); G.pull()
check("and go on", G.say(old, "After the step")["ok"] and A.say(old, "Thanks")["ok"] and A.say(club, "Hello club")["ok"])
c = A.pull()["care"]["talk"]
check("the phones hear it", c == {"on": True, "members": True, "may": True, "wipe": []} and G.pull()["care"]["talk"]["may"] is True, c)

# --- The list
FAST()
l = seen(amy)
check("a member sees the members and the staff who answer, not herself", set(l) == {"Bob Five", "Mei Six", "Zoe Seven", "Gallen Tan", "Farah Lim", "Boss Two", "Dev One"}, set(l))
check("and who can be reached", l["Bob Five"]["chat"] is True and l["Boss Two"]["chat"] is False, {k: v["chat"] for k, v in l.items()})
check("no email, no phone number", set(l["Bob Five"]) == {"id", "name", "registered", "card", "element", "staff", "chat"}, set(l["Bob Five"]))
check("searching works", set(seen(amy, words="bob")) == {"Bob Five"})
box("admin", "chat.direct", "false"); FAST()
check("staff who don't answer aren't shown to members, but to staff", not {"Gallen Tan", "Farah Lim"} & set(seen(amy)) and "Farah Lim" in seen(gallen))
box("admin", "chat.direct", "true")
sql("-c", f"update public.profiles set status = 'pending' where id = '{mei.id}'"); FAST()
check("somebody who isn't approved isn't shown, and sees nothing", "Mei Six" not in seen(amy) and mei.rpc("chat_people_find")["ok"] is False and start_chat(amy, mei)["error"] == "not_found" and start_chat(mei, amy)["ok"] is False)
sql("-c", f"update public.profiles set status = 'approved' where id = '{mei.id}'")

# --- Two members
FAST(); d = key()
r = start_chat(amy, bob, id=d)
check("a member writes to a member", r == {"ok": True, "id": d}, r)
A.pull(); B.pull()
check("each sees the other's name, nobody else is in it", A.chats[d]["info"]["name"] == "Bob Five" and B.chats[d]["info"]["name"] == "Amy Four" and inside(d) == {"Amy Four", "Bob Five"} and staff_of(d) == "")
A.say(d, "Lunch?"); B.pull(); B.say(d, "At one"); A.pull()
check("both write", B.words(d) == ["Lunch?"] and A.words(d)[-1] == "At one")
check("one chat for the two, whoever starts", start_chat(bob, amy)["id"] == d and start_chat(amy, bob)["id"] == d)
with ThreadPoolExecutor(6) as pool:
    ids = list(pool.map(lambda i: start_chat(*((bob, mei) if i % 2 else (mei, bob))), range(6)))
check("six tries at the same moment make one", len({x.get("id") for x in ids if x["ok"]}) == 1 and all(x["ok"] for x in ids), ids)
check("staff don't see it: not on a phone, not in the list of groups, not by its id", d not in str(G.pull()["chats"]) and d not in str(boss.rpc("chat_groups_list")) and gallen.rpc("chat_push", chat=d, id=key(), body="x", salt="0" * 32)["ok"] is False)
check("a third member neither", mei.rpc("chat_push", chat=d, id=key(), body="x", salt="0" * 32)["error"] == "not_found" and mei.rpc("chat_direct", chat=d, person=amy.id).get("id") != d)
check("nobody runs it", all(amy.rpc(f, **a)["ok"] is False for f, a in (("chat_edit", dict(chat=d, name="xx", colour=0, who="all")), ("chat_add", dict(chat=d, people=[mei.id])), ("chat_remove", dict(chat=d, person=bob.id)), ("chat_close", dict(chat=d, shut=True)))))
check("not with oneself, not with a stranger", start_chat(amy, amy)["error"] == "self" and amy.rpc("chat_direct", chat=key(), person=key())["error"] == "not_found")
FAST()
check("a report from it goes to staff as always", (lambda m: B.pull() and bob.rpc("chat_report", id=key(), chat=d, message=m["id"], reason="rude", note="", items=[{"id": m["id"], "body": m["body"], "salt": m["salt"]}])["ok"])(A.say(d, "Something rude")) and len(boss.rpc("chat_reports_list")["reports"]) == 1)
FAST()
check("a member writes to staff", start_chat(bob, gallen)["ok"] and staff_of(start_chat(bob, gallen)["id"]) == "Gallen Tan")

# --- Whom nothing reaches
FAST(); n = sql("-c", "select count(*) from public.chats")
r = start_chat(amy, zoe)
check("no chat is opened with somebody who isn't on chat", r["error"] == "not_on_chat" and sql("-c", "select count(*) from public.chats") == n, r)
sql("-c", f"update public.chat_phones set seen_at = now() - interval '91 days' where person_id = '{bob.id}'")
r = A.say(d, "Are you there?")
check("nor does a message go to somebody who hasn't been there for 90 days", r["error"] == "not_on_chat" and "isn't" not in r["message"] and seen(amy)["Bob Five"]["chat"] is False, r)
bob.rpc("chat_phone_add", phone=B.id, phone_name="Phone"); B.pull()
check("they open the app: it works again", A.say(d, "Are you there?")["ok"] and B.pull()["ok"] and B.words(d)[-1] == "Are you there?")
sql("-c", "update public.chat_phones set out_at = now() where person_id in (select id from public.profiles where is_admin)")
r = A.say(club, "Anybody?")
check("the club chat too, when no staff is on chat", r["error"] == "not_on_chat" and "Nobody at the club" in r["message"], r)
sql("-c", "update public.chat_phones set out_at = null"); FAST()

# --- Blocks
bm = ids[0]["id"]
assert bob.rpc("chat_block", person=mei.id, hide=True)["ok"]
bob.rpc("chat_leave", chat=bm)
check("I left and I blocked them: unblock first", start_chat(bob, mei)["error"] == "blocked")
check("they can't pull me back", start_chat(mei, bob)["error"] == "they_left")
bob.rpc("chat_block", person=mei.id, hide=False)
check("unblocked: I can open it again", start_chat(bob, mei)["id"] == bm)
gid = key(); gallen.rpc("chat_open", chat=gid, name="Tea circle", colour=0, who="all", people=[amy.id, mei.id])      # one can block only whom one shares a chat with
assert amy.rpc("chat_block", person=mei.id, hide=True)["ok"]; FAST()
r = start_chat(mei, amy)
check("somebody who blocked me looks like somebody who isn't on chat", r["error"] == "not_on_chat" and seen(mei)["Amy Four"]["chat"] is False, r)
check("and I can't write to whom I blocked", start_chat(amy, mei)["error"] == "blocked")
amy.rpc("chat_block", person=mei.id, hide=False)

# --- Members who come and go
sql("-c", f"update public.profiles set status = 'rejected' where id = '{amy.id}'")
r = B.say(d, "Where are you?")
sql("-c", f"update public.profiles set status = 'approved' where id = '{amy.id}'"); A.pull(); B.pull(); FAST()
check("stopped and approved again: her chat with Bob is still there, nothing is dropped", inside(d) == {"Amy Four", "Bob Five"} and A.pull()["care"]["talk"]["wipe"] == [] and A.say(d, "I'm back")["ok"] and B.say(d, "Good")["ok"], (inside(d), r))
flag(amy, "is_admin", "true"); A.pull()
check("she joins the staff: they go on", A.say(d, "I work here now")["ok"] and B.say(d, "Congratulations")["ok"] and staff_of(d) == "")
flag(amy, "is_admin", "false"); r = A.pull()
check("she leaves the staff: her own chat stays, the club's go", inside(d) == {"Amy Four", "Bob Five"} and d not in r["care"]["talk"]["wipe"] and A.say(d, "Not any more")["ok"], r["care"]["talk"])
FAST(); mg = start_chat(mei, gallen)["id"]
flag(gallen, "is_admin", "false"); r = G.pull()
check("staff leave: chats they had as staff close and go, also those a member started", inside(old) == {"Amy Four"} and mg in r["care"]["talk"]["wipe"] and old in r["care"]["talk"]["wipe"] and A.say(old, "x")["error"] == "closed", r["care"]["talk"])
check("the one with the other staff stays, and the other is now its staff", inside(duo) == {"Gallen Tan", "Farah Lim"} and staff_of(duo) == "Farah Lim" and G.say(duo, "Bye")["ok"])
FAST()
check("as a member he can write to Amy again: the same chat", start_chat(gallen, amy)["id"] == old and staff_of(old) == "" and G.pull()["ok"] and G.say(old, "Now as a member")["ok"] and old not in G.pull()["care"]["talk"]["wipe"])
flag(farah, "is_admin", "false"); F.pull(); FAST()
check("the last staff in a chat leaves too: it goes from their phone", inside(duo) == {"Gallen Tan"} and G.say(duo, "x")["error"] == "closed")
flag(gallen, "is_admin", "true"); flag(farah, "is_admin", "true"); G.pull(); F.pull(); FAST()

# --- How many a day
sql("-c", f"insert into public.chats (id, name, colour, who, sort, with_id, opened_by) select gen_random_uuid(), 'x1', 0, 'all', 'direct', p.id, '{mei.id}' from public.profiles p where p.id in ('{farah.id}', '{amy.id}', '{dev.id}')")
have = int(sql("-c", f"select count(*) from public.chats where sort = 'direct' and opened_by = '{mei.id}'"))
sql("-c", "alter table public.chats drop constraint if exists chats_with_id_fkey"); sql("-c", f"insert into public.chats (id, name, colour, who, sort, with_id, opened_by) select gen_random_uuid(), 'x1', 0, 'all', 'direct', gen_random_uuid(), '{mei.id}' from generate_series(1, {10 - have})")
Phone(boss)
r = start_chat(mei, boss)
check("a member starts 10 a day", r["error"] == "too_many" and "10" in r["message"], r)
sql("-c", f"delete from public.chats where name = 'x1'"); sql("-c", "alter table public.chats add constraint chats_with_id_fkey foreign key (with_id) references public.profiles (id) on delete cascade"); FAST()

# --- The switch and the box
check("off: members can't write to each other or see each other, the rest goes on", dev.set("chat_members", False)["ok"] and A.say(d, "x")["error"] == "not_allowed" and amy.rpc("chat_people_find")["ok"] is False
      and start_chat(amy, mei)["ok"] is False and A.say(club, "Club")["ok"] and G.say(old, "x")["ok"] and start_chat(gallen, bob)["ok"])
c = A.pull()["care"]["talk"]
check("the phones hear it", c["members"] is False and c["may"] is False and c["on"] is True, c)
check("on: as if nothing had happened", dev.set("chat_members", True)["ok"] and A.say(d, "Again")["ok"])
check("the other switch off: members go on, staff stop", dev.set("chat_direct", False)["ok"] and A.say(d, "Still fine")["ok"] and A.say(club, "x")["error"] == "off" and G.say(old, "x")["error"] == "not_allowed"
      and not {"Gallen Tan", "Dev One"} & set(seen(amy)) and "Bob Five" in seen(amy) and start_chat(amy, gallen)["ok"] is False and A.pull()["care"]["talk"]["may"] is True and G.pull()["care"]["talk"]["may"] is False)
dev.set("chat_direct", True); FAST()
r = boss.rpc("permissions_save", changes=[{"role": "member", "key": "chat.members", "on": False}], reason="A test")
check("a Super Admin may untick the box for members", r.get("ok") is True, r)
box("member", "chat.members", "false")
check("then members can't, staff can", A.say(d, "x")["error"] == "not_allowed" and start_chat(amy, mei)["ok"] is False and G.say(old, "x")["ok"] and A.say(old, "x")["ok"])
box("member", "chat.members", "true"); FAST()

# --- The trial of chat, and accounts that go
check("a member who is deleted: the chat goes here, the other's go on", sql("-c", f"delete from auth.users where id = '{mei.id}'") == "" and sql("-c", f"select count(*) from public.chats where id = '{bm}'") == "0" and B.say(d, "Fine")["ok"])

# --- Back and forth
sql("-1", "-f", STEP)
tail = open(STEP).read().split("-- The check:")[1].split("\n", 1)[1]
check("running 033 again changes nothing", "AGAIN" not in sql("-c", tail) and A.say(d, "Again")["ok"] and staff_of(d) == "")
sql("-1", "-f", "supabase/migrations/030_chat_direct.sql")
check("after 030 the check would say so", "RUN 033 AGAIN" in sql("-c", tail))
sql("-1", "-f", "supabase/migrations/031_chat_more.sql"); sql("-1", "-f", STEP); time.sleep(1); FAST()
check("run again: it works again", "AGAIN" not in sql("-c", tail) and A.say(d, "And again")["ok"])
sql("-1", "-f", UNDO)
now = defs()
check("the way back is exactly what was there", now == start, [f for f in set(now) | set(start) if now.get(f) != start.get(f)])
check("tables, switches and rights too", shape() == before)
time.sleep(1); FAST(); B.pull()
check("chats between members are closed, what was said arrived, and staff go on", A.say(d, "x")["error"] == "closed" and B.words(d)[-1] == "And again" and G.say(old, "After the way back")["ok"] and start_chat(amy, bob)["ok"] is False)
sql("-1", "-f", STEP); time.sleep(1); FAST()
check("the step once more: members open their chat again, and nobody in it is staff", start_chat(bob, amy)["id"] == d and staff_of(d) == "" and staff_of(old) == "Gallen Tan" and B.say(d, "Hello again")["ok"])
finish()
