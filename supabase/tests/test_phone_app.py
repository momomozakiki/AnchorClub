"""The phone app's newest version (026), run by run_phone_app_tests.sh on a throwaway local project."""
from local_project import REST, Person, check, finish, http, sql, step

STEP, UNDO = "supabase/migrations/026_phone_app.sql", "supabase/undo/026_phone_app.sql"
dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin, ali = Person("admin@demo.test", "Admin Three", "is_admin"), Person("ali@demo.test", "Ali Four")
ask = lambda **a: http("POST", REST + "/rpc/app_newest", a)[1]
PRINT = "ab" * 32


def put(who=dev, **a):
    v = {"platform": "android", "version": "0.13.0", "build": 14, "link": "https://example.com/a.apk", "notes": " New ", "print": PRINT.upper(), "oldest": 0, **a}
    return who.rpc("app_version_set", **v)


out = step(STEP, dev, "app_versions_list")
check("the check at the end says OK for every line", out.count("OK") == 3 and "AGAIN" not in out, out)
check("a visitor asks before there is an app: nothing to offer", ask(platform="android") == {"ok": True, "site": None}, ask(platform="android"))
check("only staff with the permission can set it", put(admin)["ok"] is False and put(ali)["ok"] is False and admin.rpc("app_versions_list")["ok"] is False
      and ali.rpc("app_site_set", site="https://evil.example/")["ok"] is False)
check("a visitor can't set or list", all(http("POST", REST + "/rpc/" + f, b)[0] in (401, 403, 404) for f, b in (("app_versions_list", {}), ("app_site_set", {"site": "https://a.example/"}),
      ("app_version_set", {"platform": "android", "version": "1.0.0", "build": 1, "link": "https://a.example/a", "notes": None, "print": None, "oldest": 0}))))
check("nobody reads or writes the tables", all(http(m, REST + t, b, p)[0] in (401, 403) for t in ("/app_versions", "/app_info") for p in (None, ali.token, dev.token)
      for m, b in (("GET", None), ("POST", {}))))
for name, bad in {"version": {"version": "1.2"}, "number": {"build": 0}, "http link": {"link": "http://example.com/a"}, "script link": {"link": "javascript:alert(1)"},
                  "link with a quote": {"link": 'https://example.com/"onclick'}, "print": {"print": "xyz"}, "oldest above newest": {"oldest": 15}, "platform": {"platform": "windows"},
                  "long notes": {"notes": "x" * 501}, "no number": {"build": None}, "no link": {"link": None}}.items():
    r = put(**bad)
    check(f"refused with a reason: {name}", r.get("ok") is False and r["error"] == "not_valid" and r.get("message"), r)
r = put()
check("saved", r.get("ok"), r)
a = ask(platform="android")
check("everybody sees it, tidied", (a["version"], a["build"], a["notes"], a["print"], a["newer"], a["too_old"]) == ("0.13.0", 14, "New", PRINT, False, False), a)
check("no email of staff goes to visitors", "by_email" not in a and "oldest" not in a)
check("iPhone has none", "version" not in ask(platform="iphone"))
check("an older app learns of it, the newest and a newer one don't", [ask(platform="android", build=b)["newer"] for b in (13, 14, 15)] == [True, False, False])
check("the number can't go down", put(build=13)["ok"] is False)
check("a newer one with an oldest", put(version="0.14.0", build=15, oldest=14)["ok"])
check("too old only below the oldest", [ask(platform="android", build=b)["too_old"] for b in (13, 14, 15)] == [True, False, False])
check("the list for staff says who", dev.rpc("app_versions_list")["versions"][0]["by_email"] == "dev@demo.test")
check("the site address, with its last slash added", dev.rpc("app_site_set", site="https://club.example")["ok"] and ask(platform="android")["site"] == "https://club.example/")
check("a wrong site address is refused", all(dev.rpc("app_site_set", site=s)["ok"] is False for s in ("club.example", "http://club.example/", "https://a.example/?x=1", "https://a.example/#x")))
check("switch off: nothing is offered, the site address stays", dev.set("phone_app", False)["ok"] and ask(platform="android", build=1) == {"ok": True, "site": "https://club.example/"})
check("switch on again", dev.set("phone_app", True)["ok"] and ask(platform="android")["version"] == "0.14.0")
check("no app any more", put(version=None)["ok"] and "version" not in ask(platform="android"))
put(version="0.14.0", build=15)
step(STEP, dev, "app_versions_list")
check("running 026 again keeps what is there", ask(platform="android")["version"] == "0.14.0")
sql("-1", "-f", UNDO)
check("the way back", sql("-c", "select count(*) from public.features where key = 'phone_app'") == "0" and sql("-c", "select to_regclass('public.app_versions') is null") == "t")
step(STEP, dev, "app_versions_list")
check("and forward again", put()["ok"])
finish()
