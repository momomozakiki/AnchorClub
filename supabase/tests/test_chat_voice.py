"""Voice messages in chat (step 029), run by run_chat_voice_tests.sh on a throwaway local project."""
import secrets, time

from chat_files_phone import FilePhone as Phone, get
from chat_phone import key
from local_project import check, finish, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/029_chat_voice.sql", "supabase/undo/029_chat_voice.sql"
dev, gallen, amy, bob = (Staff(*a) for a in [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("gallen@demo.test", "Gallen Tan", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five")])
for p in (dev, gallen, amy, bob): p.rpc("chat_agree", rev=1)
FAST = lambda: sql("-c", "delete from public.chat_rate")
G, A, B = Phone(gallen), Phone(amy), Phone(bob)
club = key()
assert gallen.rpc("chat_open", chat=club, name="Tea circle", colour=0, who="all", people=[amy.id, bob.id])["ok"]
defs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
start = defs()
sound = b"\xff\xf1" + secrets.token_bytes(5000)
V = dict(kind="voice", type="audio/aac")
check("before the step a voice message is refused", A.start(club, sound, **V)["ok"] is False)
out = step(STEP, dev, "chat_care_me")
check("the check at the end says OK for every line", out.count("OK") == 4 and "AGAIN" not in out, out)
check("only two functions changed", {f.split("(")[0] for f, h in start.items() if defs().get(f) != h} == {"_chat_file_rule", "_chat_file_care"})
time.sleep(1)
check("the phones hear that voice is on", A.pull()["care"]["files"]["voice"] is True and A.pull()["care"]["files"]["on"] is True)

s = A.start(club, sound, **V)
from chat_files_phone import put
check("a place for it", s["ok"] and put(amy, s["path"], b"x" * (len(sound) + 28))[0] == 200, s)
r = A.push(club, s["id"], seconds=7, name="x", **V)
check("sent", r["ok"], r)
B.pull(); m = B.msgs[s["id"]]
check("it says what it is and how long, as the sender claims", (m["kind"], m["data"]["type"], m["data"]["seconds"], m["body"]) == ("voice", "audio/aac", 7, ""), m)
check("Bob's phone can fetch it, somebody without a phone in the chat can't", get(bob, s["path"])[0] == 200 and get(dev, s["path"])[0] != 200)
check("another kind of file isn't a voice message", A.start(club, sound, kind="voice", type="image/jpeg")["ok"] is False and A.start(club, sound, kind="file", type="audio/aac")["ok"] is False)
check("too long, and nothing", A.start(club, sound, size=1048577, **V)["ok"] is False and A.start(club, b"", size=0, **V)["ok"] is False)
check("photos go on as before", A.start(club, b"\xff\xd8\xff" + sound)["ok"])
check("only its own switch counts", dev.set("chat_files", False)["ok"] and A.start(club, sound, **V)["ok"] and A.start(club, sound)["ok"] is False and dev.set("chat_files", True)["ok"])
check("the switch off: nobody sends, what waits still comes", dev.set("chat_voice", False)["ok"] and A.start(club, sound, **V)["error"] == "off" and len(B.fetch(ack=False)["files"]) == 1 and B.pull()["care"]["files"]["voice"] is False and dev.set("chat_voice", True)["ok"])
FAST()
sql("-c", f"insert into public.chat_facts (id, chat_id, no, sender, kind, file) select gen_random_uuid(), '{club}', 1000 + g, '{amy.id}', 'voice', repeat('ab', 32) from generate_series(1, 59) g")
r = A.start(club, sound, **V)
check("60 a day", r.get("error") == "too_many" and "60 voice messages" in r["message"], r)
check("photos have their own count", A.start(club, b"\xff\xd8\xff" + sound)["ok"])
sql("-c", "delete from public.chat_facts where no > 1000")

# --- A reported one: staff can fetch it, and only until the report is closed
rid = key()
r = bob.rpc("chat_report", id=rid, chat=club, message=s["id"], reason="rude", note="", items=[{"id": s["id"], "body": "", "salt": m["salt"], "type": "audio/aac"}])
check("a report without words", r["ok"], r)
o = bob.rpc("chat_report_file_start", report=rid, size=len(sound))
check("the sound goes along", o["ok"] and put(bob, o["path"], b"y" * (len(sound) + 28))[0] == 200 and bob.rpc("chat_report_file_done", report=rid, key="ab" * 32)["ok"])
item = gallen.rpc("chat_report_open", id=rid)["items"][0]
check("staff see that it is a voice message, and can listen", item["kind"] == "voice" and item["match"] is True and gallen.rpc("chat_report_file", report=rid)["ok"] and get(gallen, o["path"])[0] == 200, item)
check("removed everywhere, like a file", gallen.rpc("chat_file_remove", message=s["id"], reason="A test", never=True)["ok"] and len(bob.rpc("chat_removals", phone=B.id, after=0)["removals"]) == 1)
check("closed with a line on what was heard: the sound goes", gallen.rpc("chat_report_close", id=rid, outcome="Shouting. Talked to them")["ok"] and gallen.rpc("chat_report_file", report=rid)["ok"] is False)

# --- Back and forth
step(STEP, dev, "chat_care_me")
check("running 029 again changes nothing", "AGAIN" not in sql("-c", open(STEP).read().split("-- The check:")[1].split("\n", 1)[1]))
step("supabase/migrations/028_chat_files.sql", dev, "chat_care_me")
check("after 028 the check of 029 would say so", "RUN 029 AGAIN" in sql("-c", open(STEP).read().split("-- The check:")[1].split("\n", 1)[1]))
sql("-1", "-f", STEP); sql("-1", "-f", UNDO)
now = defs()
check("the way back is exactly what was there", now == start, [f for f in set(now) | set(start) if now.get(f) != start.get(f)])
finish()
