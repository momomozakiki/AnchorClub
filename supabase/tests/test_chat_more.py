"""Editing, names and the pinned message in chat (step 031), run by run_chat_more_tests.sh on a throwaway local project."""
import json, random, secrets, time
from concurrent.futures import ThreadPoolExecutor

from chat_phone import Phone, key
from local_project import check, finish, sql, step
from two_step_people import Staff

STEP, UNDO = "supabase/migrations/031_chat_more.sql", "supabase/undo/031_chat_more.sql"
with ThreadPoolExecutor(6) as pool:
    people = list(pool.map(lambda a: Staff(*a), [("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), ("gallen@demo.test", "Gallen Tan", "is_admin"),
        ("farah@demo.test", "Farah Lim", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("mei@demo.test", "Mei Six")]))
dev, gallen, farah, amy, bob, mei = people
for p in people: p.rpc("chat_agree", rev=1)
FAST = lambda: sql("-c", "delete from public.chat_rate")


class More(Phone):
    """Does what the app does with an edit and a pin: once each, in the order of their numbers."""

    def save(self, r):
        super().save(r)
        for e in r["events"]:
            d = e.get("data") or {}
            of = self.msgs.get(d.get("of"))
            if d.get("what") == "edit" and d.get("body") and of and of.get("by") == e["by"] and of.get("body") is not None and of.get("edited", 0) < e["no"]:
                of.setdefault("first", (of["body"], of["salt"]))
                of.update(body=d["body"], salt=d["salt"], edited=e["no"])
            if d.get("what") == "pin" and d.get("body"):
                self.pins = getattr(self, "pins", {}) | {d["of"]: d["body"]}

    def edit(self, m, body, id=None, salt=None):
        i, salt = id or key(), salt or secrets.token_hex(16)
        return self.p.rpc("chat_change", id=i, message=m, body=body, salt=salt) | {"id": i, "salt": salt}

    def pin(self, chat, m, quiet=False, **k):
        x = self.msgs[m]
        return self.p.rpc("chat_pin", **(dict(chat=chat, id=key(), message=m, body=x.get("body"), salt=x.get("salt"), quiet=quiet) | k))

    def pinned(self, chat):
        return self.pins.get(self.chats[chat]["info"].get("pin")) if hasattr(self, "pins") else None


D, G, F, A, B, M = (More(p) for p in people)
g = key()
assert gallen.rpc("chat_open", chat=g, name="Tea circle", colour=0, who="all", people=[amy.id, bob.id, farah.id])["ok"]
old = A.say(g, "Before the step")
defs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
def shape():
    return sql("-c", "select table_name, column_name, data_type from information_schema.columns where table_schema = 'public' order by 1, 2") + sql("-c", "select conname, pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace order by 1, 2") + sql("-c", "select indexname from pg_indexes where schemaname = 'public' order by 1") + sql("-c", "select key from public.features order by 1") + sql("-c", "select p.oid::regprocedure, p.proacl from pg_proc p where pronamespace = 'public'::regnamespace and proname ~ '^_?chat_' order by p.oid::regprocedure::text")
start, before = defs(), shape()
box = lambda: sql("-c", "select coalesce(string_agg(concat_ws(' ', body, data::text), ' '), '') from public.chat_waiting")

out = step(STEP, dev, "chat_care_me")
check("the check at the end says OK for every line", out.count("OK") == 6 and "AGAIN" not in out, out)
check("only five functions changed", {f.split("(")[0] for f, h in start.items() if defs().get(f) != h} == {"chat_push", "_chat_info", "_chat_care", "_chat_gone", "chat_report"}, {f for f, h in start.items() if defs().get(f) != h})
time.sleep(1)
for x in (A, B, G, F): x.pull()
check("an app from before goes on sending", A.say(g, "As before")["ok"] and A.pull()["care"]["more"] == {"edit": True, "mention": True, "pin": True})

# --- Editing
m = A.say(g, "Tee at nine")
B.pull()
r = A.edit(m["id"], "Tea at nine")
check("the writer edits", r["ok"] and set(r) == {"ok", "id", "salt"}, r)
check("the same again gets the first answer, and is there once", A.edit(m["id"], "Tea at nine", id=r["id"], salt=r["salt"])["ok"] and sql("-c", f"select count(*) from public.chat_facts where of_id = '{m['id']}'").strip() == "1")
B.pull(); G.pull(); A.pull()
check("a phone that had it shows the new words", B.msgs[m["id"]]["body"] == "Tea at nine" and B.words(g)[-1] == "Tea at nine")
check("and one that had nothing yet, in its place", G.msgs[m["id"]]["body"] == "Tea at nine" and G.words(g).count("Tea at nine") == 1)
F.pull()
check("the box is empty when every phone has it", m["id"] not in box() and "Tea at nine" not in box(), box())
check("nobody else edits it: not staff, not another member", B.edit(m["id"], "x")["error"] == "not_found" and G.edit(m["id"], "x")["error"] == "not_found")
line = next(x["id"] for x in G.msgs.values() if x["kind"] == "system")
check("no line and no edit can be edited, nor a message that isn't there", G.edit(line, "x")["error"] == "not_found" and A.edit(r["id"], "x")["error"] == "not_found" and A.edit(key(), "x")["error"] == "not_found")
check("an edit can't be deleted, removed or reported as if it were a message", amy.rpc("chat_delete", id=r["id"])["ok"] is False and gallen.rpc("chat_message_remove", id=r["id"])["ok"] is False
      and bob.rpc("chat_report", id=key(), chat=g, message=r["id"], reason="rude", note=None, items=[{"id": r["id"], "body": "x", "salt": "0" * 32}])["error"] == "not_found")
check("empty and too long are refused", A.edit(m["id"], "  ")["error"] == "not_valid" and A.edit(m["id"], "x" * 2001)["error"] == "not_valid" and A.edit(m["id"], "x", salt="zz")["error"] == "not_valid")
check("the id of another message is refused", A.edit(m["id"], "x", id=old["id"])["error"] == "not_valid")
sql("-c", f"update public.chat_facts set at = now() - interval '14 minutes 50 seconds' where id = '{m['id']}'")
check("after 14 minutes still", A.edit(m["id"], "Tea at ten")["ok"])
sql("-c", f"update public.chat_facts set at = now() - interval '15 minutes 1 second' where id = '{m['id']}'")
check("after 15 minutes no more", A.edit(m["id"], "Tea at one")["error"] == "too_late")
# Away for days, and pages of one or many
FAST(); n = A.say(g, "First"); [A.edit(n["id"], f"Try {i}") for i in range(5)]
far = More(bob, "Second phone"); far.pull(); B.pull()
check("a phone that was away gets them in order and ends with the last", B.msgs[n["id"]]["body"] == "Try 4" and B.msgs[m["id"]]["body"] == "Tea at ten")
# Edited, then deleted, while a phone is away
FAST(); d = A.say(g, "Secret one"); A.edit(d["id"], "Secret two"); amy.rpc("chat_delete", id=d["id"])
check("a delete empties the edits that wait as well (R5)", "Secret" not in box(), box())
B.pull()
check("and the phone shows neither", B.msgs[d["id"]]["body"] is None and "Secret" not in json.dumps(list(B.msgs.values())))
check("deleted: not edited any more", A.edit(d["id"], "x")["error"] == "gone")
# Nobody who can't write can edit
w = B.say(g, "Bob writes")
gallen.rpc("chat_remove", chat=g, person=bob.id)
check("out of the group: no", B.edit(w["id"], "x")["error"] == "not_in")
gallen.rpc("chat_undo", chat=g, person=bob.id); gallen.rpc("chat_add", chat=g, people=[bob.id]); B.pull()
w = B.say(g, "Bob again"); farah.rpc("chat_stop", person=bob.id, days=1, reason="Rude")
check("stopped by the club: no", B.edit(w["id"], "x")["error"] == "stopped")
farah.rpc("chat_unstop", person=bob.id)
check("off: no, and everything else goes on", dev.set("chat_edit", False)["ok"] and B.edit(w["id"], "x")["error"] == "off" and B.say(g, "Goes on")["ok"] and B.pull()["care"]["more"]["edit"] is False and dev.set("chat_edit", True)["ok"])
FAST(); w = B.say(g, "Quick"); a = [B.edit(w["id"], f"{i}") for i in range(25)]
check("edits count like messages: 20 a minute", sum(x["ok"] for x in a) == 19 and a[-1]["error"] == "too_fast", sum(x["ok"] for x in a))
FAST()

# --- A report proves the words of an edit, and shows what stood there before
A.pull(); G.pull()
h = B.say(g, "You are stupid"); A.pull(); B.edit(h["id"], "You are kind"); A.pull()
x = A.msgs[h["id"]]
def rep(phone, item, **more):
    i = key(); return phone.p.rpc("chat_report", id=i, chat=g, message=item["id"], reason="rude", note=None, items=[item | more]) | {"id": i}
r = rep(A, {"id": h["id"], "body": x["body"], "salt": x["salt"], "first": {"body": x["first"][0], "salt": x["first"][1]}})
it = gallen.rpc("chat_report_open", id=r["id"])["items"][0]
check("staff see both, and both are proven", r["ok"] and it["match"] is True and it["body"] == "You are kind" and it["first"] == "You are stupid", it)
farah.rpc("chat_report_close", id=r["id"], outcome="Spoke to them")
gallen.rpc("chat_report_close", id=r["id"], outcome="Spoke to them")
r = rep(A, {"id": h["id"], "body": "You are ugly", "salt": x["salt"], "first": {"body": "I hate you", "salt": x["first"][1]}})
it = gallen.rpc("chat_report_open", id=r["id"])["items"][0]
check("made-up words don't match, and a made-up beginning isn't shown", it["match"] is False and "first" not in it, it)
gallen.rpc("chat_report_close", id=r["id"], outcome="Not true at all")
r = rep(A, {"id": h["id"], "body": x["first"][0], "salt": x["first"][1]})
check("the first words alone are proven too, from a phone that never got the edit", gallen.rpc("chat_report_open", id=r["id"])["items"][0]["match"] is True)
for bad in ({"first": "x"}, {"first": 7}, {"first": None}, {"first": {"body": 5}}, {"first": []}):
    gallen.rpc("chat_report_close", id=r["id"], outcome="Next one please"); FAST()
    r = rep(A, {"id": h["id"], "body": x["body"], "salt": x["salt"]}, **bad)
    if not r["ok"]: break
check("nonsense in that place does no harm", r["ok"], r)

# --- Names
def mention(phone, body, who):
    i = key(); r = phone.p.rpc("chat_push", chat=g, id=i, body=body, salt=secrets.token_hex(16), reply_to=None, mentions=who); return i, r
FAST(); i, r = mention(A, "Ask @Bob Five and @Mei Six", [bob.id, mei.id, amy.id, farah.id]); B.pull()
check("who is in the group and named comes along; the others don't", r["ok"] and B.msgs[i]["data"] == {"mentions": [{"id": bob.id, "name": "Bob Five"}]}, B.msgs[i].get("data"))
i, r = mention(A, "Nobody here", [bob.id]); B.pull()
check("a name that isn't in the words isn't mentioned", r["ok"] and "data" not in B.msgs[i])
dev.set("chat_mentions", False); i, r = mention(A, "Hi @Bob Five", [bob.id]); B.pull()
check("off: the words go, without the name", r["ok"] and "data" not in B.msgs[i] and B.msgs[i]["body"] == "Hi @Bob Five")
dev.set("chat_mentions", True)

# --- The pinned message
FAST(); p = A.say(g, "We meet on Friday")
for q in (G, F, B, A): q.pull()
r = G.pin(g, p["id"]); [q.pull() for q in (A, B, F, G)]
check("staff who run the group pin", r["ok"] and all(q.pinned(g) == "We meet on Friday" for q in (A, B, F, G)), r)
check("a line says who", any(e.get("body") == "Gallen Tan pinned a message" for e in A.msgs.values() if e["kind"] == "system"))
check("a member can't, nor staff who aren't in it", A.pin(g, p["id"])["ok"] is False and dev.rpc("chat_pin", chat=g, id=key(), message=p["id"], body="x", salt="0" * 32)["ok"] is False)
check("made-up words aren't let through", G.pin(g, p["id"], body="We meet on Monday")["error"] == "not_valid" and G.pin(g, p["id"], salt=None)["error"] == "not_valid")
check("no line, no other chat's message", G.pin(g, line, body=G.msgs[line].get("body"), salt=None)["error"] == "not_found" and G.pin(g, p["id"], message=key())["error"] == "not_found")
A.edit(p["id"], "We meet on Saturday")
check("a phone without the newest words can't pin the old ones", F.pin(g, p["id"])["error"] == "not_valid")
[q.pull() for q in (A, B, F, G)]
check("with them it can", F.pin(g, p["id"])["ok"]); [q.pull() for q in (A, B, G, F)]
check("everybody sees the new words", B.pinned(g) == "We meet on Saturday")
gallen.rpc("chat_add", chat=g, people=[mei.id]); M.pull()
check("somebody new knows that one is pinned, not its words", M.chats[g]["info"]["pin"] == p["id"] and M.pinned(g) is None)
i = key(); r = G.pin(g, p["id"], quiet=True, id=i); [q.pull() for q in (M, A)]
check("until the phone that added them sends them, without a line", r["ok"] and M.pinned(g) == "We meet on Saturday" and "body" not in A.msgs[i])
p2 = B.say(g, "Bring a cup"); [q.pull() for q in (G, F, A, M)]
check("another one takes its place", G.pin(g, p2["id"])["ok"]); [q.pull() for q in (G, F, A, M, B)]
check("everywhere", A.pinned(g) == "Bring a cup" and M.pinned(g) == "Bring a cup")
check("a quiet one that comes late changes nothing", G.pin(g, p["id"], quiet=True)["ok"]); A.pull()
check("the pin is still the second", A.pinned(g) == "Bring a cup")
FAST(); p3 = B.say(g, "Secret pin"); G.pull(); G.pin(g, p3["id"]); bob.rpc("chat_delete", id=p3["id"])
check("deleted: not pinned any more, and its words go from the box", "Secret" not in box() and sql("-c", f"select coalesce(pin_id::text, 'none') from public.chats where id = '{g}'").strip() == "none")
A.pull(); check("phones hear it", A.chats[g]["info"]["pin"] is None and A.pinned(g) is None)
G.pull(); G.pin(g, p2["id"]); i = key()
check("taken away; again changes nothing", gallen.rpc("chat_pin", chat=g, id=i)["ok"] and gallen.rpc("chat_pin", chat=g, id=i)["ok"] and gallen.rpc("chat_pin", chat=g, id=key())["ok"]); A.pull()
check("everywhere, with one line", A.pinned(g) is None and [e.get("body") for e in A.msgs.values() if e["kind"] == "system"].count("Gallen Tan took the pinned message away") == 1)
dev.set("chat_pin", False)
check("off: no new pin", G.pin(g, p2["id"])["error"] == "off"); dev.set("chat_pin", True); FAST()
G.pin(g, p2["id"]); dev.set("chat_pin", False)
check("off: it can still be taken away", gallen.rpc("chat_pin", chat=g, id=key())["ok"]); dev.set("chat_pin", True)
c = key(); amy.rpc("chat_club", chat=c); A.pull(); G.pull(); q = A.say(c, "Hello club"); G.pull()
check("the club chat has none", G.pin(c, q["id"])["ok"] is False)
check("editing works there", A.edit(q["id"], "Hello, club")["ok"])
log = dev.rpc("chat_log_list")
check("the club's log has the pins, without words", "message pinned" in json.dumps(log) and "Friday" not in json.dumps(log) and "Bring a cup" not in json.dumps(log))

# --- Stories: phones that come and go, page after page, end up with the same words
for seed in range(6):
    rnd = random.Random(seed); FAST(); c = key()
    gallen.rpc("chat_open", chat=c, name=f"Story {seed}", colour=0, who="all", people=[amy.id, bob.id])
    phones = {A: [], B: [], G: []}; truth = {}
    for _ in range(45):
        q = rnd.choice(list(phones)); act = rnd.random()
        if act < .35:
            r = q.say(c, f"w{rnd.random()}")
            if r["ok"]: phones[q].append(r["id"]); truth[r["id"]] = r["body"]
        elif act < .65 and phones[q]:
            i, b = rnd.choice(phones[q]), f"e{rnd.random()}"
            if q.edit(i, b)["ok"]: truth[i] = b
        elif act < .75 and phones[q]:
            i = rnd.choice(phones[q])
            if q.p.rpc("chat_delete", id=i)["ok"]: truth[i] = None
        else: q.pull(ack=rnd.random() < .8)
        if rnd.random() < .3: FAST()
    for q in phones: q.pull()
    bad = [(seed, i, t, q.msgs[i].get("body")) for q in phones for i, t in truth.items() if q.msgs[i].get("body") != t]
    if bad: break
check("6 stories with 45 acts: all phones end with the same words", not bad, bad[:2])

# --- Back and forth
sql("-1", "-f", STEP)
tail = open(STEP).read().split("-- The check:")[1].split("\n", 1)[1]
check("running 031 again changes nothing", "AGAIN" not in sql("-c", tail) and A.say(g, "Again")["ok"])
sql("-1", "-f", "supabase/migrations/023_chat.sql")
check("after 023 the check of 031 would say so", sql("-c", tail).count("RUN 031 AGAIN") == 2)
for f in ("024_chat_care", "025_chat_alerts", "027_chat_trial", "028_chat_files", "029_chat_voice", "030_chat_direct"): sql("-1", "-f", f"supabase/migrations/{f}.sql")
sql("-1", "-f", STEP); time.sleep(1); FAST(); z = A.say(g, "Pinned at the end"); G.pull(); G.pin(g, z["id"])
sql("-1", "-f", UNDO)
now = defs()
check("the way back is exactly what was there", now == start, [f for f in set(now) | set(start) if now.get(f) != start.get(f)])
check("tables, switches and rights too", shape() == before)
time.sleep(1); FAST()
check("chat goes on, for the app of now and the one from before", A.say(g, "After the way back")["ok"] and A.pull()["ok"] and "pin" not in A.chats[g]["info"])
finish()
