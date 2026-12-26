"""The trial group of chat (step 027), run by run_chat_trial_tests.sh on a throwaway local project."""
from concurrent.futures import ThreadPoolExecutor

from chat_phone import Phone, key
from local_project import REST, Person, check, finish, http, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/027_chat_trial.sql", "supabase/undo/027_chat_trial.sql"
with ThreadPoolExecutor(6) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("gallen@demo.test", "Gallen Tan", "is_admin"),
        ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six")]))
dev, gallen, amy, bob, mei = people
for p in people: p.rpc("chat_agree", rev=1)
D, A, B = Phone(dev), Phone(amy), Phone(bob)
no = lambda p: int(sql("-c", f"select member_no from public.profiles where id = '{p.id}'"))
club = key()
assert dev.rpc("chat_open", chat=club, name="Tea circle", colour=0, who="all", people=[amy.id, bob.id])["ok"]
defs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
start = defs()

out = step(STEP, dev, "chat_trial_get")
check("the check at the end says OK for every line", out.count("OK") == 3 and "AGAIN" not in out, out)
check("only the three functions changed", {f for f, h in start.items() if defs().get(f) != h} == {"_has_perm_as(uuid,text)", "_chat_may(uuid,text)", "chat_people_find(text,text,text)"},
      {f for f, h in start.items() if defs().get(f) != h})
check("it starts off, and nobody loses chat", dev.rpc("chat_trial_get") == {"ok": True, "on": False, "people": []} and all("chat.use" in p.rpc("my_permissions") for p in people))
FNS = {"chat_trial_get": {}, "chat_trial_set": {"turn_on": True}, "chat_trial_add": {"card": no(mei)}, "chat_trial_remove": {"person": mei.id}, "chat_health": {}}
check("a member and an admin without the permission get nothing", all(p.rpc(f, **a)["ok"] is False for p in (amy, gallen) for f, a in FNS.items()))
check("a visitor neither", all(http("POST", f"{REST}/rpc/{f}", a)[0] in (401, 403, 404) for f, a in FNS.items()))
check("nobody reads or writes the list itself", all(http(m, REST + "/chat_trial", b, p.token)[0] in (401, 403) for p in (dev, amy) for m, b in (("GET", None), ("POST", {}))))

A.pull(); B.pull()
check("add by card number", dev.rpc("chat_trial_add", card=no(amy)) == {"ok": True, "name": "Amy Four"} and dev.rpc("chat_trial_add", card=no(amy))["ok"])
check("an unknown number and staff are refused", dev.rpc("chat_trial_add", card=99999999)["error"] == "not_found" and dev.rpc("chat_trial_add", card=None)["error"] == "not_found" and dev.rpc("chat_trial_add", card=no(gallen))["error"] == "not_valid")
check("on", dev.rpc("chat_trial_set", turn_on=True)["ok"] and dev.rpc("chat_trial_get")["on"] is True)
check("who has chat now: staff and Amy", ["chat.use" in p.rpc("my_permissions") for p in people] == [True, True, True, False, False])
check("the list says whose phone has chat", [(p["name"], p["app"], p["by"]) for p in dev.rpc("chat_trial_get")["people"]] == [("Amy Four", True, "Dev One")])
sent = A.say(club, "In the trial")
check("Amy writes; Bob can't write or fetch, but what is deleted still goes from his phone", sent["ok"] and B.say(club, "x")["error"] == "not_allowed" and B.pull()["open"] is False)
check("staff find only people who have chat", sorted(p["name"] for p in dev.rpc("chat_people_find")["people"]) == ["Amy Four", "Gallen Tan"])
check("no alerts for Bob", sql("-c", f"select public._chat_may('{bob.id}', 'chat.use'), public._chat_may('{amy.id}', 'chat.use'), public._chat_may('{gallen.id}', 'chat.open_groups')") == "f|t|t")
h = dev.rpc("chat_health")
check("the numbers: one message waits, nothing is lost", (h["sent"], h["late"], h["soon"], h["missed"]) == (1, 0, 0, 0) and h["waiting"] >= 1 and h["phones"] == 3, h)
check("everybody again", dev.rpc("chat_trial_set", turn_on=False)["ok"] and B.pull()["open"] is True and "In the trial" in B.words(club))
D.pull(); A.pull(); B.pull()
h = dev.rpc("chat_health")
check("everything fetched: nothing waits", h["waiting"] == 0, h)
A.say(club, "Old one")
sql("-c", "update public.chat_waiting set at = now() - interval '25 days'")
h = dev.rpc("chat_health")
check("a message that waits 25 days is named", (h["late"], h["soon"], h["missed"]) == (h["waiting"], h["waiting"], 0) and h["waiting"] > 0, h)
sql("-c", "update public.chat_waiting set at = now() - interval '31 days'", "-c", "update public.chat_settings set swept_at = now() - interval '2 hours'")
A.pull()
h = dev.rpc("chat_health")
check("dropped after 30 days: the phones that missed it are counted", h["waiting"] == 0 and h["missed"] == 2, h)
r = B.pull()
check("Bob's phone knows of the gap, and the count goes down", B.gaps == 1 and dev.rpc("chat_health")["missed"] == 1, (B.gaps, dev.rpc("chat_health")))
check("off the list", dev.rpc("chat_trial_remove", person=amy.id)["ok"] and dev.rpc("chat_trial_get")["people"] == [])
log = [l["what"] for l in dev.rpc("chat_log_list")["log"]]
check("the log says who did what", {"added to the trial group", "taken off the trial group", "chat only for the trial group", "chat open to everybody"} <= set(log), log)
check("chat's own switch still turns off all of it", dev.set("chat", False)["ok"] and "chat.use" not in dev.rpc("my_permissions") and dev.set("chat", True)["ok"])
dev.rpc("chat_trial_set", turn_on=True)
step(STEP, dev, "chat_trial_get")
check("running 027 again keeps it on", dev.rpc("chat_trial_get")["on"] is True)
sql("-1", "-f", UNDO)
check("the way back is exactly what was there", defs() == start and all("chat.use" in p.rpc("my_permissions") for p in people), {f for f in set(defs()) ^ set(start)} or [f for f in start if defs().get(f) != start[f]])
step(STEP, dev, "chat_trial_get")
check("and forward again", dev.rpc("chat_trial_get")["on"] is False)
finish()
