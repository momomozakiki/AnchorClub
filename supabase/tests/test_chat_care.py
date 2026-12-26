"""Care and control for chat (step 024), run by run_chat_care_tests.sh on a throwaway local project. Rule numbers are those of docs/chat.md."""
import time
from concurrent.futures import ThreadPoolExecutor

from chat_phone import Phone, key
from local_project import REST, Person, check, finish, http, own, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/024_chat_care.sql", "supabase/undo/024_chat_care.sql"
VISITOR = (401, 403, 404)
with ThreadPoolExecutor(8) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin"),
        ("sue@demo.test", "Sue Super", "is_admin is_super_admin"), ("gallen@demo.test", "Gallen Tan", "is_admin"), ("farah@demo.test", "Farah Lim", "is_admin"),
        ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six"), ("zed@demo.test", "Zed Outside")]))
dev, boss, sue, gallen, farah, amy, bob, mei, zed = people
FAST = lambda: sql("-c", "delete from public.chat_rate")
G, F, A, B, M, S = Phone(gallen), Phone(farah), Phone(amy), Phone(bob), Phone(mei), Phone(boss)
club = key()
check("a group from before the step", gallen.rpc("chat_open", chat=club, name="Tea circle", colour=0, who="all", people=[p.id for p in (farah, amy, bob, mei, boss)])["ok"])
old = B.say(club, "Written before the step")
funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
start = funcs()

# --- The step itself ----------------------------------------------------------------------------------------------------------
out = step(STEP, dev, "chat_care_me")
check("the check at the end says OK for every line", out.count("OK") == 5 and "AGAIN" not in out, out)
check("only the three open places of 023 changed", {f for f, h in start.items() if funcs().get(f) != h} == {"_chat_halt(uuid)", "_chat_care(uuid)", "_chat_care_sweep()"})
api = dict(l.split("|") for l in sql("-c", "select p.proname, pg_get_function_identity_arguments(p.oid) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'").splitlines())
ZERO = {"uuid": key(), "text": "x", "bigint": 1, "integer": 1, "jsonb": [], "boolean": True, "uuid[]": [], "timestamp with time zone": "2027-01-01"}
def blind(fn, p):
    args = {a.split()[0]: ZERO.get(a.split(" ", 1)[1]) for a in api[fn].split(", ") if a}
    return http("POST", f"{REST}/rpc/{fn}", args, p and p.token)
check("a visitor calls none, and nobody an inner function", all(blind(f, None)[0] in VISITOR for f in api) and all(blind(f, dev)[0] in VISITOR for f in api if f.startswith("_")))
STAFF = ["chat_reports_list", "chat_report_open", "chat_report_name", "chat_report_close", "chat_message_remove", "chat_stop", "chat_unstop", "chat_stops_list", "chat_wipe", "chat_groups_list", "chat_shut",
         "chat_settings_get", "chat_settings_set", "chat_pause", "chat_log_list"]
check("a member gets nothing from the staff functions", all(blind(f, amy)[1]["ok"] is False for f in STAFF), [(f, blind(f, amy)[1]) for f in STAFF if blind(f, amy)[1]["ok"]])
check("nobody reads or writes the tables", all(http(m, f"{REST}/{t}", {} if m == "POST" else None, p.token)[0] in VISITOR for t in ("chat_reports", "chat_stops", "chat_blocks", "chat_agreed") for m in ("GET", "POST") for p in (dev, amy)))
check("who has the two permissions", [("chat.moderate" in p.rpc("my_permissions"), "chat.settings" in p.rpc("my_permissions")) for p in (dev, boss, gallen, amy)] == [(True, True), (True, True), (True, False), (False, False)])

# --- The rules before the first message ------------------------------------------------------------------------------------------
r = A.say(club, "Too early")
check("nobody writes before they said yes to the rules", r["error"] == "rules", r)
care = A.pull()["care"]
check("the phone gets the rules to show, and messages still arrive", care["rules"]["rev"] == 1 and "Be kind" in care["rules"]["text"] and A.words(club) == ["Written before the step"], care)
check("a yes to other rules doesn't count", amy.rpc("chat_agree", rev=7)["error"] == "changed" and A.say(club, "x")["error"] == "rules")
check("after the yes: writing works, and the rules don't come again", amy.rpc("chat_agree", rev=1)["ok"] and A.say(club, "Now")["ok"] and A.pull()["care"]["rules"] is None)
check("staff say yes too, before they open or name a group", gallen.rpc("chat_open", chat=key(), name="No", colour=0, who="all", people=[])["error"] == "rules" and gallen.rpc("chat_edit", chat=club, name="No", colour=0, who="all")["error"] == "rules")
for p in people: p.rpc("chat_agree", rev=1)
check("only with the permission: change the rules", gallen.rpc("chat_settings_set", rules_on=True, rules="Be nice to everybody.", contact="x", again=False)["error"] == "not_allowed")
s = boss.rpc("chat_settings_get")
check("a small correction asks nobody again", boss.rpc("chat_settings_set", rules_on=True, rules=s["rules"] + "\n6. Have fun.", contact="WhatsApp +65 0000 0000", again=False)["ok"] and A.say(club, "Goes on")["ok"] and A.pull()["care"]["contact"] == "WhatsApp +65 0000 0000")
check("new rules ask everybody again", boss.rpc("chat_settings_set", rules_on=True, rules="Be nice to everybody.", contact="", again=True)["ok"] and A.say(club, "x")["error"] == "rules" and A.pull()["care"]["rules"] == {"rev": 2, "text": "Be nice to everybody."})
check("the switch: rules off, and everybody writes", boss.rpc("chat_settings_set", rules_on=False, rules="Be nice to everybody.", contact="", again=False)["ok"] and A.say(club, "Off")["ok"] and A.pull()["care"]["rules"] is None)
check("empty rules are refused", boss.rpc("chat_settings_set", rules_on=True, rules=" ", contact="", again=False)["error"] == "not_valid")

# --- Reports: F6 --------------------------------------------------------------------------------------------------------------------
said = [B.say(club, f"Line {i}") for i in range(8)]
bad = B.say(club, "Something rude")
said += [B.say(club, f"After {i}") for i in range(7)]
FAST(); A.pull()
item = lambda m, **k: {"id": m["id"], "body": m["body"], "salt": m["salt"]} | k
around = [item(m) for m in said[-12:-7]] + [item(bad)] + [item(m) for m in said[-7:-2]]
rid = key()
def report(p, m, items, id=None, reason="rude", note=""): return p.rpc("chat_report", id=id or key(), chat=club, message=m["id"], reason=reason, note=note, items=items)
r = report(A.p, bad, around, rid, note="Please look")
check("a member reports a message with what was around it", r["ok"], r)
check("the same report again is one", report(amy, bad, around, rid)["ok"] and report(amy, bad, around)["ok"] and sql("-c", "select count(*) from public.chat_reports") == "1")
check("somebody else's report id is refused", report(mei, bad, around, rid)["error"] == "not_valid")
r = gallen.rpc("chat_reports_list")["reports"]
check("staff see it, with the registered name beside the one shown", len(r) == 1 and (r[0]["chat"], r[0]["reason"], r[0]["registered"], r[0]["shown"]) == ("Tea circle", "rude", "Bob Five", "Bob Five"), r)
check("the number for the menu, also in the phone's pull", gallen.rpc("chat_care_me")["reports"] == 1 and G.pull()["care"]["reports"] == 1 and A.pull()["care"]["reports"] is None)
r = gallen.rpc("chat_report_open", id=rid)
check("the words, in order, each one confirmed, 5 before and 5 after", [i["body"] for i in r["items"]] == [m["body"] for m in said[3:8]] + ["Something rude"] + [m["body"] for m in said[8:13]] and all(i["match"] for i in r["items"]), r)
check("nobody learns from it who reported", amy.id not in str(r) and "Amy" not in str({**r, "items": 0}) and r["may_name"] is False)
check("an admin can't open the name, a Super Admin can, and both looks are in the log", gallen.rpc("chat_report_name", id=rid)["error"] == "not_allowed" and boss.rpc("chat_report_name", id=rid)["name"] == "Amy Four"
      and [l["what"] for l in boss.rpc("chat_log_list")["log"][:2]] == ["who reported was opened", "report opened"], boss.rpc("chat_log_list")["log"][:3])
check("the log never holds words or the reporter", "rude" not in str(boss.rpc("chat_log_list")) and "Amy" not in str([l for l in boss.rpc("chat_log_list")["log"] if "report" in l["what"]]))
r = report(mei, bad, [item(bad, body="Something I made up")])
fake = boss.rpc("chat_reports_list")["reports"][-1]["id"]
check("changed words are taken, and shown as not what was sent", r["ok"] and [i["match"] for i in boss.rpc("chat_report_open", id=fake)["items"]] == [False])
check("without the secret part it can't be confirmed", report(farah, bad, [{"id": bad["id"], "body": "Something rude"}])["ok"] and [i["match"] for i in boss.rpc("chat_report_open", id=boss.rpc("chat_reports_list")["reports"][-1]["id"])["items"]] == [None])
check("who wrote it is what the server knows, whatever the phone says", report(farah, said[0], [item(said[0], by=mei.id, no=1, at=5)])["ok"] and boss.rpc("chat_report_open", id=boss.rpc("chat_reports_list")["reports"][-1]["id"])["items"][0]["by"] == bob.id)
check("not: my own message, a system line, a message of another group, without its words, for no reason, nonsense", [report(*a)["error"] for a in (
    (bob, bad, [item(bad)]), (amy, {"id": sql("-c", "select id from public.chat_facts where kind = 'system' limit 1")}, [item(bad)]), (amy, {"id": key()}, [item(bad)]), (amy, said[1], [item(bad)]),
    (amy, said[1], [item(said[1])], None, "because"), (amy, said[1], ["x"]), (amy, said[1], [{"id": 5, "body": {}, "salt": None}]), (amy, said[1], []))] ==
    ["not_valid", "not_found", "not_found", "not_valid", "not_valid", "not_valid", "not_valid", "not_valid"])
check("somebody outside the group learns nothing", report(zed, bad, [item(bad)]) == zed.rpc("chat_report", id=key(), chat=key(), message=key(), reason="rude", note="", items=[item(bad)]))
sql("-c", "update public.chat_reports set by_id = null")
FAST(); many = [report(amy, m, [item(m)])["ok"] for m in said[:11]]
check("10 a day", many == [True] * 10 + [False], many)
sql("-c", "delete from public.chat_reports where id <> '" + rid + "'"); sql("-c", f"update public.chat_reports set by_id = '{amy.id}'")

# Somebody who came later can't use a report to get hold of older messages, and somebody who was in it before can still report.
FAST(); gallen.rpc("chat_add", chat=club, people=[zed.id]); Z = Phone(zed); Z.pull()
new = B.say(club, "New rude words"); Z.pull()
check("only messages from their own time come along", report(zed, new, [item(bad, salt=None), item(new)])["ok"] and [i["body"] for i in boss.rpc("chat_report_open", id=boss.rpc("chat_reports_list")["reports"][-1]["id"])["items"]] == ["New rude words"])
gallen.rpc("chat_remove", chat=club, person=mei.id); gallen.rpc("chat_add", chat=club, people=[mei.id])
check("joined again: an older message can still be reported, with its secret part", report(mei, said[2], [item(said[2])])["ok"] and report(mei, said[3], [item(said[3], salt=None)])["error"] == "not_valid")
gallen.rpc("chat_remove", chat=club, person=mei.id)
check("after leaving a group too", report(mei, said[4], [item(said[4])])["ok"])
gallen.rpc("chat_add", chat=club, people=[mei.id])

# --- Who may judge whom ---------------------------------------------------------------------------------------------------------------
FAST()
says = {p.p.id: p.say(club, f"By {p.p.email}") for p in (G, S)}; D = Phone(dev); gallen.rpc("chat_add", chat=club, people=[dev.id, sue.id]); D.pull(); says[dev.id] = D.say(club, "By dev")
sees = {}
for who in (gallen, boss, dev):
    i = key(); check(f"a report about {who.email}", report(amy, says[who.id], [item(says[who.id])], i)["ok"])
    sees[who.email.split("@")[0]] = [n for n, p in (("dev", dev), ("boss", boss), ("sue", sue), ("gallen", gallen), ("farah", farah)) if p.rpc("chat_report_open", id=i)["ok"]]
check("about an admin: Super Admins. About a Super Admin: the Developer. About the Developer: Super Admins. Never the person or a colleague", sees == {"gallen": ["dev", "boss", "sue"], "boss": ["dev"], "dev": ["boss", "sue"]}, sees)
lists = {n: {r["registered"] for r in p.rpc("chat_reports_list")["reports"]} for n, p in (("dev", dev), ("boss", boss), ("gallen", gallen), ("farah", farah))}
check("the lists say the same", "Boss Two" in lists["dev"] and "Dev One" not in lists["dev"] and "Boss Two" not in lists["boss"] and "Dev One" in lists["boss"] and all("Gallen Tan" not in lists[n] and "Boss Two" not in lists[n] for n in ("gallen", "farah")), lists)
check("the log doesn't tell a Super Admin that they were reported", not [l for l in boss.rpc("chat_log_list")["log"] if l["person"] == "Boss Two" and "report" in l["what"]] and [l for l in dev.rpc("chat_log_list")["log"] if l["person"] == "Boss Two" and "report" in l["what"]])
check("an admin doesn't see the log", gallen.rpc("chat_log_list")["ok"] is False)
sql("-c", f"update public.profiles set is_admin = false where id = '{gallen.id}'")
check("somebody who isn't admin any more: still only for Super Admins, because of what they were then", not any(r["registered"] == "Gallen Tan" for r in farah.rpc("chat_reports_list")["reports"]) and gallen.rpc("chat_reports_list")["ok"] is False)
sql("-c", f"update public.profiles set is_admin = true where id = '{gallen.id}'; update public.profiles set is_admin = true where id = '{bob.id}'")
check("somebody who became admin: from now on only Super Admins", not any(r["registered"] == "Bob Five" for r in farah.rpc("chat_reports_list")["reports"]) and any(r["registered"] == "Bob Five" for r in boss.rpc("chat_reports_list")["reports"]))
check("a report about me: I can't close it", bob.rpc("chat_report_close", id=rid, outcome="Nothing to see")["error"] == "not_found")
sql("-c", f"update public.profiles set is_admin = false where id = '{bob.id}'")

# --- Removing: F5 ------------------------------------------------------------------------------------------------------------------------
FAST(); amy.rpc("chat_agree", rev=2)
check("a member can't remove somebody's message", amy.rpc("chat_message_remove", id=bad["id"])["error"] == "not_allowed")
check("staff remove a member's message, and every phone hears it", gallen.rpc("chat_message_remove", id=bad["id"])["ok"] and A.pull() and A.msgs[bad["id"]]["gone"] == "staff" and A.msgs[bad["id"]]["body"] is None)
check("the report still has it, and says that it is removed", (r := gallen.rpc("chat_report_open", id=rid))["gone"] and r["items"][5]["body"] == "Something rude")
check("an admin can't remove a colleague's or a Super Admin's message; a Super Admin removes an admin's", [p.rpc("chat_message_remove", id=says[w.id]["id"]).get("error") for p, w in ((farah, gallen), (gallen, boss), (sue, boss), (boss, gallen), (dev, boss), (boss, dev))] == ["not_allowed"] * 3 + [None] * 3)
other = key(); farah.rpc("chat_open", chat=other, name="Farah's group", colour=0, who="all", people=[amy.id])
A.pull(); hidden = A.say(other, "Between us")
check("not in a group they aren't in (D2) ...", gallen.rpc("chat_message_remove", id=hidden["id"])["error"] == "not_found")
farah.rpc("chat_report", id=key(), chat=other, message=hidden["id"], reason="other", note="", items=[item(hidden)])
check("... until it is reported", gallen.rpc("chat_message_remove", id=hidden["id"])["ok"])
check("closing needs a few words, and is done once", gallen.rpc("chat_report_close", id=rid, outcome=" ")["error"] == "not_valid" and gallen.rpc("chat_report_close", id=rid, outcome="Message removed, talked to Bob")["ok"] and farah.rpc("chat_report_close", id=rid, outcome="Again")["ok"]
      and (c := gallen.rpc("chat_reports_list", closed=True)["reports"])[0]["outcome"] == "Message removed, talked to Bob" and c[0]["closed_by"] == "Gallen Tan", c)

# --- Stopping and the pause: F12 ---------------------------------------------------------------------------------------------------------------
FAST()
check("a stop needs a reason", gallen.rpc("chat_stop", person=bob.id, days=7, reason="")["error"] == "not_valid")
check("staff stop a member for a week", gallen.rpc("chat_stop", person=bob.id, days=7, reason="Rude twice")["ok"])
r = B.say(club, "But I")
check("they can't write anywhere, are told until when, and not why", r["error"] == "stopped" and "until" in r["message"] and "Rude" not in r["message"], r)
amy.rpc("chat_push", chat=club, id=key(), body="Still here", salt="0" * 32); care = B.pull()["care"]
check("they can still read, and their phone knows", "Still here" in B.words(club) and care["halt"] == r["message"], care)
check("the list for staff", [(s["name"], s["reason"], s["by"], s["mine"]) for s in farah.rpc("chat_stops_list")["stops"]] == [("Bob Five", "Rude twice", "Gallen Tan", True)])
check("lifted: writing again", farah.rpc("chat_unstop", person=bob.id)["ok"] and B.say(club, "Thank you")["ok"])
gallen.rpc("chat_stop", person=bob.id, days=1, reason="Once more"); sql("-c", "update public.chat_stops set until = now() - interval '1 minute'")
check("it ends by itself", B.say(club, "A new day")["ok"] and B.pull()["care"]["halt"] is None)
check("nobody stops themselves, a colleague, a Super Admin or the Developer; a Super Admin stops an admin", [p.rpc("chat_stop", person=w.id, days=None, reason="Because").get("error") for p, w in ((gallen, gallen), (farah, gallen), (gallen, boss), (boss, sue), (boss, dev), (boss, gallen))] == ["not_allowed"] * 5 + [None])
check("an admin who is stopped can't open or name a group either, and can't lift it", gallen.rpc("chat_open", chat=key(), name="Way round", colour=0, who="all", people=[])["error"] == "stopped" and gallen.rpc("chat_edit", chat=club, name="Way round", colour=0, who="all")["error"] == "stopped" and gallen.rpc("chat_unstop", person=gallen.id)["error"] == "not_allowed")
boss.rpc("chat_unstop", person=gallen.id)
check("only with the permission: pause", gallen.rpc("chat_pause", shut=True)["error"] == "not_allowed" and boss.rpc("chat_pause", shut=True)["ok"])
last = B.words(club)[-1:]; r = [p.say(club, "x")["error"] for p in (A, G, S)]
check("the pause: nobody writes, everybody reads", r == ["paused"] * 3 and A.pull()["care"]["paused"] and B.pull()["ok"], r)
check("deleting my own message still works", amy.rpc("chat_delete", id=sql("-c", f"select id from public.chat_facts where sender = '{amy.id}' and gone_no is null order by no limit 1"))["ok"])
check("on again", boss.rpc("chat_pause", shut=False)["ok"] and A.say(club, "Back")["ok"] and boss.rpc("chat_settings_get")["paused"] is None)

# --- Blocking ------------------------------------------------------------------------------------------------------------------------------
check("a member blocks a member: only their phone knows", amy.rpc("chat_block", person=bob.id, hide=True)["ok"] and A.pull()["care"]["blocked"] == [{"id": bob.id, "name": "Bob Five"}] and B.pull()["care"]["blocked"] == [] and B.say(club, "Hello?")["ok"])
check("staff, myself and strangers can't be blocked; a stranger and nobody get the same answer", amy.rpc("chat_block", person=gallen.id, hide=True)["error"] == "not_valid" and amy.rpc("chat_block", person=amy.id, hide=True) == amy.rpc("chat_block", person=key(), hide=True))
check("unblocked", amy.rpc("chat_block", person=bob.id, hide=False)["ok"] and A.pull()["care"]["blocked"] == [])

# --- Everything from one person: F11 -----------------------------------------------------------------------------------------------------------
FAST(); B.pull(); farah.rpc("chat_add", chat=other, people=[bob.id]); B.pull(); B.say(other, "In the other group"); A.pull()
n = int(sql("-c", f"select count(*) from public.chat_facts where sender = '{bob.id}' and gone_no is null"))
check("an admin can't, a reason is needed", gallen.rpc("chat_wipe", person=bob.id, reason="Asked for it")["error"] == "not_allowed" and boss.rpc("chat_wipe", person=bob.id, reason="")["error"] == "not_valid")
r = boss.rpc("chat_wipe", person=bob.id, reason="Asked to be erased")
A.pull()
check("everything Bob wrote is gone, in every group, on every phone", r["removed"] == n > 15 and not [m for m in A.msgs.values() if m.get("by") == bob.id and m["body"]] and [m for m in A.msgs.values() if m.get("by") == amy.id and m["body"]], r)
marks = sql("-c", f"select count(*), count(distinct gone_no), max(gone_no) from public.chat_facts where chat_id = '{club}' and gone_no is not null")
check("the delete marks have no double numbers", marks.split("|")[0] == marks.split("|")[1] and marks.split("|")[2] == sql("-c", f"select gone_no from public.chats where id = '{club}'"), marks)
check("twice does nothing more, and Bob can write on", boss.rpc("chat_wipe", person=bob.id, reason="Asked to be erased")["removed"] == 0 and B.say(club, "Hello again")["ok"])
check("a Super Admin can't do it to another one, the Developer can", sue.rpc("chat_wipe", person=boss.id, reason="No reason")["error"] == "not_allowed" and dev.rpc("chat_wipe", person=boss.id, reason="Asked for it")["ok"])

# --- Groups for staff ----------------------------------------------------------------------------------------------------------------------------
r = gallen.rpc("chat_groups_list")
check("staff see every group and who is in it, without a word of what is written", {g["name"] for g in r["groups"]} == {"Tea circle", "Farah's group"} and "Amy Four" in r["groups"][0]["people"] and "Between us" not in str(r) and r["may_close"] is False)
check("closing from outside needs chat settings, and the group says so", gallen.rpc("chat_shut", chat=other, shut=True)["error"] == "not_allowed" and boss.rpc("chat_shut", chat=other, shut=True)["ok"] and A.pull() and A.say(other, "x")["error"] == "closed" and "The club closed this group" in [m["body"] for m in A.msgs.values()])
check("and open again", boss.rpc("chat_shut", chat=other, shut=False)["ok"] and A.say(other, "Open")["ok"])

# --- Two-step login, the switch, time, accounts ------------------------------------------------------------------------------------------------------
farah.set_up(); farah.login()
check("staff without their code handle nothing", farah.rpc("chat_reports_list")["ok"] is False and farah.rpc("chat_stop", person=bob.id, days=1, reason="Because")["error"] == "not_allowed")
farah.code()
check("with it they do", farah.rpc("chat_reports_list")["ok"])
dev.set("chat", False)
check("while chat is off: no new reports, but the open ones can be handled", report(amy, bad, [item(bad)])["error"] == "not_allowed" and gallen.rpc("chat_reports_list")["ok"])
dev.set("chat", True)
sql("-c", "update public.chat_reports set closed_at = now() - interval '91 days' where closed_at is not null; update public.chat_settings set swept_at = now() - interval '2 hours'"); A.pull()
r = gallen.rpc("chat_reports_list", closed=True)["reports"]
check("90 days after closing the words are gone, the rest stays for a year", len(r) == 1 and gallen.rpc("chat_report_open", id=rid)["items"] is None and sql("-c", "select count(*) from public.chat_reports where closed_at is null and items is null") == "0")
sql("-c", "update public.chat_reports set closed_at = now() - interval '13 months' where closed_at is not null; update public.chat_settings set swept_at = now() - interval '2 hours'"); A.pull()
check("after a year it is gone", gallen.rpc("chat_reports_list", closed=True)["reports"] == [])
sql("-c", "update public.chat_reports set at = at - interval '15 days'")
check("open for more than 14 days: marked", all(r["late"] for r in boss.rpc("chat_reports_list")["reports"]))
i = key(); m = B.say(club, "One more"); report(amy, m, [item(m)], i); sql("-c", f"delete from auth.users where id in ('{bob.id}', '{amy.id}')")
r = boss.rpc("chat_report_open", id=i)
check("both accounts are gone: the report stays, without a person to stop or a name to open", r["ok"] and r["person"] is None and r["registered"] == "Bob Five" and r["may_name"] is False and r["items"][0]["shown"] == "Former member", r)

# --- Many at once -----------------------------------------------------------------------------------------------------------------------------------------
FAST(); m = M.say(club, "Rush") if mei.rpc("chat_agree", rev=2)["ok"] or True else None
with ThreadPoolExecutor(8) as pool:
    r = list(pool.map(lambda f: f(), [lambda: boss.rpc("chat_wipe", person=mei.id, reason="At once"), lambda: M.say(club, "During"), lambda: gallen.rpc("chat_message_remove", id=m["id"]), lambda: M.pull(),
                                      lambda: boss.rpc("chat_pause", shut=True), lambda: boss.rpc("chat_pause", shut=False), lambda: G.pull(), lambda: gallen.rpc("chat_stop", person=mei.id, days=1, reason="At once")]))
check("many at the same moment: nobody waits for ever", all(isinstance(x, dict) for x in r) and sql("-c", "select count(*) - count(distinct (chat_id, gone_no)) from public.chat_facts where gone_no is not null") == "0", r)
boss.rpc("chat_pause", shut=False)

# --- Running files again, and the way back ---------------------------------------------------------------------------------------------------------------------
TABLES = ("chat_reports", "chat_stops", "chat_blocks", "chat_agreed", "chat_settings", "chats", "chat_facts")
snap = lambda: {t: sql("-c", f"select md5(coalesce(string_agg(x, '|' order by x), '')) from (select to_jsonb(t)::text x from public.{t} t) y") for t in TABLES}
gallen.rpc("chat_stop", person=mei.id, days=None, reason="Stays"); kept = snap()
out = sql("-1", "-f", STEP)
check("running 024 again keeps everything", "AGAIN" not in out and snap() == kept, out)
out = sql("-1", "-f", "supabase/migrations/023_chat.sql"); time.sleep(1)
check("running 023 again doesn't lift a stop or open a function", "AGAIN" not in out and snap() == kept and M.say(club, "x")["error"] == "stopped" and gallen.rpc("chat_reports_list")["ok"])
out = sql("-1", "-f", UNDO); time.sleep(1)
check("the way back: chat goes on as after 023", out.count("OK") == 3 and "LOOK" not in out and M.say(club, "Free")["ok"] and http("POST", f"{REST}/rpc/chat_care_me", {}, dev.token)[0] == 404 and "chat.moderate" not in gallen.rpc("my_permissions"), out)
check("every function is as before 024", funcs() == start, set(funcs().items()) ^ set(start.items()))
check("twice too", "LOOK" not in sql("-1", "-f", UNDO))
out = sql("-1", "-f", STEP); time.sleep(1)
check("024 after it goes on where it stopped", "AGAIN" not in out and M.say(club, "x")["error"] == "stopped" and gallen.rpc("chat_reports_list")["ok"])
out = sql("-1", "-f", "supabase/undo/023_chat.sql"); time.sleep(1)
check("the undo of 023 alone takes everything along", "LOOK" not in out and sql("-c", "select count(*) from public.permission_keys where key like 'chat.%'") == "0", out)
check("023 and 024 again: all there", "AGAIN" not in sql("-1", "-f", "supabase/migrations/023_chat.sql") + sql("-1", "-f", STEP) and (time.sleep(1) or M.say(club, "x")["error"]) == "stopped")
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
