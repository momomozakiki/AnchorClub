"""Every switch in both positions, run by run_feature_tests.sh on a throwaway local project. Everything a person does goes
over HTTP, to the same login and API programs Supabase uses. Standard library only."""
import json, subprocess, sys, time, urllib.error, urllib.request, uuid

AUTH, REST = "http://127.0.0.1:59993", "http://127.0.0.1:53003"
PW, PIN = "Test-pass-1234", "482916"
STEP = "supabase/migrations/017_feature_switches.sql"
failed = passed = 0


def check(name, ok, detail=""):
    global failed, passed
    failed += not ok
    passed += bool(ok)
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"  -> {detail}"))


def http(method, url, body=None, token=None, prefer="return=representation"):
    req = urllib.request.Request(url, method=method, data=None if body is None else json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json", "Prefer": prefer})
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            text = r.read().decode()
            return r.status, json.loads(text) if text else None
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode() or "null")


def sql(*args):
    r = subprocess.run(["psql", "-h", "127.0.0.1", "-p", "55433", "-U", "postgres", "-d", "postgres", "-qXAt", "-v", "ON_ERROR_STOP=1", *args],
                       capture_output=True, text=True)
    if r.returncode:
        raise SystemExit("SQL failed: " + r.stderr)
    return r.stdout.strip()


def step(file):
    """Runs a file as the SQL Editor does, then waits until the API program has read the database again."""
    out = sql("-1", "-f", file)
    for _ in range(50):
        time.sleep(0.2)
        if (dev.rpc("features_list") or {}).get("ok"):
            break
    return out


class Person:
    def __init__(self, email, name, flags=""):
        s, r = http("POST", AUTH + "/signup", {"email": email, "password": PW,
                                               "data": {"name": name, "phone": "+65 8111 1111", "nationality": "SG", "consent": True}})
        self.id, self.token = r["user"]["id"], r["access_token"]
        sql("-c", f"update public.profiles set status = 'approved' where id = '{self.id}'")
        for f in flags.split():
            sql("-c", f"update public.profiles set {f} = true where id = '{self.id}'")

    def rpc(self, fn, **params):
        return http("POST", f"{REST}/rpc/{fn}", params, self.token)[1]

    def get(self, path):
        return http("GET", f"{REST}/{path}", token=self.token)[1]

    def post(self, path, body):
        return http("POST", f"{REST}/{path}", body, self.token)

    def set(self, key, on, reason="Testing the switch"):
        return self.rpc("feature_set", feature_key=key, turn_on=on, reason=reason)


key = lambda: str(uuid.uuid4())
dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
boss = Person("boss@demo.test", "Boss Two", "is_admin is_super_admin")
admin = Person("admin@demo.test", "Admin Three", "is_admin")
ali, bo = Person("ali@demo.test", "Ali Four"), Person("bo@demo.test", "Bo Five")
everyone = [dev, boss, admin, ali, bo]
for p in (dev, admin, ali, bo):
    assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
before = {p.id: p.rpc("my_permissions") for p in everyone}
assert admin.post("news_posts", {"title": "Hello", "body": "First post"})[0] == 201
code = {"code": "TEN", "description": "Ten off", "discount_type": "percentage", "discount_value": 10}
status, made = admin.post("promo_codes", code)
assert status == 201, made
promo = made[0]["id"]

# --- The step itself -----------------------------------------------------------------------------------------------
out = step(STEP)
check("the check at the end says OK for every line", out.count("OK") == 6 and "AGAIN" not in out, out)
check("nobody loses anything when 017 is run",
      all(set(p.rpc("my_permissions")) >= set(before[p.id]) for p in everyone))
check("only the Developer and Super Admins get the switches",
      [("features.manage" in p.rpc("my_permissions")) for p in everyone] == [True, True, False, False, False])
listed = dev.rpc("features_list")
check("three switches, all on", [(f["key"], f["on"]) for f in listed["features"]] ==
      [("news", True), ("offers", True), ("points_between_members", True)], listed)

# --- Who may turn a switch ------------------------------------------------------------------------------------------
for who, p in (("an admin", admin), ("a member", ali)):
    check(f"{who} can't see or turn the switches", p.rpc("features_list")["ok"] is False and p.set("news", False)["ok"] is False)
    check(f"{who} can't read or write the table itself", http("GET", REST + "/features", token=p.token)[0] in (401, 403)
          and http("PATCH", REST + "/features?key=eq.news", {"is_on": False}, p.token)[0] in (401, 403))
check("a visitor can't either", http("POST", REST + "/rpc/features_list", {})[0] in (401, 403, 404)
      and http("GET", REST + "/features")[0] in (401, 403))
check("no reason, no change", dev.set("news", False, " ")["error"] == "bad_reason")
check("an unknown feature is refused", dev.set("nothing", False)["error"] == "not_found")
check("the Developer can take the switches away from Super Admins", dev.rpc("permissions_save", changes=[
    {"role": "super_admin", "key": "features.manage", "on": False}], reason="Only me")["ok"] and boss.set("news", False)["ok"] is False)
check("and give them to admins", dev.rpc("permissions_save", changes=[{"role": "super_admin", "key": "features.manage", "on": True},
      {"role": "admin", "key": "features.manage", "on": True}], reason="Admins too")["ok"] and admin.rpc("features_list")["ok"])
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "features.manage", "on": False}], reason="Back again")

# --- News -----------------------------------------------------------------------------------------------------------
check("News on: a member reads it", len(ali.get("news_posts")) == 1)
check("a Super Admin turns News off", boss.set("news", False)["changed"] is True)
check("News off: gone for a member", ali.get("news_posts") == [] and "news.read" not in ali.rpc("my_permissions"))
check("News off: the app's answer (points_my) leaves it out", "news.read" not in ali.rpc("points_my")["permissions"])
check("News off: staff can still write a post", admin.post("news_posts", {"title": "Ready", "body": "For later"})[0] == 201)
check("News off: a member can't write one", ali.post("news_posts", {"title": "x", "body": "y"})[0] in (401, 403))
check("News on again: both posts are there", boss.set("news", True)["ok"] and len(ali.get("news_posts")) == 2)

# --- My offers -----------------------------------------------------------------------------------------------------
check("Offers on: a member sees and redeems", len(ali.get("promo_codes")) == 1
      and ali.post("promo_redemptions", {"user_id": ali.id, "promo_id": promo})[0] == 201)
dev.set("offers", False)
check("Offers off: no codes for a member", bo.get("promo_codes") == [])
check("Offers off: redeeming is refused, even with the code's ID",
      bo.post("promo_redemptions", {"user_id": bo.id, "promo_id": promo})[0] in (401, 403))
check("Offers off: refused for the Developer too", dev.post("promo_redemptions", {"user_id": dev.id, "promo_id": promo})[0] in (401, 403))
check("Offers off: staff can prepare codes", admin.post("promo_codes", {**code, "code": "LATER"})[0] == 201)
check("Offers off: what was redeemed is kept", len(ali.get("promo_redemptions")) == 1)
dev.set("offers", True)
check("Offers on again", len(bo.get("promo_codes")) == 2 and bo.post("promo_redemptions", {"user_id": bo.id, "promo_id": promo})[0] == 201)

# --- Points between members ------------------------------------------------------------------------------------------
gift = lambda p, n: p.rpc("points_create_gift", amount=n, note=None, for_member_no=None, pin=PIN, idem_key=key())
ask = lambda p, n: p.rpc("points_create_request", amount=n, note=None, idem_key=key())
pay = lambda p, qr: p.rpc("points_pay", code=qr, pin=PIN, idem_key=key())
top_up = lambda p, qr: p.rpc("points_topup_pay", code=qr, pin=PIN, idem_key=key())
check("a top-up to start with", top_up(dev, ask(ali, 1000)["qr"])["ok"])
check("Points on: Ali pays Bo", pay(ali, ask(bo, 50)["qr"])["ok"])
early, held, asked = gift(ali, 100), gift(ali, 200), ask(bo, 60)
dev.set("points_between_members", False, "Until the lawyer answers")
check("Points off: no new Send code", gift(ali, 10)["ok"] is False)
check("Points off: a member can't pay another member's code", pay(ali, asked["qr"])["ok"] is False)
check("Points off: the app is told before the PIN", ali.rpc("points_preview", code=asked["qr"])["can_send"] is False)
check("Points off: not for the Developer either", gift(dev, 1)["ok"] is False)
check("Points off: a Send code made before can be collected", bo.rpc("points_claim", code=early["qr"], idem_key=key())["ok"])
check("Points off: or cancelled, and the points come back", ali.rpc("points_cancel", code_id=held["code_id"])["refunded"] == 200)
check("Points off: top-ups by QR go on", top_up(dev, ask(bo, 500)["qr"])["ok"])
check("Points off: balances stay", (ali.rpc("points_my")["balance"], bo.rpc("points_my")["balance"]) == (850, 650))
check("Points on again", dev.set("points_between_members", True)["ok"] and pay(ali, asked["qr"])["ok"])
check("all points add up", dev.rpc("points_admin_audit")["balanced"] is True)

# --- The record, and running files again ------------------------------------------------------------------------------
last = next(f for f in dev.rpc("features_list")["features"] if f["key"] == "points_between_members")
check("the list shows who, when and why", last["changed_by"] == "dev@demo.test" and last["changed_at"] and last["reason"] == "Testing the switch", last)
log = dev.get("permission_changes?role=eq.feature&select=perm,new_value")
check("each change is in the log once", len(log) == 6, log)
check("turning on what is on changes and logs nothing", dev.set("news", True)["changed"] is False
      and len(dev.get("permission_changes?role=eq.feature")) == 6)
dev.set("offers", False)
step(STEP)
check("running 017 again keeps a switch that is off", bo.get("promo_codes") == [])
step("supabase/migrations/015_elements_as_tier.sql")
leak = len(bo.get("promo_codes"))
check("known trap: 015 run again puts its old rule back, and 017 run again mends it",
      leak > 0 and "AGAIN" not in step(STEP) and bo.get("promo_codes") == [], leak)
sql("-1", "-f", "supabase/undo/017_feature_switches.sql")
time.sleep(1)
check("the way back: every feature is on, and everybody has what they had before",
      all(set(p.rpc("my_permissions")) == set(before[p.id]) for p in everyone) and len(bo.get("promo_codes")) == 2 and len(bo.get("news_posts")) == 2)
check("the way back: the switches are gone", http("POST", REST + "/rpc/features_list", {}, dev.token)[0] == 404)
check("017 can be run after it", "AGAIN" not in step(STEP) and len(dev.rpc("features_list")["features"]) == 3)
own = lambda text: text.split("-- Make the Supabase API see")[0].strip()
check("schema.sql, for a new project, holds the same step",
      own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())

print(f"{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
