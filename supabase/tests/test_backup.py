"""Fills a project, or compares a restored one with what was there. Run by run_backup_tests.sh."""
import json, sys, uuid

from local_project import AUTH, PIN, PW, Person, check, finish, http, sql

key = lambda: str(uuid.uuid4())
mode, file = sys.argv[1:]
WHO = ("dev", "admin", "ali", "bo")


class Again(Person):
    """Somebody who was there before: only logs in, with the password of then."""

    def __init__(self, email):
        s, r = http("POST", AUTH + "/token?grant_type=password", {"email": email, "password": PW})
        assert s == 200, (email, r)
        self.id, self.token = r["user"]["id"], r["access_token"]


def picture(people):
    """What each of them sees, and how many rows every table has."""
    seen = {n: {"permissions": sorted(p.rpc("my_permissions")), "points": {k: v for k, v in p.rpc("points_my").items() if k not in ("now", "server_time")},
                "news": p.get("news_posts?select=title,body")} for n, p in people.items()}
    tables = sql("-c", "select relname from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' order by 1").split()
    # Not what the API program and a login count themselves.
    rows = {t: sql("-c", f"select count(*) || ' ' || coalesce(md5(string_agg(x::text, '' order by x::text)), '') from public.{t} x") for t in tables}
    return {"seen": seen, "rows": rows}


if mode == "fill":
    p = {"dev": Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer"), "admin": Person("admin@demo.test", "Admin Two", "is_admin"),
         "ali": Person("ali@demo.test", "Ali Four"), "bo": Person("bo@demo.test", "Bo O'Five; drop table")}
    for x in p.values():
        assert x.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
    give = p["dev"].rpc("points_admin_adjust", target=p["ali"].id, amount=500, reason="Helped the club", pin=PIN, idem_key=key())
    assert give.get("ok"), give
    gift = p["ali"].rpc("points_create_gift", amount=120, note="Thanks", for_member_no=None, pin=PIN, idem_key=key())
    assert p["bo"].rpc("points_claim", code=gift["qr"], idem_key=key())["ok"]
    assert p["dev"].post("news_posts", {"title": "Hello", "body": "Line one\nLine two \\. and 'quotes' 金"})[0] == 201
    assert p["dev"].rpc("feature_set", feature_key="offers", turn_on=False, reason="Not yet")["ok"]
    assert p["dev"].rpc("permissions_save", changes=[{"role": "admin", "key": "news.post", "on": False}], reason="A test")["ok"]
    json.dump(picture(p), open(file, "w"))
else:
    before = json.load(open(file))
    p = {n: Again(f"{n}@demo.test") for n in WHO}
    check("everybody logs in with the same password", len(p) == 4)
    now = picture(p)
    for n in WHO:
        check(f"{n} sees the same as before", now["seen"][n] == before["seen"][n], (before["seen"][n], now["seen"][n]))
    different = [t for t in before["rows"] if before["rows"][t] != now["rows"].get(t)]
    check(f"every one of the {len(before['rows'])} tables has the same rows", not different, different)
    balance = lambda n: p[n].rpc("points_my")["balance"]
    check("the balances", (balance("ali"), balance("bo")) == (380, 120))
    gift = p["bo"].rpc("points_create_gift", amount=20, note=None, for_member_no=None, pin=PIN, idem_key=key())
    check("the points PIN works, and points move on", gift.get("ok") and p["ali"].rpc("points_claim", code=gift["qr"], idem_key=key())["ok"] and balance("ali") == 400, gift)
    check("a new member joins, with a new number", len({Person("new@demo.test", "New One").id, *[x.id for x in p.values()]}) == 5
          and sql("-c", "select count(distinct member_no) = count(*) from public.profiles") == "t")
    finish()
