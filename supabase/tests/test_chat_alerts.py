"""Alerts for chat (step 025 and the function chat-alert), run by run_chat_alert_tests.sh on a throwaway local project with a made-up Google."""
import base64, json, os, subprocess, threading, time, urllib.parse
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from chat_phone import Phone, key
from local_project import REST, Person, check, finish, http, own, sql, step

STEP, UNDO = "supabase/migrations/025_chat_alerts.sql", "supabase/undo/025_chat_alerts.sql"
FN, DIR = f"http://127.0.0.1:{os.environ['FN_PORT']}/", os.environ["KEY_DIR"]
VISITOR = (401, 403, 404)


# --- A made-up Google: its login and its Cloud Messaging ------------------------------------------------------------------------
class Google(BaseHTTPRequestHandler):
    logins, sent, odd, answers = [], [], [], {}     # answers: address -> a list of answers to give first
    login_answer = 200

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        if self.path == "/token":
            jwt = urllib.parse.parse_qs(body)["assertion"][0]
            head, claims, sign = jwt.split(".")
            pad = lambda x: base64.urlsafe_b64decode(x + "=" * (-len(x) % 4))
            open(f"{DIR}/sign", "wb").write(pad(sign)); open(f"{DIR}/text", "w").write(f"{head}.{claims}")
            ok = subprocess.run(["openssl", "dgst", "-sha256", "-verify", f"{DIR}/pub.pem", "-signature", f"{DIR}/sign", f"{DIR}/text"], capture_output=True).returncode == 0
            Google.logins.append(json.loads(pad(claims)))
            return self.answer(Google.login_answer if ok else 400, {"access_token": "pass-1", "expires_in": 3600})
        m = json.loads(body)["message"]
        if self.path != "/v1/projects/club-test/messages:send" or self.headers["Authorization"] != "Bearer pass-1":
            Google.odd.append((self.path, self.headers["Authorization"]))
            return self.answer(401, {})
        first = Google.answers.get(m.get("fid"), [])
        code = first.pop(0) if first else 200
        if code == 200:
            Google.sent.append((time.time(), m, body))
        self.answer(code, {"error": {"status": "NOT_FOUND", "details": [{"errorCode": "UNREGISTERED"}]}} if code == 404 else {})

    def answer(self, code, body):
        b = json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)

    def log_message(self, *a): pass


ThreadingHTTPServer.request_queue_size = 256
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", int(os.environ["GOOGLE_PORT"])), Google).serve_forever, daemon=True).start()
account = {"type": "service_account", "project_id": "club-test", "client_email": "sender@club-test.example", "private_key": open(f"{DIR}/key.pem").read(),
           "token_uri": f"http://127.0.0.1:{os.environ['GOOGLE_PORT']}/token"}


def function(secret):
    open(f"{DIR}/account.json", "w").write(secret if isinstance(secret, str) else json.dumps(secret))
    subprocess.run(["bash", "-c", f"start_function {DIR + '/account.json' if secret else ''}"], check=True)


def told(since=0.0, wait=4.0, n=None):
    """The addresses that were told, once n came or nothing new comes."""
    end = time.time() + wait
    while time.time() < end and (n is None or len([1 for t, *_ in Google.sent if t > since]) < n):
        time.sleep(0.05)
    if n is not None: time.sleep(0.5)
    return sorted(m["fid"] for t, m, _ in Google.sent if t > since)


with ThreadPoolExecutor(8) as pool:
    boss, gallen, amy, bob, mei, zed = pool.map(lambda a: Person(*a), [("boss@demo.test", "Boss Two", "is_admin is_super_admin"), ("gallen@demo.test", "Gallen Tan", "is_admin"),
        ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six"), ("zed@demo.test", "Zed Outside")])
sql("-c", "update public.chat_settings set rules_on = false")   # the rules have their own tests
G, A, B, M, Z = Phone(gallen), Phone(amy), Phone(bob), Phone(mei), Phone(zed)
club, tea = key(), key()
for c, name in ((club, "Secret circle"), (tea, "Tea circle")):
    gallen.rpc("chat_open", chat=c, name=name, colour=0, who="all", people=[p.id for p in (amy, bob, mei)])
aside = lambda: sql("-c", "delete from public.chat_rate")
fid = lambda n: f"fid-{n}-aaaaaaaaaa"
state = lambda: boss.rpc("chat_alerts_state")
funcs = lambda: sql("-c", "select md5(string_agg(pg_get_functiondef(p.oid), '' order by p.oid::regprocedure::text)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'")
start = funcs()

# --- The step itself ------------------------------------------------------------------------------------------------------------
out = step(STEP, boss, "chat_alerts_state")
check("the check at the end says OK for every line", out.count("OK") == 6 and "AGAIN" not in out and "STOP" not in out, out)
check("members and visitors can't send alerts or read addresses", all(http("POST", f"{REST}/rpc/{f}", a, p and p.token)[0] in VISITOR for p in (None, amy, boss)
    for f, a in (("alerts_take", {}), ("alerts_done", {"results": []}), ("alerts_ready", {"url": "http://x", "ready": True, "trouble": None}), ("_chat_alert_ring", {})))
    and all(http("GET", f"{REST}/{t}", None, p.token)[0] in VISITOR for p in (amy, boss) for t in ("chat_alert_setup", "chat_alert_phones", "chat_alerts")))
check("a visitor sets no address", http("POST", f"{REST}/rpc/chat_alert_set", {"phone": A.id, "address": fid("a")})[0] in VISITOR)
check("only staff with the permission see how it stands", amy.rpc("chat_alerts_state")["ok"] is False and gallen.rpc("chat_alerts_state")["ok"] is False and state()["ok"])

# --- Before there is a key ------------------------------------------------------------------------------------------------------
r = amy.rpc("chat_alert_set", phone=A.id, address=fid("a"))
check("without a key: the address is kept, and the app shows no switch", r == {"ok": True, "on": False}, r)
check("without a key nothing is noted, and messages go as before", B.say(club, "Before the key")["ok"] and sql("-c", "select count(*) from public.chat_alerts") == "0")
function("")
check("the function says what is missing", http("POST", FN, {"check": True}) == (200, {"ready": False, "trouble": "The Firebase key isn't set yet."}) and state()["trouble"] == "The Firebase key isn't set yet.", state())
function('{"project_id": "x"}')
check("half a key file", http("POST", FN, {"check": True})[1] == {"ready": False, "trouble": "The Firebase key isn't a whole key file."})
other = subprocess.run(["openssl", "genpkey", "-algorithm", "RSA"], capture_output=True, text=True).stdout
function({**account, "private_key": other})
check("a key that Google refuses", http("POST", FN, {"check": True})[1] == {"ready": False, "trouble": "Google doesn't accept the Firebase key."})
function(account)
check("a working key", http("POST", FN, {"check": True}) == (200, {"ready": True, "trouble": None}) and state()["ready"] and state()["trouble"] is None, state())
check("the function told where it is", sql("-c", "select url from public.chat_alert_setup") == f"http://127.0.0.1:{os.environ['GATE_PORT']}/functions/v1/chat-alert")
sql("-c", f"update public.chat_alert_setup set url = '{os.environ['FN_FROM_DB']}'")   # the database's container knows this computer by another address
Google.login_answer = 503
check("Google is away while somebody checks: a working key stays working", http("POST", FN, {"check": True})[1]["ready"] is False and state()["ready"] is True)
Google.login_answer = 200
check("asks Google for nothing but sending", all(c["scope"] == "https://www.googleapis.com/auth/firebase.messaging" for c in Google.logins))

# --- A message ------------------------------------------------------------------------------------------------------------------
for p, f, n in ((bob, B, "b"), (mei, M, "m"), (gallen, G, "g"), (zed, Z, "z")):
    r = p.rpc("chat_alert_set", phone=f.id, address=fid(n))
check("with a key the app shows its switch", r == {"ok": True, "on": True}, r)
t = time.time()
B.say(club, "Words that nobody else may see")
got = told(t, 10, 3)
took = max(x[0] for x in Google.sent) - t
check(f"everybody in the group but the sender is told, nobody else ({took * 1000:.0f} ms)", got == [fid("a"), fid("g"), fid("m")] and took < 10, got)
m = Google.sent[0][1]
check("it says 'New message' and which chat to open", m["notification"] == {"title": "AnchorClub", "body": "New message"} and m["data"] == {"chat": club} and m["android"]["notification"] == {"channel_id": "messages", "tag": club}, m)
check("the same for iPhones, one for each chat, and no words", m["apns"]["headers"]["apns-collapse-id"] == club and m["apns"]["payload"] == {"aps": {"sound": "default", "thread-id": club}}, m)
check("no words, no names, no numbers go to Google", not any(w in b for *_, b in Google.sent for w in ("Words that", "Secret circle", "Bob", "Amy", "65 8111", bob.id, amy.id)))
check("the club sees that alerts go out", state()["sent"] is not None and state()["phones"] == 5 and state()["trouble"] is None, state())
aside()
t = time.time()
for i in range(5): B.say(club, f"More {i}")
check("more within the minute, still unread: it doesn't ring again", told(t, 2.5) == [])
A.pull(); amy.rpc("chat_read", chat=club, no=A.chats[club]["no"])
t = time.time()
B.say(club, "After Amy read")
check("read, and a new one comes: it rings again, only for her", told(t, 4, 1) == [fid("a")])
t = time.time()
B.say(tea, "In another group")
check("another group rings by itself", told(t, 6, 3) == [fid("a"), fid("g"), fid("m")])
sql("-c", "update public.chat_alerts set sent_at = now() - interval '61 seconds'")
t = time.time()
B.say(club, "A minute later")
check("a minute later it rings again", told(t, 6, 3) == [fid("a"), fid("g"), fid("m")])

# --- Who is not told ------------------------------------------------------------------------------------------------------------
later = lambda: (aside(), sql("-c", "update public.chat_alerts set sent_at = now() - interval '61 seconds'"))
def rings(text, n=None, by=B):
    later(); t = time.time(); by.say(club, text)
    return [x.split("-")[1] for x in told(t, 6 if n else 2.5, n)]
amy.rpc("chat_block", person=bob.id, hide=True)
check("who blocked the sender", rings("Blocked", 2) == ["g", "m"])
amy.rpc("chat_block", person=bob.id, hide=False)
gallen.rpc("chat_remove", chat=club, person=mei.id)
check("who was removed; and 'Mei was removed' itself rings for nobody", rings("Without Mei", 2) == ["a", "g"])
gallen.rpc("chat_undo", chat=club, person=mei.id)
sql("-c", f"update public.role_permissions set granted = false where role = 'admin' and perm = 'chat.use'")
check("who may not use chat any more", rings("Without admins", 2) == ["a", "m"])
sql("-c", f"update public.role_permissions set granted = true where role = 'admin' and perm = 'chat.use'")
sql("-c", f"update public.profiles set status = 'rejected' where id = '{mei.id}'")
check("who isn't a member any more", rings("Without Mei again", 2) == ["a", "g"])
sql("-c", f"update public.profiles set status = 'approved' where id = '{mei.id}'")
sql("-c", f"delete from auth.sessions where user_id = '{mei.id}'")
check("whose login ended, also from far away", rings("Mei logged out everywhere", 2) == ["a", "g"])
amy.rpc("chat_alert_set", phone=A.id, address=None)
check("who turned alerts off on the phone", rings("Amy wants quiet", 1) == ["g"])
r = zed.rpc("chat_alert_set", phone=Z.id, address=fid("a"))
amy.rpc("chat_alert_set", phone=A.id, address=fid("a"))
check("one phone, two people: the one who uses it now has its alerts", sql("-c", f"select phone_id from public.chat_alert_phones where address = '{fid('a')}'") == A.id)
A2 = Phone(amy, "Second"); amy.rpc("chat_alert_set", phone=A2.id, address=fid("a2"))
check("both phones of a member", rings("Two phones", 3) == ["a", "a2", "g"])
amy.rpc("chat_phone_out", phone=A2.id)
check("a phone that was logged out, and its address is gone", rings("One phone", 2) == ["a", "g"] and sql("-c", f"select count(*) from public.chat_alert_phones where address = '{fid('a2')}'") == "0")
check("somebody else's phone can't be given an address", amy.rpc("chat_alert_set", phone=B.id, address=fid("x"))["error"] == "phone_out")
check("nonsense isn't an address", all(amy.rpc("chat_alert_set", phone=A.id, address=a)["error"] == "not_valid" for a in ("", "short", "a b c d e f g h", "x" * 500)))
later(); sql("-c", "update public.features set is_on = false where key = 'chat_alerts'"); t = time.time()
check("the switch is off: messages go, nothing rings", B.say(club, "Quiet")["ok"] and told(t, 2.5) == [] and amy.rpc("chat_alert_set", phone=A.id, address=fid("a")) == {"ok": True, "on": False})
sql("-c", "update public.features set is_on = true where key = 'chat_alerts'")
later(); docker_stop = subprocess.run(["docker", "pause", "ac_alert_fn"], capture_output=True); t = time.time()
B.say(club, "The app is open on Amy's phone"); A.pull()
subprocess.run(["docker", "unpause", "ac_alert_fn"], capture_output=True)
check("a phone that has the message already", [x.split("-")[1] for x in told(t, 8, 1)] == ["g"])

# --- When something goes wrong ---------------------------------------------------------------------------------------------------
Google.answers = {fid("g"): [404]}
rings("Gallen removed the app", 1)
check("Google doesn't know the phone any more: its address is deleted", sql("-c", f"select count(*) from public.chat_alert_phones where address = '{fid('g')}'") == "0")
gallen.rpc("chat_alert_set", phone=G.id, address=fid("g"))
Google.answers = {fid("a"): [503, 429]}
later(); t = time.time(); B.say(club, "Google is busy")
check("Google is busy: tried again, and told once", told(t, 16, 2) == [fid("a"), fid("g")] and "busy" in state()["trouble"], state())
Google.answers = {fid("a"): [403]}
check("Google refuses one: the others are told, and the club can see it", rings("Refused", 1) == ["g"] and "refused" in state()["trouble"], state())
subprocess.run(["docker", "rm", "-f", "ac_alert_fn"], capture_output=True)
later(); t = time.time(); r = B.say(club, "The function is gone"); took = time.time() - t
check("the function is away: the message goes at once", r["ok"] and took < 1, (r, took))
function(account)
t = time.time(); A.say(tea, "It is back")
check("it is back: what waited is told with the next message", set(told(t, 8, 4)) >= {fid("a"), fid("b"), fid("g")}, told(t, 0))
sql("-c", "update public.chat_alerts set due = true, at = now() - interval '61 minutes', taken_at = null, tries = 0")
t = time.time(); http("POST", FN, {})
check("older than an hour: not told any more", told(t, 2.5) == [] and sql("-c", "select count(*) from public.chat_alerts where due") == "0")
sql("-U", "supabase_admin", "-c", "alter schema net rename to net_away")
check("without Supabase's tool messages still go, and the club can see why nothing rings", (later(), B.say(club, "No tool"))[1]["ok"] and "can't reach" in state()["trouble"], state())
sql("-U", "supabase_admin", "-c", "alter schema net_away rename to net")

# --- A stranger, and many at once ----------------------------------------------------------------------------------------------------
later(); sql("-c", "update public.chat_alerts set due = false")
t = time.time()
with ThreadPoolExecutor(16) as pool: codes = list(pool.map(lambda _: http("POST", FN, {"check": "x", "results": [{"how": "sent"}]})[0], range(40)))
check("a stranger knocks 40 times: nobody is told", set(codes) == {202} and told(t, 2) == [])
crowd = []
sql("-c", "delete from public.chat_people where chat_id = '%s' and person_id not in ('%s', '%s')" % (tea, gallen.id, bob.id))
sql("-c", f"""do $$ declare p uuid; i int; begin for i in 1..200 loop
  p := gen_random_uuid(); insert into auth.users (id, email, raw_user_meta_data) values (p, 'n' || i || '@demo.test', '{{"name": "Crowd Person", "phone": "+65 8111 1111", "nationality": "SG", "consent": true}}'); update public.profiles set status = 'approved' where id = p;
  insert into auth.sessions (id, user_id) values (p, p);
  insert into public.chat_people (chat_id, person_id) values ('{tea}', p); insert into public.chat_phones (id, person_id, name, session_id) values (p, p, 'P', p);
  insert into public.chat_alert_phones (phone_id, address) values (p, 'crowd-aaaaaaaa-' || i); end loop; end $$""")
later(); t = time.time()
B.say(tea, "To two hundred"); quick = time.time() - t
with ThreadPoolExecutor(8) as pool: list(pool.map(lambda _: http("POST", FN, {}), range(8)))
all_told = told(t, 20, 201); took = max(x[0] for x in Google.sent) - t
check(f"200 phones at once, with 8 more knocks in between: each is told exactly once ({took:.1f} s; the sender waited {quick * 1000:.0f} ms)", len(all_told) == 201 and len(set(all_told)) == 201 and took < 20 and quick < 1, len(all_told))
check("nothing odd reached Google", Google.odd == [], Google.odd[:3])

# --- Again, and the way back -----------------------------------------------------------------------------------------------------------
before, rows = funcs(), sql("-c", "select count(*) from public.chat_alert_phones")
out = step(STEP, boss, "chat_alerts_state")
check("running the step again changes nothing", funcs() == before and rows == sql("-c", "select count(*) from public.chat_alert_phones") and state()["ready"] and "OK, ready" in out, out)
for f in ("023_chat", "024_chat_care"): sql("-1", "-f", f"supabase/migrations/{f}.sql")
check("running 023 and 024 again gives the sender's functions to nobody", funcs() == before and all(http("POST", f"{REST}/rpc/alerts_take", {}, p.token)[0] in VISITOR for p in (amy, boss)) and rings("After 023 again", 2) == ["a", "g"])
schema = open("supabase/schema.sql").read()
check("schema.sql holds the same text", own(open(STEP).read()) in schema)
out = sql("-1", "-f", UNDO); time.sleep(1)
check("the way back: every line says OK, and the functions are as before", out.count("OK") == 3 and "AGAIN" not in out and funcs() == start, out)
aside()
check("the way back: chat goes on, and nothing rings", B.say(club, "Without alerts")["ok"] and http("POST", FN, {})[0] == 202)
step(STEP, boss, "chat_alerts_state")
check("and forward again: it waits for the next check of the key", state()["ready"] is False and state()["phones"] == 0)
finish()
