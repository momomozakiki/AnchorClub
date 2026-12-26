"""Tests for supabase/migrations/016_member_card.sql (display name, card design).

Runs against a LOCAL Postgres test database only (see run_member_card_tests.sh),
never the live Supabase project. Members' calls run as the "authenticated" role
with auth.uid() set, the way Supabase's API runs them.
"""

import json
import sys
import uuid

import psycopg

from test_points import DSN, FAILED, PASSED, Member, check, expect_error, make_member, owner

PW, PIN = "Secret-pass-1", "482916"
DESIGNS = ("deep_sky", "open_sky", "my_element", "clean_white", "earth_night")


def k():
    return str(uuid.uuid4())


def role_connection(role, uid=""):
    c = psycopg.connect(DSN, autocommit=True)
    c.execute(f"set role {role}")
    c.execute("select set_config('request.jwt.claim.sub', %s, false)", (uid,))
    return c


def main():
    o = owner()
    sa_id = make_member(o, "sa@test.local", "Sam Super", admin=True)
    adm_id = make_member(o, "adm@test.local", "Amy Admin", admin=True)
    a_id = make_member(o, "alice@test.local", "Alice Tan")
    b_id = make_member(o, "bob@test.local", "Bob Member")
    f_id = make_member(o, "frozen@test.local", "Fred Frozen")
    p_id = make_member(o, "pending@test.local", "Pending Pat", approved=False)
    o.execute("update public.profiles set is_super_admin = true where id = %s", (sa_id,))
    o.execute("update public.point_accounts set frozen = true where member_id = %s", (f_id,))
    SA, ADM, A, B, F, P = (Member(u) for u in (sa_id, adm_id, a_id, b_id, f_id, p_id))

    def col(uid, name):
        return o.execute(f"select {name} from public.profiles where id = %s", (uid,)).fetchone()[0]

    def name_of(uid):
        return col(uid, "display_name")

    def design_of(uid):
        return col(uid, "card_design")

    def others(uid, changed="display_name"):
        return o.execute("select to_jsonb(p) - %s::text from public.profiles p where id = %s", (changed, uid)).fetchone()[0]

    def everyone_else(uid):
        return o.execute("select jsonb_agg(to_jsonb(p) order by id) from public.profiles p where id <> %s", (uid,)).fetchone()[0]

    def log_lines():
        return o.execute("select count(*) from public.member_changes").fetchone()[0]

    check("members start with no display name and the deep_sky card",
          all(name_of(u) is None and design_of(u) == "deep_sky" for u in (sa_id, adm_id, a_id, b_id, f_id, p_id)))

    # --- Display name: set, change, clear, trim -----------------------------------
    before, rest, changes = others(a_id), everyone_else(a_id), log_lines()
    r = A.rpc("set_display_name", "Ally")
    check("set", r == {"ok": True, "display_name": "Ally"} and name_of(a_id) == "Ally", r)
    r = A.rpc("set_display_name", "Ally T")
    check("change", r["ok"] and name_of(a_id) == "Ally T", r)
    r = A.rpc("set_display_name", "  \t Ah \u3000\n  Ling\u00a0 ")
    check("trims and collapses spaces", r.get("display_name") == "Ah Ling" and name_of(a_id) == "Ah Ling", r)
    for label, value in (("empty", ""), ("only spaces", "  \u3000 "), ("null", None)):
        A.rpc("set_display_name", "Ally")
        r = A.rpc("set_display_name", value)
        check(f"{label} clears it", r == {"ok": True, "display_name": None} and name_of(a_id) is None, r)

    # --- Display name: length and characters --------------------------------------
    r = A.rpc("set_display_name", "x" * 30)
    check("30 characters accepted", r["ok"] and name_of(a_id) == "x" * 30, r)
    r = A.rpc("set_display_name", "y" * 31)
    check("31 characters refused", r.get("error") == "too_long" and name_of(a_id) == "x" * 30, r)
    r = A.rpc("set_display_name", "  " + "z" * 30 + "  ")
    check("length counted after trimming", r["ok"], r)
    r = A.rpc("set_display_name", "陈小明")
    check("Chinese accepted", r.get("display_name") == "陈小明" and name_of(a_id) == "陈小明", r)
    r = A.rpc("set_display_name", "界" * 30)
    check("30 Chinese characters accepted", r["ok"], r)
    A.rpc("set_display_name", "Ally")
    for code in (0x01, 0x7F, 0x85, 0xAD, 0x61C, 0x200B, 0x200D, 0x200F, 0x2028, 0x202E, 0x2066, 0x3164, 0xFEFF):
        r = A.rpc("set_display_name", "Al" + chr(code) + "ly")
        check(f"hidden character U+{code:04X} refused",
              r.get("error") == "hidden_characters" and r.get("message") and name_of(a_id) == "Ally", r)
    for text in ("Earth Card", "earth  card", "EARTHCARD", "My earth\u3000card", "Ｅａｒｔｈ Ｃａｒｄ",
                 "A (Earth Card 1)"):
        r = A.rpc("set_display_name", text)
        check(f"{text!r} refused", r.get("error") == "reserved_words" and name_of(a_id) == "Ally", r)

    check("display name: own other columns untouched", others(a_id) == before)
    check("display name: other members' rows untouched", everyone_else(a_id) == rest)

    # --- Card design ----------------------------------------------------------------
    before = others(a_id, "card_design")
    for design in DESIGNS:
        r = A.rpc("set_card_design", design)
        check(f"design {design} accepted", r == {"ok": True, "card_design": design} and design_of(a_id) == design, r)
    for design in ("gold", "", "Deep_Sky", " deep_sky", None):
        r = A.rpc("set_card_design", design)
        check(f"design {design!r} refused",
              r.get("error") == "bad_design" and r.get("message") and design_of(a_id) == "earth_night", r)
    check("card design: own other columns untouched", others(a_id, "card_design") == before)
    check("card design: other members' rows untouched", everyone_else(a_id) == rest)
    check("no change-log lines", log_lines() == changes)
    r = SA.rpc("set_card_design", "my_element")
    check("Super Admin (no element) refused my_element",
          r.get("error") == "bad_design" and "element" in r["message"] and design_of(sa_id) == "deep_sky", r)
    r = SA.rpc("set_card_design", "earth_night")
    check("Super Admin can choose another design", r["ok"] and design_of(sa_id) == "earth_night", r)
    err = expect_error(lambda: o.execute("update public.profiles set card_design = 'gold' where id = %s", (a_id,)))
    check("constraint refuses an unknown design", err and "profiles_card_design_known" in err, err)

    # --- Who may call, and direct writes -------------------------------------------
    A.rpc("set_display_name", "Ally")
    A.rpc("set_card_design", "open_sky")
    for fn, value in (("set_display_name", "Nobody"), ("set_card_design", "clean_white")):
        r = role_connection("authenticated").execute(f"select public.{fn}(%s::text)", (value,)).fetchone()[0]
        check(f"{fn}: not signed in refused", r.get("error") == "not_signed_in", r)
        r = role_connection("authenticated", str(uuid.uuid4())).execute(
            f"select public.{fn}(%s::text)", (value,)).fetchone()[0]
        check(f"{fn}: a login without a member row refused", r.get("error") == "no_profile", r)
        for role in ("anon", "service_role"):
            err = expect_error(lambda: role_connection(role, a_id).execute(f"select public.{fn}(%s::text)", (value,)))
            check(f"{fn}: {role} can't run it", err and "permission denied" in err, err)
    for column, value in (("display_name", "Hack"), ("card_design", "clean_white")):
        for who, m, target in (("member on own row", A, a_id), ("member on another row", A, b_id),
                               ("admin on another row", ADM, b_id), ("Super Admin on another row", SA, b_id)):
            err = expect_error(lambda: m.sql(f"update public.profiles set {column} = %s where id = %s", value, target))
            check(f"direct {column} update refused: {who}", err and "permission denied" in err, err)
        # The second lock: a column right given by mistake still doesn't open it.
        o.execute(f"grant update ({column}) on public.profiles to authenticated")
        err = expect_error(lambda: A.sql(f"update public.profiles set {column} = %s where id = %s", value, a_id))
        check(f"guard refuses direct {column} update even with a column right",
              err and "only change your phone" in err, err)
        A.sql(f"update public.profiles set {column} = %s where id = %s", value, b_id)
        o.execute(f"revoke update ({column}) on public.profiles from authenticated")
    check("nothing was written by those",
          (name_of(a_id), design_of(a_id), name_of(b_id), design_of(b_id)) == ("Ally", "open_sky", None, "deep_sky"))

    # --- Registered name is fixed after joining; phone is not ------------------------
    check("sign-up stores the registered name", (col(a_id, "name"), col(adm_id, "name")) == ("Alice Tan", "Amy Admin"))
    people = (("member", A, a_id), ("admin", ADM, adm_id), ("Super Admin", SA, sa_id))
    names = [col(u, "name") for _, _, u in people]
    for who, m, uid in people:
        err = expect_error(lambda: m.sql("update public.profiles set name = 'New Name' where id = %s", uid))
        check(f"{who} can't change own registered name", err and "permission denied" in err, err)
        err = expect_error(lambda: m.sql("update public.profiles set phone = '+6598765432' where id = %s", uid))
        check(f"{who} can change own phone", err is None and col(uid, "phone") == "+6598765432", err)
    o.execute("grant update (name) on public.profiles to authenticated")
    for who, m, uid in people:
        err = expect_error(lambda: m.sql("update public.profiles set name = 'New Name' where id = %s", uid))
        check(f"guard refuses {who} name change even with a column right", err and "only change your phone" in err, err)
    o.execute("revoke update (name) on public.profiles from authenticated")
    check("registered names unchanged", [col(u, "name") for _, _, u in people] == names)
    o.execute("grant select, update on public.profiles to service_role")
    for who, c in (("service role", role_connection("service_role")), ("database owner", o)):
        err = expect_error(lambda: c.execute("update public.profiles set name = 'Bob Fixed' where id = %s", (b_id,)))
        check(f"{who} can correct a registered name", err is None and col(b_id, "name") == "Bob Fixed", err)
        o.execute("update public.profiles set name = 'Bob Member' where id = %s", (b_id,))

    # --- Every kind of account ------------------------------------------------------
    for who, m, uid in (("frozen", F, f_id), ("pending", P, p_id), ("admin", ADM, adm_id), ("Super Admin", SA, sa_id)):
        before = o.execute("select to_jsonb(p) - 'display_name' - 'card_design' from public.profiles p where id = %s",
                           (uid,)).fetchone()[0]
        r, d = m.rpc("set_display_name", "Nick"), m.rpc("set_card_design", "clean_white")
        after = o.execute("select to_jsonb(p) - 'display_name' - 'card_design' from public.profiles p where id = %s",
                          (uid,)).fetchone()[0]
        check(f"{who} account can set both",
              r["ok"] and d["ok"] and name_of(uid) == "Nick" and design_of(uid) == "clean_white" and after == before,
              (r, d))
    err = expect_error(lambda: o.execute("update public.profiles set display_name = %s where id = %s", (" padded ", a_id)))
    check("constraint refuses untrimmed text", err and "profiles_display_name_plain" in err, err)
    err = expect_error(lambda: o.execute("update public.profiles set display_name = '' where id = %s", (a_id,)))
    check("constraint refuses empty text", err and "profiles_display_name_plain" in err, err)
    err = expect_error(lambda: o.execute("update public.profiles set status = 'approved' where id = %s", (p_id,)))
    check("existing triggers still work on a member with both set", err is None, err)

    # --- Money screens keep the registered name -------------------------------------
    for m in (SA, ADM, A):
        m.rpc("points_set_pin", PW, PIN)
    SA.rpc("points_admin_set_settings", json.dumps({"actions_per_minute": 600}))
    for m, nick in ((SA, "Nick SA"), (ADM, "Nick Admin"), (A, "Nick A"), (B, "Nick B")):
        m.rpc("set_display_name", nick)
    label = o.execute("select public._pt_label(%s)", (b_id,)).fetchone()[0]
    check("_pt_label shows the registered name", label.startswith("Bob Member (Earth Card ID No. "), label)

    stock_code = ADM.rpc("points_create_stock_request", 1000, None, k())["qr"]
    r = SA.rpc("points_preview", stock_code)
    check("stock preview shows the registered name", r["ok"] and r["other"].startswith("Amy Admin ("), r)
    r = SA.rpc("points_topup_pay", stock_code, PIN, k())
    check("stock given", r["ok"], r)
    top = A.rpc("points_create_request", 300, None, k())["qr"]
    r = ADM.rpc("points_preview", top)
    check("top-up preview shows the registered name", r["ok"] and r["other"].startswith("Alice Tan ("), r)
    r = ADM.rpc("points_topup_pay", top, PIN, k())
    check("top-up done", r["ok"], r)
    req = B.rpc("points_create_request", 100, None, k())["qr"]
    r = A.rpc("points_preview", req)
    check("transfer preview shows the registered name", r["ok"] and r["other"].startswith("Bob Member ("), r)
    r = A.rpc("points_pay", req, PIN, k())
    check("transfer done", r["ok"], r)
    labels = [row[0] for row in o.execute(
        "select counterparty_label from public.point_ledger where counterparty_label is not null "
        "union all select used_by_label from public.point_codes where used_by_label is not null").fetchall()]
    check("ledger and codes keep registered names",
          labels and not any("Nick" in x for x in labels)
          and all(any(x.startswith(n + " (") for x in labels) for n in ("Alice Tan", "Bob Member", "Amy Admin")), labels)
    history = json.dumps([A.rpc("points_my"), ADM.rpc("points_my"), B.rpc("points_my")])
    check("history shown to members has no display name", "Bob Member" in history and "Nick" not in history, history[:300])

    print(f"\n{len(PASSED)} passed, {len(FAILED)} failed")
    sys.exit(1 if FAILED else 0)


if __name__ == "__main__":
    main()
