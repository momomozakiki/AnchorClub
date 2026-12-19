"""Rule tests for supabase/migrations/014_roles_permissions.sql (roles, permissions, Earth Card ID 0,
the five elements).

Runs against a LOCAL Postgres test database only (see run_points_tests.sh), never the live
Supabase project. Each call runs as the "authenticated" role with auth.uid() set, the same way
Supabase's API runs a member's request.
"""

import json
import os
import sys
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


def save(m, cells, reason="Testing the grid"):
    return m.rpc("permissions_save", json.dumps([{"role": r, "key": key, "on": on} for r, key, on in cells]), reason)


def main():
    o = psycopg.connect(DSN, autocommit=True)
    # Supabase gives new tables to the API roles; 014 must take that back itself.
    for t in ("role_permissions", "permission_changes"):
        o.execute(f"grant all on public.{t} to authenticated")
    o.execute("grant select, insert, update, delete on public.news_posts, public.promo_codes to authenticated")
    o.execute("grant select on public.profiles, public.point_accounts to authenticated")
    o.execute("grant update (whatsapp_number, updated_at) on public.site_settings to authenticated")
    o.execute("grant select on public.site_settings to authenticated")
    # The migration revoke runs again here, as in a re-run of 014.
    o.execute(open("supabase/migrations/014_roles_permissions.sql").read())

    dev_id = make_member(o, "dev@test.local", "Dana Developer", admin=True)
    sa_id = make_member(o, "gallen@test.local", "Gail Super", admin=True)
    ad_id = make_member(o, "adam@test.local", "Adam Admin", admin=True)
    m_id = make_member(o, "mia@test.local", "Mia Member")
    p_id = make_member(o, "pending@test.local", "Pat Pending", approved=False)
    o.execute("update public.profiles set is_super_admin = true where id in (%s, %s)", (dev_id, sa_id))
    o.execute("update public.profiles set is_developer = true where id = %s", (dev_id,))
    D, S, A, M, P = (Member(u) for u in (dev_id, sa_id, ad_id, m_id, p_id))

    # --- Roles -------------------------------------------------------------------------------
    check("roles: developer, super admin, admin, member, none when pending",
          [x.rpc("my_role") for x in (D, S, A, M, P)] == ["developer", "super_admin", "admin", "member", None])
    check("two Super Admins at once", o.execute("select count(*) from public.profiles where is_super_admin").fetchone()[0] == 2)
    err = expect_error(lambda: o.execute("update public.profiles set is_developer = true where id = %s", (sa_id,)))
    check("only one Developer", err and "profiles_one_developer" in err, err)
    err = expect_error(lambda: o.execute("update public.profiles set is_developer = true where id = %s", (m_id,)))
    check("a Developer must be a Super Admin", err and "developer_is_super_admin" in err, err)
    for who, conn in (("member", M), ("admin", A), ("super admin", S)):
        err = expect_error(lambda: conn.c.execute("update public.profiles set is_developer = true, is_super_admin = true, is_admin = true "
                                                  "where id = %s", (conn.uid,)))
        check(f"a {who} can't make themselves Developer", err is not None, err)
    err = expect_error(lambda: A.c.execute("update public.profiles set is_super_admin = true where id = %s", (ad_id,)))
    check("an admin can't make themselves Super Admin", err is not None, err)
    o.execute("grant select, update on public.profiles to service_role")
    svc = Member(sa_id, role="service_role")
    err = expect_error(lambda: svc.c.execute("update public.profiles set is_developer = false where id = %s", (dev_id,)))
    check("the Edge Function's service role can't change the Developer", err and "SQL Editor" in err, err)
    logged = o.execute("select count(*) from public.member_changes where member_id = %s and field = 'developer'",
                       (dev_id,)).fetchone()[0]
    check("making the Developer is in the change log", logged == 1, logged)
    meta = json.dumps({"name": "Sneaky", "phone": "+6512345678", "consent": True, "is_developer": True})
    o.execute("insert into auth.users (email, encrypted_password, raw_user_meta_data) values ('sneak@test.local', 'x', %s::jsonb)", (meta,))
    check("a sign-up can't arrive as Developer",
          o.execute("select is_developer from public.profiles where email = 'sneak@test.local'").fetchone()[0] is False)

    # --- Default permissions -----------------------------------------------------------------
    perms = {name: set(x.rpc("my_permissions")) for name, x in (("D", D), ("S", S), ("A", A), ("M", M), ("P", P))}
    total = o.execute("select count(*) from public.permission_keys").fetchone()[0]
    check("30 permissions in the list", total == 30, total)
    check("the Developer has every permission", len(perms["D"]) == total, perms["D"])
    check("a Super Admin has everything but asking for stock", perms["S"] == perms["D"] - {"points.request_stock"},
          perms["D"] - perms["S"])
    check("admins can't create points, open Permissions, give admin access or change limits by default",
          not perms["A"] & {"points.create", "permissions.manage", "members.admin", "points.limits",
                            "settings.membership_points"}, perms["A"])
    check("admins can top up, approve, see Clients and post news by default",
          {"points.topup", "members.approve", "clients.view", "news.post", "points.pause"} <= perms["A"], perms["A"])
    check("members get send, News and My offers only", perms["M"] == {"points.send", "news.read", "offers.use"}, perms["M"])
    check("a pending member has no permissions", perms["P"] == set(), perms["P"])
    check("an unknown permission is never held", D.rpc("has_perm", "made.up") is False)

    # --- The grid ----------------------------------------------------------------------------
    r = A.rpc("permissions_grid")
    check("an admin can't open the Permissions page", r.get("ok") is False and r.get("error") == "not_admin", r)
    r = M.rpc("permissions_grid")
    check("a member can't open the Permissions page", r.get("ok") is False, r)
    g = S.rpc("permissions_grid")
    rows = {row["key"]: row["cells"] for row in g["rows"]}
    check("a Super Admin sees all 30 rows", g["ok"] and len(rows) == 30 and g["me"] == "super_admin")
    check("the Developer column is locked on",
          all(c["developer"]["on"] and c["developer"]["lock"] for c in rows.values()))
    check("a Super Admin can't change the Super Admin column",
          rows["clients.export"]["super_admin"]["why_not"] == "Only the Developer changes what Super Admins can do.",
          rows["clients.export"]["super_admin"])
    check("a Super Admin can change the Admin column", rows["members.admin"]["admin"]["why_not"] is None)
    check("creating points is locked off for admins, with a reason",
          rows["points.create"]["admin"]["on"] is False and "create points" in rows["points.create"]["admin"]["lock"])
    gd = D.rpc("permissions_grid")
    rows_d = {row["key"]: row["cells"] for row in gd["rows"]}
    check("the Developer can change the Super Admin column", rows_d["clients.export"]["super_admin"]["why_not"] is None)

    # --- Saving --------------------------------------------------------------------------------
    r = save(S, [("admin", "members.admin", True)], reason="")
    check("a reason is needed", r.get("error") == "bad_reason", r)
    r = save(S, [("admin", "members.admin", True)], reason="Gallen's team runs sign-ups")
    check("a Super Admin gives admins admin access", r.get("ok") and r["changed"] == 1 and A.rpc("has_perm", "members.admin"), r)
    row = o.execute("select role, perm, old_value, new_value, reason, changed_by::text from public.permission_changes "
                    "order by id desc limit 1").fetchone()
    check("the change is logged with who and why",
          row == ("admin", "members.admin", False, True, "Gallen's team runs sign-ups", sa_id), row)
    r = save(S, [("super_admin", "clients.export", False)])
    check("a Super Admin can't change what Super Admins can do", r.get("error") == "locked", r)
    r = save(S, [("admin", "points.create", True)])
    check("nobody gives admins point creation", r.get("error") == "locked" and not A.rpc("has_perm", "points.create"), r)
    r = save(D, [("admin", "points.create", True)])
    check("not even the Developer", r.get("error") == "locked", r)
    r = save(S, [("member", "clients.view", True)])
    check("members can't be given admin features", r.get("error") == "locked" and not M.rpc("has_perm", "clients.view"), r)
    r = save(D, [("admin", "permissions.manage", True)])
    check("the Permissions page stays with the Developer and Super Admins", r.get("error") == "locked", r)
    r = save(S, [("admin", "news.post", False), ("super_admin", "news.post", False)])
    check("all or nothing: one refused cell saves none", r.get("error") == "locked" and A.rpc("has_perm", "news.post"), r)
    r = save(D, [("super_admin", "clients.export", False)])
    check("the Developer changes what Super Admins can do", r.get("ok") and not S.rpc("has_perm", "clients.export"), r)
    r = save(S, [("admin", "clients.export", False)])
    r = save(S, [("admin", "clients.export", True)])
    check("a Super Admin can't give what they don't have", r.get("error") == "locked" and "don't have" in r["message"], r)
    save(D, [("super_admin", "clients.export", True), ("admin", "clients.export", True)])
    r = save(A, [("admin", "points.limits", True)])
    check("an admin can't change permissions", r.get("error") == "not_admin" and not A.rpc("has_perm", "points.limits"), r)
    err = expect_error(lambda: A.c.execute("update public.role_permissions set granted = true"))
    check("no one changes the table directly", err and "permission denied" in err, err)
    err = expect_error(lambda: A.c.execute("select * from public.role_permissions").fetchall())
    check("no one reads the table directly", err and "permission denied" in err, err)
    n = A.c.execute("select count(*) from public.permission_changes").fetchone()[0]
    check("admins don't see the permission log", n == 0, n)
    n = S.c.execute("select count(*) from public.permission_changes").fetchone()[0]
    check("Super Admins see the permission log", n >= 3, n)
    err = expect_error(lambda: A.rpc("member_has_perm", ad_id, "clients.view"))
    check("the Edge Function's check isn't callable from the site", err and "permission denied" in err, err)
    check("the Edge Function's check works with the service key",
          Member(sa_id, role="service_role").rpc("member_has_perm", ad_id, "members.reset_password") is True)

    # --- Every permission is checked in the database -------------------------------------------
    for x in (A, M):
        x.rpc("points_set_pin", PW, PIN)
    save(S, [("admin", "points.freeze", False)])
    r = A.rpc("points_admin_freeze", m_id, True, "test")
    check("with Freeze off, an admin can't freeze", r.get("error") == "not_admin", r)
    save(S, [("admin", "points.freeze", True)])
    r = A.rpc("points_admin_freeze", m_id, True, "test")
    check("with Freeze on again, they can", r.get("ok"), r)
    A.rpc("points_admin_freeze", m_id, False, "test")
    save(S, [("admin", "clients.view", False)])
    n = A.c.execute("select count(*) from public.profiles").fetchone()[0]
    check("with Clients off, an admin sees only their own profile", n == 1, n)
    save(S, [("admin", "clients.view", True)])
    n = A.c.execute("select count(*) from public.profiles").fetchone()[0]
    check("with Clients on, they see everyone", n >= 5, n)
    save(S, [("admin", "news.post", False)])
    err = expect_error(lambda: A.c.execute("insert into public.news_posts (title, body) values ('Hello all', 'Body text here')"))
    check("with Post news off, an admin can't post", err and "row-level security" in err, err)
    save(S, [("admin", "news.post", True)])
    save(S, [("admin", "settings.whatsapp", False)])
    n = A.c.execute("update public.site_settings set whatsapp_number = '6599999999'").rowcount
    check("with the WhatsApp setting off, an admin's change does nothing", n == 0, n)
    save(S, [("admin", "settings.whatsapp", True)])
    save(S, [("admin", "members.approve", False)])
    err = expect_error(lambda: A.rpc("set_member_status", p_id, "approved"))
    check("with Approve off, an admin can't approve", err and "permission" in err, err)
    save(S, [("admin", "members.approve", True)])
    r = A.rpc("points_admin_set_settings", json.dumps({"max_per_transfer": 5}))
    check("admins can't change limits by default", r.get("error") == "super_admin_only", r)
    r = A.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": False}))
    check("admins can still pause transfers", r.get("ok"), r)
    S.rpc("points_admin_set_settings", json.dumps({"transfers_enabled": True}))
    save(S, [("member", "points.send", False)])
    r = M.rpc("points_create_gift", 1, None, None, PIN, k())
    check("with Send off, a member can't send", r.get("error") == "not_admin", r)
    save(S, [("member", "points.send", True)])
    # A Super Admin is still protected from admins who hold "Give or remove admin access".
    err = expect_error(lambda: A.rpc("set_member_admin", sa_id, False))
    check("an admin can't remove a Super Admin's admin access", err and "Super Admin" in err, err)
    err = expect_error(lambda: A.rpc("set_member_status", dev_id, "rejected"))
    check("an admin can't reject the Developer", err and "Super Admin" in err, err)

    # --- Reset ------------------------------------------------------------------------------------
    r = S.rpc("permissions_reset", "Back to the start")
    check("Reset puts the admin column back", r.get("ok") and not A.rpc("has_perm", "members.admin"), r)

    # --- Earth Card ID 0 --------------------------------------------------------------------------
    err = expect_error(lambda: D.c.execute("update public.profiles set member_no = 0 where id = %s", (dev_id,)))
    check("no one moves an ID from the site", err is not None, err)
    err = expect_error(lambda: o.execute("update public.profiles set member_no = 0 where id = %s", (dev_id,)))
    check("the owner can't move an ID by mistake", err and "cannot be changed" in err, err)
    with o.transaction():
        o.execute("select set_config('anchorclub.renumber', 'on', true)")
        o.execute("update public.profiles set member_no = 0 where id = %s", (dev_id,))
    check("the owner can move an ID to 0 on purpose",
          o.execute("select member_no from public.profiles where id = %s", (dev_id,)).fetchone()[0] == 0)
    row = o.execute("select old_value, new_value from public.member_changes where member_id = %s and field = 'card_id'",
                    (dev_id,)).fetchone()
    check("the move is in the change log", row is not None and row[1] == "00000000", row)
    err = expect_error(lambda: o.execute("update public.profiles set member_no = 5 where id = %s", (sa_id,)))
    check("the switch only lasts for that one go", err and "cannot be changed" in err, err)
    check("points_my shows ID 0, the role and the permissions",
          (lambda r: r["member_no"] == 0 and r["role"] == "developer" and len(r["permissions"]) == 30
           and r["is_developer"] is True)(D.rpc("points_my")))
    D.rpc("points_set_pin", PW, PIN)
    D.rpc("points_admin_adjust", m_id, 5, "Points to send", PIN, k())
    r = M.rpc("points_create_gift", 1, "For ID 0", 0, PIN, k())
    check("a Send code can be for Earth Card ID 0", r.get("ok"), r)

    # --- The five elements -----------------------------------------------------------------------
    types = dict(o.execute("select type::text, points from public.membership_types").fetchall())
    check("five elements with 1M, 3M, 7M, 10M, 12M",
          types == {"gold": 1_000_000, "wood": 3_000_000, "water": 7_000_000, "fire": 10_000_000, "earth": 12_000_000}, types)
    check("new members start at Gold",
          o.execute("select membership_type::text from public.profiles where email = 'sneak@test.local'").fetchone()[0] == "gold")
    o.execute(open("supabase/migrations/014_roles_permissions.sql").read())
    o.execute("select public._pt_credit_type(%s)", (m_id,))
    note = o.execute("select note from public.point_ledger where member_id = %s and kind = 'type_issue'", (m_id,)).fetchone()
    check("the history says Membership: 金 Gold", note == ("Membership: 金 Gold",), note)

    # --- Super Admins have no element ------------------------------------------------------------
    err = expect_error(lambda: D.rpc("set_member_type", sa_id, "earth"))
    check("nobody sets a Super Admin's element", err and "all elements" in err, err)
    added = o.execute("select public._pt_credit_type(%s)", (sa_id,)).fetchone()[0]
    check("a Super Admin gets no membership points", added == 0
          and o.execute("select balance from public.point_accounts where member_id = %s", (sa_id,)).fetchone()[0] == 0, added)

    print(f"\n{len(PASSED)} passed, {len(FAILED)} failed")
    if FAILED:
        print("Failed:", ", ".join(FAILED))
        sys.exit(1)


if __name__ == "__main__":
    main()
