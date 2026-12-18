"""Rule tests for supabase/migrations/010_news.sql (News & Affairs posts).

Runs against a LOCAL Postgres test database only (see run_news_tests.sh), never the
live Supabase project. Each call runs as the "authenticated" (or "anon") role with
auth.uid() set, the same way Supabase's API runs a member's request.
"""
import json
import os
import sys

import psycopg

DSN = os.environ.get("NEWS_TEST_DSN", "dbname=newstest")
PASSED, FAILED = [], []


def check(name, cond, detail=""):
    (PASSED if cond else FAILED).append(name)
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else f"  -> {detail}"))


def owner():
    return psycopg.connect(DSN, autocommit=True)


def make_member(o, email, name, status="approved", admin=False):
    meta = json.dumps({"name": name, "phone": "+6512345678", "consent": True})
    uid = o.execute(
        "insert into auth.users (email, raw_user_meta_data) values (%s, %s::jsonb) returning id",
        (email, meta),
    ).fetchone()[0]
    o.execute("update public.profiles set status = %s, is_admin = %s where id = %s", (status, admin, uid))
    return str(uid)


class As:
    def __init__(self, uid=None):
        self.c = psycopg.connect(DSN, autocommit=True)
        if uid:
            self.c.execute("set role authenticated")
            self.c.execute("select set_config('request.jwt.claim.sub', %s, false)", (uid,))
        else:
            self.c.execute("set role anon")

    def q(self, sql, *args):
        return self.c.execute(sql, args)

    def rows(self, sql, *args):
        return self.c.execute(sql, args).fetchall()


def err(fn):
    try:
        fn()
        return None
    except psycopg.Error as e:
        return str(e).splitlines()[0]


def main():
    o = owner()
    admin = make_member(o, "admin@test.local", "Admin One", admin=True)
    admin2 = make_member(o, "admin2@test.local", "Admin Two", admin=True)
    member = make_member(o, "member@test.local", "Member One")
    waiting = make_member(o, "waiting@test.local", "Waiting One", status="pending")
    rejected = make_member(o, "rejected@test.local", "Rejected One", status="rejected")
    waiting_admin = make_member(o, "wadmin@test.local", "Waiting Admin", status="pending", admin=True)

    A, A2, M, W, R, WA, V = As(admin), As(admin2), As(member), As(waiting), As(rejected), As(waiting_admin), As()

    # Posting
    pid = A.rows("insert into public.news_posts (title, body) values ('  Year-end gathering ', 'All welcome.') returning id")[0][0]
    row = o.execute("select title, created_by, created_by_name, updated_at from public.news_posts where id = %s", (pid,)).fetchone()
    check("admin can post", row is not None)
    check("database fills in who posted", str(row[1]) == admin and row[2] == "Admin One", row)
    check("title is trimmed", row[0] == "Year-end gathering", row)
    check("a new post has no edit time", row[3] is None, row)

    e = err(lambda: A.q("insert into public.news_posts (title, body, created_by) values ('x', 'y', %s)", member))
    check("can't post in someone else's name", e is not None and "permission denied" in e, e)
    e = err(lambda: A.q("insert into public.news_posts (title, body, created_at) values ('x', 'y', '2020-01-01')"))
    check("can't back-date a post", e is not None and "permission denied" in e, e)

    e = err(lambda: M.q("insert into public.news_posts (title, body) values ('Hi', 'from a member')"))
    check("member can't post", e is not None and "row-level security" in e, e)
    e = err(lambda: WA.q("insert into public.news_posts (title, body) values ('Hi', 'from a waiting admin')"))
    check("admin waiting for approval can't post", e is not None and "row-level security" in e, e)
    e = err(lambda: V.q("insert into public.news_posts (title, body) values ('Hi', 'visitor')"))
    check("visitor can't post", e is not None and "permission denied" in e, e)

    # Sizes
    check("empty title refused", err(lambda: A.q("insert into public.news_posts (title, body) values ('   ', 'x')")) is not None)
    check("title over 120 characters refused", err(lambda: A.q("insert into public.news_posts (title, body) values (%s, 'x')", "t" * 121)) is not None)
    check("empty text refused", err(lambda: A.q("insert into public.news_posts (title, body) values ('t', '  ')")) is not None)
    check("text over 5000 characters refused", err(lambda: A.q("insert into public.news_posts (title, body) values ('t', %s)", "b" * 5001)) is not None)
    check("5000 characters allowed", err(lambda: A.q("delete from public.news_posts where id = (select id from public.news_posts where title = 'long')") or A.q("insert into public.news_posts (title, body) values ('long', %s)", "b" * 5000)) is None)
    A.q("delete from public.news_posts where title = 'long'")

    # Reading
    check("approved member reads posts", len(M.rows("select id from public.news_posts")) == 1)
    check("member waiting for approval reads nothing", len(W.rows("select id from public.news_posts")) == 0)
    check("rejected member reads nothing", len(R.rows("select id from public.news_posts")) == 0)
    e = err(lambda: V.rows("select id from public.news_posts"))
    check("visitor can't read", e is not None and "permission denied" in e, e)

    # Members can't change or delete
    n = M.q("update public.news_posts set title = 'hacked' where id = %s", pid).rowcount
    check("member can't edit", n == 0)
    n = M.q("delete from public.news_posts where id = %s", pid).rowcount
    check("member can't delete", n == 0)
    n = W.q("update public.news_posts set pinned = true where id = %s", pid).rowcount
    check("waiting member can't pin", n == 0)

    # Editing by another admin
    n = A2.q("update public.news_posts set body = 'All members welcome.' where id = %s", pid).rowcount
    row = o.execute("select body, created_by_name, updated_at, updated_by_name from public.news_posts where id = %s", (pid,)).fetchone()
    check("another admin can edit", n == 1 and row[0] == "All members welcome.", row)
    check("edit keeps the first poster", row[1] == "Admin One", row)
    check("edit records who and when", row[2] is not None and row[3] == "Admin Two", row)
    first_edit = row[2]
    A.q("update public.news_posts set pinned = true where id = %s", pid)
    row = o.execute("select pinned, updated_at, updated_by_name from public.news_posts where id = %s", (pid,)).fetchone()
    check("pinning works and isn't counted as an edit", row[0] is True and row[1] == first_edit and row[2] == "Admin Two", row)
    e = err(lambda: A.q("update public.news_posts set created_by_name = 'Someone' where id = %s", pid))
    check("can't change who posted", e is not None and "permission denied" in e, e)
    e = err(lambda: A.q("update public.news_posts set created_at = now() - interval '1 year' where id = %s", pid))
    check("can't change the post date", e is not None and "permission denied" in e, e)

    # Order: pinned first, then newest
    A.q("insert into public.news_posts (title, body) values ('Newer', 'text')")
    titles = [r[0] for r in M.rows("select title from public.news_posts order by pinned desc, created_at desc")]
    check("pinned post comes first", titles == ["Year-end gathering", "Newer"], titles)

    # An admin who loses admin access can't post any more
    o.execute("update public.profiles set is_admin = false where id = %s", (admin2,))
    e = err(lambda: A2.q("insert into public.news_posts (title, body) values ('x', 'y')"))
    check("former admin can't post", e is not None, e)
    check("former admin can't delete", A2.q("delete from public.news_posts").rowcount == 0)
    check("former admin still reads as a member", len(A2.rows("select id from public.news_posts")) == 2)

    # Deleting
    n = A.q("delete from public.news_posts where title = 'Newer'").rowcount
    check("admin can delete", n == 1)

    # A post stays when the member who wrote it is removed
    o.execute("delete from auth.users where id = %s", (admin,))
    row = o.execute("select created_by, created_by_name from public.news_posts where id = %s", (pid,)).fetchone()
    check("post stays after its poster's account is deleted", row is not None and row[0] is None and row[1] == "Admin One", row)

    print(f"\n{len(PASSED)} passed, {len(FAILED)} failed")
    sys.exit(1 if FAILED else 0)


if __name__ == "__main__":
    main()
