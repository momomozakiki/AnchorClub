"""Rule tests for supabase/migrations/013_super_admin_topups.sql (Super Admin and top-ups).

Runs against a LOCAL Postgres test database only (see run_points_tests.sh),
never the live Supabase project. Each call runs as the "authenticated" role
with auth.uid() set, the same way Supabase's API runs a member's request.
"""

import json
import os
import sys
import threading
import uuid

import psycopg

DSN = os.environ.get("POINTS_TEST_DSN", "dbname=actest")
PASSED = []
FAILED = []
PW = "Secret-pass-1"
PIN = "482916"


def check(name, cond, detail=""):
    (PASSED if cond else FAILED).append(name)
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else f"  -> {detail}"))


def k():
    return str(uuid.uuid4())


def make_member(o, email, name, approved=True, admin=False):
    meta = json.dumps({"name": name, "phone": "+6512345678", "consent": True})
    uid = o.execute(
        "insert into auth.users (email, encrypted_password, raw_user_meta_data) "
        "values (%s, extensions.crypt(%s, extensions.gen_salt('bf', 4)), %s::jsonb) returning id",
        (email, PW, meta),
    ).fetchone()[0]
    if approved:
        o.execute("update public.profiles set status = 'approved' where id = %s", (uid,))
    if admin:
        o.execute("update public.profiles set is_admin = true where id = %s", (uid,))
    return str(uid)


class Member:
    def __init__(self, uid, role="authenticated"):
        self.uid = uid
        self.c = psycopg.connect(DSN, autocommit=True)
        self.c.execute(f"set role {role}")
        self.c.execute("select set_config('request.jwt.claim.sub', %s, false)", (uid,))

    def rpc(self, fn, *args):
        ph = ", ".join(["%s"] * len(args))
        return self.c.execute(f"select public.{fn}({ph})", args).fetchone()[0]


def expect_error(fn):
    try:
        fn()
        return None
    except psycopg.Error as e:
        return str(e).splitlines()[0]


def main():
    o = psycopg.connect(DSN, autocommit=True)
    sa_id = make_member(o, "sa@test.local", "Sam Super", admin=True)
    x_id = make_member(o, "xavier@test.local", "Xavier Admin", admin=True)
    y_id = make_member(o, "yvonne@test.local", "Yvonne Admin", admin=True)
    a_id = make_member(o, "alice@test.local", "Alice")
    b_id = make_member(o, "bob@test.local", "Bob")
    p_id = make_member(o, "pending@test.local", "Pending Pat", approved=False)
    o.execute("update public.profiles set is_super_admin = true where id = %s", (sa_id,))
    SA, X, Y, A, B = (Member(u) for u in (sa_id, x_id, y_id, a_id, b_id))
    for m in (SA, X, Y, A, B):
        m.rpc("points_set_pin", PW, PIN)
    SA.rpc("points_admin_set_settings", json.dumps({"actions_per_minute": 600}))
    # 014 turns "Give or remove admin access" off for admins by default; these tests check the
    # Super Admin rules behind it, so admins get it back here (when 014 is in).
    o.execute("do $$ begin if to_regclass('public.role_permissions') is not null then "
              "update public.role_permissions set granted = true where role = 'admin' and perm = 'members.admin'; "
              "end if; end $$")

    def bal(u):
        return o.execute("select balance from public.point_accounts where member_id = %s", (u,)).fetchone()[0]

    def stock(u):
        return o.execute("select stock from public.point_accounts where member_id = %s", (u,)).fetchone()[0]

    # --- Who is Super Admin -------------------------------------------------------------
    check("is_super_admin() is true for the SA", SA.rpc("is_super_admin") is True)
    check("is_super_admin() is false for an admin", X.rpc("is_super_admin") is False)
    err = expect_error(lambda: A.c.execute("update public.profiles set is_super_admin = true where id = %s", (a_id,)))
    check("a member can't make themselves SA", err is not None, err)
    err = expect_error(lambda: X.c.execute("update public.profiles set is_super_admin = true where id = %s", (x_id,)))
    check("an admin can't make themselves SA", err is not None, err)
    o.execute("grant select, update on public.profiles to service_role")
    svc = Member(sa_id, role="service_role")
    err = expect_error(lambda: svc.c.execute("update public.profiles set is_super_admin = true where id = %s", (x_id,)))
    check("the Edge Function's service role can't set SA", err and "SQL Editor" in err, err)
    err = expect_error(lambda: svc.c.execute("update public.profiles set is_super_admin = false where id = %s", (sa_id,)))
    check("the service role can't remove SA either", err and "SQL Editor" in err, err)
    # 014: more than one Super Admin may exist (set only here, in the SQL Editor); undone straight away.
    err = expect_error(lambda: o.execute("update public.profiles set is_super_admin = true where id = %s", (x_id,)))
    check("a second SA can be set in the SQL Editor", err is None, err)
    o.execute("update public.profiles set is_super_admin = false where id = %s", (x_id,))
    err = expect_error(lambda: o.execute("update public.profiles set is_super_admin = true, is_admin = false where id = %s", (sa_id,)))
    check("an SA must also be an admin", err and "super_admin_is_admin" in err, err)
    logged = o.execute("select count(*) from public.member_changes where member_id = %s and field = 'super_admin' "
                       "and new_value = 'true'", (sa_id,)).fetchone()[0]
    check("making the SA is in the change log", logged == 1, logged)
    err = expect_error(lambda: X.rpc("set_member_status", sa_id, "rejected"))
    check("an admin can't reject the SA", err and "Super Admin" in err, err)
    err = expect_error(lambda: X.rpc("set_member_admin", sa_id, False))
    check("an admin can't remove the SA's admin access", err and "Super Admin" in err, err)
    o.execute("update public.profiles set status = 'pending' where id = %s", (sa_id,))
    check("an SA who isn't approved has no SA rights", SA.rpc("is_super_admin") is False)
    o.execute("update public.profiles set status = 'approved' where id = %s", (sa_id,))

    # --- SA -> admin stock by QR ------------------------------------------------------------
    r = A.rpc("points_create_stock_request", 1000, None, k())
    check("a member can't ask for stock", r.get("error") == "not_admin", r)
    r = SA.rpc("points_create_stock_request", 1000, None, k())
    check("the SA doesn't ask for stock", r.get("error") in ("super_admin", "not_admin"), r)
    r = X.rpc("points_create_stock_request", 50000, "December stock", k())
    check("an admin makes a stock code", r["ok"] and r["qr"].startswith("ACPT1."), r)
    sq = r["qr"]
    r = Y.rpc("points_preview", sq)
    check("another admin can't open a stock code", r.get("error") == "super_admin_only", r)
    r = Y.rpc("points_topup_pay", sq, PIN, k())
    check("another admin can't give stock (no admin can create points)", r.get("error") == "super_admin_only" and stock(x_id) == 0, r)
    r = A.rpc("points_topup_pay", sq, PIN, k())
    check("a member can't give stock", r.get("error") == "not_admin", r)
    r = A.rpc("points_pay", sq, PIN, k())
    check("a stock code can't be paid as a Receive code", r.get("error") == "wrong_kind", r)
    r = A.rpc("points_claim", sq, k())
    check("a stock code can't be collected", r.get("error") == "wrong_kind", r)
    r = SA.rpc("points_preview", sq)
    check("the SA sees who asks for stock and how much",
          r["ok"] and r["action"] == "give_stock" and r["amount"] == 50000 and "Xavier" in r["other"], r)
    r = SA.rpc("points_topup_pay", sq, "000001", k())
    check("wrong PIN gives no stock", r.get("error") == "wrong_pin" and stock(x_id) == 0, r)
    r = SA.rpc("points_topup_pay", sq, PIN, k())
    check("the SA gives stock by QR", r["ok"] and r["created"] and stock(x_id) == 50000, r)
    r = SA.rpc("points_topup_pay", sq, PIN, k())
    check("a stock code works once", r.get("error") == "used" and stock(x_id) == 50000, r)
    line = o.execute("select account, kind, amount, counterparty_id::text, actor_id::text from public.point_ledger "
                     "where member_id = %s order by id desc limit 1", (x_id,)).fetchone()
    check("stock history line: who, whom, how much", line == ("stock", "stock_issue", 50000, sa_id, sa_id), line)
    check("stock is not the admin's own points", bal(x_id) == 0)

    # --- Admin stock -> member by QR ----------------------------------------------------------
    r = B.rpc("points_create_request", 300, "Top-up", k())
    bq = r["qr"]
    r = X.rpc("points_preview", bq)
    check("an admin can top up a Receive code", r["ok"] and r["can_top_up"] and r["stock"] == 50000, r)
    r = A.rpc("points_preview", bq)
    check("a member can't top up (only pay)", r["ok"] and not r["can_top_up"], r)
    r = A.rpc("points_topup_pay", bq, PIN, k())
    check("a member can't use top-up", r.get("error") == "not_admin" and bal(b_id) == 0, r)
    r = X.rpc("points_topup_pay", bq, "000001", k())
    check("top-up needs the admin's PIN", r.get("error") == "wrong_pin" and bal(b_id) == 0, r)
    key = k()
    r = X.rpc("points_topup_pay", bq, PIN, key)
    check("an admin tops up a member from stock", r["ok"] and bal(b_id) == 300 and stock(x_id) == 49700, r)
    r2 = X.rpc("points_topup_pay", bq, PIN, key)
    check("a repeated tap tops up once", r2 == r and bal(b_id) == 300 and stock(x_id) == 49700, r2)
    r = Y.rpc("points_topup_pay", bq, PIN, k())
    check("a used Receive code can't be topped up again", r.get("error") == "used", r)
    lines = o.execute("select account, kind, amount from public.point_ledger where code_id = "
                      "(select code_id from public.point_ledger where member_id = %s order by id desc limit 1) "
                      "order by id", (b_id,)).fetchall()
    check("top-up history: stock out, points in", lines == [("stock", "topup_out", -300), ("points", "topup_in", 300)], lines)
    big = B.rpc("points_create_request", 5000000, None, k())["qr"]
    r = Y.rpc("points_topup_pay", big, PIN, k())
    check("an admin with no stock can't top up", r.get("error") == "not_enough_stock" and bal(b_id) == 300, r)
    r = X.rpc("points_topup_pay", big, PIN, k())
    check("an admin can't top up more than their stock", r.get("error") == "not_enough_stock", r)
    own = X.rpc("points_create_request", 10, None, k())["qr"]
    r = Y.rpc("points_topup_pay", own, PIN, k())
    check("one admin may top up another admin's own points from stock", r.get("error") == "not_enough_stock", r)
    r = SA.rpc("points_topup_pay", own, PIN, k())
    check("the SA tops up an admin's own points (created)", r["ok"] and bal(x_id) == 10 and stock(x_id) == 49700, r)
    mine = X.rpc("points_create_request", 10, None, k())["qr"]
    r = X.rpc("points_topup_pay", mine, PIN, k())
    check("an admin can't top up themselves", r.get("error") == "self", r)
    r = SA.rpc("points_topup_pay", big, PIN, k())
    check("the SA tops up a member by QR (created)", r["ok"] and r["created"] and bal(b_id) == 5000300, r)
    o.execute("update public.point_codes set expires_at = now() - interval '1 second' where id = "
              "(select id from public.point_codes where creator_id = %s and status = 'open' order by created_at desc limit 1)", (x_id,))
    exp_code = A.rpc("points_create_request", 5, None, k())["qr"]
    o.execute("update public.point_codes set expires_at = now() - interval '1 second' where creator_id = %s and status = 'open'", (a_id,))
    r = X.rpc("points_topup_pay", exp_code, PIN, k())
    check("an expired code can't be topped up", r.get("error") == "expired", r)

    # --- Top-ups without meeting ------------------------------------------------------------
    r = X.rpc("points_admin_adjust", a_id, 200, "Welcome", PIN, k())
    check("an admin tops up from the admin screen (from stock)", r["ok"] and bal(a_id) == 200 and stock(x_id) == 49500, r)
    r = X.rpc("points_admin_adjust", a_id, 200, "Welcome", "000001", k())
    check("admin screen top-up needs the PIN", r.get("error") == "wrong_pin" and bal(a_id) == 200, r)
    r = X.rpc("points_admin_adjust", a_id, 100000, "Too much", PIN, k())
    check("admin screen: no more than the stock", r.get("error") == "not_enough_stock", r)
    r = Y.rpc("points_admin_adjust", a_id, 1, "Make points", PIN, k())
    check("an admin with no stock can't create points", r.get("error") == "not_enough_stock" and bal(a_id) == 200, r)
    r = A.rpc("points_admin_adjust", b_id, 1, "Hack", PIN, k())
    check("a member can't use the admin screen", r.get("error") == "not_admin", r)
    r = X.rpc("points_admin_adjust", x_id, 1, "Self", PIN, k())
    check("an admin can't top up themselves from the screen", r.get("error") == "self", r)
    r = X.rpc("points_admin_adjust", a_id, -50, "Typo", PIN, k())
    check("an admin takes back what they topped up, into stock", r["ok"] and bal(a_id) == 150 and stock(x_id) == 49550, r)
    r = X.rpc("points_admin_adjust", a_id, -151, "Too much", PIN, k())
    check("not more than the member has", r.get("error") == "not_enough", r)
    r = X.rpc("points_admin_adjust", b_id, -301, "Grab", PIN, k())
    check("an admin can't take points someone else gave (no filling stock from members)",
          r.get("error") == "not_yours" and bal(b_id) == 5000300 and stock(x_id) == 49550, r)
    r = X.rpc("points_admin_adjust", b_id, -300, "Undo", PIN, k())
    check("an admin can take back exactly their own top-up", r["ok"] and stock(x_id) == 49850, r)
    r = X.rpc("points_admin_adjust", b_id, -1, "Again", PIN, k())
    check("and no more after that", r.get("error") == "not_yours", r)
    r = SA.rpc("points_admin_adjust", a_id, 1000, "Gift", PIN, k())
    check("the SA creates points from the admin screen", r["ok"] and r["created"] and bal(a_id) == 1150, r)
    r = SA.rpc("points_admin_adjust", a_id, -1000, "Back", PIN, k())
    check("the SA deletes points", r["ok"] and bal(a_id) == 150, r)
    r = SA.rpc("points_admin_adjust", sa_id, 1, "Self", PIN, k())
    check("the SA can't top up themselves", r.get("error") == "self", r)

    # --- SA stock without meeting -------------------------------------------------------------
    r = X.rpc("points_sa_stock", y_id, 100, "Stock", PIN, k())
    check("an admin can't give stock", r.get("error") == "super_admin_only" and stock(y_id) == 0, r)
    r = SA.rpc("points_sa_stock", a_id, 100, "Stock", PIN, k())
    check("stock only for admins", r.get("error") == "not_admin_target" and stock(a_id) == 0, r)
    r = SA.rpc("points_sa_stock", sa_id, 100, "Stock", PIN, k())
    check("the SA holds no stock", r.get("error") == "self", r)
    r = SA.rpc("points_sa_stock", y_id, 700, "Stock", "000001", k())
    check("giving stock needs the SA's PIN", r.get("error") == "wrong_pin" and stock(y_id) == 0, r)
    r = SA.rpc("points_sa_stock", y_id, 700, "Stock", PIN, k())
    check("the SA gives stock from the admin screen", r["ok"] and stock(y_id) == 700, r)
    err = expect_error(lambda: X.rpc("set_member_admin", y_id, False))
    check("an admin holding stock keeps admin access", err and "stock" in err, err)
    r = SA.rpc("points_sa_stock", y_id, -701, "Back", PIN, k())
    check("the SA can't take back more than the stock", r.get("error") == "not_enough_stock", r)
    r = SA.rpc("points_sa_stock", y_id, -700, "Back", PIN, k())
    check("the SA takes stock back", r["ok"] and stock(y_id) == 0, r)
    X.rpc("set_member_admin", y_id, False)
    r = Y.rpc("points_create_stock_request", 10, None, k())
    check("an ex-admin can't ask for stock", r.get("error") == "not_admin", r)
    r = SA.rpc("points_sa_stock", y_id, 10, "Stock", PIN, k())
    check("an ex-admin can't get stock", r.get("error") == "not_admin_target", r)

    # --- Settings -------------------------------------------------------------------------------
    r = X.rpc("points_admin_set_settings", json.dumps({"max_per_transfer": 99999999}))
    check("an admin can't change limits", r.get("error") == "super_admin_only", r)
    r = X.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": False}))
    check("an admin can switch transfers off", r["ok"], r)
    q = A.rpc("points_create_request", 5, None, k())
    check("transfers off stops new codes", q.get("error") == "transfers_off", q)
    r = SA.rpc("points_admin_adjust", a_id, 1, "x", PIN, k())   # admin screen still works for the SA
    r = X.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": True}))
    check("only the SA switches transfers back on", r.get("error") == "super_admin_only", r)
    r = SA.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": True}))
    check("the SA switches transfers on", r["ok"], r)
    r = SA.rpc("points_admin_set_settings", json.dumps({"max_per_transfer": 6000000}))
    check("the SA changes limits", r["ok"], r)

    # --- Frozen admin -------------------------------------------------------------------------
    SA.rpc("points_admin_freeze", x_id, True, "Check")
    q = A.rpc("points_create_request", 5, None, k())["qr"]
    r = X.rpc("points_topup_pay", q, PIN, k())
    check("an admin whose points are on hold can't top up", r.get("error") == "not_allowed", r)
    SA.rpc("points_admin_freeze", x_id, False, None)

    # --- Guards on the tables -------------------------------------------------------------------
    err = expect_error(lambda: o.execute("update public.point_accounts set stock = 999999 where member_id = %s", (x_id,)))
    check("stock can't be changed outside the functions, even by the owner", err and "only change" in err, err)
    err = expect_error(lambda: X.c.execute("update public.point_accounts set stock = 999999 where member_id = %s", (x_id,)))
    check("an admin can't write stock from the website", err is not None, err)
    err = expect_error(lambda: o.execute("update public.point_ledger set amount = 1 where member_id = %s", (x_id,)))
    check("stock history can't be edited", err and "cannot be changed" in err, err)
    w_id = make_member(o, "wanda@test.local", "Wanda Admin", admin=True)
    SA.rpc("points_sa_stock", w_id, 5, "Stock", PIN, k())
    err = expect_error(lambda: o.execute("delete from auth.users where id = %s", (w_id,)))
    check("an admin holding stock can't be deleted", err and "stock" in err, err)
    err = expect_error(lambda: X.rpc("_pt_post_stock", x_id, 5, "stock_issue", None, None, "x"))
    check("the stock posting function can't be called from the website", err and "permission denied" in err, err)
    err = expect_error(lambda: o.execute(
        "insert into public.point_accounts (member_id, stock) values (gen_random_uuid(), 5)"))
    check("a new account can't start with stock", err is not None, err)

    # --- Race: one admin's stock, 8 top-ups at once ------------------------------------------
    o.execute("delete from public.point_codes where creator_id = %s and status = 'open'", (a_id,))
    racers = [make_member(o, f"r{i}@test.local", f"Racer {i}") for i in range(8)]
    rconns = [Member(u) for u in racers]
    for m in rconns:
        m.rpc("points_set_pin", PW, PIN)
    z_id = make_member(o, "zoe@test.local", "Zoe Admin", admin=True)
    Z = Member(z_id)
    Z.rpc("points_set_pin", PW, PIN)
    SA.rpc("points_sa_stock", z_id, 1000, "Race", PIN, k())
    codes = [m.rpc("points_create_request", 1000, None, k())["qr"] for m in rconns]
    zconns = [Member(z_id) for _ in codes]
    barrier = threading.Barrier(len(codes))
    out = []

    def topup(m, q):
        barrier.wait()
        out.append(m.rpc("points_topup_pay", q, PIN, k()))

    ts = [threading.Thread(target=topup, args=(m, q)) for m, q in zip(zconns, codes)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    got = sum(bal(u) for u in racers)
    check("8 top-ups of all the stock at once: exactly one goes through",
          sum(1 for x in out if x["ok"]) == 1 and got == 1000 and stock(z_id) == 0, [x.get("error") for x in out])

    # --- One balance: membership type points go into the balance (new members start at 金 Gold, 014) --
    worth = dict(o.execute("select type::text, points from public.membership_types").fetchall())
    def credited(u):
        return o.execute("select type_credited from public.point_accounts where member_id = %s", (u,)).fetchone()[0]
    n_id = make_member(o, "newbie@test.local", "Nina New", approved=False)
    SA.rpc("points_sa_stock", x_id, 20_000_000, "Type stock", PIN, k())
    st0 = stock(x_id)
    X.rpc("set_member_status", n_id, "approved")
    check("approving a member adds their type's points, from the admin's stock",
          bal(n_id) == worth["gold"] and stock(x_id) == st0 - worth["gold"] and credited(n_id) == worth["gold"])
    line = o.execute("select kind, amount, counterparty_id::text, note from public.point_ledger where member_id = %s "
                     "order by id desc limit 1", (n_id,)).fetchone()
    check("the history says it was membership points from that admin", line == ("type_in", worth["gold"], x_id, "Membership: 金 Gold"), line)
    X.rpc("set_member_type", n_id, "wood")
    check("moving up adds only the difference", bal(n_id) == worth["wood"] and credited(n_id) == worth["wood"], bal(n_id))
    X.rpc("set_member_type", n_id, "gold")
    check("moving down takes nothing away", bal(n_id) == worth["wood"])
    X.rpc("set_member_type", n_id, "wood")
    check("moving back up adds nothing twice (no loop to make points)", bal(n_id) == worth["wood"] and credited(n_id) == worth["wood"])
    st1 = stock(x_id)
    SA.rpc("set_member_type", n_id, "earth")
    check("the SA's upgrade creates the difference (no stock used)",
          bal(n_id) == worth["earth"] and stock(x_id) == st1, bal(n_id))
    poor_id = make_member(o, "poor@test.local", "Pete Poor", approved=False)
    err = expect_error(lambda: Z.rpc("set_member_status", poor_id, "approved"))
    check("an admin without enough stock can't approve (it would make points)",
          err and "top-up stock" in err and bal(poor_id) == 0, err)
    check("and the refused approval changed nothing",
          o.execute("select status::text from public.profiles where id = %s", (poor_id,)).fetchone()[0] == "pending")
    err = expect_error(lambda: X.rpc("set_member_type", x_id, "earth"))
    check("nobody changes their own type", err and "your own membership type" in err, err)
    err = expect_error(lambda: X.rpc("set_membership_points", "gold", 999999999))
    check("only the SA changes what a type is worth", err and "permission" in err, err)
    SA.rpc("set_membership_points", "gold", 1_500_000)
    check("the SA changes what a type is worth",
          o.execute("select points from public.membership_types where type = 'gold'").fetchone()[0] == 1_500_000)
    err = expect_error(lambda: o.execute("update public.point_accounts set type_credited = 0 where member_id = %s", (n_id,)))
    check("the record of points added can't be reset outside the functions", err and "only change" in err, err)
    o.execute("update public.profiles set status = 'pending' where id = %s", (poor_id,))
    o.execute("update public.profiles set status = 'approved' where id = %s", (poor_id,))
    check("an approval made in the SQL Editor adds nothing by itself", bal(poor_id) == 0)
    o.execute("select public._pt_credit_type(%s)", (poor_id,))
    check("the owner can credit an existing member's type points (go-live option)",
          bal(poor_id) == 1_500_000 and credited(poor_id) == 1_500_000, bal(poor_id))

    # --- Reading and the balance check -------------------------------------------------------
    me = X.rpc("points_my")
    check("an admin sees their stock", me["stock"] == stock(x_id) and me["is_super_admin"] is False, me)
    me = SA.rpc("points_my")
    check("the SA is shown as SA", me["is_super_admin"] is True, me)
    row = X.c.execute("select stock, is_admin, is_super_admin from public.points_admin_accounts() where member_id = %s",
                      (sa_id,)).fetchone()
    check("the admin list shows stock and the SA", row == (0, True, True), row)
    A.rpc("points_create_gift", 7, None, None, PIN, k())   # some points held in an open Send code
    audit = SA.rpc("points_admin_audit")
    check("balance check: created = balances + stock + held", audit["balanced"]
          and audit["issued"] == audit["balances"] + audit["stock"] + audit["held_in_codes"]
          # everything was created by the SA, except 1,500,000 credited from the SQL Editor above
          and audit["created_by_super_admin"] == audit["issued"] - 1_500_000, audit)
    o.execute("select set_config('anchorclub.pt_post', '1', false)")
    o.execute("update public.point_accounts set stock = stock + 1 where member_id = %s", (x_id,))
    o.execute("select set_config('anchorclub.pt_post', '', false)")
    audit = SA.rpc("points_admin_audit")
    check("balance check catches stock that doesn't match its history",
          not audit["balanced"] and len(audit["mismatched_members"]) == 1, audit)

    print(f"\n{len(PASSED)} passed, {len(FAILED)} failed")
    if FAILED:
        print("Failed:", ", ".join(FAILED))
        sys.exit(1)


if __name__ == "__main__":
    main()
