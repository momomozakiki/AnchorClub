"""Introductions and deal records, run by run_introduction_tests.sh on a throwaway local project."""
import datetime, json, time, uuid
from concurrent.futures import ThreadPoolExecutor

from local_project import REST, Person, check, finish, http, own, sql, step

STEP = "supabase/migrations/020_introductions_deals.sql"
UNDO = "supabase/undo/020_introductions_deals.sql"
KEYS = {"introductions.use", "introductions.manage", "deals.use", "deals.manage"}
key = lambda: str(uuid.uuid4())

dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
boss = Person("boss@demo.test", "Boss Two", "is_admin is_super_admin")
admin = Person("admin@demo.test", "Admin Three", "is_admin")
amy = Person("amy@demo.test", "Amy Tan Mei Ling")   # a lawyer with a company
ben = Person("ben@demo.test", "Ben Registered")     # a builder with two companies
cai = Person("cai@demo.test", "Cai Helper")         # knows both
dan = Person("dan@demo.test", "Dan Stranger")       # has nothing to do with it
everyone = [dev, boss, admin, amy, ben, cai, dan]
sql("-c", "update public.point_settings set actions_per_minute = 600")
before = {p.id: p.rpc("my_permissions") for p in everyone}
card = {p.id: sql("-c", f"select member_no from public.profiles where id = '{p.id}'") for p in everyone}


def company(owner, name):
    c = {"name": name, "fields": ["other"], "about": "A company for the tests.", "services": [{"name": "Work"}], "whatsapp": "+65 8111 0003"}
    cid = owner.rpc("company_save", target=None, content=c)["id"]
    assert dev.rpc("company_check", target=cid, decision="approve", seen_rev=1)["ok"]
    return cid


law, build, paint = company(amy, "Amy Law"), company(ben, "Ben Build"), company(ben, "Ben Paint")

# --- The step itself ---------------------------------------------------------------------------------------------------
out = step(STEP, dev, "introductions_me")
check("the check at the end says OK for every line", out.count("OK") == 5 and "AGAIN" not in out, out)
gained = lambda p: set(p.rpc("my_permissions")) - set(before[p.id])
check("Super Admins get all four permissions, an admin everything but the amounts, a member two", [gained(p) for p in everyone] ==
      [KEYS, KEYS, KEYS - {"deals.manage"}] + [{"introductions.use", "deals.use"}] * 4 and all(set(before[p.id]) <= set(p.rpc("my_permissions")) for p in everyone), [gained(p) for p in everyone])
check("both switches are there and on", [(f["key"], f["on"]) for f in dev.rpc("features_list")["features"]][-2:] == [("introductions", True), ("deal_records", True)])
check("a member can't be given a staff permission", dev.rpc("permissions_save", changes=[{"role": "member", "key": "deals.manage", "on": True}], reason="Try")["error"] == "locked")
tables = ["introductions", "introduction_sides", "deals", "deal_changes", "deal_currencies"]
check("nobody reads or writes a table directly, the Developer included", all(http("GET", f"{REST}/{t}", token=p.token)[0] in (401, 403) for t in tables for p in (dev, amy))
      and http("POST", f"{REST}/introductions", {"kind": "club"}, dev.token)[0] in (401, 403))
helpers = [f for f in sql("-c", r"select proname from pg_proc where pronamespace = 'public'::regnamespace and (proname like '\_in\_%' or proname like '\_de\_%')").split()]
check("nobody can call the inner functions", len(helpers) == 13 and all(sql("-c", f"select bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')) from pg_proc where proname = '{h}'") == "f" for h in helpers), helpers)

# --- A member introduces two others ------------------------------------------------------------------------------------------
of = lambda p, name=None: {"card": card[p.id], "name": name or {amy.id: "amy TAN", ben.id: "Ben Registered", cai.id: "Cai Helper", dan.id: "Dan Stranger"}[p.id]}
co = lambda cid: {"company": cid}
ME = {"me": True}
A, B, C, D = {"phone": "+65 8000 0001"}, {"whatsapp": "+65 8000 0002", "email": "ben@work.example"}, {"email": "cai@work.example"}, {"phone": "+65 8000 0004"}
start = lambda p, one, two, why="They both work on shop houses.", contact=None, k=None: p.rpc("introduction_start", one=one, two=two, why=why, contact=contact, request_key=k or key())
yes = lambda p, i, c: p.rpc("introduction_accept", target=i, contact=c)
close = lambda p, i, why=None: p.rpc("introduction_close", target=i, reason=why)
mine = lambda p: p.rpc("introductions_mine")["list"]
see = lambda p, i: next((x for x in mine(p) if x["id"] == i), None)
todo = lambda p: (lambda r: (r["introductions"], r["deals"], r["any"]))(p.rpc("introductions_me"))
staff_see = lambda i, p=admin: next(x for x in p.rpc("introductions_all")["list"] if x["id"] == i)

k = key()
r = start(cai, of(amy), co(build), k=k)
i1 = r.get("id")
check("a member introduces two others, by Card ID and name, and by company", r["ok"] is True, r)
check("the same tap again is not a second one", start(cai, of(amy), co(build), k=k) == r and len(mine(cai)) == 1)
a, b, c = see(amy, i1), see(ben, i1), see(cai, i1)
check("each of the two is asked, and sees who asks, why, and the other as they were chosen", [a["state"], a["from"], a["other"], b["other"], b["why"]] == ["answer", "Cai Helper", "Ben Build", "Amy Tan", "They both work on shop houses."], (a, b))
check("before both yes: no whole name and no contact detail, for nobody", all("contact" not in x and "name" not in x for x in (a, b, c)) and "8111" not in json.dumps([a, b, c]) and "Mei Ling" not in json.dumps([b, c]))
check("whoever started it sees that it waits, and not on whom", c["state"] == "waiting" and c["two"] == ["Amy Tan", "Ben Build"] and "answer" not in json.dumps({k_: v for k_, v in c.items() if k_ != "answer_by"}), c)
check("the menu counts what waits for an answer", [todo(p) for p in (amy, ben, cai, dan)] == [(1, 0, True), (1, 0, True), (0, 0, True), (0, 0, False)], [todo(p) for p in (amy, ben, cai, dan)])
check("a member who isn't in it sees and can do nothing", see(dan, i1) is None and yes(dan, i1, D)["error"] == "not_found" and close(dan, i1)["error"] == "not_found" and dan.rpc("introductions_all")["ok"] is False)
check("a yes needs a way to be reached, in the right form", [yes(amy, i1, x)["error"] for x in ({}, None, {"phone": "81110001"}, {"email": "amy"}, {"phone": " "})] == ["not_valid"] * 5)
check("one yes is not enough: the other still gets nothing", yes(amy, i1, A)["state"] == "open" and "contact" not in see(ben, i1) and see(amy, i1)["state"] == "waiting" and see(ben, i1)["state"] == "answer", see(ben, i1))
check("the first one isn't told more than before", "contact" not in see(amy, i1) and see(amy, i1)["my_contact"] == A)
check("the second yes brings them together", yes(ben, i1, B | {"website": "x", "phone": ""})["state"] == "met")
a, b, c = see(amy, i1), see(ben, i1), see(cai, i1)
check("now each gets the other's whole name and exactly what the other typed", (a["name"], a["contact"], b["name"], b["contact"]) == ("Ben Registered", B, "Amy Tan Mei Ling", A), (a, b))
check("nothing from the member account is shared", "8111 1111" not in json.dumps([a, b]) and "demo.test" not in json.dumps([a, b]))
check("whoever introduced them sees that they met, and no details", c["state"] == "met" and "contact" not in c and "8000" not in json.dumps(c) and "work.example" not in json.dumps(c), c)
check("saying yes again changes what is shared", yes(ben, i1, {"phone": "+65 8000 0009"})["ok"] and see(amy, i1)["contact"] == {"phone": "+65 8000 0009"})
yes(ben, i1, B)

# --- Thank you, without points ----------------------------------------------------------------------------------------------------
points = lambda: sql("-c", "select count(*) || ':' || coalesce(sum(amount), 0) from public.point_ledger")
p0 = points()
check("a thank you reaches whoever introduced them", see(amy, i1)["can_thank"] and amy.rpc("introduction_thank", target=i1, words="Great  match!")["ok"] and see(cai, i1)["thanks"] == [{"who": "Amy Tan", "words": "Great match!"}], see(cai, i1))
amy.rpc("introduction_thank", target=i1, words="Again")
check("once each, and without words too", see(cai, i1)["thanks"][0]["words"] == "Great match!" and ben.rpc("introduction_thank", target=i1)["ok"] and len(see(cai, i1)["thanks"]) == 2 and not see(ben, i1)["can_thank"])
check("nobody else can thank, and not at length", cai.rpc("introduction_thank", target=i1)["ok"] is False and dan.rpc("introduction_thank", target=i1)["ok"] is False and amy.rpc("introduction_thank", target=i1, words="x" * 201)["error"] == "not_valid")
check("no points came from any of it", points() == p0)

# --- What can't be sent ------------------------------------------------------------------------------------------------------------
check("the same two again: refused, from either side and by anyone, without saying more to a member", start(cai, co(paint), of(amy))["error"] == "already" and start(amy, ME, co(paint), contact=A)["error"] == "already" and start(admin, of(amy), of(ben))["error"] == "already"
      and "may know" in start(cai, co(paint), of(amy))["message"])
wrong = [{"card": card[dan.id], "name": "Ben Registered"}, {"card": card[dan.id], "name": "Dan"}, {"card": "999999", "name": "Dan Stranger"}, {"card": "x", "name": "Dan"}, {"name": "Dan Stranger"}, {}, None, {"company": key()}, {"company": "x"}]
check("a wrong name, half a name, a wrong number or company: not found", all(start(cai, of(amy), w)["error"] == "not_found" for w in wrong), [start(cai, of(amy), w)["error"] for w in wrong])
check("a wrong name and a wrong number read the same", start(cai, of(amy), wrong[0])["message"] == start(cai, of(amy), wrong[2])["message"])
check("not yourself, in any way", start(cai, of(cai), of(dan))["error"] == "self" and start(ben, ME, co(paint), contact=B)["error"] == "self" and start(ben, co(build), of(dan))["error"] == "self")
r = start(cai, co(build), co(paint))
check("two companies of one owner: refused without giving that away", r["error"] == "not_possible" and "same" not in r["message"], r)
bad = ["", "Hi", "x" * 501, "Call him on 8123 4567", "write to ben@work.example please", "+65-8123-4567", "6581234567"]
check("phone numbers and email addresses can't slip through in the words", [start(cai, of(amy), of(dan), why=w)["error"] for w in bad] == ["not_valid"] * 7)
check("but years, dates and amounts are fine", sql("-c", "select bool_or(public._in_tells(t)) from unnest(array['Built 2026-2027 for 1,500,000 dollars', 'Since 2026-12-26', 'on 26/12/2026, 3000 sq ft', 'unit 04-64']) t") == "f")

# --- Asking for yourself, from a company page ------------------------------------------------------------------------------------------------
check("asking for yourself needs your own details first", start(dan, ME, co(law))["error"] == "not_valid")
i2 = start(dan, ME, co(law), why="I need a contract checked.", contact=D)["id"]
d2, a2 = see(dan, i2), see(amy, i2)
check("the owner is asked by name; the asker sees only the company, never the owner's name", a2["from"] == "Dan Stranger" and a2["other"] == "Dan Stranger" and a2["state"] == "answer" and d2["other"] == "Amy Law" and "Amy Tan" not in json.dumps(d2) and "contact" not in a2, (d2, a2))
check("a no: over for the asker, without saying that it was a no", close(amy, i2)["ok"] and see(dan, i2)["over"] == "not_ahead" and see(amy, i2)["over"] == "by_me", see(dan, i2))
check("the details that were typed are wiped", sql("-c", f"select count(*) from public.introduction_sides where introduction_id = '{i2}' and contact is not null") == "0")
check("a no can't be turned round", yes(amy, i2, A)["error"] == "over" and yes(dan, i2, D)["error"] == "over" and close(dan, i2)["error"] == "over")
check("asking again soon: refused, also through somebody else", start(dan, ME, co(law), contact=D)["error"] == "not_again" and start(cai, of(dan), co(law))["error"] == "not_again")
r = start(amy, ME, of(dan), contact=A)
check("whoever said no can start it themselves, and take it back", r["ok"] and close(amy, r["id"])["ok"] and see(dan, r["id"]) is None and see(amy, r["id"])["over"] == "by_me", r)
sql("-c", f"update public.introductions set over_at = now() - interval '91 days' where id = '{i2}'")
r = start(dan, ME, co(law), contact=D)
check("after 90 days they may ask again", r["ok"], r)
i3 = r["id"]
sql("-c", f"update public.introductions set answer_by = public._rw_today() - 1 where id = '{i3}'")
check("no answer in 30 days: over, reads the same as a no, and is gone for whoever never answered", see(dan, i3)["over"] == "not_ahead" and see(amy, i3) is None and todo(amy)[0] == 0 and yes(amy, i3, A)["error"] == "over" and staff_see(i3)["how"] == "no_answer")
check("asking again soon after no answer: refused", start(dan, ME, co(law), contact=D)["error"] == "not_again")

# --- Staff -----------------------------------------------------------------------------------------------------------------------------------------------
r = start(admin, of(amy), of(dan))
i4 = r.get("id")
check("staff can start again earlier", r["ok"], r)
s = staff_see(i4)
check("it comes from staff by name, for the club", s["kind"] == "club" and see(amy, i4)["kind"] == "club" and see(amy, i4)["from"] == "Admin Three", see(amy, i4))
check("a yes can be taken back while it waits", yes(amy, i4, A)["ok"] and close(amy, i4)["ok"] and see(dan, i4) is None and see(admin, i4)["over"] == "not_ahead")
s = staff_see(i2)
check("staff see who said what, with Card IDs, and never the contact details", [x["answer"] for x in s["sides"]] == ["yes", "no"] and "Card ID" in s["sides"][0]["who"] and "8000" not in json.dumps(admin.rpc("introductions_all")) and "work.example" not in json.dumps(admin.rpc("introductions_all")), s)
check("staff find one by a name, a Card ID or a company", [len(admin.rpc("introductions_all", find=f)["list"]) > 0 for f in ("mei ling", card[dan.id].zfill(8), "ben build", "nobody")] == [True, True, True, False])
i5 = start(cai, of(dan), of(ben))["id"]
check("stopping needs a reason", close(admin, i5)["error"] == "bad_reason")
yes(dan, i5, D); yes(ben, i5, B)
check("staff stop one that has met: both read why, and the details are gone", see(dan, i5)["contact"] == B and close(admin, i5, "A complaint")["ok"] and see(dan, i5)["over"] == "stopped" and see(dan, i5)["note"] == "A complaint" and "contact" not in see(dan, i5) and see(cai, i5)["over"] == "stopped")
check("and members can't start it again soon", start(cai, of(dan), of(ben))["error"] == "not_again" and start(ben, ME, of(dan), contact=B)["error"] == "not_again")
check("the pause holds for a member who introduces", start(cai, of(dan), of(amy))["error"] == "not_again")
check("whoever started one can take it back only while it waits", close(cai, i1)["error"] == "met")

# --- At the same moment --------------------------------------------------------------------------------------------------------------------------------
def both(*calls):
    with ThreadPoolExecutor(len(calls)) as pool:
        return [f.result() for f in [pool.submit(c) for c in calls]]


r = both(*[lambda p=p: start(p, of(cai), of(dan)) for p in (admin, boss, dev, admin, boss, dev)])
check("six at once for the same two: one", sum(x["ok"] for x in r) == 1, r)
i7 = next(x["id"] for x in r if x["ok"])
r = both(lambda: yes(cai, i7, C), lambda: yes(dan, i7, D))
check("both say yes at the same moment: they met", sorted(x["state"] for x in r) == ["met", "open"] and see(cai, i7)["contact"] == D and see(dan, i7)["contact"] == C, r)
i8 = start(dev, of(cai), of(ben))["id"]
yes(cai, i8, C)
r = both(lambda: yes(ben, i8, B), lambda: close(cai, i8))
end = see(cai, i8)
check("a yes against a taking back: one clear end", end["state"] == "over" and "contact" not in end, (r, end))
k = key()
r = both(*[lambda: start(ben, ME, of(cai), contact=B, k=k)] * 6)
check("six taps with one key: one introduction or one refusal, never two", len({json.dumps(x) for x in r}) == 1, r)

# --- A member suspended or deleted afterwards --------------------------------------------------------------------------------------------------------------------
status = lambda p, s: sql("-c", f"update public.profiles set status = '{s}' where id = '{p.id}'")
status(dan, "rejected")
check("suspended: they see and do nothing", all(dan.rpc(f)["ok"] is False for f in ("introductions_mine", "deals_mine")) and todo(dan) == (0, 0, False) and yes(dan, i7, D)["ok"] is False and close(dan, i7)["ok"] is False)
check("suspended: the other no longer sees their details", "contact" not in see(cai, i7) and see(cai, i7)["away"] is True)
check("suspended: nobody can introduce them", start(cai, of(amy), of(dan))["error"] == "not_found")
status(dan, "approved")
check("back again: as before", see(cai, i7)["contact"] == D)
sql("-c", f"update public.profiles set must_change_password = true where id = '{dan.id}'")
check("with a temporary password, which staff know: nothing until they choose their own", dan.rpc("introductions_mine")["ok"] is False and yes(dan, i7, D)["ok"] is False and dan.rpc("deals_mine")["ok"] is False)
sql("-c", f"update public.profiles set must_change_password = false where id = '{dan.id}'")
eve = Person("eve@demo.test", "Eve Leaving")
i9 = admin.rpc("introduction_start", one={"card": sql("-c", f"select member_no from public.profiles where id = '{eve.id}'"), "name": "eve leaving"}, two=of(amy), why="Both write contracts.", contact=None, request_key=key())["id"]
i10 = admin.rpc("introduction_start", one={"card": sql("-c", f"select member_no from public.profiles where id = '{eve.id}'"), "name": "eve leaving"}, two=of(ben), why="Both write contracts.", contact=None, request_key=key())["id"]
yes(eve, i9, A); yes(amy, i9, A); yes(ben, i10, B)

# --- Deals ---------------------------------------------------------------------------------------------------------------------------------------------
today = datetime.date.fromisoformat(sql("-c", "select public._rw_today()"))
T = today.isoformat()
sql("-c", f"update public.introductions set met_at = now() - interval '20 days' where id in ('{i1}', '{i9}')")
deal = lambda **x: {"what": "Shop house renovation", "amount": "12,500.50", "currency": "SGD", "day": T, "seller": "me"} | x
save = lambda p, i, c, t=None, rev=None, k=None: p.rpc("deal_save", target=t, introduction=i, seen_rev=rev, content=c, request_key=k or key())
deals = lambda p: p.rpc("deals_mine")["deals"]
one = lambda p, t: next((x for x in deals(p) if x["id"] == t), None)
book = lambda p=boss, **x: p.rpc("deals_all", **x)
row = lambda t, p=boss: next(x for x in book(p)["deals"] if x["id"] == t)
say = lambda p, t, what, why=None, rev=None: p.rpc("deal_answer", target=t, seen_rev=rev or one(p, t)["rev"], decision=what, reason=why)
manage = lambda t, act, p=boss, rev=None, **c: p.rpc("deal_manage", target=t, seen_rev=rev or row(t)["rev"], action=act, content=c)

check("a deal can be recorded with those they met, and nobody else", [x["other"] for x in amy.rpc("deals_mine")["pairs"]] == ["Ben Registered", "Eve Leaving"], amy.rpc("deals_mine")["pairs"])
check("only for an introduction where both said yes, and only by one of the two", save(ben, i10, deal())["error"] == "not_met" and save(cai, i1, deal())["error"] == "not_found" and save(dan, i1, deal())["error"] == "not_found" and save(admin, i1, deal())["error"] == "not_found")
k = key()
r = save(ben, i1, deal(), k=k)
d1 = r.get("id")
check("one of the two records a deal", r["ok"] is True and save(ben, i1, deal(), k=k) == r and len(deals(ben)) == 1, r)
b, a = one(ben, d1), one(amy, d1)
check("whoever records it agrees; the other is asked", (b["state"], b["i_sold"], b["by"], a["state"], a["i_sold"], a["by"], a["other"]) == ("waiting", True, "me", "confirm", False, "other", "Ben Registered") and todo(amy)[1] == 1 and todo(ben)[1] == 0, (a, b))
check("the amount is exact", (a["amount"], a["currency"], a["day"]) == ("12500.50", "SGD", T), a)
check("nobody else sees it: not whoever introduced them, not other members, not an admin", deals(cai) == [] and deals(dan) == [] and admin.rpc("deals_all")["error"] == "not_admin" and cai.rpc("deals_all")["ok"] is False and "12500" not in json.dumps([mine(cai), admin.rpc("introductions_all")]))
check("staff with the permission see it, with names, Card IDs and who introduced them", (row(d1)["names"], str(row(d1)["cards"][0]), row(d1)["seller"], row(d1)["state"]) == (["Amy Tan Mei Ling", "Ben Registered"], card[amy.id], 2, "waiting") and row(d1)["introduced_by"].startswith("Cai Helper"), row(d1))
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "deals.manage", "on": True}], reason="A bookkeeper")
check("an admin sees amounts only after somebody gives them the permission", admin.rpc("deals_all")["ok"] is True)
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "deals.manage", "on": False}], reason="Back")
check("and no longer after it is taken away", admin.rpc("deals_all")["ok"] is False)

amounts = [("12500", "SGD", "12500.00"), ("0.01", "USD", "0.01"), ("1,234,567.89", "MYR", "1234567.89"), ("999999999999999", "VND", "999999999999999"), ("150000", "JPY", "150000"), ("0.1", "EUR", "0.10"), ("9007199254740993", "SGD", None),
           ("123456789012345.67", "SGD", "123456789012345.67"), ("12.345", "SGD", None), ("100.5", "JPY", None), ("1.234,50", "EUR", None), ("12,34", "SGD", None), ("-5", "SGD", None), ("0", "SGD", None), ("1e5", "SGD", None), ("", "SGD", None), ("5", "XXX", None), ("5", None, None), ("SGD 5", "SGD", None), (" 12 ", "SGD", "12.00")]
got = []
for n, (t, cur, want) in enumerate(amounts):
    r = save(amy, i1, deal(what=f"Test amount {n}", amount=t, currency=cur))
    got.append(one(amy, r["id"])["amount"] if r["ok"] else None)
check("amounts are kept to the last cent or refused, never rounded", got == [w for _, _, w in amounts], [(t, g, w) for (t, _, w), g in zip(amounts, got) if g != w])
for x in deals(amy):
    if x["what"].startswith("Test amount"):
        assert say(amy, x["id"], "cancel")["ok"]
day = lambda n: (today + datetime.timedelta(n)).isoformat()
check("the day: not in the future, not before they met, a real day", [save(amy, i1, deal(what="Day", day=x))["error"] for x in (day(1), day(-21), "2026-02-30", "", None, "26/12/2026")] == ["not_valid"] * 6 and "before the introduction" in save(amy, i1, deal(day=day(-30)))["message"])
check("what it is for, and who provides it, are needed", [save(amy, i1, deal(**x))["error"] for x in ({"what": "x"}, {"what": "x" * 121}, {"seller": None}, {"seller": "club"})] == ["not_valid"] * 4)
r = save(amy, i1, deal(seller="other", amount="12500.5"))
check("the other one recording the same deal: refused", r["error"] == "same", r)

# --- Confirm, wrong, correct --------------------------------------------------------------------------------------------------------------------------
check("somebody who isn't in it can't confirm", dan.rpc("deal_answer", target=d1, seen_rev=1, decision="confirm")["error"] == "not_found" and cai.rpc("deal_answer", target=d1, seen_rev=1, decision="confirm")["error"] == "not_found")
check("whoever recorded it can't confirm it for the other", say(ben, d1, "confirm")["error"] == "nothing")
check("something is wrong: say what", say(amy, d1, "wrong")["error"] == "bad_reason" and say(amy, d1, "wrong", "It was 11,500")["state"] == "wrong" and one(ben, d1)["note"] == "It was 11,500" and todo(ben)[1] == 1 and todo(amy)[1] == 0)
old = one(amy, d1)["rev"]
check("a correction needs a real change", save(ben, None, deal(), t=d1, rev=one(ben, d1)["rev"])["error"] == "nothing")
check("the correction goes back to the other one", save(ben, None, deal(amount="11500"), t=d1, rev=one(ben, d1)["rev"])["ok"] and one(amy, d1)["state"] == "confirm" and one(amy, d1)["amount"] == "11500.00" and "note" in one(amy, d1) and one(amy, d1)["note"] is None)
check("nobody confirms a version they haven't seen", say(amy, d1, "confirm", rev=old)["error"] == "changed" and one(amy, d1)["state"] == "confirm")
check("the other one can correct too, and then the first confirms", save(amy, None, deal(amount="11500", what="Shop house renovation, phase 1", seller="other"), t=d1, rev=one(amy, d1)["rev"])["ok"] and one(ben, d1)["state"] == "confirm" and say(ben, d1, "confirm")["state"] == "confirmed")
check("confirmed by both", [one(p, d1)["state"] for p in (amy, ben)] == ["confirmed"] * 2 and row(d1)["ok"] == [True, True] and row(d1)["confirmed_at"])
h = one(ben, d1)["history"]
check("the history keeps every version and who made it", [(x["action"], x["by"], (x["terms"] or {}).get("amount")) for x in h] == [("recorded", "me", "12500.50"), ("wrong", "other", None), ("corrected", "me", "11500.00"), ("corrected", "other", "11500.00"), ("confirmed", "me", None)], h)
check("after both confirmed, members can't change or cancel it alone", save(ben, None, deal(amount="1"), t=d1, rev=one(ben, d1)["rev"])["error"] == "confirmed" and say(ben, d1, "cancel")["error"] == "confirmed" and say(amy, d1, "wrong", "Too late")["error"] == "confirmed")
d2_ = save(amy, i1, deal(what="A mistake"))["id"]
check("only whoever recorded it can cancel it, before it is confirmed", say(ben, d2_, "cancel")["error"] == "nothing" and say(amy, d2_, "cancel")["ok"] and one(ben, d2_)["state"] == "cancelled" and say(ben, d2_, "confirm")["error"] == "cancelled")

# --- The club's side: commission and invoices ------------------------------------------------------------------------------------------------------------------------
check("only staff with the permission do this", all(p.rpc("deal_manage", target=d1, seen_rev=row(d1)["rev"], action="commission", content={"amount": "1", "from": 1})["error"] == "not_admin" for p in (admin, amy, cai)))
check("commission: exact, not more than the deal, and somebody to invoice", [manage(d1, "commission", amount=x, **{"from": f})["error"] for x, f in (("575.001", 2), ("11500.01", 2), ("575", None), ("five", 2))] == ["not_valid"] * 4)
check("staff type it by the club's own agreement", manage(d1, "commission", amount="575.00", basis="5% by the agreement of 1 December", **{"from": 2})["ok"] and (row(d1)["commission"], row(d1)["commission_from"]) == ("575.00", 2))
check("members see nothing of it", "575.00" not in json.dumps([deals(amy), deals(ben)]) and "agreement" not in json.dumps([deals(amy), deals(ben)]))
tot = {t["currency"]: t for t in book()["totals"]}
check("what is left to invoice, each currency by itself", tot["SGD"] == {"currency": "SGD", "confirmed": "11500.00", "to_invoice": "575.00", "invoiced": "0.00"}, tot)
check("an invoice needs a real day", manage(d1, "invoiced", invoice_no="AC-001", day=day(1))["error"] == "not_valid" and manage(d1, "invoiced", invoice_no="x" * 41)["error"] == "not_valid")
check("invoiced: number and day", manage(d1, "invoiced", invoice_no="AC-001")["ok"] and (row(d1)["invoice_no"], row(d1)["invoiced_on"]) == ("AC-001", T) and {t["currency"]: t for t in book()["totals"]}["SGD"]["invoiced"] == "575.00")
check("after that nothing changes until it is taken back", manage(d1, "commission", amount="1", **{"from": 1})["error"] == "nothing" and manage(d1, "cancel", reason="Mistake")["error"] == "nothing" and manage(d1, "invoiced")["error"] == "nothing"
      and save(boss, None, deal(**{"as": "club", "seller": 2, "reason": "Typing"}), t=d1, rev=row(d1)["rev"])["error"] == "invoiced")
check("taking it back needs a reason", manage(d1, "not_invoiced")["error"] == "bad_reason" and manage(d1, "not_invoiced", reason="Wrong number")["ok"] and row(d1)["invoiced_on"] is None and row(d1)["commission"] == "575.00")
check("staff correct a confirmed deal with a reason, and both confirm again", save(boss, None, deal(amount="11000", seller=2, **{"as": "club"}), t=d1, rev=row(d1)["rev"])["error"] == "bad_reason"
      and save(boss, None, deal(amount="11000", seller=2, reason="The final bill", **{"as": "club"}), t=d1, rev=row(d1)["rev"])["ok"] and [one(p, d1)["state"] for p in (amy, ben)] == ["confirm"] * 2)
check("the commission is cleared, because it was for the old amount", row(d1)["commission"] is None and row(d1)["history"][-1]["note"] == "Cleared by the correction", row(d1)["history"][-2:])
check("one confirms, it still waits for the other", say(amy, d1, "confirm")["state"] == "waiting" and row(d1)["state"] == "waiting")
check("the club can settle it with a reason", manage(d1, "settle")["error"] == "bad_reason" and manage(d1, "settle", reason="Ben confirmed by phone")["ok"] and one(ben, d1)["settled"] is True and one(ben, d1)["state"] == "confirmed")
check("members read what the club did, not who", [x["by"] for x in one(ben, d1)["history"] if x["action"] == "settled"] == ["club"] and "boss@demo.test" not in json.dumps(deals(ben)) and row(d1)["history"][-1]["by"] == "boss@demo.test")
check("no commission can be noted as 0, and then there is nothing to invoice", manage(d1, "commission", amount="0")["ok"] and row(d1)["commission"] == "0.00" and manage(d1, "invoiced")["error"] == "nothing" and manage(d1, "commission", amount="")["ok"] and row(d1)["commission"] is None)
r = save(boss, i1, deal(what="Recorded by the club", seller=1, currency="JPY", amount="150000", **{"as": "club"}))
d3 = r["id"]
check("staff can record one: then both confirm", r["ok"] and [one(p, d3)["by"] for p in (amy, ben)] == ["club"] * 2 and say(amy, d3, "confirm")["state"] == "waiting" and say(ben, d3, "confirm")["state"] == "confirmed" and one(amy, d3)["i_sold"] is True)
check("currencies are never added together", [t["currency"] for t in book()["totals"]] == ["SGD", "JPY"])
check("a range of days", len(book(from_day=T)["deals"]) == len(book()["deals"]) and book(to_day=day(-1))["deals"] == [] and book(to_day=day(-1))["totals"] == [])
# A staff member in a deal of their own
adm = start(dev, of(cai), {"card": card[admin.id], "name": "Admin Three"})["id"]
yes(cai, adm, C); yes(admin, adm, A)
d4 = save(cai, adm, deal())["id"]
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "deals.manage", "on": True}], reason="A bookkeeper")
check("nobody settles or invoices their own deal", manage(d4, "settle", p=admin, reason="Mine")["error"] == "own_deal" and row(d4, admin)["own"] is True and save(admin, None, deal(amount="1", seller=1, reason="Mine", **{"as": "club"}), t=d4, rev=1)["error"] == "own_deal")
check("but they answer it as a member", say(admin, d4, "confirm")["state"] == "confirmed")
bs = start(dev, of(cai), {"card": card[boss.id], "name": "Boss Two"})["id"]
yes(cai, bs, C); yes(boss, bs, A)
d5 = save(cai, bs, deal())["id"]
check("a Super Admin can, or a club with one person in charge would be stuck", manage(d5, "settle", reason="I am in it")["ok"])
r = both(*[lambda: manage(d5, "commission", amount="10", rev=row(d5)["rev"], **{"from": 1}), lambda: manage(d5, "commission", amount="20", rev=row(d5)["rev"], **{"from": 1})])
check("two staff at once: the second one looks again, or comes after", row(d5)["commission"] in ("10.00", "20.00") and all(x["ok"] or x["error"] == "changed" for x in r), r)
k = key()
r = both(*[lambda: save(cai, bs, deal(what="Twice"), k=k)] * 5)
check("five taps, one deal", len({x["id"] for x in r}) == 1 and sum(x["what"] == "Twice" for x in deals(cai)) == 1, r)
r = both(lambda: save(cai, bs, deal(what="Together", seller="me")), lambda: save(boss, bs, deal(what="Together", seller="other")))
check("both record it at the same moment: one", sorted(x["ok"] for x in r) == [False, True], r)

# --- Afterwards: no longer sharing, suspended, deleted -----------------------------------------------------------------------------------------------------------------------
check("one stops sharing: neither sees details any more, and the deals stay", close(amy, i1)["ok"] and all(see(p, i1)["over"] == "ended" and "contact" not in see(p, i1) for p in (amy, ben)) and one(ben, d1)["state"] == "confirmed" and see(cai, i1)["over"] == "ended")
d6 = save(ben, i1, deal(what="Signed last week", day=day(-3)))
check("a deal from before that can still be recorded", d6["ok"], d6)
status(amy, "rejected")
check("a suspended member can't confirm; staff can settle", amy.rpc("deal_answer", target=d6["id"], seen_rev=1, decision="confirm")["ok"] is False and manage(d6["id"], "settle", reason="Seen on paper")["ok"])
status(amy, "approved")
d7 = save(eve, i9, deal(what="Contract templates", amount="300"))["id"]
say(amy, d7, "confirm")
d8 = save(eve, i9, deal(what="More templates", amount="400"))["id"]
sql("-c", f"delete from auth.users where id = '{eve.id}'")
check("a deleted account: its answer and contact details are gone with it", sql("-c", f"select count(*) from public.introduction_sides where introduction_id in ('{i9}', '{i10}')") == "2" and "contact" not in see(amy, i9) and see(amy, i9)["other"] == "A former member", see(amy, i9))
check("one that waited is over, for the one who had said yes", see(ben, i10)["state"] == "over" and yes(ben, i10, B)["error"] == "over" and staff_see(i10)["sides"][0]["who"] == "Deleted account")
check("the club's records stay, with the name as it was", row(d7)["names"][0] == "Eve Leaving" and row(d7)["here"] == [False, True] and one(amy, d7)["state"] == "confirmed" and manage(d7, "commission", amount="15", **{"from": 1})["ok"])
check("what it hadn't confirmed yet can be settled, and nothing new recorded with it", say(amy, d8, "confirm")["state"] == "confirmed" and save(amy, i9, deal())["error"] == "gone")
sql("-c", f"delete from auth.users where id = '{cai.id}'")
check("whoever introduced them leaves: the rest stands", staff_see(i1)["by"] == "Deleted account" and row(d1)["introduced_by"] == "Deleted account" and see(ben, i1)["from"] == "A former member" and not see(ben, i1)["can_thank"])
check("somebody who isn't approved, or isn't logged in, gets nothing", http("POST", f"{REST}/rpc/introductions_mine", {}, None)[0] in (401, 403, 404) and http("POST", f"{REST}/rpc/deals_all", {}, None)[0] in (401, 403, 404))

# --- Each switch in both positions --------------------------------------------------------------------------------------------------------------------------------
fay = Person("fay@demo.test", "Fay Newcomer")
fc = {"card": sql("-c", f"select member_no from public.profiles where id = '{fay.id}'"), "name": "Fay Newcomer"}
w1 = start(admin, fc, of(ben))["id"]                                              # waits for both
w2 = start(admin, fc, of(amy))["id"]; yes(fay, w2, C); yes(amy, w2, A)           # met
f1 = save(fay, w2, deal(what="Before the switch"))["id"]
f2 = save(fay, w2, deal(what="Before the switch, wrong"))["id"]; say(amy, f2, "wrong", "No such thing")
dev.set("introductions", False)
check("Introductions off: nobody starts one or says yes, the Developer included", [start(p, fc, of(dan))["error"] for p in (dev, boss, admin, amy)] == ["not_allowed"] * 4 and yes(fay, w1, C)["error"] == "not_allowed" and start(dan, ME, co(law), contact=D)["error"] == "not_allowed")
check("off: the permission is gone, deals aren't touched", "introductions.use" not in fay.rpc("my_permissions") and "deals.use" in fay.rpc("my_permissions") and "introductions.use" not in dev.rpc("my_permissions"))
check("off: those who met still see each other, and only the deal that was called wrong waits in the menu", see(fay, w2)["contact"] == A and fay.rpc("introductions_mine")["can_start"] is False and todo(fay) == (0, 1, True), todo(fay))
check("off: saying no, no longer sharing and stopping still work", close(ben, w1)["ok"] and see(fay, w1) is None and staff_see(w1)["how"] == "no")
check("off: staff still see all of them", admin.rpc("introductions_all")["ok"] and save(fay, w2, deal(what="While introductions are off"))["ok"])
dev.set("introductions", True)
w3 = start(boss, fc, of(ben))["id"]
check("on again: as before", yes(fay, w3, C)["ok"] and yes(ben, w3, B)["state"] == "met")
dev.set("deal_records", False)
check("Deal records off: no member records a new one", save(fay, w2, deal(what="While it is off"))["error"] == "not_allowed" and save(dev, w2, deal())["error"] == "not_allowed" and fay.rpc("deals_mine")["can_record"] is False and see(fay, w2)["can_deal"] is False and "deals.use" not in dev.rpc("my_permissions"))
check("off: what was recorded can still be confirmed and corrected", say(amy, f1, "confirm")["state"] == "confirmed" and save(fay, None, deal(what="Before the switch, right"), t=f2, rev=one(fay, f2)["rev"])["ok"] and say(amy, f2, "confirm")["state"] == "confirmed")
check("off: staff go on, and introductions aren't touched", manage(f1, "commission", amount="5", **{"from": 1})["ok"] and start(boss, fc, of(dan))["ok"])
dev.set("deal_records", True)
check("on again: a new one can be recorded", save(fay, w2, deal(what="On again"))["ok"])
dev.set("companies", False)
check("Member companies off: nobody can be chosen by company, by Card ID it still works", start(dan, ME, co(law), contact=D)["error"] == "not_found" and "id" in start(dev, of(dan), {"card": card[boss.id], "name": "boss two"}))
dev.set("companies", True)

# --- Too many -------------------------------------------------------------------------------------------------------------------------------------------------
people = [Person(f"p{n}@demo.test", f"Person Number{n}") for n in range(11)]
pc = [{"card": sql("-c", f"select member_no from public.profiles where id = '{p.id}'"), "name": f"Person Number{n}"} for n, p in enumerate(people)]
r = [start(fay, ME, c, contact=C) for c in pc]
check("a member has at most 10 waiting", [x["ok"] for x in r] == [True] * 10 + [False] and r[-1]["error"] == "too_many", r[-1])
sql("-c", "update public.point_settings set actions_per_minute = 5")
time.sleep(0.1)
tries = [start(dan, of(ben), {"card": str(n), "name": "Amy Tan"})["error"] for n in range(900, 908)]
check("Card IDs can't be tried quickly", tries[-1] == "too_fast", tries)
sql("-c", "update public.point_settings set actions_per_minute = 600")

# --- Running files again, and the way back ------------------------------------------------------------------------------------------------------------
snapshot = lambda: json.dumps([mine(amy), mine(ben), deals(amy), deals(ben), book(), admin.rpc("introductions_all")], sort_keys=True)
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "deals.manage", "on": False}], reason="Back")
kept = snapshot()
dev.set("deal_records", False)
out = step(STEP, dev, "introductions_me")
check("running 020 again keeps everything, the switch and the permissions somebody set", snapshot() == kept.replace('"can_deal": true', '"can_deal": false') and "OK, off" in out and "deals.manage" not in admin.rpc("my_permissions"))
dev.set("deal_records", True)
step("supabase/migrations/018_member_companies.sql", dev, "companies_list")
check("known trap: 018 run again takes both from members", not {"introductions.use", "deals.use"} & set(ben.rpc("my_permissions")))
check("020's own check says what to do", "RUN 019 AGAIN" in step(STEP, dev, "introductions_me"))
step("supabase/migrations/019_club_rewards.sql", dev, "rewards_list")
check("and 019 run again mends it", {"introductions.use", "deals.use", "rewards.use", "companies.use"} <= set(ben.rpc("my_permissions")) and snapshot() == kept and "AGAIN" not in step(STEP, dev, "introductions_me"))
step("supabase/migrations/017_feature_switches.sql", dev, "features_list")
check("running 017 again does no harm", len(dev.rpc("features_list")["features"]) == 8)
out = sql("-1", "-f", UNDO)
time.sleep(1)
calls = {"introduction_start": {"one": {}, "two": {}, "why": "", "contact": {}, "request_key": key()}, "introduction_accept": {"target": key(), "contact": {}}, "introductions_me": {}, "introductions_mine": {}, "introductions_all": {},
         "deals_mine": {}, "deals_all": {}, "deal_manage": {"target": key(), "seen_rev": 1, "action": "x"}, "deal_answer": {"target": key(), "seen_rev": 1, "decision": "x"}}
check("the way back: functions, switches and permissions are gone", out.count("OK") == 3 and "AGAIN" not in out and all(http("POST", f"{REST}/rpc/{f}", a, dev.token)[0] == 404 for f, a in calls.items())
      and all(set(p.rpc("my_permissions")) == set(before[p.id]) for p in (dev, admin, amy)) and len(dev.rpc("features_list")["features"]) == 6, out)
check("the way back: the records stay, closed", http("GET", REST + "/deals", token=dev.token)[0] in (401, 403) and int(sql("-c", "select count(*) from public.deals")) > 5)
check("the way back: companies and rewards still work", amy.rpc("companies_list")["ok"] and amy.rpc("rewards_list")["ok"])
sql("-1", "-f", UNDO)
out = step(STEP, dev, "introductions_me")
check("020 after it (and after a second way back) brings everything back", "AGAIN" not in out and snapshot() == kept)
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
