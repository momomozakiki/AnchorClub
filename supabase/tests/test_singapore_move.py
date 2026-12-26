"""The Singapore move from end to end, run by run_singapore_move_tests.sh between two throwaway local projects.
Everything a member does goes over HTTP, to the same login and API programs Supabase uses. Standard library only."""
import base64, hashlib, hmac, http.server, json, os, re, subprocess, sys, tempfile, threading, time, urllib.error, urllib.request, uuid

KEY = os.environ["JWT_KEY"].encode()
STEPS = "supabase/singapore/"
PW, PIN = "Old-pass-1234", "482916"
AUTH = REST = PORT = ""
failed = 0


def use(name):
    """Which project the helpers below talk to."""
    global AUTH, REST, PORT
    n = 1 if name == "old" else 2
    AUTH, REST, PORT = f"http://127.0.0.1:5999{n}", f"http://127.0.0.1:5300{n}", f"5543{n}"


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"  -> {detail}"))


def jwt(role):
    b64 = lambda x: base64.urlsafe_b64encode(x).rstrip(b"=")
    body = b64(b'{"alg":"HS256","typ":"JWT"}') + b"." + b64(json.dumps({"role": role, "exp": int(time.time()) + 3600}).encode())
    return (body + b"." + b64(hmac.new(KEY, body, hashlib.sha256).digest())).decode()


def call(method, url, body=None, token=None):
    req = urllib.request.Request(url, method=method, data=None if body is None else json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json", "Prefer": "return=minimal"})
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            text = r.read().decode()
            return r.status, json.loads(text) if text else None
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode() or "null")


def sql(*args):
    r = subprocess.run(["psql", "-h", "127.0.0.1", "-p", PORT, "-U", "postgres", "-d", "postgres", "-qXAt", "-v", "ON_ERROR_STOP=1", *args],
                       capture_output=True, text=True)
    return r.returncode, r.stdout.strip(), r.stderr


def one(query):
    return sql("-c", query)[1]


def step(file, *changes):
    """Runs one step's file, all in one go as the SQL Editor does, with small changes for these local projects."""
    text = open(STEPS + file, encoding="utf-8").read()
    for a, b in changes:
        assert a in text, a
        text = text.replace(a, b)
    with tempfile.NamedTemporaryFile("w", suffix=".sql", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        return sql("-1", "-f", f.name)


def sign_up(email, name, consent=True):
    data = {"name": name, "phone": "+65 8111 1111", "nationality": "SG", "consent": consent}
    return call("POST", AUTH + "/signup", {"email": email, "password": PW, "data": data})


def log_in(email, pw=PW):
    s, r = call("POST", AUTH + "/token?grant_type=password", {"email": email, "password": pw})
    return r.get("access_token") if s == 200 else None


def rpc(token, fn, **args):
    return call("POST", f"{REST}/rpc/{fn}", args, token)


def get(token, path):
    return call("GET", f"{REST}/{path}", token=token)


def top_up(giver, member, amount):
    s, r = rpc(member, "points_create_request", amount=amount, note="Test", idem_key=str(uuid.uuid4()))
    return rpc(giver, "points_topup_pay", code=r["qr"], pin=PIN, idem_key=str(uuid.uuid4()))[1].get("ok") is True


def differences(a, b):
    a, b = a.splitlines(), b.splitlines()
    return [f"{x} / {y}" for x, y in zip(a, b) if x != y] if len(a) == len(b) == 25 else [a, b]


class Gate(http.server.BaseHTTPRequestHandler):
    """Stands in for the old project's public address: only its API, and only with the publishable key."""
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        ok = self.path.startswith("/rest/v1/") and self.headers.get("apikey", "").startswith("sb_publishable_")
        s, r = call("POST", "http://127.0.0.1:53001" + self.path[len("/rest/v1"):], body) if ok else (401, None)
        out = json.dumps(r).encode()
        self.send_response(s)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *a):
        pass


threading.Thread(target=http.server.ThreadingHTTPServer(("0.0.0.0", 55999), Gate).serve_forever, daemon=True).start()
OLD_ADDRESS = ("https://eeqctpkymuyeldxgiedi.supabase.co", f"http://{os.environ['GATEWAY']}:55999")
ONLY_016 = ["99 steps|015| / 99 steps|016|"]
UNPROTECTED = ["23 new tables protected|yes| / 23 new tables protected|no|"]
COPIED = "Copied 4 logins, 4 members (2 admins) and 500 points."

# ---- The old project: members, points and history, made the way the website and app make them.
use("old")
for mail, name in (("dev@test.local", "Dev Owner"), ("second@test.local", "Second Admin"), ("gone@test.local", "Gone Again"),
                   ("friend@test.local", "Friend 朋友"), ("waiting@test.local", "Waiting Pat")):
    sign_up(mail, name)
sql("-c", "update public.profiles set status = 'approved', is_admin = true where email in ('dev@test.local', 'second@test.local')",
    "-c", "update public.profiles set is_super_admin = true where is_admin",
    "-c", "update public.profiles set is_developer = true where email = 'dev@test.local'",
    "-c", "select set_config('anchorclub.renumber', 'on', false); update public.profiles set member_no = 0 where is_developer; "
          "update public.profiles set member_no = 1 where email = 'second@test.local'",
    "-c", "delete from auth.users where email = 'gone@test.local'",
    "-c", "insert into public.promo_codes (code, description, discount_type, discount_value, is_active, elements) "
          "values ('OLDCODE', 'Made by hand', 'fixed', 12.50, false, '{water,wood}')")
dev = log_in("dev@test.local")
ids = {m["email"]: m["id"] for m in get(dev, "profiles?select=*")[1]}
friend = ids["friend@test.local"]
rpc(dev, "set_member_status", target=friend, new_status="approved")
rpc(dev, "set_member_type", target=friend, new_type="wood")
call("POST", REST + "/news_posts", {"title": "Hello", "body": "Two\nlines, 'quotes' and \\ 新闻", "pinned": True}, dev)
call("PATCH", REST + "/site_settings?id=eq.true", {"whatsapp_number": "6581111111"}, dev)
t = log_in("friend@test.local")
rpc(dev, "points_set_pin", password=PW, new_pin=PIN)
rpc(t, "points_set_pin", password=PW, new_pin="135790")
check("(old project) a member has 500 points", top_up(dev, t, 500) and get(t, "point_accounts?select=balance")[1] == [{"balance": 500}])
# As on the live project: the helper, and one function without its comments and with other spacing.
step("9_protect_new_tables.sql")
plain = re.sub(r"--[^\n]*", "  ", one("select pg_get_functiondef('public.points_topup_pay(text,text,uuid)'::regprocedure)"))
check("(old project) a function without its comments", sql("-c", plain)[0] == 0)
old_rows = step("6_compare_both.sql")[1]

# ---- The new project, as step 1 leaves it.
use("new")
code, out, err = step("2_check_structure.sql")
check("step 2 says OK on every row", code == 0 and out.count("|OK") == 10, out + err)
code, fingerprint, err = step("3_prepare_new.sql", OLD_ADDRESS)
check("step 3 shows only a fingerprint", code == 0 and re.fullmatch(r"[0-9a-f]{64}", fingerprint) is not None, fingerprint + err)
key = one("select value from singapore_move.key")
code, _, err = step("5_copy_new.sql")
check("the copy stops when the old project isn't open", code != 0 and "answered 404" in err and one("select count(*) from auth.users") == "0", err)

# ---- Way A: the temporary function on the old project.
use("old")
read = lambda k, token=None: rpc(token, "singapore_move_read", key=k)
check("step 4 without the fingerprint does nothing", step("4_open_old.sql")[0] != 0)
code, _, err = step("4_open_old.sql", ("PASTE-THE-FINGERPRINT-FROM-STEP-3", fingerprint))
check("step 4 opens the old project", code == 0, err)
time.sleep(1.5)
check("without the key nobody gets anything", all(read(k)[0] >= 400 for k in ("", fingerprint, "0" * 64, None)))
check("logged-in people can't call it either", read(key, dev)[0] >= 400 and read(key, t)[0] >= 400)
s, r = read(key)
check("the key gives everything", s == 200 and len(r["users"]) == 4 and "encrypted_password" in r["users"][0], s)
check("step 6 shows no change on the old project", step("6_compare_both.sql")[1] == old_rows)

use("new")
state = ("select (select count(*) from auth.users), (select count(*) from public.promo_codes), (select count(*) from pg_trigger "
         "where tgenabled <> 'O'), md5(pg_get_functiondef('public.handle_new_user()'::regprocedure))")
before = one(state)
sql("-c", "alter table public.member_changes add constraint broken check (field <> 'type')")
code, _, err = step("5_copy_new.sql")
check("a copy that breaks halfway leaves the new project as it was", code != 0 and "broken" in err and one(state) == before, err)
sql("-c", "alter table public.member_changes drop constraint broken")
code, out, err = step("5_copy_new.sql")
check("the copy works", code == 0 and out == COPIED, out + err)
diff = differences(old_rows, step("6_compare_both.sql")[1])
check("step 6: every line is the same, except the helper and 015 or 016", diff == UNPROTECTED + ONLY_016, diff)
code, out, err = step("9_protect_new_tables.sql")
check("step 9 turns the helper on, and can run twice", out == "ensure_rls|t" and step("9_protect_new_tables.sql")[1] == "ensure_rls|t", out + err)
rows_on = lambda t: one(f"select relrowsecurity from pg_class where oid = '{t}'::regclass")
sql("-c", "create table public.later (x int); create table public.later_as as select 1 x; create schema other; create table other.elsewhere (x int)")
check("a new table gets row rules by itself, only in public", [rows_on(x) for x in ("public.later", "public.later_as", "other.elsewhere")] == ["t", "t", "f"])
check("the helper can't be called over the API", rpc(None, "rls_auto_enable")[0] >= 400)
sql("-c", "drop table public.later, public.later_as; drop schema other cascade")
diff = differences(old_rows, step("6_compare_both.sql")[1])
check("step 6 after step 9: only 015 and 016 differ", diff == ONLY_016, diff)
check("step 2 still says OK on every row", step("2_check_structure.sql")[1].count("|OK") == 10)
check("the promo codes are the old project's own",
      one("select string_agg(code || ' ' || is_active, ', ') from public.promo_codes") == "OLDCODE false", one("select code, is_active from public.promo_codes"))
check("our triggers and the sign-up step are back", one(state).split("|")[2:] == before.split("|")[2:])

# ---- Everyone, on the new project.
dev, t = log_in("dev@test.local"), log_in("friend@test.local")
check("old passwords work, a wrong one doesn't", bool(dev and t) and not log_in("friend@test.local", "Wrong-pass-1"))
check("a member who waits for approval still waits", get(log_in("waiting@test.local"), "profiles?select=status")[1] == [{"status": "pending"}])
s, r = get(t, "profiles?select=*")
check("a member sees only themselves, with the same ID and card number",
      len(r) == 1 and (r[0]["id"], r[0]["member_no"], r[0]["name"]) == (friend, 4, "Friend 朋友"), r)
check("the Developer sees all four", len(get(dev, "profiles?select=*")[1]) == 4)
check("points came along", get(t, "point_accounts?select=balance")[1] == [{"balance": 500}])
check("the old points PIN works for a new top-up", top_up(dev, t, 250) and get(t, "point_accounts?select=balance")[1] == [{"balance": 750}])
s, r = rpc(dev, "points_admin_audit")
check("the points check adds up", s == 200 and r["balanced"] and r["issued"] == 750 and not r["mismatched_members"], r)
check("the news came along", len(get(t, "news_posts?select=*")[1]) == 1)
s, r = sign_up("fresh@test.local", "Fresh Friend")
check("a new sign-up works and gets the next card number",
      s == 200 and one("select member_no || ' ' || status::text from public.profiles where email = 'fresh@test.local'") == "6 pending", r)
check("without consent a sign-up is refused", sign_up("no@test.local", "No Consent", consent=False)[0] >= 400)
check("a second sign-up with a copied email is refused", sign_up("friend@test.local", "Copycat")[0] >= 400)
fresh = one("select id from public.profiles where email = 'fresh@test.local'")
check("approving works", rpc(dev, "set_member_status", target=fresh, new_status="approved")[0] < 300)
promo = {"code": "SG10", "description": "Test", "discount_type": "percentage", "discount_value": 10, "elements": ["wood"]}
check("adding a promo code works", call("POST", REST + "/promo_codes", promo, dev)[0] == 201)
s, promos = get(t, "promo_codes?select=*")
check("the member sees and uses it", [p["code"] for p in promos] == ["SG10"]
      and call("POST", REST + "/promo_redemptions", {"user_id": friend, "promo_id": promos[0]["id"]}, t)[0] == 201, promos)
check("the member can't add one", call("POST", REST + "/promo_codes", {**promo, "code": "HACK"}, t)[0] >= 400)
check("the member can't make themselves admin", call("PATCH", f"{REST}/profiles?id=eq.{friend}", {"is_admin": True}, t)[0] >= 400)
for table in ("profiles", "promo_codes", "point_accounts", "member_changes", "point_pins"):
    check(f"a visitor who isn't logged in can't read {table}", get(None, f"{table}?select=*")[0] in (401, 403))
check("the WhatsApp number can be read before login", get(None, "site_settings?select=whatsapp_number")[1] == [{"whatsapp_number": "6581111111"}])
s, r = rpc(t, "set_card_design", new_design="open_sky")
check("step 016 works from the phone app", s == 200 and r.get("ok"), r)
check("nobody can reach the copy tools over the API", all(rpc(x, f)[0] >= 400 for x in (None, dev) for f in ("copy_with_key", "load")))

# ---- The password reset, with the rights the Edge Function has (its own code isn't run here).
svc = jwt("service_role")
row = f"{REST}/profiles?id=eq.{friend}"
check("reset: the function finds the member", len(call("GET", row + "&select=id,email,is_admin,status", token=svc)[1]) == 1)
check("reset: it checks the admin's permission", rpc(svc, "member_has_perm", member=ids["dev@test.local"], k="members.reset_password")[1] is True)
steps = [call("PATCH", row, {"must_change_password": True}, svc)[0], call("PUT", f"{AUTH}/admin/users/{friend}", {"password": "Temp-pass-99"}, svc)[0],
         rpc(svc, "record_password_reset", target=friend)[0], rpc(svc, "end_member_sessions", target=friend)[0],
         call("POST", REST + "/member_changes", {"changed_by": ids["dev@test.local"], "changed_by_email": "dev@test.local", "member_id": friend,
              "member_email": "friend@test.local", "field": "password", "new_value": "reset"}, svc)[0]]
check("reset: every step works", all(s < 300 for s in steps), steps)
check("reset: only the temporary password works now", not log_in("friend@test.local") and bool(log_in("friend@test.local", "Temp-pass-99")))
check("the secret key can't make anyone admin", call("PATCH", row, {"is_admin": True}, svc)[0] >= 400)

# ---- A second copy, closing the old project, and way B.
code, _, err = step("5_copy_new.sql")
check("a new copy refuses while somebody exists only in the new project", code != 0 and "1 account(s) exist only" in err, err)
sql("-c", "delete from auth.users where email = 'fresh@test.local'")
use("old")
check("step 7 closes the old project", step("7_close_old.sql")[1] == "t")
time.sleep(1.5)
check("the key is worth nothing after that", read(key)[0] == 404)
check("the old project is exactly as before", step("6_compare_both.sql")[1] == old_rows)
use("new")
code, _, err = step("3_prepare_new.sql", OLD_ADDRESS, ("postgres\\.eeqctpkymuyeldxgiedi:", "postgres:"), ("sslmode=require", "sslmode=prefer"))
check("step 3 can run again", code == 0, err)
way_b = lambda pw: sql("-c", f"select singapore_move.copy_with_password('postgresql://postgres:{pw}@ac_old_db:5432/postgres')")
code, out, err = way_b("Wrong-Secret")
check("way B: a wrong password copies nothing and isn't repeated", out.startswith("NOT COPIED") and "Wrong-Secret" not in out + err, out + err)
code, out, err = way_b("localtest")
check("way B copies the same, over an earlier copy", out == COPIED, out + err)
diff = differences(old_rows, step("6_compare_both.sql")[1])
check("way B: step 6 matches too", diff == ONLY_016, diff)
check("way B: old passwords work again", bool(log_in("friend@test.local")))
logs = subprocess.run(["docker", "logs", "ac_new_db"], capture_output=True, text=True)
check("way B: the password isn't in the database's log", not re.search("Wrong-Secret|:localtest@", logs.stdout + logs.stderr))
check("step 8 removes the tools", step("8_tidy_new.sql")[1] == "t" and one("select count(*) from pg_extension where extname in ('http', 'dblink')") == "0")
check("everything still says OK", step("2_check_structure.sql")[1].count("|OK") == 10)
print(f"{failed} failed")
sys.exit(1 if failed else 0)
