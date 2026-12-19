"""Attack and flow tests for supabase/migrations/009_points_transfers.sql
(with 013: the admin who adds points is the Super Admin).

Runs against a LOCAL Postgres test database only (see run_points_tests.sh),
never the live Supabase project. Each call runs as the "authenticated" role
with auth.uid() set, the same way Supabase's API runs a member's request,
and commits on its own like one API request.
"""

import json
import os
import secrets
import sys
import threading
import uuid

import psycopg

DSN = os.environ.get("POINTS_TEST_DSN", "dbname=actest")
PASSED = []
FAILED = []


def check(name, cond, detail=""):
    (PASSED if cond else FAILED).append(name)
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else f"  -> {detail}"))


def owner():
    return psycopg.connect(DSN, autocommit=True)


def make_member(o, email, name, password="Secret-pass-1", approved=True, admin=False):
    meta = json.dumps({"name": name, "phone": "+6512345678", "consent": True})
    uid = o.execute(
        "insert into auth.users (email, encrypted_password, raw_user_meta_data) "
        "values (%s, extensions.crypt(%s, extensions.gen_salt('bf', 4)), %s::jsonb) returning id",
        (email, password, meta),
    ).fetchone()[0]
    if approved:
        o.execute("update public.profiles set status = 'approved' where id = %s", (uid,))
    if admin:
        o.execute("update public.profiles set is_admin = true where id = %s", (uid,))
    return str(uid)


class Member:
    def __init__(self, uid):
        self.uid = uid
        self.c = psycopg.connect(DSN, autocommit=True)
        self.c.execute("set role authenticated")
        self.c.execute("select set_config('request.jwt.claim.sub', %s, false)", (uid,))

    def rpc(self, fn, *args):
        ph = ", ".join(["%s"] * len(args))
        return self.c.execute(f"select public.{fn}({ph})", args).fetchone()[0]

    def sql(self, q, *args):
        return self.c.execute(q, args)


def balance(o, uid):
    return o.execute("select balance from public.point_accounts where member_id = %s", (uid,)).fetchone()[0]


def k():
    return str(uuid.uuid4())


def expect_error(fn):
    try:
        fn()
        return None
    except psycopg.Error as e:
        return str(e).splitlines()[0]


def main():
    o = owner()
    admin_id = make_member(o, "admin@test.local", "Admin One", admin=True)
    admin2_id = make_member(o, "admin2@test.local", "Admin Two", admin=True)
    a_id = make_member(o, "alice@test.local", "Alice")
    b_id = make_member(o, "bob@test.local", "Bob")
    c_id = make_member(o, "carol@test.local", "Carol")
    d_id = make_member(o, "dave@test.local", "Dave")
    p_id = make_member(o, "pending@test.local", "Pending Pat", approved=False)
    adm, adm2, A, B, C, D, P = (Member(x) for x in (admin_id, admin2_id, a_id, b_id, c_id, d_id, p_id))
    PIN = "482916"
    # From 013 only the Super Admin creates points (admins top up from stock, see
    # test_topups.py). Admin One is the Super Admin here, set the way the owner does
    # it in the SQL Editor, and needs a PIN for every top-up.
    o.execute("update public.profiles set is_super_admin = true where id = %s", (admin_id,))
    adm.rpc("points_set_pin", "Secret-pass-1", PIN)
    # Tests make many calls a minute; the rate limit has its own test below.
    adm.rpc("points_admin_set_settings", json.dumps({"actions_per_minute": 600}))

    # --- Accounts and admin issue -------------------------------------------------
    check("every member gets an account at 0", balance(o, a_id) == 0 and balance(o, p_id) == 0)
    r = adm.rpc("points_admin_adjust", a_id, 1000, "Opening points", PIN, k())
    check("admin adds points", r["ok"] and r["balance"] == 1000, r)
    r = adm.rpc("points_admin_adjust", admin_id, 500, "Self", PIN, k())
    check("admin can't add points to self", r.get("error") == "self", r)
    r = A.rpc("points_admin_adjust", b_id, 500, "Hack", PIN, k())
    check("member can't use admin adjust", r.get("error") == "not_admin", r)
    r = adm.rpc("points_admin_adjust", a_id, -5000, "Too much", PIN, k())
    check("admin can't remove more than the balance", r.get("error") == "not_enough", r)
    r = adm.rpc("points_admin_adjust", a_id, 10, "x", PIN, k())
    check("admin change needs a reason", r.get("error") == "bad_reason", r)

    # --- PIN ---------------------------------------------------------------------
    r = A.rpc("points_set_pin", "wrong password", PIN)
    check("set PIN needs the login password", r.get("error") == "wrong_password", r)
    r = A.rpc("points_set_pin", "Secret-pass-1", "111111")
    check("weak PIN refused", r.get("error") == "weak_pin", r)
    r = A.rpc("points_set_pin", "Secret-pass-1", "12345")
    check("5-digit PIN refused", r.get("error") == "bad_pin", r)
    for m in (A, B, C, D):
        r = m.rpc("points_set_pin", "Secret-pass-1", PIN)
    check("set PIN with password", r["ok"], r)
    stored = o.execute("select pin_hash from public.point_pins where member_id = %s", (a_id,)).fetchone()[0]
    check("PIN stored only as a bcrypt hash", stored.startswith("$2") and PIN not in stored)

    # --- Receive (request) flow ---------------------------------------------------
    r = B.rpc("points_create_request", 300, "Lunch", k())
    check("receiver makes a Receive code", r["ok"] and r["qr"].startswith("ACPT1."), r)
    qr = r["qr"]
    tok = qr[6:]
    n = o.execute("select count(*) from public.point_codes where token_hash = public._pt_hash(%s)", (tok,)).fetchone()[0]
    raw = o.execute("select count(*) from public.point_codes where encode(token_hash, 'escape') like %s", ("%" + tok + "%",)).fetchone()[0]
    check("database keeps only the code's fingerprint", n == 1 and raw == 0)
    pv = A.rpc("points_preview", qr)
    check("payer preview shows amount and receiver from the server",
          pv["ok"] and pv["action"] == "pay" and pv["amount"] == 300 and pv["other"].startswith("Bob"), pv)
    r = B.rpc("points_preview", qr)
    check("receiver can't scan own code", r.get("error") == "own_code", r)
    r = A.rpc("points_pay", qr, "000001", k())
    check("wrong PIN refused", r.get("error") == "wrong_pin" and balance(o, a_id) == 1000, r)
    r = A.rpc("points_pay", qr, PIN, k())
    check("payer pays with PIN", r["ok"] and balance(o, a_id) == 700 and balance(o, b_id) == 300, r)
    r = C.rpc("points_pay", qr, PIN, k())
    check("used code can't be paid again (replay)", r.get("error") == "used" and balance(o, c_id) == 0, r)
    r = A.rpc("points_pay", qr, PIN, k())
    check("same payer can't pay the same code twice", r.get("error") == "used" and balance(o, a_id) == 700, r)

    # --- One-time keys (double tap) ------------------------------------------------
    qr2 = B.rpc("points_create_request", 50, None, k())["qr"]
    key = k()
    r1 = A.rpc("points_pay", qr2, PIN, key)
    r2 = A.rpc("points_pay", qr2, PIN, key)
    check("repeated tap returns the first result, pays once",
          r1["ok"] and r2 == r1 and balance(o, a_id) == 650, (r1, r2))
    r = A.rpc("points_pay", qr, PIN, key)
    check("a key can't be reused for another code", r.get("error") == "key_reused", r)

    # --- Send (gift) flow ----------------------------------------------------------
    r = A.rpc("points_create_gift", 200, "Gift", None, PIN, k())
    check("sender makes a Send code, points held", r["ok"] and balance(o, a_id) == 450, r)
    gqr = r["qr"]
    pv = C.rpc("points_preview", gqr)
    check("collector preview", pv["ok"] and pv["action"] == "collect" and pv["amount"] == 200, pv)
    r = A.rpc("points_claim", gqr, k())
    check("sender can't collect own code", r.get("error") == "self", r)
    r = C.rpc("points_claim", gqr, k())
    check("member collects", r["ok"] and balance(o, c_id) == 200, r)
    r = D.rpc("points_claim", gqr, k())
    check("second collector refused", r.get("error") == "used" and balance(o, d_id) == 0, r)
    r = C.rpc("points_pay", gqr, PIN, k())
    check("Send code can't be paid as a Receive code", r.get("error") == "wrong_kind", r)
    rq = B.rpc("points_create_request", 10, None, k())["qr"]
    r = C.rpc("points_claim", rq, k())
    check("Receive code can't be collected", r.get("error") == "wrong_kind", r)

    # --- Locked to one member ----------------------------------------------------------
    carol_no = o.execute("select member_no from public.profiles where id = %s", (c_id,)).fetchone()[0]
    alice_no = o.execute("select member_no from public.profiles where id = %s", (a_id,)).fetchone()[0]
    r = A.rpc("points_create_gift", 100, None, alice_no, PIN, k())
    check("can't lock a Send code to yourself", r.get("error") == "self", r)
    r = A.rpc("points_create_gift", 100, None, 99999999, PIN, k())
    check("can't lock to a number nobody has", r.get("error") == "no_such_member", r)
    lqr = A.rpc("points_create_gift", 100, None, carol_no, PIN, k())["qr"]
    r = D.rpc("points_preview", lqr)
    check("wrong member sees no amount or sender", r.get("error") == "not_for_you" and "amount" not in r, r)
    r = D.rpc("points_claim", lqr, k())
    check("wrong member can't collect a locked code", r.get("error") == "not_for_you", r)
    r = C.rpc("points_claim", lqr, k())
    check("right member collects a locked code", r["ok"] and balance(o, c_id) == 300, r)

    # --- Expiry and cancel ---------------------------------------------------------
    before = balance(o, a_id)
    er = A.rpc("points_create_gift", 50, None, None, PIN, k())
    o.execute("update public.point_codes set expires_at = now() - interval '1 second' where id = %s", (er["code_id"],))
    r = C.rpc("points_claim", er["qr"], k())
    check("expired code can't be collected", r.get("error") == "expired", r)
    check("points still held until sweep", balance(o, a_id) == before - 50)
    A.rpc("points_my")
    check("expired Send points go back to the sender", balance(o, a_id) == before)
    cr = A.rpc("points_create_gift", 40, None, None, PIN, k())
    r = B.rpc("points_cancel", cr["code_id"])
    check("can't cancel another member's code", r.get("error") == "not_found", r)
    r = A.rpc("points_cancel", cr["code_id"])
    check("sender cancels, points come back", r["ok"] and r["refunded"] == 40 and balance(o, a_id) == before, r)
    r = C.rpc("points_claim", cr["qr"], k())
    check("cancelled code can't be collected", r.get("error") == "cancelled", r)

    # --- Tampered and guessed codes ----------------------------------------------------
    flipped = "ACPT1." + ("A" if tok[0] != "A" else "B") + tok[1:]
    check("changed code isn't found", A.rpc("points_preview", flipped).get("error") == "not_found")
    check("random code isn't found",
          A.rpc("points_preview", "ACPT1." + secrets.token_urlsafe(24)).get("error") == "not_found")
    check("junk text isn't found", A.rpc("points_preview", "'; drop table x; --").get("error") == "not_found")

    # --- Amount rules ------------------------------------------------------------------
    check("zero refused", B.rpc("points_create_request", 0, None, k()).get("error") == "bad_amount")
    check("negative refused", B.rpc("points_create_request", -5, None, k()).get("error") == "bad_amount")
    check("negative Send refused", A.rpc("points_create_gift", -5, None, None, PIN, k()).get("error") == "bad_amount")
    check("over one-transfer limit refused",
          B.rpc("points_create_request", 5000001, None, k()).get("error") == "over_limit")
    check("not enough points refused",
          A.rpc("points_create_gift", 999999, None, None, PIN, k()).get("error") == "not_enough")
    big = B.rpc("points_create_request", 100000, None, k())["qr"]
    check("can't pay more than the balance",
          A.rpc("points_pay", big, PIN, k()).get("error") == "not_enough")
    adm.rpc("points_admin_set_settings", json.dumps({"daily_send_limit": 600}))
    r = A.rpc("points_create_gift", 100, None, None, PIN, k())
    check("24-hour send limit", r.get("error") == "daily_limit", r)
    adm.rpc("points_admin_set_settings", json.dumps({"daily_send_limit": 10000000}))

    # --- Direct table access from the website ----------------------------------------
    err = expect_error(lambda: A.sql("update public.point_accounts set balance = 999999 where member_id = %s", a_id))
    check("member can't write a balance", err and "permission denied" in err, err)
    err = expect_error(lambda: A.sql("insert into public.point_ledger (member_id, amount, balance_after, kind) values (%s, 5, 5, 'admin_issue')", a_id))
    check("member can't write history", err and "permission denied" in err, err)
    err = expect_error(lambda: A.sql("insert into public.point_codes (token_hash, kind, creator_id, amount, expires_at) values ('x', 'gift', %s, 5, now())", a_id))
    check("member can't write codes", err and "permission denied" in err, err)
    rows = A.sql("select count(*) from public.point_accounts").fetchone()[0]
    check("member sees only own balance", rows == 1, rows)
    rows = A.sql("select count(*) from public.point_ledger where member_id <> %s", a_id).fetchone()[0]
    check("member sees only own history", rows == 0, rows)
    err = expect_error(lambda: A.sql("select token_hash from public.point_codes"))
    check("member can't read code fingerprints", err and "permission denied" in err, err)
    err = expect_error(lambda: A.sql("select * from public.point_pins"))
    check("member can't read PINs", err and "permission denied" in err, err)
    err = expect_error(lambda: A.rpc("_pt_post", a_id, 1000000, "admin_issue", None, None, "hack"))
    check("member can't call the internal move function", err and "permission denied" in err, err)
    err = expect_error(lambda: A.rpc("_pt_new_token"))
    check("member can't call internal helpers", err and "permission denied" in err, err)
    anon = psycopg.connect(DSN, autocommit=True)
    anon.execute("set role anon")
    err = expect_error(lambda: anon.execute("select public.points_my()"))
    check("logged-out visitor can't call points functions", err and "permission denied" in err, err)

    # --- Owner-level guards ----------------------------------------------------------------
    err = expect_error(lambda: o.execute("update public.point_ledger set amount = 1"))
    check("history can't be edited, even by the owner", err and "cannot be changed" in err, err)
    err = expect_error(lambda: o.execute("delete from public.point_ledger"))
    check("history can't be deleted, even by the owner", err and "cannot be changed" in err, err)
    err = expect_error(lambda: o.execute("truncate public.point_ledger"))
    check("history can't be emptied, even by the owner", err and "cannot be changed" in err, err)
    err = expect_error(lambda: o.execute("update public.point_accounts set balance = balance + 1 where member_id = %s", (a_id,)))
    check("balance can't be edited directly, even by the owner", err and "only change through" in err, err)

    # --- Pending, frozen ---------------------------------------------------------------------
    P.c.execute("select 1")
    r = P.rpc("points_create_request", 10, None, k())
    check("pending member can't make codes", r.get("error") == "not_allowed", r)
    r = P.rpc("points_preview", qr2)
    check("pending member can't scan", r.get("error") == "not_allowed", r)
    fg = A.rpc("points_create_gift", 30, None, None, PIN, k())
    adm.rpc("points_admin_freeze", a_id, True, "Checking")
    r = C.rpc("points_claim", fg["qr"], k())
    check("frozen sender's Send code can't be collected", r.get("error") == "sender_blocked", r)
    r = A.rpc("points_create_gift", 10, None, None, PIN, k())
    check("frozen member can't send", r.get("error") == "not_allowed", r)
    rq = A.rpc("points_create_request", 10, None, k())
    check("frozen member can't make Receive codes", rq.get("error") == "not_allowed", rq)
    r = A.rpc("points_cancel", fg["code_id"])
    check("frozen member can still cancel and get points back", r["ok"], r)
    adm.rpc("points_admin_freeze", a_id, False, None)
    brq = B.rpc("points_create_request", 10, None, k())["qr"]
    adm.rpc("points_admin_freeze", b_id, True, "Checking")
    r = A.rpc("points_pay", brq, PIN, k())
    check("can't pay a frozen receiver", r.get("error") == "receiver_blocked", r)
    adm.rpc("points_admin_freeze", b_id, False, None)

    # --- Transfers switched off ---------------------------------------------------------------
    og = A.rpc("points_create_gift", 20, None, None, PIN, k())
    adm.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": False}))
    check("switched off: no new codes", B.rpc("points_create_request", 5, None, k()).get("error") == "transfers_off")
    check("switched off: no collecting", C.rpc("points_claim", og["qr"], k()).get("error") == "transfers_off")
    check("switched off: cancel still gives points back", A.rpc("points_cancel", og["code_id"])["ok"])
    adm.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": True}))

    # --- Settings -----------------------------------------------------------------------------
    check("member can't change settings",
          A.rpc("points_admin_set_settings", json.dumps({"max_per_transfer": 1})).get("error") == "not_admin")
    check("unknown setting refused",
          adm.rpc("points_admin_set_settings", json.dumps({"balance": 1})).get("error") == "bad_settings")
    check("out-of-range setting refused",
          adm.rpc("points_admin_set_settings", json.dumps({"gift_minutes": 0})).get("error") == "bad_settings")
    check("bad value refused",
          adm.rpc("points_admin_set_settings", json.dumps({"max_per_transfer": "lots"})).get("error") == "bad_settings")

    # --- PIN lockout --------------------------------------------------------------------------
    sq = B.rpc("points_create_request", 1, None, k())["qr"]
    results = [D.rpc("points_pay", sq, "000000", k()).get("error") for _ in range(5)]
    check("5 wrong PINs lock points", results[-1] == "pin_locked" and results[0] == "wrong_pin", results)
    r = D.rpc("points_pay", sq, PIN, k())
    check("locked even with the right PIN", r.get("error") == "pin_locked", r)
    r = D.rpc("points_set_pin", "Secret-pass-1", "907315")
    check("PIN can't be reset while locked", r.get("error") == "pin_locked", r)
    adm.rpc("points_admin_clear_pin", d_id)
    check("admin clears a forgotten PIN", D.rpc("points_set_pin", "Secret-pass-1", PIN)["ok"])

    # --- Rate limit ---------------------------------------------------------------------------
    o.execute("delete from public.point_rate")
    adm.rpc("points_admin_set_settings", json.dumps({"actions_per_minute": 5}))
    errs = [C.rpc("points_preview", "ACPT1." + secrets.token_urlsafe(24)).get("error") for _ in range(7)]
    check("too many tries a minute are refused", errs[-1] == "too_fast" and errs[0] == "not_found", errs)
    adm.rpc("points_admin_set_settings", json.dumps({"actions_per_minute": 600}))
    o.execute("delete from public.point_rate")

    # --- Open code limit ----------------------------------------------------------------------
    for _ in range(5):
        B.rpc("points_create_request", 1, None, k())
    check("too many open codes refused",
          B.rpc("points_create_request", 1, None, k()).get("error") == "too_many_codes")
    o.execute("update public.point_codes set status = 'cancelled' where creator_id = %s and kind = 'request' and status = 'open'", (b_id,))

    # --- Race: many phones collect one Send code at the same moment ----------------------------
    adm.rpc("points_admin_adjust", a_id, 5000, "Race test", PIN, k())
    race_qr = A.rpc("points_create_gift", 500, None, None, PIN, k())["qr"]
    racers = [make_member(o, f"r{i}@test.local", f"Racer {i}") for i in range(15)]
    racer_conns = [Member(x) for x in racers]
    out = []
    barrier = threading.Barrier(len(racer_conns))

    def claim(m):
        barrier.wait()
        out.append(m.rpc("points_claim", race_qr, k()))

    ts = [threading.Thread(target=claim, args=(m,)) for m in racer_conns]
    [t.start() for t in ts]
    [t.join() for t in ts]
    winners = [x for x in out if x["ok"]]
    total = sum(balance(o, x) for x in racers)
    check("15 phones at once: exactly one collects", len(winners) == 1 and total == 500,
          [x.get("error") for x in out])

    # --- Race: spend the same points twice at the same moment -----------------------------
    adm.rpc("points_admin_adjust", c_id, 1000 - balance(o, c_id), "Set to 1000", PIN, k())
    reqs = [B.rpc("points_create_request", 1000, None, k())["qr"] for _ in range(4)]
    reqs += [D.rpc("points_create_request", 1000, None, k())["qr"] for _ in range(4)]
    out = []
    payer_conns = [Member(c_id) for _ in reqs]
    barrier = threading.Barrier(len(reqs))

    def pay(m, q):
        barrier.wait()
        out.append(m.rpc("points_pay", q, PIN, k()))

    ts = [threading.Thread(target=pay, args=(m, q)) for m, q in zip(payer_conns, reqs)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    check("8 payments of all my points at once: exactly one goes through",
          sum(1 for x in out if x["ok"]) == 1 and balance(o, c_id) == 0, [x.get("error") for x in out])

    # --- Race: two members paying each other at the same time (deadlock check) ----------------
    adm.rpc("points_admin_adjust", a_id, 1000, "Cross test", PIN, k())
    adm.rpc("points_admin_adjust", b_id, 1000, "Cross test", PIN, k())
    errors = []

    def cross(payer, payee_conn):
        mine = Member(payer)
        for _ in range(15):
            q = payee_conn.rpc("points_create_request", 1, None, k())["qr"]
            try:
                r = mine.rpc("points_pay", q, PIN, k())
                if not r["ok"]:
                    errors.append(r["error"])
            except psycopg.Error as e:
                errors.append(str(e).splitlines()[0])

    t1 = threading.Thread(target=cross, args=(a_id, Member(b_id)))
    t2 = threading.Thread(target=cross, args=(b_id, Member(a_id)))
    t1.start(); t2.start(); t1.join(); t2.join()
    check("members paying each other at once: no stuck or failed payments", not errors, errors)

    # --- Delete guard ----------------------------------------------------------------------------
    err = expect_error(lambda: o.execute("delete from auth.users where id = %s", (b_id,)))
    check("member with points can't be deleted", err and "still has" in err, err)
    gone = make_member(o, "gone@test.local", "Gone")
    o.execute("delete from auth.users where id = %s", (gone,))
    check("member with no points can be deleted",
          o.execute("select count(*) from public.profiles where id = %s", (gone,)).fetchone()[0] == 0)

    # --- Balance check -----------------------------------------------------------------------------
    A.rpc("points_create_gift", 7, None, None, PIN, k())   # leave points held in an open code
    audit = adm.rpc("points_admin_audit")
    check("balance check: everything adds up", audit["balanced"], audit)
    check("member can't run the balance check", A.rpc("points_admin_audit").get("error") == "not_admin")
    accounts = adm.c.execute("select count(*) from public.points_admin_accounts()").fetchone()[0]
    check("admin sees every balance", accounts >= 7, accounts)
    err = expect_error(lambda: A.c.execute("select * from public.points_admin_accounts()").fetchall())
    check("member can't list every balance", err and "Only admins" in err, err)

    print(f"\n{len(PASSED)} passed, {len(FAILED)} failed")
    if FAILED:
        print("Failed:", ", ".join(FAILED))
        sys.exit(1)


if __name__ == "__main__":
    main()
