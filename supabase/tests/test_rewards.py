"""Club rewards, partner offers and the reasons for giving points, run by run_reward_tests.sh on a throwaway local project."""
import json, time, uuid
from concurrent.futures import ThreadPoolExecutor

from local_project import AUTH, PIN, PW, REST, Person, check, finish, http, own, sql, step

STEP = "supabase/migrations/019_club_rewards.sql"
UNDO = "supabase/undo/019_club_rewards.sql"
KEYS = {"rewards.use", "partner_offers.use", "points.reasons", "rewards.manage", "rewards.confirm"}
key = lambda: str(uuid.uuid4())

dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Person("admin@demo.test", "Admin Two", "is_admin")
admin2 = Person("admin2@demo.test", "Admin Three", "is_admin")
ali = Person("ali@demo.test", "Ali Registered")      # swaps points
bo = Person("bo@demo.test", "Bo Registered")         # swaps points too
gia = Person("gia@demo.test", "Gia Registered")      # owns a company that becomes a partner
everyone = [dev, admin, admin2, ali, bo, gia]
for p in everyone:
    assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
sql("-c", "update public.point_settings set actions_per_minute = 600")
before = {p.id: p.rpc("my_permissions") for p in everyone}
food = {"name": "Gia Catering", "fields": ["food"], "about": "Indonesian buffet for offices.", "services": [{"name": "Buffet"}], "whatsapp": "+65 8111 0003"}
cid = gia.rpc("company_save", target=None, content=food)["id"]
decide = lambda what, why=None: admin.rpc("company_check", target=cid, decision=what, reason=why,
                                          seen_rev=next(c for c in admin.rpc("companies_to_check")["companies"] if c["id"] == cid)["rev"])
assert decide("approve")["ok"]

give = lambda by, to, n, why, k=None, pin=PIN: by.rpc("points_admin_adjust", target=to.id, amount=n, reason=why, pin=pin, idem_key=k or key())
assert give(dev, ali, 50, "typed before the step")["ok"]

# --- The step itself ---------------------------------------------------------------------------------------------------
out = step(STEP, dev, "rewards_list")
check("the check at the end says OK for every line", out.count("OK") == 6 and "AGAIN" not in out, out)
gained = lambda p: set(p.rpc("my_permissions")) - set(before[p.id])
check("staff get five permissions, members two, and nobody loses any", [gained(p) for p in everyone] == [KEYS] * 3 + [{"rewards.use", "partner_offers.use"}] * 3
      and all(set(before[p.id]) <= set(p.rpc("my_permissions")) for p in everyone), [gained(p) for p in everyone])
check("both switches are there and on", [(f["key"], f["on"]) for f in dev.rpc("features_list")["features"]][-2:] == [("club_rewards", True), ("partner_offers", True)])
check("a member can't be given a staff permission", dev.rpc("permissions_save", changes=[{"role": "member", "key": "rewards.confirm", "on": True}], reason="Try")["error"] == "locked")
audit = lambda: dev.rpc("points_admin_audit")
check("points from before the step still add up", audit()["balanced"] is True and audit()["used_up"] == 0)

# --- Giving points for a reason ------------------------------------------------------------------------------------------
labels = lambda p: [r["label"] for r in p.rpc("point_reasons_list").get("reasons", [])]
first = ["Helped the club", "Came to a club event", "Used a club service", "Bought from a partner or member company"]
check("a first list of reasons", labels(admin) == first, labels(admin))
check("a member can't see or change it", bo.rpc("point_reasons_list")["ok"] is False and bo.rpc("point_reason_save", target=None, reason_label="Me", usual_points=1, turn_on=True)["ok"] is False)
r = give(dev, ali, 500, "because I like Ali")
check("any typed reason is refused, and the answer lists the right ones", r["error"] == "bad_reason" and first[0] in r["message"], r)
check("no reason is refused", give(dev, ali, 500, None)["error"] == "bad_reason" and give(dev, ali, 500, "")["error"] == "bad_reason")
check("a reason from the list works, whatever its capitals", give(dev, ali, 500, "  helped THE club ")["balance"] == 550)
last = lambda p: p.get("point_ledger?select=amount,kind,note,balance_after&account=eq.points&order=id.desc&limit=1")[0]
check("the history has the reason as the list has it", last(ali)["note"] == "Helped the club", last(ali))
check("taking back still asks for words", give(dev, ali, -50, "Typed 500, meant 450")["ok"] and last(ali)["note"] == "Typed 500, meant 450")
check("nobody gives points to themselves", give(dev, dev, 5, first[0])["error"] == "self" and give(admin, admin, 5, first[0])["error"] == "self")
dev.rpc("points_sa_stock", target=admin.id, amount=2000, reason="Stock for the counter", pin=PIN, idem_key=key())
check("an admin gives from their stock, for a reason", give(admin, bo, 300, first[1])["stock"] == 1700 and give(admin, bo, 1, "x")["error"] == "bad_reason")
req = lambda p, n, note=None: p.rpc("points_create_request", amount=n, note=note, idem_key=key())["qr"]
qr, k = req(bo, 40, "Year-end dinner"), key()
check("by QR a wrong reason is refused and the code stays open", admin.rpc("points_topup_pay", code=qr, pin=PIN, idem_key=key(), reason="friend")["error"] == "bad_reason")
a = admin.rpc("points_topup_pay", code=qr, pin=PIN, idem_key=k, reason=first[1])
check("by QR with a reason: it is in the history with the member's note", a["ok"] and last(bo)["note"] == "Came to a club event · Year-end dinner", (a, last(bo)))
check("the same tap again gives nothing more", admin.rpc("points_topup_pay", code=qr, pin=PIN, idem_key=k, reason=first[1]) == a and last(bo)["balance_after"] == 340)
check("an older app, which sends no reason, still tops up, and the history says so", admin.rpc("points_topup_pay", code=req(bo, 10), pin=PIN, idem_key=key())["ok"]
      and last(bo)["note"] == "No reason chosen (older app)")
sv = lambda t, l, n=None, on=True, p=admin: p.rpc("point_reason_save", target=t, reason_label=l, usual_points=n, turn_on=on)
new = sv(None, " Gave  a talk ", 100)
ids = {x["label"]: x["id"] for x in admin.rpc("point_reasons_list")["reasons"]}
check("staff add a reason with its usual points", new["ok"] and admin.rpc("point_reasons_list")["reasons"][-1] == {"id": new["id"], "label": "Gave a talk", "usual_points": 100, "on": True})
check("the same reason twice is refused, also with other capitals", sv(None, "gave A talk")["error"] == "same_name")
check("too short, too long, zero points: refused", [sv(None, "x")["error"], sv(None, "x" * 61)["error"], sv(None, "Fine words", 0)["error"]] == ["not_valid"] * 3)
check("a reason turned off can't be used any more, the history keeps it", sv(ids[first[1]], first[1], on=False)["ok"] and give(admin, bo, 5, first[1])["error"] == "bad_reason"
      and any("Year-end" in (x["note"] or "") for x in bo.get("point_ledger?select=note")))
sv(ids[first[1]], first[1])
for l in first + ["Gave a talk"]:
    end = sv(ids.get(l, new["id"]), l, on=False)
check("the last one can't be turned off", end["error"] == "last_one" and labels(admin2) and [x["on"] for x in admin.rpc("point_reasons_list")["reasons"]].count(True) == 1)
for l in first + ["Gave a talk"]:
    sv(ids.get(l, new["id"]), l)
check("staff who can't edit the list see only what is on", dev.rpc("permissions_save", changes=[{"role": "admin", "key": "points.reasons", "on": False}], reason="Only me")["ok"]
      and sv(None, "Another one")["ok"] is False and labels(admin)[:4] == first)
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "points.reasons", "on": True}], reason="Back")

# --- Setting up rewards and partners ----------------------------------------------------------------------------------------
base = {"title": "Coffee mug", "about": "With the club's logo.", "how_to_use": "At the club desk.", "points": 100, "stock": "", "per_member": 1, "valid_days": 30, "last_day": "", "is_active": True}
save = lambda c, target=None, rev=None, p=admin: p.rpc("reward_save", target=target, seen_rev=rev, content=c)
manage = lambda p=admin: p.rpc("rewards_manage")
adm = lambda i: next(x for x in manage()["rewards"] if x["id"] == i)
shelf = lambda p: {x["title"]: x for x in p.rpc("rewards_list").get("rewards", [])}
mine = lambda p: p.rpc("rewards_list")["mine"]
swap = lambda p, title, k=None, pin=PIN, rev=None: (lambda x: p.rpc("reward_swap", target=x["id"], seen_rev=rev or x["rev"], pin=pin, idem_key=k or key()))(shelf(dev)[title])
bal = lambda p: p.rpc("points_my")["balance"]
mug = save(base)["id"]
check("staff add a club reward, and members see it at once", shelf(ali)["Coffee mug"]["points"] == 100 and shelf(ali)["Coffee mug"]["partner"] is None)
check("a member can't add, change or look behind the counter", [bo.rpc("reward_save", target=mug, seen_rev=1, content={**base, "points": 1})["ok"], bo.rpc("rewards_manage")["ok"],
      bo.rpc("partner_save", target=None, content={"name": "Bo", "is_active": True})["ok"], bo.rpc("reward_claims_recent", find=None)["ok"], bo.rpc("reward_code_look", code="ABCDEFGH")["ok"]] == [False] * 5)
wrong = {"no name": {"title": " "}, "a long name": {"title": "x" * 81}, "no points": {"points": ""}, "0 points": {"points": 0}, "minus points": {"points": -5}, "half a point": {"points": 1.5},
         "points as words": {"points": "many"}, "a huge price": {"points": 10**12}, "minus stock": {"stock": -1}, "none for each": {"per_member": 0}, "no days": {"valid_days": ""}, "0 days": {"valid_days": 0},
         "400 days": {"valid_days": 400}, "a day that has passed": {"last_day": "2020-01-01"}, "a day that isn't one": {"last_day": "2027-02-30"}, "words as a day": {"last_day": "soon"},
         "a long text": {"about": "x" * 1001}, "on or off missing": {"is_active": None}}
bad = {k: r for k, v in wrong.items() if (r := save({**base, "title": "Test", **v})).get("error") != "not_valid"}
check(f"{len(wrong)} wrong entries are refused with a reason", not bad, bad)
with ThreadPoolExecutor(6) as pool:
    six = list(pool.map(lambda i: save({**base, "title": "Umbrella"}), range(6)))
check("six taps on Save add it once", sum(x["ok"] for x in six) == 1 and {x.get("error") for x in six} == {None, "same_name"}, six)
partner = lambda c, target=None: admin.rpc("partner_save", target=target, content={"is_active": True, **c})
check("a member company that is on the list can be chosen as partner", [c["name"] for c in manage()["companies"]] == ["Gia Catering"])
gp = partner({"company_id": cid, "about": "5 Food Street"})["id"]
op = partner({"name": "Old Bookshop", "about": "1 Paper Lane"})["id"]
check("a partner outside the club can be added by name; twice is refused", partner({"name": "old BOOKSHOP"})["error"] == "same_name" and partner({"company_id": cid})["ok"] is False)
check("a partner needs a name, or a company that is listed", partner({"name": ""})["error"] == "not_valid" and partner({"company_id": key()})["error"] == "not_found")
buffet = save({**base, "title": "10% off a buffet", "partner_id": gp, "how_to_use": "Tell Gia before you pay."})["id"]
books = save({**base, "title": "Free bookmark", "partner_id": op, "points": 20, "per_member": 3})["id"]
s = shelf(ali)
check("members see a partner's offers with the partner's name", (s["10% off a buffet"]["partner"], s["10% off a buffet"]["company_id"], s["Free bookmark"]["partner"], s["Free bookmark"]["company_id"]) ==
      ("Gia Catering", cid, "Old Bookshop", None), s)

# --- Swapping: once and not twice ----------------------------------------------------------------------------------------------
check("before: 500 points", bal(ali) == 500)
check("a wrong PIN takes nothing", swap(ali, "Coffee mug", pin="000001")["error"] == "wrong_pin" and bal(ali) == 500 and mine(ali) == [])
k = key()
a = swap(ali, "Coffee mug", k)
c = a["claim"]
check("a swap takes the points and gives a code", a["ok"] and a["balance"] == 400 and len(c["code"]) == 8 and c["state"] == "open" and c["title"] == "Coffee mug", a)
check("no limit is not shown as none left", [shelf(ali)["Coffee mug"][x] for x in ("left", "per_member", "mine_left")] == [None, 1, 0], shelf(ali)["Coffee mug"])
check("the same request again (a lost answer) gives the same code and takes nothing more", swap(ali, "Coffee mug", k) == a and bal(ali) == 400 and len(mine(ali)) == 1)
check("a second one is refused: one for each member", swap(ali, "Coffee mug")["error"] == "limit" and bal(ali) == 400 and shelf(ali)["Coffee mug"]["mine_left"] == 0)
check("the history has one line, received by nobody", last(ali)["kind"] == "reward_spend" and last(ali)["amount"] == -100 and last(ali)["note"] == "Coffee mug"
      and sql("-c", f"select count(*) from public.point_ledger where code_id = '{c['id']}'") == "1")
check("all points still add up, with the used ones counted", audit()["balanced"] is True and audit()["used_up"] == 100, audit())
k = key()
with ThreadPoolExecutor(8) as pool:
    many = list(pool.map(lambda i: swap(bo, "Coffee mug", k), range(8)))
check("8 taps with one request: one swap", len({json.dumps(x, sort_keys=True) for x in many if x["ok"]}) == 1 and bal(bo) == 250 and len(mine(bo)) == 1, many)
with ThreadPoolExecutor(8) as pool:
    many = list(pool.map(lambda i: swap(bo, "10% off a buffet"), range(8)))
check("8 phones at once, one for each member: one swap", sum(x["ok"] for x in many) == 1 and bal(bo) == 150 and {x["error"] for x in many if not x["ok"]} == {"limit"}, many)
big = save({**base, "title": "Big prize", "points": 150, "per_member": ""})["id"]
check("no limit for each member is shown as no limit", shelf(bo)["Big prize"]["mine_left"] is None and shelf(bo)["Big prize"]["left"] is None, shelf(bo)["Big prize"])
with ThreadPoolExecutor(8) as pool:
    many = list(pool.map(lambda i: swap(bo, "Big prize"), range(8)))
check("8 phones at once with points for one: one swap, never below 0", sum(x["ok"] for x in many) == 1 and bal(bo) == 0 and {x["error"] for x in many if not x["ok"]} == {"not_enough"}, many)
give(dev, bo, 1000, first[0]); give(dev, gia, 1000, first[0])
rare = save({**base, "title": "Last ticket", "points": 10, "stock": 1, "per_member": ""})["id"]
with ThreadPoolExecutor(9) as pool:
    many = list(pool.map(lambda i: swap([ali, bo, gia][i % 3], "Last ticket"), range(9)))
check("three members after the last one: one gets it", sum(x["ok"] for x in many) == 1 and {x["error"] for x in many if not x["ok"]} == {"none_left"} and shelf(ali)["Last ticket"]["left"] == 0, many)
check("a request key can't be used for another reward", swap(bo, "Free bookmark", (k2 := key()))["ok"] and swap(bo, "Umbrella", k2)["error"] == "key_reused")
check("still adds up", audit()["balanced"] is True, audit())

# --- Changed, stopped or edited meanwhile -------------------------------------------------------------------------------------
old = adm(mug)
check("staff raise the price", save({**base, "title": "Big mug", "points": 200, "about": "Bigger."}, mug, old["rev"])["ok"])
check("somebody who saw the old price doesn't pay the new one", gia.rpc("reward_swap", target=mug, seen_rev=old["rev"], pin=PIN, idem_key=key())["error"] == "changed" and bal(gia) in (1000, 990))
m = next(x for x in mine(ali) if x["code"] == c["code"])
check("what a member already has keeps its words and price", (m["title"], m["about"], m["points"]) == ("Coffee mug", "With the club's logo.", 100))
check("two staff editing the same: the second is told", save(base, mug, old["rev"])["error"] == "changed")
now = adm(mug)
check("a partner can't be swapped into an existing reward", save({**base, "title": "Big mug", "partner_id": gp}, mug, now["rev"])["ok"] and adm(mug)["partner_id"] is None)
check("a stopped reward is gone, the code still works", save({**base, "is_active": False}, mug, adm(mug)["rev"])["ok"] and "Coffee mug" not in shelf(ali)
      and gia.rpc("reward_swap", target=mug, seen_rev=adm(mug)["rev"], pin=PIN, idem_key=key())["error"] == "gone" and admin.rpc("reward_code_look", code=c["code"])["claim"]["why_not"] is None)

# --- At the counter --------------------------------------------------------------------------------------------------------------
look = lambda p, code: p.rpc("reward_code_look", code=code)
use = lambda p, code: p.rpc("reward_code_use", code=code)
seen = look(admin, c["code"].lower()[:4] + "-" + c["code"][4:])["claim"]
check("staff see what it is and whose, typed with a dash and small letters", seen["title"] == "Coffee mug" and "Ali Registered" in seen["who"] and seen["state"] == "open", seen)
check("the scanned form works too", look(admin, "ACRW1." + c["code"])["claim"]["id"] == c["id"])
check("looking changes nothing", mine(ali)[0]["state"] == "open")
check("a wrong code is nothing", [look(admin, x)["error"] for x in ("ZZZZZZZZ", "", None, "ABC", "' or 1=1")] == ["not_found"] * 5)
with ThreadPoolExecutor(6) as pool:
    many = list(pool.map(lambda i: use([admin, admin2][i % 2], c["code"]), range(6)))
check("six taps by two staff: used once, the others hear when", sum(x["ok"] for x in many) == 1 and {x["error"] for x in many if not x["ok"]} == {"used"} and "Already used on" in next(x["message"] for x in many if not x["ok"]), many)
check("the member sees it as used", mine(ali)[-1]["state"] == "used" or [x["state"] for x in mine(ali) if x["id"] == c["id"]] == ["used"])
check("a used one stays used up: the points don't come back to the member by themselves", ali.rpc("reward_cancel", target=c["id"])["error"] == "staff_only")
give(dev, admin, 500, first[0])
mineA = swap(admin, "Umbrella")["claim"]
check("staff can't confirm or cancel their own, another admin can", use(admin, mineA["code"])["error"] == "own_reward" and look(admin, mineA["code"])["claim"]["why_not"] and use(admin2, mineA["code"])["ok"]
      and admin.rpc("reward_cancel", target=mineA["id"], reason="Give me back")["error"] == "own_reward")
give(admin, dev, 100, first[0])
check("a Super Admin may, so a club with one person at the top isn't stuck", use(dev, swap(dev, "Umbrella")["claim"]["code"])["ok"])

# --- A partner's offer ----------------------------------------------------------------------------------------------------------------
b1 = next(x for x in mine(bo) if x["title"] == "10% off a buffet")
check("the owner of the partner's company can confirm it, without the member's name", (g := look(gia, b1["code"]))["ok"] and g["claim"]["who"] is None and "Bo Registered" not in json.dumps(g) and use(gia, b1["code"])["ok"], g)
before_gia = bal(gia)
check("the partner gets no points for it", before_gia == bal(gia) and audit()["balanced"] is True and not [x for x in gia.get("point_ledger?select=kind") if x["kind"] not in ("admin_issue", "reward_spend")])
bm = next(x for x in mine(bo) if x["title"] == "Free bookmark")
check("the owner can't see or confirm anything else", look(gia, bm["code"])["error"] == "not_found" and use(gia, next(x for x in mine(bo) if x["title"] == "Coffee mug")["code"])["error"] == "not_found")
pc = gia.rpc("reward_claims_recent", find=None)["claims"]
check("the owner's list: what was used with them, no codes or names", [x["title"] for x in pc] == ["10% off a buffet"] and not {"code", "who"} & set(pc[0]), pc)
check("the menu knows who confirms what", [p.rpc("rewards_me")["counter"] for p in (admin, gia, bo)] == ["staff", "partner", None])
check("a partner without a login: the member taps Use now, once", bo.rpc("reward_use_now", target=bm["id"])["claim"]["state"] == "used" and bo.rpc("reward_use_now", target=bm["id"])["error"] == "used")
check("nobody else can do that for them", ali.rpc("reward_use_now", target=swap(bo, "Free bookmark")["claim"]["id"])["error"] == "not_found")
check("Use now never works for a club reward", bo.rpc("reward_use_now", target=next(x for x in mine(bo) if x["title"] == "Coffee mug")["id"])["error"] == "staff_only")

# --- Cancelling, with the points given back ----------------------------------------------------------------------------------------
um = swap(gia, "Umbrella")["claim"]
left = bal(gia)
with ThreadPoolExecutor(6) as pool:
    many = list(pool.map(lambda i: gia.rpc("reward_cancel", target=um["id"]), range(6)))
check("a member cancels their own club reward: the points come back once", sum(x["ok"] for x in many) == 1 and bal(gia) == left + 100 and {x["error"] for x in many if not x["ok"]} == {"cancelled"}, many)
check("and it can be swapped for again", shelf(gia)["Umbrella"]["mine_left"] == 1 and use(admin, um["code"])["error"] == "cancelled")
fb = next(x for x in mine(bo) if x["title"] == "Free bookmark" and x["state"] == "open")
check("a partner's offer isn't the member's to cancel", bo.rpc("reward_cancel", target=fb["id"])["error"] == "staff_only")
check("staff cancel it, and must say why", admin.rpc("reward_cancel", target=fb["id"], reason=" ")["error"] == "bad_reason")
left = bal(bo)
check("staff cancel: the points come back and the member reads why", admin.rpc("reward_cancel", target=fb["id"], reason="The shop has closed")["ok"] and bal(bo) == left + 20
      and next(x for x in mine(bo) if x["id"] == fb["id"])["note"] == "The shop has closed" and last(bo)["kind"] == "reward_return" and "The shop has closed" in last(bo)["note"])
left = bal(bo)
check("one marked as used by mistake can be cancelled by staff too, once", admin.rpc("reward_cancel", target=bm["id"], reason="Tapped by mistake")["ok"] and admin.rpc("reward_cancel", target=bm["id"], reason="Again")["error"] == "cancelled" and bal(bo) == left + 20)
check("another member can't cancel it, nor the partner", ali.rpc("reward_cancel", target=b1["id"], reason="Because")["error"] == "not_found" and gia.rpc("reward_cancel", target=b1["id"], reason="Because")["error"] == "not_found")
check("used and cancelled still add up", audit()["balanced"] is True, audit())

# --- Running out --------------------------------------------------------------------------------------------------------------------------
today = sql("-c", "select (now() at time zone 'Asia/Singapore')::date")
day = lambda n: sql("-c", f"select date '{today}' + {n}")
ev = save({**base, "title": "Dinner seat", "points": 5, "valid_days": 90, "last_day": day(3), "stock": 1})["id"]
seat = swap(ali, "Dinner seat")["claim"]
check("never usable after the reward's own last day", seat["use_by"] == day(3) and swap(gia, "Umbrella")["claim"]["use_by"] == day(30))
sql("-c", f"update public.reward_claims set use_by = date '{today}' where id = '{seat['id']}'")
check("on the last day it still works", look(admin, seat["code"])["claim"]["why_not"] is None and swap(bo, "Dinner seat")["error"] == "none_left")
sql("-c", f"update public.reward_claims set use_by = date '{day(-1)}' where id = '{seat['id']}'")
left = bal(ali)
check("a day later it has ended: not usable, not the member's to cancel", mine(ali)[0]["title"] != "x" and next(x for x in mine(ali) if x["id"] == seat["id"])["state"] == "ended"
      and use(admin, seat["code"])["error"] == "ended" and ali.rpc("reward_cancel", target=seat["id"])["error"] == "staff_only" and bal(ali) == left)
check("the seat is free for somebody else", swap(bo, "Dinner seat")["ok"])
check("staff may give the points back after all", admin.rpc("reward_cancel", target=seat["id"], reason="Was ill")["ok"] and bal(ali) == left + 5)
sql("-c", f"update public.rewards set last_day = date '{day(-1)}' where id = '{ev}'")
check("after its last day a reward is off the page and can't be swapped", "Dinner seat" not in shelf(gia) and gia.rpc("reward_swap", target=ev, seen_rev=adm(ev)["rev"], pin=PIN, idem_key=key())["error"] == "gone")

# --- Suspended, on hold, paused ----------------------------------------------------------------------------------------------------------
g1 = next(x for x in mine(gia) if x["title"] == "Umbrella" and x["state"] == "open")
b2 = swap(ali, "10% off a buffet")["claim"]
admin.rpc("set_member_status", target=gia.id, new_status="rejected")
check("a suspended member can't swap, see or cancel", [gia.rpc("rewards_list")["ok"], swap(gia, "Free bookmark")["ok"], gia.rpc("reward_cancel", target=g1["id"])["ok"], gia.rpc("rewards_me")["open"]] == [False, False, False, 0])
check("their code is refused at the counter", use(admin, g1["code"])["error"] == "member_blocked")
check("their company's offers are off the page, and can't be swapped", "10% off a buffet" not in shelf(bo) and bo.rpc("reward_swap", target=buffet, seen_rev=adm(buffet)["rev"], pin=PIN, idem_key=key())["error"] == "gone")
check("the owner can't confirm meanwhile", use(gia, b2["code"])["ok"] is False)
check("an offer somebody already has can still be used", ali.rpc("reward_use_now", target=b2["id"])["ok"])
admin.rpc("set_member_status", target=gia.id, new_status="approved")
check("approved again: everything is back", "10% off a buffet" in shelf(bo) and look(admin, g1["code"])["claim"]["why_not"] is None)
gia.rpc("company_show", target=cid, show=False)
check("a hidden company's offers are off too", "10% off a buffet" not in shelf(bo) and next(p for p in manage()["partners"] if p["id"] == gp)["on_view"] is False)
gia.rpc("company_show", target=cid, show=True)
admin.rpc("points_admin_freeze", target=gia.id, do_freeze=True, reason="Checking")
check("points on hold: no swap, no use, no cancel", swap(gia, "Free bookmark")["error"] == "not_allowed" and use(admin, g1["code"])["error"] == "member_blocked" and gia.rpc("reward_cancel", target=g1["id"])["ok"] is False)
admin.rpc("points_admin_freeze", target=gia.id, do_freeze=False, reason="Fine")
check("Pause all transfers can be switched (until 019 Supabase refused it)", dev.rpc("points_admin_set_settings", changes={"transfers_enabled": False}).get("ok") is True)
check("Pause all transfers stops swaps, but not using one", swap(bo, "Umbrella")["error"] == "transfers_off" and use(admin, g1["code"])["ok"])
dev.rpc("points_admin_set_settings", changes={"transfers_enabled": True})
check("a partner turned off: the offers are gone", partner({"name": "Old Bookshop", "is_active": False}, op)["ok"] and "Free bookmark" not in shelf(bo))
partner({"name": "Old Bookshop"}, op)

# --- The two switches ----------------------------------------------------------------------------------------------------------------------
kept = swap(bo, "Umbrella")["claim"]
kept2 = swap(ali, "Free bookmark")["claim"]
dev.set("club_rewards", False)
s = shelf(bo)
check("Club rewards off: only partner offers are left", s and all(x["partner"] for x in s.values()) and "rewards.use" not in bo.rpc("my_permissions"))
umb = next(x for x in manage()["rewards"] if x["title"] == "Umbrella")
check("off: no swap, for the Developer neither", [p.rpc("reward_swap", target=umb["id"], seen_rev=umb["rev"], pin=PIN, idem_key=key())["error"] for p in (ali, dev)] == ["not_open"] * 2)
check("off: a reward somebody has is still shown and works", bo.rpc("rewards_me")["open"] >= 1 and any(x["id"] == kept["id"] for x in mine(bo)) and use(admin, kept["code"])["ok"])
check("off: staff can still get rewards ready", save({**base, "title": "For later"})["ok"])
dev.set("partner_offers", False)
check("both off: nothing to swap, and what is there can be used", shelf(bo) == {} and ali.rpc("reward_use_now", target=kept2["id"])["ok"] and bo.rpc("reward_swap", target=books, seen_rev=adm(books)["rev"], pin=PIN, idem_key=key())["error"] == "not_open")
dev.set("club_rewards", True)
check("only partner offers off: no partner in the list", shelf(bo) and not any(x["partner"] for x in shelf(bo).values()))
dev.set("partner_offers", True)
check("both on again: all there", {"Umbrella", "For later", "Free bookmark"} <= set(shelf(bo)))

# --- Who may read and call what ---------------------------------------------------------------------------------------------------------------
for t in ("rewards", "partners", "reward_claims", "point_reasons"):
    codes = [http("GET", f"{REST}/{t}", token=p.token)[0] for p in (bo, dev)] + [http("GET", f"{REST}/{t}")[0], bo.post(t, {})[0], http("PATCH", f"{REST}/{t}?id=not.is.null", {}, bo.token)[0],
             http("DELETE", f"{REST}/{t}?id=not.is.null", token=bo.token)[0]]
    check(f"nobody reads or writes the table {t} directly", all(x in (400, 401, 403) for x in codes), codes)
calls = {"rewards_list": {}, "rewards_me": {}, "reward_swap": {"target": mug, "seen_rev": 1, "pin": PIN, "idem_key": key()}, "reward_use_now": {"target": c["id"]}, "reward_code_look": {"code": c["code"]},
         "reward_code_use": {"code": c["code"]}, "reward_cancel": {"target": c["id"], "reason": "abc"}, "reward_claims_recent": {"find": None}, "rewards_manage": {}, "partner_save": {"target": None, "content": {}},
         "reward_save": {"target": None, "seen_rev": 1, "content": {}}, "point_reasons_list": {}, "point_reason_save": {"target": None, "reason_label": "x", "usual_points": 1, "turn_on": True}}
codes = {f: http("POST", f"{REST}/rpc/{f}", a)[0] for f, a in calls.items()}
check("a visitor can call none of the functions", all(x in (401, 403, 404) for x in codes.values()), codes)
helpers = ["_pt_reason", "_rw_log", "_rw_today", "_rw_partner_ok", "_rw_taken", "_rw_new_code", "_rw_code", "_rw_view", "_rw_counter", "_rw_is_mine", "_rw_use", "_rw_why_not", "_rw_int", "_perm_lock"]
open_to = sql("-c", "select coalesce(string_agg(p.proname, ' '), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like any (array['\\_rw%', '\\_pt\\_reason', '\\_pt\\_bad%', '\\_perm\\_lock%']) and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))")
check("a member can call none of the helpers", open_to == "", open_to)
s_, signed = http("POST", AUTH + "/signup", {"email": "new@demo.test", "password": PW, "data": {"name": "New Person", "phone": "+65 8111 1111", "nationality": "SG", "consent": True}})
check("somebody who isn't approved yet gets nothing", http("POST", REST + "/rpc/rewards_list", {}, signed["access_token"])[1]["ok"] is False)
found = lambda t: admin.rpc("reward_claims_recent", find=t)["claims"]
no = sql("-c", f"select member_no from public.profiles where id = '{ali.id}'")
check("staff find swaps by name, Card ID, code and title", {x["who"].split(" (")[0] for x in found("ali reg")} == {"Ali Registered"} and len(found(no)) == len(found("Ali")) and [x["id"] for x in found(c["code"])] == [c["id"]] and found("no such thing") == []
      and all("bookmark" in x["title"] for x in found("BOOKMARK")))
check("the log says who changed prices", int(sql("-c", "select count(*) from public.point_admin_log where action = 'reward' and admin_email = 'admin@demo.test'")) > 5)
sql("-c", "update public.point_settings set actions_per_minute = 5")
time.sleep(0.1)
tries = [look(admin, "ABCDEFG" + ch)["error"] for ch in "ABCDEFGH"]
check("codes can't be guessed quickly", tries[-1] == "too_fast", tries)
sql("-c", "update public.point_settings set actions_per_minute = 600")

# --- Accounts that go, and running files again ------------------------------------------------------------------------------------------------------
snapshot = lambda: json.dumps([mine(ali), mine(bo), manage()["partners"], admin.rpc("point_reasons_list")], sort_keys=True)
kept = snapshot()
dev.set("club_rewards", False)
step(STEP, dev, "rewards_list")
check("running 019 again keeps swaps, partners, reasons and the switch", snapshot() == kept and [f["on"] for f in dev.rpc("features_list")["features"] if f["key"] == "club_rewards"] == [False])
dev.set("club_rewards", True)
step("supabase/migrations/018_member_companies.sql", dev, "companies_list")
check("known trap: 018 run again takes both from members", not {"rewards.use", "partner_offers.use"} & set(bo.rpc("my_permissions")))
out = step(STEP, dev, "rewards_list")
check("and 019 run again mends it", "AGAIN" not in out and {"rewards.use", "partner_offers.use", "companies.use", "points.send"} <= set(bo.rpc("my_permissions")))
step("supabase/migrations/017_feature_switches.sql", dev, "features_list")
check("running 017 again does no harm", len(dev.rpc("features_list")["features"]) == 6 and "Umbrella" in shelf(bo))
total = audit()
sql("-1", "-f", UNDO)
time.sleep(1)
check("the way back: functions, switches and permissions are gone", all(http("POST", f"{REST}/rpc/{f}", a, dev.token)[0] == 404 for f, a in calls.items())
      and all(set(p.rpc("my_permissions")) == set(before[p.id]) for p in everyone) and len(dev.rpc("features_list")["features"]) == 4)
check("the way back: any typed reason works again, by QR as well", give(dev, bo, 5, "typed after the way back")["ok"] and admin.rpc("points_topup_pay", code=req(bo, 5), pin=PIN, idem_key=key())["ok"])
check("the way back: used points still add up, and the tables stay closed", audit()["balanced"] is True and audit()["used_up"] == total["used_up"] and http("GET", REST + "/reward_claims", token=dev.token)[0] in (401, 403))
sql("-1", "-f", UNDO)
out = step(STEP, dev, "rewards_list")
check("019 after it (and after a second way back) brings everything back", "AGAIN" not in out and snapshot() == kept)
bo_points = bal(bo)
give(dev, bo, -bo_points, "Closing the account")
sql("-c", f"delete from auth.users where id = '{bo.id}'")
check("a removed member: the points still add up, and staff see 'Deleted account' without a name", audit()["balanced"] is True and any(x["who"] == "Deleted account" for x in found("")) and "Bo Registered" not in json.dumps(found("")))
give(dev, gia, -bal(gia), "Closing the account")
sql("-c", f"delete from auth.users where id = '{gia.id}'")
check("a partner whose member account goes is off, not turned into an outside partner", "10% off a buffet" not in shelf(ali) and next(p for p in manage()["partners"] if p["id"] == gp)["on_view"] is False)
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
