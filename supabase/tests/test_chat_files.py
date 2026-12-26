"""Photos and documents in chat (step 028), run by run_chat_file_tests.sh on a throwaway local project. Rule numbers are those of docs/chat.md."""
import hashlib, json, secrets, time
from concurrent.futures import ThreadPoolExecutor

from chat_files_phone import FilePhone as Phone, bin_, get, put, store
from chat_phone import key
from local_project import REST, check, finish, http, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/028_chat_files.sql", "supabase/undo/028_chat_files.sql"
VISITOR = (401, 403, 404)
with ThreadPoolExecutor(8) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin"),
        ("gallen@demo.test", "Gallen Tan", "is_admin"), ("farah@demo.test", "Farah Lim", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six"), ("zed@demo.test", "Zed Outside")]))
dev, boss, gallen, farah, amy, bob, mei, zed = people
for p in people: p.rpc("chat_agree", rev=1)
FAST = lambda: sql("-c", "delete from public.chat_rate")
G, A, B, M = Phone(gallen), Phone(amy), Phone(bob), Phone(mei)
club, other = key(), key()
assert gallen.rpc("chat_open", chat=club, name="Tea circle", colour=0, who="all", people=[amy.id, bob.id, mei.id])["ok"]
assert gallen.rpc("chat_open", chat=other, name="Garden", colour=1, who="all", people=[amy.id, bob.id])["ok"]
defs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
rows = lambda t, w="true": int(sql("-c", f"select count(*) from public.{t} where {w}"))
start = defs()
jpg = lambda n=5000: b"\xff\xd8\xff" + secrets.token_bytes(n)
sha = lambda d: hashlib.sha256(d).hexdigest()

# --- The step itself
out = step(STEP, dev, "chat_care_me")
check("the check at the end says OK for every line", out.count("OK") == 5 and "AGAIN" not in out and "NO STORAGE" not in out, out)
check("only the three functions changed", {f.split("(")[0] for f, h in start.items() if defs().get(f) != h} == {"_chat_care", "_chat_care_sweep", "chat_report"})
time.sleep(1)
for _ in range(20):
    if amy.rpc("chat_files", phone=A.id).get("ok"): break
    time.sleep(.3)
api = dict(l.split("|") for l in sql("-c", "select p.proname, pg_get_function_identity_arguments(p.oid) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'").splitlines())
ZERO = {"uuid": key(), "text": "x", "bigint": 1, "integer": 1, "jsonb": [], "boolean": True, "uuid[]": [], "timestamp with time zone": "2027-01-01"}
def blind(fn, p):
    args = {a.split()[0]: ZERO.get(a.split(" ", 1)[1]) for a in api[fn].split(", ") if a}
    return http("POST", f"{REST}/rpc/{fn}", args, p and p.token)
check("a visitor calls none, and nobody an inner function", all(blind(f, None)[0] in VISITOR for f in api) and all(blind(f, dev)[0] in VISITOR for f in api if f.startswith("_")))
check("nobody reads or writes the tables", all(http(m, f"{REST}/{t}", {} if m == "POST" else None, p.token)[0] in VISITOR for t in ("chat_files_waiting", "chat_file_needs", "chat_file_asks", "chat_removed_files", "chat_file_trash") for m in ("GET", "POST") for p in (dev, amy)))
FAST()

# --- Sending and fetching
photo = jpg()
s = A.start(club, photo)
check("start gives the object a name, the same one again", s["ok"] and A.start(club, photo, id=s["id"])["path"] == s["path"], s)
check("nobody fetches before it is sent", get(bob, s["path"])[0] != 200 and get(amy, s["path"])[0] != 200)
check("without the file the message isn't taken", A.push(club, s["id"])["error"] == "no_file")
check("only the sender puts it there, and only under this name", put(bob, s["path"], photo + b"x" * 28)[0] != 200 and put(None, s["path"], photo)[0] != 200 and put(amy, key(), photo)[0] != 200)
check("put", put(amy, s["path"], photo + b"x" * 28)[0] == 200)
check("a second time says it is there already", put(amy, s["path"], photo + b"y" * 28)[0] in (400, 409))
r = A.push(club, s["id"], body="Look", name="beach\u202e.jpg", w=800, h=600, preview="QUJD")
check("sent", r["ok"] and r["rn"] == 0, r)
check("a repeat gets the first answer (R1)", A.push(club, s["id"])["no"] == r["no"] and A.start(club, photo, id=s["id"])["sent"] is True)
check("nothing more can be put there", put(amy, s["path"], photo)[0] != 200)
page = B.pull()
e = B.msgs[s["id"]]
check("the message brings words, size, type, a clean name and the preview, not the key", (e["kind"], e["body"], e["data"]) == ("file", "Look", {"print": sha(photo), "size": len(photo), "type": "image/jpeg", "name": "beach.jpg", "w": 800, "h": 600, "preview": "QUJD", "rn": 0}), e)
check("the pull says that a file waits, for this phone", page["care"]["files"]["wait"] == {B.id: 1} and page["care"]["files"]["on"] is True, page["care"])
check("somebody outside, and a visitor, can't fetch it", get(zed, s["path"])[0] != 200 and get(None, s["path"])[0] != 200 and zed.rpc("chat_files", phone=B.id)["ok"] is False)
check("the sender's own phone has nothing to fetch", amy.rpc("chat_files", phone=A.id)["files"] == [])
f = B.fetch(ack=False)["files"][0]
check("Bob fetches it whole, with its key", B.disk[s["id"]] == photo and (f["key"], f["print"], f["size"]) == ("ab" * 32, sha(photo), len(photo)))
check("until his phone says it is saved, it can fetch it again", B.fetch()["files"] and bob.rpc("chat_files", phone=B.id)["files"] == [])
check("then not any more, and the others still can", get(bob, s["path"])[0] != 200 and len(M.p.rpc("chat_files", phone=M.id)["files"]) == 1)
M.pull(); M.fetch(); G.pull(); G.fetch()
check("the last one has it: the row and the key are gone, and the object is rubbish", rows("chat_files_waiting") == 0 and rows("chat_file_trash") == 1)
check("the pull tells a phone that there is rubbish", A.pull()["care"]["files"]["trash"] == 1)
bag = amy.rpc("chat_files", phone=A.id)["trash"]
check("one phone gets it, not all at once", bag == [s["path"]] and bob.rpc("chat_files", phone=B.id)["trash"] == [])
objects = lambda: int(sql("-c", "select count(*) from storage.objects where bucket_id = 'chat-files'"))
bin_(bob, s["path"]); bin_(None, s["path"])
check("nobody but that phone can delete it", objects() == 1)
bin_(amy, s["path"])
check("deleted from the storage", objects() == 0)
s2 = A.start(club, photo); put(amy, s2["path"], photo + b"x" * 28)
bin_(amy, s2["path"])
check("nor can anybody delete an object that isn't rubbish", objects() == 1)
sql("-c", "delete from public.chat_files_waiting"); amy.rpc("chat_files", phone=A.id); bin_(amy, s2["path"])
sql("-c", "update public.chat_file_trash set at = now() - interval '2 days'", "-c", "select public._chat_file_sweep()")
check("and forgotten a day later", rows("chat_file_trash") == 0)

# --- What is refused
FAST()
check("a stranger's group", Phone(zed).start(club, photo)["error"] == "not_found")
big = lambda t, n: A.start(club, b"", type=t, size=n, print="ab" * 32)
DOCX = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
check("sizes: photo 1 MB, document 10 MB", big("image/png", 1048576)["ok"] and big("image/png", 1048577)["ok"] is False and big("application/pdf", 10485760)["ok"] and big(DOCX, 10485761)["ok"] is False)
check("programs, web pages, SVG, archives, macros and old Word files", all(big(t, 5)["error"] == "not_valid" for t in ("application/vnd.android.package-archive", "text/html", "image/svg+xml", "application/zip", "application/vnd.ms-word.document.macroEnabled.12", "application/msword", None)))
check("a voice message isn't there yet", A.start(club, b"x", kind="voice", type="audio/aac")["ok"] is False)
check("a wrong print, no size, no id", A.start(club, b"x", print="zz")["ok"] is False and big("image/png", 0)["ok"] is False and amy.rpc("chat_file_start", chat=club, id=None, kind="file", type="image/png", size=5, print="ab" * 32)["ok"] is False)
s = A.start(club, photo)
check("a file of another length than said isn't taken", put(amy, s["path"], photo)[0] == 200 and A.push(club, s["id"])["error"] == "no_file")
check("somebody else can't push it", B.push(club, s["id"])["error"] == "no_file")
s = A.start(club, photo); put(amy, s["path"], photo + b"x" * 28)
check("another type in the message than allowed", A.push(club, s["id"], type="text/html")["ok"] is False and A.push(club, s["id"], preview="<b>")["ok"] is False and A.push(club, s["id"], preview="A" * 14001)["ok"] is False
      and A.push(club, s["id"], k="short")["ok"] is False and A.push(club, s["id"], w="wide")["ok"] is False)
FAST()
check("the same one, right, goes", A.push(club, s["id"], w=12.7)["ok"])
check("two phones pushing at once: one message", (lambda i: (lambda rs: all(x["ok"] for x in rs) and rows("chat_facts", f"id = '{i['id']}'") == 1)(list(ThreadPoolExecutor(4).map(lambda _: A.push(club, i["id"]), range(4)))))(
      (lambda i: (put(amy, i["path"], photo + b"x" * 28), i)[1])(A.start(club, photo))))
FAST(); sql("-c", f"insert into public.chat_facts (id, chat_id, no, sender, kind, file) select gen_random_uuid(), '{club}', 1000000 + n, '{mei.id}', 'file', repeat('0', 64) from generate_series(1, 30) n")
check("30 a day", M.start(club, photo)["error"] == "too_many")
sql("-c", f"delete from public.chat_facts where sender = '{mei.id}'")
check("the switch off: nobody sends, what waits still comes", dev.set("chat_files", False)["ok"] and A.start(club, photo)["error"] == "off" and len(B.fetch(ack=False)["files"]) == 2 and B.pull()["care"]["files"]["on"] is False)
dev.set("chat_files", True)
sql("-c", "delete from public.chat_files_waiting where ready_at is null")

# --- Six chats, one file; two phones; delete; leaving
FAST()
for p in (A, B, M, G): p.pull(); p.fetch()
A2 = Phone(amy, "Tablet")
r1, r2 = A.share(club, photo), A.share(other, photo)
check("sent on: its own object each time, the same print", r1["ok"] and r2["ok"] and r1["path"] != r2["path"])
check("my second phone gets it too", len(A2.fetch()["files"]) == 2 and A.fetch()["files"] == [])
amy.rpc("chat_phone_out", phone=A2.id)
B.pull(); B.fetch(); G.pull(); G.fetch()
check("Mei isn't in the second group: only one waits, for her", rows("chat_files_waiting") == 1 and [f["message"] for f in M.p.rpc("chat_files", phone=M.id)["files"]] == [r1["id"]])
d = amy.rpc("chat_delete", id=r1["id"])
check("deleted for everyone: the waiting file goes at once (R5)", d["ok"] and rows("chat_files_waiting") == 0 and get(mei, r1["path"])[0] != 200, (d, sql("-c", "select * from public.chat_files_waiting"), get(mei, r1["path"])))
M.pull()
check("and the phone learns that the message is gone", M.msgs[r1["id"]].get("gone") == "sender")
r = A.share(club, photo)
mei.rpc("chat_leave", chat=club)
check("who left can't fetch any more (R7)", get(mei, r["path"])[0] != 200 and mei.rpc("chat_files", phone=M.id)["files"] == [])
check("undo: can again", mei.rpc("chat_undo", chat=club)["ok"] and get(mei, r["path"])[0] == 200, mei.rpc("chat_undo", chat=club))
sql("-c", f"update public.profiles set status = 'rejected' where id = '{mei.id}'")
check("not approved any more: nothing (F10)", get(mei, r["path"])[0] != 200)
sql("-c", f"update public.profiles set status = 'approved' where id = '{mei.id}'")
check("back within 7 days: it still waits", get(mei, r["path"])[0] == 200)
B.fetch(); G.fetch()
check("Mei's phone logged out: nothing waits for it", mei.rpc("chat_phone_out", phone=M.id)["ok"] and rows("chat_files_waiting") == 0)
M = Phone(mei.login())
mei.rpc("chat_agree", rev=1)
FAST()

# --- 14 days, half uploads
r = A.share(club, photo); s = A.start(club, photo)
sql("-c", f"update public.chat_files_waiting set ready_at = now() - interval '15 days' where id = '{r['path']}'", "-c", f"update public.chat_files_waiting set at = now() - interval '25 hours' where id = '{s['path']}'", "-c", "select public._chat_file_sweep()")
check("14 days, and a day for an upload nobody finished: gone (D11)", rows("chat_files_waiting") == 0 and get(bob, r["path"])[0] != 200 and put(amy, s["path"], photo + b"x" * 28)[0] != 200)
lost = key()
sql("-c", f"insert into storage.objects (bucket_id, name, created_at) values ('chat-files', '{lost}', now() - interval '2 days'), ('chat-files', '{key()}', now())", "-c", "select public._chat_file_sweep()")
check("an object that no row knows becomes rubbish, a fresh one doesn't", rows("chat_file_trash", f"id = '{lost}'") == 1 and int(sql("-c", "select count(*) from storage.objects o where not exists (select 1 from public.chat_file_trash t where t.id::text = o.name)")) == 1, sql("-c", "select o.name, o.created_at, t.id from storage.objects o left join public.chat_file_trash t on t.id::text = o.name"))

# --- Ask again
B.pull()
a = bob.rpc("chat_file_ask", phone=B.id, message=r["id"])
check("Bob asks again: the sender's phone is asked", a == {"ok": True, "there": False}, a)
care = A.pull()["care"]["files"]
asks = amy.rpc("chat_files", phone=A.id)["asks"]
check("Amy's phone hears it, with message and print", care["asks"] == 1 and asks == [{"message": r["id"], "print": sha(photo)}], (care, asks))
check("nobody else is told", gallen.rpc("chat_files", phone=G.id)["asks"] == [] and G.pull()["care"]["files"]["asks"] == 0)
check("only the sender can answer", gallen.rpc("chat_file_give", phone=G.id, message=r["id"], size=10)["ok"] is False)
g = amy.rpc("chat_file_give", phone=A.id, message=r["id"], size=len(photo))
put(amy, g["path"], photo + b"z" * 28)
check("given", amy.rpc("chat_file_given", message=r["id"], key="cd" * 32)["ok"] and A.pull()["care"]["files"]["asks"] == 0)
check("only Bob can fetch it, with the new key", get(gallen, g["path"])[0] != 200 and [(f["key"]) for f in B.fetch()["files"]] == ["cd" * 32] and B.disk[r["id"]] == photo)
check("gone after that", rows("chat_files_waiting") == 0)
bob.rpc("chat_file_ask", phone=B.id, message=r["id"])
amy.rpc("chat_file_give", phone=A.id, message=r["id"], size=None)
check("Amy hasn't got it either: she isn't asked every minute", A.pull()["care"]["files"]["asks"] == 0 and amy.rpc("chat_files", phone=A.id)["asks"] == [])
r = A.share(club, photo)
bob.rpc("chat_file_ack", phone=B.id, messages=[r["id"]])
check("while it still waits for others, it is there at once", bob.rpc("chat_file_ask", phone=B.id, message=r["id"]) == {"ok": True, "there": True} and len(B.fetch()["files"]) == 1)
check("not for a message from before one's time, a deleted one or a stranger", zed.rpc("chat_file_ask", phone=Phone(zed).id, message=r["id"])["error"] == "not_found" and bob.rpc("chat_file_ask", phone=B.id, message=r1["id"])["error"] == "not_found")

# --- Removed by the club (F7)
FAST()
bad = jpg()
r = A.share(club, bad, name="bad.jpg", preview="QUJD"); r3 = A.share(other, bad)
B.pull(); B.fetch(); M.pull()
check("a member can't, a reason is needed", bob.rpc("chat_file_remove", message=r["id"], reason="Not nice", never=False)["ok"] is False and gallen.rpc("chat_file_remove", message=r["id"], reason=" ", never=False)["error"] == "not_valid")
check("staff outside the group can't, without a report", farah.rpc("chat_file_remove", message=r["id"], reason="Not nice", never=False)["error"] == "not_found")
check("Gallen removes it, twice pressed is once", gallen.rpc("chat_file_remove", message=r["id"], reason="Not nice", never=False)["ok"] and gallen.rpc("chat_file_remove", message=r["id"], reason="Not nice", never=False)["ok"] and rows("chat_removed_files") == 1)
check("waiting copies in every group are refused at once", rows("chat_files_waiting", f"print = '{sha(bad)}'") == 0 and get(mei, r["path"])[0] != 200)
check("the preview is gone from the box", rows("chat_waiting", "data ? 'preview'") == 0)
rem = bob.rpc("chat_removals", phone=B.id, after=0)["removals"]
check("every phone gets the number and the print", rem == [{"no": rem[0]["no"], "print": sha(bad)}] and B.pull()["care"]["files"]["rn"] == rem[0]["no"] and bob.rpc("chat_removals", phone=B.id, after=rem[0]["no"])["removals"] == [], rem)
check("asking again for it is refused", bob.rpc("chat_file_ask", phone=B.id, message=r["id"])["error"] == "removed")
again = A.share(club, bad)
check("it may be shared again, and says after which removal", again["ok"] and again["rn"] == rem[0]["no"], again)
check("removed for good", gallen.rpc("chat_file_remove", message=again["id"], reason="Really not", never=True)["ok"] and A.start(club, bad)["error"] == "removed")
s = B.start(club, jpg(50)); d = jpg(50)
s = B.start(club, d); put(bob, s["path"], d + b"x" * 28)
sql("-c", f"insert into public.chat_removed_files (print, never, reason) values ('{sha(d)}', true, 'x')")
check("also one that was on its way", B.push(club, s["id"])["error"] == "removed" and rows("chat_files_waiting", f"id = '{s['path']}'") == 0)
sql("-c", f"update public.profiles set status = 'rejected' where id = '{mei.id}'")
check("removals reach somebody who can't use chat (F8)", len(mei.rpc("chat_removals", phone=M.id, after=0)["removals"]) == 3)
sql("-c", f"update public.profiles set status = 'approved' where id = '{mei.id}'")
rb = Phone(boss)
gallen.rpc("chat_add", chat=club, people=[boss.id])
b = rb.share(club, jpg())
check("an admin can't remove a Super Admin's file", b["ok"] and gallen.rpc("chat_file_remove", message=b["id"], reason="Not nice", never=False)["error"] == "not_allowed", b)
own = G.share(club, jpg())
check("staff can remove their own", gallen.rpc("chat_file_remove", message=own["id"], reason="My mistake", never=False)["ok"])
check("the log says so", {"file removed", "file removed, never again"} <= {l["what"] for l in dev.rpc("chat_log_list")["log"]})

# --- A report with a photo (F6)
FAST()
pic = jpg()
r = A.share(club, pic, body="")
B.pull(); B.fetch()
rid = key()
m = B.msgs[r["id"]]
q = bob.rpc("chat_report", id=rid, chat=club, message=r["id"], reason="unsuitable", note="", items=[{"id": r["id"], "body": "", "salt": m["salt"], "type": "image/jpeg", "name": "x\u202e.jpg"}])
check("a photo without words can be reported", q["ok"], q)
fs = bob.rpc("chat_report_file_start", report=rid, size=len(pic))
check("only the reporter brings its file", fs["ok"] and amy.rpc("chat_report_file_start", report=rid, size=5)["ok"] is False and put(bob, fs["path"], pic + b"x" * 28)[0] == 200, fs)
check("staff see that it isn't there yet", farah.rpc("chat_report_file", report=rid)["error"] == "no_file")
check("done", bob.rpc("chat_report_file_done", report=rid, key="ef" * 32)["ok"] and bob.rpc("chat_report_file_done", report=rid, key="ef" * 32)["ok"])
items = farah.rpc("chat_report_open", id=rid)["items"]
check("the report says what it is, and that it is the one that was sent", items[0]["kind"] == "file" and items[0]["match"] is True and (items[0]["type"], items[0]["name"]) == ("image/jpeg", "x.jpg"), items)
o = farah.rpc("chat_report_file", report=rid)
check("staff who may see the report open it, and it is in the log", (o["key"], o["print"]) == ("ef" * 32, sha(pic)) and get(farah, o["path"])[1][:-28] == pic and "reported file opened" in [l["what"] for l in dev.rpc("chat_log_list")["log"]])
check("nobody else", get(bob, o["path"])[0] != 200 and get(amy, o["path"])[0] != 200 and bob.rpc("chat_report_file", report=rid)["ok"] is False)
check("14 days don't take it while the report is open", (sql("-c", "update public.chat_files_waiting set ready_at = now() - interval '20 days', at = now() - interval '20 days' where why = 'report'", "-c", "select public._chat_file_sweep()"), rows("chat_files_waiting", "why = 'report'"))[1] == 1)
check("farah may remove it by the report", farah.rpc("chat_file_remove", message=r["id"], reason="Reported", never=True)["ok"] and rows("chat_files_waiting", "why = 'report'") == 1)
check("closed: the copy goes", farah.rpc("chat_report_close", id=rid, outcome="Removed")["ok"] and rows("chat_files_waiting", "why = 'report'") == 0 and farah.rpc("chat_report_file", report=rid)["error"] == "no_file")

# --- A group's picture
FAST()
check("a member can't change it", amy.rpc("chat_picture", chat=club, id=key(), picture="QUJD")["ok"] is False)
i = key()
check("staff who run the group can, a repeat is once", gallen.rpc("chat_picture", chat=club, id=i, picture="QUJD")["ok"] and gallen.rpc("chat_picture", chat=club, id=i, picture="QUJD")["ok"])
gallen.rpc("chat_picture", chat=club, id=key(), picture="QUJD", quiet=True); gallen.rpc("chat_picture", chat=club, id=key(), picture=None)
B.pull()
lines = [(m.get("body"), m["data"].get("quiet"), m["data"].get("picture")) for m in sorted(B.msgs.values(), key=lambda m: m["no"]) if m["chat"] == club and (m.get("data") or {}).get("what") == "picture"]
check("it comes like a message, the quiet one without a line", lines == [("Gallen Tan changed the group's picture", False, "QUJD"), (None, True, "QUJD"), ("Gallen Tan took the group's picture away", False, None)], lines)
check("too large or not a picture", gallen.rpc("chat_picture", chat=club, id=key(), picture="A" * 40001)["ok"] is False and gallen.rpc("chat_picture", chat=club, id=key(), picture="<b>")["ok"] is False)

# --- Back and forth
A.share(club, photo)
step(STEP, dev, "chat_care_me")
check("running 028 again keeps what is there", rows("chat_files_waiting") >= 1 and rows("chat_removed_files") >= 4)
step("supabase/migrations/024_chat_care.sql", dev, "chat_care_me")
check("after 024 the check of 028 would say so", "AGAIN" in sql("-c", sql_check := open(STEP).read().split("-- The check:")[1].split("\n", 1)[1]))
sql("-1", "-f", UNDO)
now = defs()
check("the way back is exactly what was there", now == start, [f for f in set(now) | set(start) if now.get(f) != start.get(f)])
for _ in range(20):
    if "PGRST" not in str(amy.rpc("chat_pull", phone=A.id, have=[]).get("code", "")): break
    time.sleep(.3)
check("words go on", A.say(club, "Still here")["ok"])
step(STEP, dev, "chat_care_me")
time.sleep(1); FAST()
check("and forward again", A.share(club, photo)["ok"])
finish()
