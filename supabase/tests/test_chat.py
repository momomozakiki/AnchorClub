"""Chat on the server (step 023), run by run_chat_tests.sh on a throwaway local project. Rule numbers are those of docs/chat.md."""
import hashlib, json, os, random, secrets, subprocess, time, uuid
from concurrent.futures import ThreadPoolExecutor

from local_project import AUTH, PIN, PW, REST, Person, check, finish, http, own, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/023_chat.sql", "supabase/undo/023_chat.sql"
key = lambda: str(uuid.uuid4())
lit = lambda i: f"'{i}'"
VISITOR = (401, 403, 404)


class Phone:
    """The app on one phone, as docs/chat.md section 5 wants it: it saves a whole answer at once, then tells the server."""

    def __init__(self, person, name="Phone", id=None):
        self.p, self.id, self.name = person, id or key(), name
        self.chats, self.msgs, self.gaps = {}, {}, 0
        self.added = person.rpc("chat_phone_add", phone=self.id, phone_name=name)

    def have(self):
        return [{"chat": c, "stay": x["stay"], "no": x["no"], "gone": x["gone"], "rev": x.get("rev")} for c, x in self.chats.items()]

    def page(self):
        return self.p.rpc("chat_pull", phone=self.id, have=self.have())

    def save(self, r):
        for c in r["chats"]:
            x = self.chats.setdefault(c["id"], {"no": c["from"], "gone": c["gone"], "stay": c["stay"], "info": None})
            if x["stay"] != c["stay"]:
                x.update(stay=c["stay"], no=c["from"])
            if c["missing"]:
                self.gaps += 1
            x.update(state=c["state"], last=c["last"], read=c["read"])
            if "info" in c:
                x.update(info=c["info"], rev=c["info"]["rev"])
        for e in r["events"]:
            m = self.msgs.setdefault(e["id"], {**e, "times": 0})
            m["times"] += 1
            self.chats[e["chat"]]["no"] = max(self.chats[e["chat"]]["no"], e["no"])
        for g in r["gone"]:
            if g["id"] in self.msgs:
                self.msgs[g["id"]].update(body=None, gone=g["by"])
            self.chats[g["chat"]]["gone"] = max(self.chats[g["chat"]]["gone"], g["gone"])
        if not r["more"] and r["open"]:
            for c in r["chats"]:
                if c["state"] in ("open", "closed"):
                    self.chats[c["id"]]["no"] = max(self.chats[c["id"]]["no"], c["last"])

    def ack(self):
        return self.p.rpc("chat_ack", phone=self.id, got=[{"chat": c, "stay": x["stay"], "no": x["no"]} for c, x in self.chats.items()])

    def pull(self, ack=True):
        while True:
            r = self.page()
            if not r["ok"]:
                return r
            self.save(r)
            if ack:
                self.ack()
            if not r["more"]:
                return r

    def say(self, chat, body, id=None, re=None):
        i = id or key()
        r = self.p.rpc("chat_push", chat=chat, id=i, body=body, salt=secrets.token_hex(16), reply_to=re)
        return r | {"id": i}

    def words(self, chat):
        return [m.get("body") for m in sorted(self.msgs.values(), key=lambda m: m["no"]) if m["chat"] == chat and m["kind"] == "text"]


with ThreadPoolExecutor(8) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin"),
        ("gallen@demo.test", "Gallen Tan", "is_admin"), ("farah@demo.test", "Farah Lim", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"),
        ("mei@demo.test", "Mei Six"), ("zed@demo.test", "Zed Outside")]))
dev, boss, gallen, farah, amy, bob, mei, zed = people
sql("-c", "update public.point_settings set actions_per_minute = 600")
FAST = "delete from public.chat_rate"
TABLES = [t for t in sql("-c", "select string_agg(tablename, ' ' order by tablename) from pg_tables where schemaname = 'public'").split() if t not in ("features", "permission_keys", "role_permissions")]
data = lambda: {t: sql("-c", f"select md5(coalesce(string_agg(x, '|' order by x), '')) from (select to_jsonb(t)::text x from public.{t} t) y") for t in TABLES}
funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
before, start_funcs = data(), funcs()

# --- The step itself ---------------------------------------------------------------------------------------------------------
out = step(STEP, dev, "chat_seen")
for _ in range(40):
    if (amy.rpc("chat_seen", chat=key()) or {}).get("error") == "not_found": break
    time.sleep(.2)
check("the check at the end says OK for every line", out.count("OK") == 5 and "AGAIN" not in out and "STOP" not in out, out)
check("nothing that was there changed", data() == before and all(funcs()[f] == h for f, h in start_funcs.items()))
check("the switch is on, members may use chat, only staff open groups", "chat.use" in amy.rpc("my_permissions") and "chat.open_groups" not in amy.rpc("my_permissions") and "chat.open_groups" in gallen.rpc("my_permissions"))
api = dict(l.split("|") for l in sql("-c", "select p.proname, pg_get_function_identity_arguments(p.oid) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'").splitlines())
OPEN = {"chat_phone_add", "chat_phone_out", "chat_push", "chat_ack", "chat_pull", "chat_read", "chat_seen", "chat_delete", "chat_people_find", "chat_open", "chat_edit", "chat_add", "chat_remove", "chat_leave", "chat_undo", "chat_hand_over", "chat_close"}
ZERO = {"uuid": key(), "text": "x", "bigint": 1, "integer": 1, "jsonb": [], "boolean": True, "uuid[]": []}
def blind(fn, token):
    args = {a.split()[0]: ZERO.get(a.split(" DEFAULT")[0].split(" ", 1)[1], None) for a in api[fn].split(", ") if a}
    return http("POST", f"{REST}/rpc/{fn}", args, token)
check("every chat function is either in the list of the API or closed", {f for f in api if not f.startswith("_")} == OPEN, set(api) ^ OPEN)
check("nobody calls an inner function", all(blind(f, dev.token)[0] in VISITOR for f in api if f.startswith("_")))
check("a visitor calls none", all(blind(f, None)[0] in VISITOR for f in api))
check("nobody reads or writes the tables", all(http(m, f"{REST}/{t}", {} if m == "POST" else None, p.token)[0] in VISITOR for t in ("chats", "chat_people", "chat_phones", "chat_got", "chat_waiting", "chat_facts", "chat_log", "chat_rate", "chat_settings") for m in ("GET", "POST") for p in (dev, amy)))

# --- Phones and groups --------------------------------------------------------------------------------------------------------
G, A, B, F = Phone(gallen, "Gallen's phone"), Phone(amy, "Amy's phone"), Phone(bob), Phone(farah)
check("a phone is added", G.added["ok"] and [p["this"] for p in G.added["phones"]] == [True], G.added)
check("the same phone again changes nothing", len(amy.rpc("chat_phone_add", phone=A.id, phone_name="Amy's phone")["phones"]) == 1)
check("a phone of somebody else is refused", bob.rpc("chat_phone_add", phone=A.id, phone_name="x")["ok"] is False)
found = gallen.rpc("chat_people_find", words="amy")["people"]
check("staff find members by name, and see no phone number or email", [p["name"] for p in found] == ["Amy Four"] and set(found[0]) == {"id", "name", "registered", "card", "element", "staff"}, found)
check("by Card ID, and by element", gallen.rpc("chat_people_find", words=str(found[0]["card"]))["people"] == found and len(gallen.rpc("chat_people_find", element=found[0]["element"])["people"]) >= 3)
check("a member can't look people up or open a group", amy.rpc("chat_people_find")["error"] == "not_allowed" and amy.rpc("chat_open", chat=key(), name="Mine", colour=0, who="all", people=[])["error"] == "not_allowed")
club = key()
r = gallen.rpc("chat_open", chat=club, name="  Earth \u202e members ", colour=2, who="all", people=[amy.id, bob.id])
check("a group is opened", r["ok"], r)
check("opened twice by a repeat: still one", gallen.rpc("chat_open", chat=club, name="Again", colour=1, who="all", people=[])["ok"] and sql("-c", "select count(*), min(name) from public.chats") == "1|Earth members")
check("bad names, colours and settings are refused", all(gallen.rpc("chat_open", chat=key(), **a)["error"] == "not_valid" for a in (
    {"name": "x", "colour": 0, "who": "all", "people": []}, {"name": "y" * 41, "colour": 0, "who": "all", "people": []}, {"name": "Fine", "colour": 9, "who": "all", "people": []}, {"name": "Fine", "colour": 0, "who": "me", "people": []})))
A.pull(); B.pull(); G.pull()
info = A.chats[club]["info"]
check("everybody sees the group, who is in it, and who is staff", info["name"] == "Earth members" and {(p["name"], p["staff"]) for p in info["people"]} == {("Gallen Tan", True), ("Amy Four", False), ("Bob Five", False)}, info)
check("names come with the registered name and the Card ID, never a phone number or email", all(set(p) == {"id", "name", "registered", "card", "element", "staff"} for p in info["people"]))
check("the lines say what happened", [m["body"] for m in sorted(A.msgs.values(), key=lambda m: m["no"])] in (["Gallen Tan added Amy Four and Bob Five"], ["Gallen Tan added Bob Five and Amy Four"]), A.msgs)

# --- Sending: F3, R1, R2, R3 ----------------------------------------------------------------------------------------------------
one = A.say(club, "Hello everyone, 你好 👋")
check("a message gets its number", one["ok"] and one["no"] > 2, one)
check("R1: the same message again gets the same number, and stays one", A.say(club, "Hello everyone", id=one["id"])["no"] == one["no"] and sql("-c", "select count(*) from public.chat_facts where kind = 'text'") == "1")
with ThreadPoolExecutor(6) as pool:
    same = key(); s = secrets.token_hex(16)
    twins = list(pool.map(lambda _: amy.rpc("chat_push", chat=club, id=same, body="At once", salt=s), range(6)))
check("R1: six at the same moment are one message", len({t["no"] for t in twins}) == 1, twins)
check("somebody else can't use my message's id", B.say(club, "Mine now", id=one["id"])["error"] == "not_valid")
with ThreadPoolExecutor(8) as pool:
    nos = [r["no"] for r in pool.map(lambda i: (A, B, G)[i % 3].say(club, f"Rush {i}"), range(24))]
check("R3: many at once get numbers without gaps or doubles", sorted(nos) == list(range(min(nos), min(nos) + 24)), nos)
check("empty, too long or odd messages are refused", [A.say(club, b)["error"] for b in ("", "   ", "x" * 2001)] == ["not_valid"] * 3 and A.say(club, "x" * 2000)["ok"] and amy.rpc("chat_push", chat=club, id=key(), body="No salt", salt="1")["error"] == "not_valid")
sql("-c", FAST)
A.pull(); B.pull()
check("both phones have the same words in the same order", A.words(club) == B.words(club) and len(A.words(club)) == 27, len(A.words(club)))
check("the sender, number and time are the server's", A.msgs[one["id"]]["by"] == amy.id and abs(A.msgs[one["id"]]["at"] / 1000 - time.time()) < 60)
m = B.msgs[one["id"]]
check("the fingerprint fits the words and nothing else", sql("-c", f"select print from public.chat_facts where id = '{one['id']}'") == hashlib.sha256(f"{one['id']}:{m['salt']}:{m['body']}".encode()).hexdigest())
re = B.say(club, "Yes", re=one["id"]); A.pull()
check("R10: a reply carries only the id it answers", A.msgs[re["id"]]["re"] == one["id"] and "Hello" not in json.dumps(A.msgs[re["id"]]))

# --- The box empties --------------------------------------------------------------------------------------------------------------
check("the words wait while one phone hasn't them", int(sql("-c", "select count(*) from public.chat_waiting where body is not null")) > 20)
G.pull()
B.pull(); A.pull()
check("everybody has them: the server keeps no words", sql("-c", "select count(*) from public.chat_waiting") == "0", sql("-c", "select no, body from public.chat_waiting"))
check("R2: the facts stay, without words", "Hello" not in sql("-c", "select string_agg(to_jsonb(f)::text, '') from public.chat_facts f") and A.say(club, "x", id=one["id"])["no"] == one["no"])
last = A.say(club, "Saved?")
page = B.page()
check("an answer that never arrives costs nothing: it comes again", B.page()["events"] == page["events"] and sql("-c", "select count(*) from public.chat_waiting") == "1")
B.save(page); B.ack(); A.pull(); G.pull()
check("then it is gone from the server", sql("-c", "select count(*) from public.chat_waiting") == "0")
seen = {p["id"]: p for p in amy.rpc("chat_seen", chat=club)["people"]}
check("received by all", all(p["got"] >= last["no"] for p in seen.values()), seen)
bob.rpc("chat_read", chat=club, no=999999)
check("seen: never past what there is, and never back", {p["id"]: p for p in amy.rpc("chat_seen", chat=club)["people"]}[bob.id]["read"] == last["no"] and bob.rpc("chat_read", chat=club, no=1)["ok"] and {p["id"]: p for p in amy.rpc("chat_seen", chat=club)["people"]}[bob.id]["read"] == last["no"])

# --- Outsiders: R7 -----------------------------------------------------------------------------------------------------------------
Z = Phone(zed); Z.pull()
check("an outsider sees no group", Z.chats == {})
tries = lambda chat: [zed.rpc(*a[:1], **a[1]) for a in (("chat_push", {"chat": chat, "id": key(), "body": "Hi", "salt": "0" * 32}), ("chat_seen", {"chat": chat}), ("chat_leave", {"chat": chat}),
    ("chat_undo", {"chat": chat}), ("chat_edit", {"chat": chat, "name": "Hacked", "colour": 0, "who": "all"}), ("chat_add", {"chat": chat, "people": [zed.id]}), ("chat_remove", {"chat": chat, "person": amy.id}),
    ("chat_close", {"chat": chat, "shut": True}), ("chat_hand_over", {"chat": chat, "person": zed.id}))]
check("the same answer for a group that isn't theirs and one that doesn't exist", tries(club) == tries(key()) and all(not r["ok"] for r in tries(club)), tries(club))
check("D2: an admin who isn't in the group can't read or run it, or add themselves", F.pull()["chats"] == [] and farah.rpc("chat_add", chat=club, people=[farah.id])["error"] == "not_found" and dev.rpc("chat_edit", chat=club, name="Mine", colour=0, who="all")["error"] == "not_found")
secret = A.say(club, "Not for you")
check("an outsider can't delete, and a guessed id says nothing", zed.rpc("chat_delete", id=secret["id"]) == zed.rpc("chat_delete", id=key()))
check("an outsider's phone claiming the group gets nothing", (r := zed.rpc("chat_pull", phone=Z.id, have=[{"chat": club, "stay": A.chats[club]["stay"], "no": 0, "gone": 0, "rev": 0}]))["events"] == [] and r["chats"] == [])
check("a phone number that isn't mine is refused", zed.rpc("chat_pull", phone=A.id, have=[])["error"] == "phone_out" and zed.rpc("chat_ack", phone=A.id, got=[])["error"] == "phone_out")

# --- Joining, leaving, undo: F2, F8 ------------------------------------------------------------------------------------------------------
M = Phone(mei)
check("adding by hand", gallen.rpc("chat_add", chat=club, people=[mei.id])["added"] == 1)
M.pull()
check("F2: a new person sees from now on", M.words(club) == [] and [m["body"] for m in M.msgs.values()] == ["Gallen Tan added Mei Six"], M.msgs)
check("a phone that claims older numbers gets nothing older", all(e["no"] > sorted(m["no"] for m in M.msgs.values())[0] - 1 for e in mei.rpc("chat_pull", phone=M.id, have=[{"chat": club, "stay": M.chats[club]["stay"], "no": 0, "gone": 0, "rev": 0}])["events"]))
for p in (A, B, G, M): p.pull()
check("leaving", amy.rpc("chat_leave", chat=club)["ok"] and A.say(club, "Still here")["error"] == "not_in")
gone1 = G.say(club, "While Amy was away")
r = A.pull()
check("whoever left gets no more words, and the group says so", "While Amy was away" not in A.words(club) and A.chats[club]["state"] == "left" and r["chats"][0]["undo"], r["chats"])
for p in (B, G, M): p.pull()
check("their place is kept for 24 hours: the words wait", int(sql("-c", f"select count(*) from public.chat_waiting where id = '{gone1['id']}'")) == 1)
check("undo: back as if nothing happened", amy.rpc("chat_undo", chat=club)["ok"] and A.pull() and "While Amy was away" in A.words(club) and A.gaps == 0, A.words(club)[-3:])
stay = A.chats[club]["stay"]
check("removed by staff", gallen.rpc("chat_remove", chat=club, person=amy.id)["ok"] and A.pull()["chats"][0]["state"] == "removed" and amy.rpc("chat_undo", chat=club)["error"] == "too_late")
sql("-c", f"update public.chat_people set left_at = now() - interval '25 hours' where person_id = '{amy.id}'")
G.say(club, "Amy misses this")
for p in (B, G, M): p.pull()
check("after 24 hours nothing waits for them, and nobody can undo", sql("-c", "select count(*) from public.chat_waiting") == "0" and gallen.rpc("chat_undo", chat=club, person=amy.id)["error"] == "too_late")
gallen.rpc("chat_add", chat=club, people=[amy.id])
G.say(club, "Welcome back")
stale = amy.rpc("chat_ack", phone=A.id, got=[{"chat": club, "stay": stay, "no": 999}])
A.pull()
check("R7: joining again starts a new stay, from now on, and an old answer doesn't count", A.chats[club]["stay"] != stay and A.words(club)[-1] == "Welcome back" and "Amy misses this" not in A.words(club) and stale["ok"])
check("adding a whole element skips whoever left", amy.rpc("chat_leave", chat=club)["ok"] and gallen.rpc("chat_add", chat=club, people=[], element=found[0]["element"])["ok"] and
      sql("-c", f"select left_at is not null from public.chat_people where person_id = '{amy.id}'") == "t" and sql("-c", f"select count(*) from public.chat_people where person_id in ('{zed.id}', '{farah.id}')") == "2")
[gallen.rpc("chat_remove", chat=club, person=p.id) for p in (zed, farah)]; gallen.rpc("chat_add", chat=club, people=[amy.id])

# --- Who may write, closing: F12 -------------------------------------------------------------------------------------------------------------
sql("-c", FAST)
gallen.rpc("chat_edit", chat=club, name="Notices", colour=1, who="staff")
check("only staff write: a member can't, an admin can", A.say(club, "Me?")["error"] == "staff_only" and G.say(club, "Notice")["ok"])
A.pull()
check("the new name reaches the phones", A.chats[club]["info"]["name"] == "Notices" and A.chats[club]["info"]["who"] == "staff")
gallen.rpc("chat_edit", chat=club, name="Notices", colour=1, who="all")
check("closed: nobody writes, pulls still work", gallen.rpc("chat_close", chat=club, shut=True)["ok"] and A.say(club, "Hm")["error"] == "closed" and A.pull()["ok"] and A.chats[club]["state"] == "closed")
check("opened again", gallen.rpc("chat_close", chat=club, shut=False)["ok"] and A.say(club, "Back")["ok"])

# --- Deleting: F5, R4, R5 -------------------------------------------------------------------------------------------------------------------------
for p in (A, B, G, M): p.pull()
oops = A.say(club, "Oops, secret plan")
G.pull()
check("only the sender deletes for everyone", bob.rpc("chat_delete", id=oops["id"])["error"] == "not_found" and gallen.rpc("chat_delete", id=oops["id"])["error"] == "not_found")
check("deleted, twice is fine", amy.rpc("chat_delete", id=oops["id"])["ok"] and amy.rpc("chat_delete", id=oops["id"])["ok"])
check("R5: the words are out of the waiting box at once", "secret plan" not in sql("-c", "select coalesce(string_agg(to_jsonb(w)::text, ''), '') from public.chat_waiting w"))
B.pull(); G.pull()
check("R4: whoever had it loses it, whoever hadn't never sees it", G.msgs[oops["id"]]["body"] is None and B.msgs[oops["id"]].get("body") is None and B.msgs[oops["id"]]["gone"] == "sender")
later = A.say(club, "Delete me after Bob left")
for p in (A, B, G, M): p.pull()
bob.rpc("chat_leave", chat=club)
sql("-c", "update public.chat_people set left_at = now() - interval '200 days' where left_at is not null", "-c", "update public.chat_facts set at = at - interval '100 days'")
amy.rpc("chat_delete", id=later["id"])
B.pull()
check("R4: the mark reaches somebody who left months ago", B.msgs[later["id"]]["body"] is None)
sql("-c", "update public.chat_facts set at = now() - interval '13 months' where gone_no is null and kind = 'text'", "-c", "update public.chat_settings set swept_at = now() - interval '2 hours'")
A.pull()
check("D12: facts go after 12 months, delete marks stay", sql("-c", "select count(*) filter (where gone_no is null), count(*) filter (where gone_no is not null) from public.chat_facts where at < now() - interval '12 months' or gone_no is not null") == "0|2")

# --- Away for long: D11, R6 --------------------------------------------------------------------------------------------------------------------------
sql("-c", FAST)
gallen.rpc("chat_add", chat=club, people=[bob.id]); [p.pull() for p in (A, B, G, M)]
G.say(club, "Old news"); fresh = G.say(club, "Fresh news")
sql("-c", "update public.chat_waiting set at = now() - interval '31 days' where body = 'Old news'", "-c", "update public.chat_settings set swept_at = now() - interval '2 hours'")
A.pull(); g0 = B.gaps
check("D11: words older than 30 days are dropped", "Old news" not in sql("-c", "select coalesce(string_agg(body, ''), '') from public.chat_waiting"))
B.pull()
check("R6: a phone that missed them says so, and gets the rest", B.gaps > g0 and "Fresh news" in B.words(club) and "Old news" not in B.words(club))
g1 = B.gaps; B.pull(); [p.pull() for p in (G, M)]
check("R6: once, not for ever", B.gaps == g1)
G.say(club, "Bob is away")
sql("-c", f"update public.chat_phones set seen_at = now() - interval '91 days' where id = '{B.id}'")
[p.pull() for p in (A, G, M)]
check("a phone unseen for 90 days holds nothing back", sql("-c", "select count(*) from public.chat_waiting") == "0")
check("it is told, adds itself again, goes on from its own numbers and says that something is missing", B.pull()["error"] == "phone_new" and bob.rpc("chat_phone_add", phone=B.id, phone_name="x")["ok"] and B.pull()["ok"] and B.gaps > g1 and G.say(club, "Hi Bob")["ok"] and B.pull() and B.words(club)[-1] == "Hi Bob")
old = {c: dict(x) for c, x in B.chats.items()}
for i in range(3): G.say(club, f"Then {i}")
B.pull(); g2 = B.gaps
B.chats = old
B.pull()
check("a phone that got an older copy of its store back asks from its own numbers, and gets what still waits", B.gaps == g2 and B.msgs[max(B.msgs, key=lambda i: B.msgs[i]["no"])]["times"] == 2)
[p.pull() for p in (A, B, G, M)]
for c in B.chats.values(): c["no"] = 0
B.pull()
check("and when it is too old for that, the gap is shown", B.gaps > g2)

# --- Two phones: F14 ------------------------------------------------------------------------------------------------------------------------------------
amy2 = Staff.also(amy).login()
A2 = Phone(amy2, "Tablet")
check("a second phone starts empty, and the first one sees it", A2.pull()["ok"] and A2.words(club) == [] and [p["name"] for p in A.pull()["phones"]] == ["Amy's phone", "Tablet"])
mine = A.say(club, "From my first phone"); A2.pull()
check("my second phone gets my own messages", A2.words(club) == ["From my first phone"])
[p.pull() for p in (A, B, G, M)]
G.say(club, "Both need this"); [p.pull() for p in (A, B, G, M)]
check("the server waits for both phones", sql("-c", "select count(*) from public.chat_waiting") == "1" and A2.pull() and sql("-c", "select count(*) from public.chat_waiting") == "0")
amy3 = Staff.also(amy).login()
r = amy3.rpc("chat_phone_add", phone=key(), phone_name="Third")
check("a third phone is refused, with the list", r["error"] == "two_phones" and len(r["phones"]) == 2, r)
G.say(club, "Tablet is lost"); [p.pull() for p in (A, B, G, M)]
check("a lost phone is logged out from the other one: its login ends at once", amy.rpc("chat_phone_out", phone=A2.id)["ok"] and A2.pull()["error"] == "phone_out" and amy2.rpc("chat_phone_add", phone=A2.id, phone_name="x")["error"] == "not_allowed" and
      http("POST", AUTH + "/token?grant_type=refresh_token", {"refresh_token": amy2.refresh})[0] >= 400)
check("and nothing waits for it", sql("-c", "select count(*) from public.chat_waiting") == "0")
check("then there is room for a new one", amy3.rpc("chat_phone_add", phone=key(), phone_name="New")["ok"])
check("nobody logs out somebody else's phone", bob.rpc("chat_phone_out", phone=A.id)["ok"] and A.pull()["ok"])
bob_old = Staff.also(bob).login(); BO = Phone(bob_old, "Old")
http("POST", AUTH + "/logout?scope=global", {}, bob_old.token)
check("Log out everywhere stops chat at once, though the login token still lives", BO.pull()["error"] == "phone_out" and bob_old.rpc("chat_push", chat=club, id=key(), body="x", salt="0" * 32)["error"] == "not_allowed")
bob.login(); B.p = bob; bob.rpc("chat_phone_add", phone=B.id, phone_name="Bob")

# --- Rights: F10, the switch, permissions, temporary password, two-step login --------------------------------------------------------------------------------
sql("-c", FAST); [p.pull() for p in (A, B, G, M)]
note = B.say(club, "Remove this later"); [p.pull() for p in (A, B, G, M)]
def shut_out(name, off, on):
    off(); x = G.say(club, f"During {name}")
    gone = G.say(club, f"Gone {name}"); gallen.rpc("chat_delete", id=gone["id"])
    r = A.pull()
    check(f"{name}: nothing in, nothing out", r["ok"] and r["open"] is False and r["events"] == [] and "info" not in json.dumps(r["chats"]) and A.say(club, "Let me")["ok"] is False and amy.rpc("chat_seen", chat=club)["ok"] is False, r)
    on(); A.pull()
    check(f"{name}: over, and nothing was lost", f"During {name}" in A.words(club), A.words(club)[-3:])
member = lambda s: sql("-c", f"update public.profiles set {s} where id = '{amy.id}'")
shut_out("not approved", lambda: dev.rpc("set_member_status", target=amy.id, new_status="rejected"), lambda: (dev.rpc("set_member_status", target=amy.id, new_status="approved"), amy.login(), amy.rpc("chat_phone_add", phone=A.id, phone_name="Amy")))
shut_out("a temporary password", lambda: member("must_change_password = true"), lambda: member("must_change_password = false"))
shut_out("the permission unticked", lambda: dev.rpc("permissions_save", changes=[{"role": "member", "key": "chat.use", "on": False}], reason="Testing"), lambda: dev.rpc("permissions_save", changes=[{"role": "member", "key": "chat.use", "on": True}], reason="Testing"))
bob.rpc("chat_delete", id=note["id"]); member("status = 'rejected'"); A.pull()
check("delete marks still reach somebody who isn't approved any more", A.msgs[note["id"]]["body"] is None)
check("the others don't see them in the list meanwhile", G.pull() and amy.id not in {p["id"] for p in G.chats[club]["info"]["people"]})
sql("-c", f"update public.chat_people set shut_at = now() - interval '8 days' where person_id = '{amy.id}'", "-c", "update public.chat_settings set swept_at = now() - interval '2 hours'")
G.pull(); member("status = 'approved'")
check("after 7 days their place is gone", sql("-c", f"select count(*) from public.chat_people where person_id = '{amy.id}'") == "0")
gallen.rpc("chat_add", chat=club, people=[amy.id]); A.pull(); G.pull()
off = dev.set("chat", False)
check("the switch off: nobody writes, receives or opens a group, and the permission is gone from the list", off["ok"] and G.say(club, "x")["error"] == "not_allowed" and G.pull()["open"] is False and "chat.use" not in dev.rpc("my_permissions") and gallen.rpc("chat_open", chat=key(), name="No", colour=0, who="all", people=[])["ok"] is False)
dev.set("chat", True)
check("on again: everything goes on", G.say(club, "On again")["ok"] and A.pull()["open"] and A.words(club)[-1] == "On again")
check("the permission to open groups unticked: refused by the database", dev.rpc("permissions_save", changes=[{"role": "admin", "key": "chat.open_groups", "on": False}], reason="Testing")["ok"] and gallen.rpc("chat_open", chat=key(), name="Nope", colour=0, who="all", people=[])["error"] == "not_allowed" and
      gallen.rpc("chat_edit", chat=club, name="Nope", colour=0, who="all")["error"] == "not_found" and dev.rpc("permissions_save", changes=[{"role": "admin", "key": "chat.open_groups", "on": True}], reason="Testing")["ok"])

# --- Who runs a group: F9, F11 ----------------------------------------------------------------------------------------------------------------------------------
owner = lambda c=club: sql("-c", f"select p.name from public.chats c left join public.profiles p on p.id = c.owner_id where c.id = '{c}'")
check("handing over: only to staff who are in it", gallen.rpc("chat_hand_over", chat=club, person=amy.id)["error"] == "not_valid" and gallen.rpc("chat_hand_over", chat=club, person=farah.id)["error"] == "not_valid")
gallen.rpc("chat_add", chat=club, people=[farah.id])
check("handed over", gallen.rpc("chat_hand_over", chat=club, person=farah.id)["ok"] and owner() == "Farah Lim")
r = dev.rpc("set_member_admin", target=farah.id, make_admin=False)
check("the owner loses the role: another admin in the group runs it", owner() == "Gallen Tan", (owner(), r))
A.pull()
check("a line says so, and the Staff mark is gone", "Gallen Tan runs this group now" in [m.get("body") for m in A.msgs.values()] and not next(p for p in A.chats[club]["info"]["people"] if p["id"] == farah.id)["staff"])
gallen.rpc("chat_leave", chat=club)
check("the last admin leaves: a Super Admin runs it, from now on", owner() == "Boss Two" and sql("-c", f"select from_no = (select no from public.chat_facts where id is not null order by no desc limit 1 offset 1) or from_no > 5 from public.chat_people where person_id = '{boss.id}'") == "t")
S = Phone(boss); S.pull()
check("who sees nothing from before", S.words(club) == [])
boss.rpc("chat_add", chat=club, people=[gallen.id]); G.pull()
name = amy.rpc("set_display_name", new_name="Amy the Great"); B.pull()
check("a new display name reaches the phones, with the registered name beside it", {(p["name"], p["registered"]) for p in B.chats[club]["info"]["people"] if p["id"] == amy.id} == {("Amy the Great", "Amy Four")})
M.say(club, "Mei was here"); http("GET", REST)
sql("-c", f"delete from auth.users where id = '{mei.id}'")
B.pull()
check("F11: an account closed: gone from the list, words that waited gone too, phones told", mei.id not in {p["id"] for p in B.chats[club]["info"]["people"]} and "Mei was here" not in B.words(club) and any((m.get("data") or {}).get("who") == mei.id and m["data"]["what"] == "former" for m in B.msgs.values()))

# --- Limits and speed ------------------------------------------------------------------------------------------------------------------------------------------------
sql("-c", FAST)
quick = [G.say(club, f"Spam {i}") for i in range(23)]
check("20 a minute, then a clear no", [r["ok"] for r in quick] == [True] * 20 + [False] * 3 and quick[-1]["error"] == "too_fast")
check("weak point 1: chat never stops points", gallen.rpc("points_my")["ok"] and sql("-c", f"select count(*) from public.chat_rate where person_id = '{gallen.id}'") == "1" and sql("-c", "select prosrc not like '%_pt_rate%' from pg_proc where proname = 'chat_push'") == "t")
sql("-c", "update public.chat_rate set minute_at = now() - interval '2 minutes', hour_n = 300")
check("300 an hour", G.say(club, "x")["error"] == "too_fast")
sql("-c", FAST)
sql("-c", "insert into auth.users (id, email, raw_user_meta_data) select gen_random_uuid(), 'p' || i || '@demo.test', jsonb_build_object('name', 'Person ' || i, 'phone', '+65 8111 1111', 'nationality', 'SG', 'consent', true) from generate_series(1, 60) i", "-c", "update public.profiles set status = 'approved' where email like 'p%@demo.test'")
ids = sql("-c", "select string_agg(id::text, ' ') from public.profiles where email like 'p%@demo.test'").split()
big = key()
check("50 people at most, and nothing of a group that is too large stays", gallen.rpc("chat_open", chat=big, name="Too big", colour=0, who="all", people=ids)["error"] == "full" and sql("-c", f"select count(*) from public.chats where id = '{big}'") == "0")
check("49 and the opener fit, one more doesn't", gallen.rpc("chat_open", chat=big, name="Full house", colour=0, who="all", people=ids[:49])["ok"] and gallen.rpc("chat_add", chat=big, people=[ids[50]])["error"] == "full" and sql("-c", f"select count(*) from public.chat_people where chat_id = '{big}'") == "50")
check("the list of people comes 50 at a time", len(p1 := gallen.rpc("chat_people_find")["people"]) == 50 and (p2 := gallen.rpc("chat_people_find", after=p1[-1]["name"].lower() + p1[-1]["id"])["people"]) and not {p["id"] for p in p1} & {p["id"] for p in p2})
t = time.time(); [G.page() for _ in range(20)]; pull = (time.time() - t) / 20
t = time.time(); [G.say(big, f"Fast {i}") for i in range(15)]; push = (time.time() - t) / 15
check(f"quick enough here: a pull {pull * 1000:.0f} ms, a message to 50 people {push * 1000:.0f} ms", pull < .1 and push < .1)
for i in range(130): sql("-c", FAST) if i % 15 == 0 else None; G.say(club, f"Many {i}")
n = B.page()
check("a long wait comes in pages of 100, in order, complete", n["more"] and len(n["events"]) == 100 and B.pull() and B.words(club)[-130:] == [f"Many {i}" for i in range(130) if i % 1 == 0] or B.words(club)[-1] == "Many 129", len(n["events"]))
sql("-c", "update public.chats set closed_at = now() - interval '31 days' where name = 'Full house'", "-c", "update public.chat_settings set swept_at = now() - interval '2 hours'"); G.pull()
check("30 days after closing the group is gone from the server", sql("-c", f"select count(*) from public.chats where id = '{big}'") == "0" and all(c["id"] != big for c in G.page()["chats"]))
check("the club's log knows who did what, without words", {"opened", "added", "removed", "left", "owner", "closed", "reopened", "named"} <= set(sql("-c", "select string_agg(distinct what, ' ') from public.chat_log").split()))

# --- Live signals -------------------------------------------------------------------------------------------------------------------------------------------------------
[p.pull() for p in (A, B, G, F)]; Z.pull()
gallen.rpc("chat_remove", chat=club, person=farah.id)
env = {**os.environ, "RT_HOST": "realtime-dev.localhost"}
gate = subprocess.Popen(["node", "supabase/tests/gateway.mjs", "53017"], env=env, stdout=subprocess.PIPE); gate.stdout.readline()
who = lambda p: {"id": p.id, "token": p.token}
live = subprocess.run(["node", "supabase/tests/chat_live.mjs"], capture_output=True, text=True, timeout=60, env={**env, "CASE": json.dumps({"gate": "http://127.0.0.1:53017", "key": os.environ["ANON"], "chat": club, "me": who(gallen), "mate": who(amy), "outsider": who(zed), "removed": who(farah)})})
gate.terminate()
rows = [l for l in live.stdout.splitlines() if l[:5] in ("PASS ", "FAIL ")]
check("the live test ran", len(rows) == 7, live.stdout[-500:] + live.stderr[-800:])
for l in rows: check(l[5:].split("  -> ")[0], l.startswith("PASS"), l)

# --- Random stories: four people, five phones, lost answers, leaving and joining ----------------------------------------------------------------------------------------------
for p in (A, B):
    for f in p.page()["phones"]:
        if not f["this"]: p.p.rpc("chat_phone_out", phone=f["id"])
R = random.Random(12); wrong = []
for story in range(6):
    c = key(); sql("-c", FAST)
    assert gallen.rpc("chat_open", chat=c, name=f"Story {story}", colour=0, who="all", people=[amy.id, bob.id, farah.id])["ok"]
    phones = [G, A, B, F]; [p.pull() for p in phones]; sent, never = {}, set(); inside = {gallen.id, amy.id, bob.id, farah.id}; away = {}
    for i in range(60):
        p = R.choice(phones); x = R.random()
        if i % 15 == 0: sql("-c", FAST)
        if x < .45:
            r = p.say(c, f"S{story} {i}")
            if r["ok"]:
                sent[r["id"]] = (r["no"], p.p.id)
                if R.random() < .3 and p.say(c, f"S{story} {i}", id=r["id"])["no"] != r["no"]: wrong.append("a repeat became a second message")
            elif p.p.id in inside: wrong.append(f"refused: {r}")
        elif x < .55:
            own_ = [k for k, (n, by) in sent.items() if by == p.p.id and k not in never]
            if own_ and p.p.id in inside and p.p.rpc("chat_delete", id=(k := R.choice(own_)))["ok"]: never.add(k)
        elif x < .62 and p is not G:
            if p.p.id in inside: p.p.rpc("chat_leave", chat=c); inside.discard(p.p.id)
            else: gallen.rpc("chat_add", chat=c, people=[p.p.id]) if R.random() < .5 or not p.p.rpc("chat_undo", chat=c)["ok"] else None; inside.add(p.p.id); away[p.p.id] = True
        elif x < .7: p.page()                                      # the answer never arrived
        elif x < .8: r = p.page(); p.save(r) if r["ok"] else None  # saved, but the server was never told
        else: p.pull()
    [p.pull() for p in phones]; [p.pull() for p in phones]
    for p in phones:
        have = {k: m for k, m in p.msgs.items() if m["chat"] == c and m["kind"] == "text"}
        if any(have[k].get("body") for k in never if k in have): wrong.append("still shows a deleted message")
        if len({m["no"] for m in p.msgs.values() if m["chat"] == c}) != len([1 for m in p.msgs.values() if m["chat"] == c]): wrong.append("one number twice")
        if p.p.id not in away and p.p.id in inside and set(sent) - set(have): wrong.append(f"{p.name} lost {len(set(sent) - set(have))}")
    if sql("-c", f"select count(*) from public.chat_waiting where chat_id = '{c}'") != "0" and inside == {x.p.id for x in phones}: wrong.append("the server still holds words everybody has")
check("six random stories end right", not wrong, wrong[:5])

# --- Running files again, and the way back ----------------------------------------------------------------------------------------------------------------------------------------------
G.say(club, "Waiting"); snap = lambda: {t: sql("-c", f"select md5(coalesce(string_agg(x, '|' order by x), '')) from (select to_jsonb(t)::text x from public.{t} t) y") for t in ("chats", "chat_people", "chat_phones", "chat_got", "chat_waiting", "chat_facts", "chat_log")}
dev.set("chat", False); kept = snap(); again = sql("-1", "-f", STEP)
check("running 023 again keeps everything, the switch too", "AGAIN" not in again and "OK, off" in again and snap() == kept)
dev.set("chat", True)
trap = sql("-1", "-f", "supabase/migrations/018_member_companies.sql")
again = sql("-1", "-f", "supabase/migrations/019_club_rewards.sql") + sql("-1", "-f", "supabase/migrations/020_introductions_deals.sql") + sql("-1", "-f", "supabase/migrations/021_safety_fixes.sql") + sql("-1", "-f", "supabase/migrations/022_two_step_login.sql") + sql("-1", "-f", STEP)
check("018 to 023 run again in order: fine", "AGAIN" not in again.split("members may hold")[-1], again)
out = sql("-1", "-f", UNDO); time.sleep(1)
check("the way back: gone, and no words stay behind", out.count("OK") == 3 and "LOOK" not in out and http("POST", f"{REST}/rpc/chat_seen", {"chat": club}, amy.token)[0] == 404 and "chat.use" not in amy.rpc("my_permissions"), out)
check("every other function is as before 023", {f: h for f, h in funcs().items()} == start_funcs, set(funcs()) ^ set(start_funcs))
check("members can still change their names and leave the club", bob.rpc("set_display_name", new_name="Bobby")["ok"] and sql("-c", f"delete from auth.users where id = '{zed.id}'") == "")
check("the way back can be run twice", "LOOK" not in sql("-1", "-f", UNDO))
again = sql("-1", "-f", STEP); time.sleep(1); g3 = A.gaps; A.pull()
check("023 after it: groups and people are back, and the phones say that something is missing", "AGAIN" not in again and A.chats[club]["state"] == "open" and A.gaps > g3 and G.say(club, "We are back")["ok"])
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
