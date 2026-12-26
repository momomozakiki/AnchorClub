"""Member companies from the first typed word to the way back, run by run_company_tests.sh on a throwaway local project."""
import json, time
from concurrent.futures import ThreadPoolExecutor

from local_project import AUTH, REST, Person, check, finish, http, own, sql, step

STEP = "supabase/migrations/018_member_companies.sql"
UNDO = "supabase/undo/018_member_companies.sql"

dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Person("admin@demo.test", "Admin Two", "is_admin")
admin2 = Person("admin2@demo.test", "Admin Three", "is_admin")
amy = Person("amy@demo.test", "Amy Registered")      # a lawyer who lists a company
bo = Person("bo@demo.test", "Bo Registered")         # a member who looks for one
everyone = [dev, admin, admin2, amy, bo]
before = {p.id: p.rpc("my_permissions") for p in everyone}

law = {"name": "Amy Law LLC", "fields": ["legal"], "about": "Contracts and company set-up for small businesses.",
       "services": [{"name": "Contract review", "about": "Within 3 days"}, {"name": "Company set-up"}],
       "area": "Singapore", "contact_name": "Amy Tan", "phone": "+65 8111 0001", "whatsapp": "+65 8111 0002",
       "email": "hello@amylaw.example", "website": "www.amylaw.example/contact"}
PRIVATE = {"contact_name", "phone", "whatsapp", "email", "website"}

save = lambda p, c, target=None: p.rpc("company_save", target=target, content=c)
names = lambda p: [c["name"] for c in p.rpc("companies_list").get("companies", [{"name": "refused"}])]
opened = lambda p, i: p.rpc("company_open", target=i)
mine = lambda p, i: next((c for c in p.rpc("my_companies")["companies"] if c["id"] == i), None)
queue = lambda p, i: next((c for c in p.rpc("companies_to_check")["companies"] if c["id"] == i), None)


def decide(p, i, decision, reason=None, rev=None):
    return p.rpc("company_check", target=i, seen_rev=queue(admin, i)["rev"] if rev is None else rev, decision=decision, reason=reason)


# --- The step itself ---------------------------------------------------------------------------------------------------
out = step(STEP, dev, "companies_list")
check("the check at the end says OK for every line", out.count("OK") == 4 and "AGAIN" not in out, out)
gained = lambda p: set(p.rpc("my_permissions")) - set(before[p.id])
check("staff get both permissions, members the one to use it, and nobody loses any",
      [gained(p) for p in everyone] == [{"companies.use", "companies.check"}] * 3 + [{"companies.use"}] * 2
      and all(set(before[p.id]) <= set(p.rpc("my_permissions")) for p in everyone))
check("its switch is there and on", [f["on"] for f in dev.rpc("features_list")["features"] if f["key"] == "companies"] == [True])

# --- The main path -----------------------------------------------------------------------------------------------------
r = save(amy, law)
law_id = r.get("id")
check("a member adds a company, and it waits", r["ok"] and r["state"] == "waiting", r)
check("nobody else sees it yet, and it can't be opened with its ID", names(bo) == [] and opened(bo, law_id)["ok"] is False)
check("its owner sees it waiting", mine(amy, law_id)["state"] == "waiting" and mine(amy, law_id)["live"] is None)
check("staff see one waiting", (admin.rpc("companies_waiting"), bo.rpc("companies_waiting")) == (1, 0))
q = queue(admin, law_id)
check("staff see who owns it and how to reach them", (q["owner"]["name"], q["owner"]["email"], q["owner"]["status"]) == ("Amy Registered", "amy@demo.test", "approved"), q["owner"])
check("staff approve it", decide(admin, law_id, "approve")["ok"] and admin.rpc("companies_waiting") == 0)
listed = bo.rpc("companies_list")["companies"]
check("another member finds it", [c["name"] for c in listed] == ["Amy Law LLC"] and listed[0]["fields"] == ["legal"] and len(listed[0]["services"]) == 2, listed)
check("the list itself holds no contact details", not (PRIVATE & set(listed[0])) and "8111" not in json.dumps(listed), listed)
one = opened(bo, law_id)["company"]
check("opening it shows the contact details the owner typed", (one["phone"], one["whatsapp"], one["email"], one["website"], one["contact_name"]) ==
      ("+65 8111 0001", "+65 8111 0002", "hello@amylaw.example", "https://www.amylaw.example/contact", "Amy Tan"), one)
check("it says whose it is only to the owner", one["mine"] is False and opened(amy, law_id)["company"]["mine"] is True)
sees = json.dumps([bo.rpc("companies_list"), opened(bo, law_id)])
check("a member never gets the owner's own name, email, phone or account ID", not any(x in sees for x in ("Amy Registered", "amy@demo.test", "8111 1111", amy.id)), sees[:300])
found = {f["key"]: f for f in bo.rpc("companies_list")["fields"]}
check("the types of business come with words people look for", len(found) == 24 and "lawyer" in found["legal"]["words"])

# --- Contact details: only what the owner chose ------------------------------------------------------------------------
only_mail = {**law, "phone": "", "whatsapp": "+65 8111 0009", "contact_name": ""}
r = save(amy, only_mail, law_id)
one = opened(bo, law_id)["company"]
check("removing the phone and the person works at once, without a check", r["state"] == "approved" and "phone" not in one and "contact_name" not in one, (r, one))
check("a changed WhatsApp number works at once", one["whatsapp"] == "+65 8111 0009")
check("nothing waits for staff after that", admin.rpc("companies_waiting") == 0)
r = save(amy, {**only_mail, "contact_name": "Amy T."}, law_id)
check("a new person's name waits for a check", r["state"] == "waiting" and "contact_name" not in opened(bo, law_id)["company"])
decide(admin, law_id, "approve")
r = save(amy, {**only_mail, "contact_name": "Ben Lim"}, law_id)
check("a changed person: the old name goes at once, the new one waits", r["state"] == "waiting" and "contact_name" not in opened(bo, law_id)["company"])
save(amy, only_mail, law_id)
check("going back to the approved words needs no check", mine(amy, law_id)["state"] == "approved" and mine(amy, law_id)["draft"] is None)
check("the last way to reach it can't be removed", save(amy, {**law, "phone": "", "whatsapp": "", "email": "", "website": ""}, law_id)["error"] == "not_valid")

# --- An edit to an approved company --------------------------------------------------------------------------------------
edit = {**only_mail, "about": "Now also wills and family matters.", "fields": ["legal", "consulting"]}
check("new words wait", save(amy, edit, law_id)["state"] == "waiting")
one = opened(bo, law_id)["company"]
check("the approved version stays on view meanwhile", one["about"] == law["about"] and one["fields"] == ["legal"])
seen = queue(admin, law_id)["rev"]
save(amy, {**edit, "about": "Something quite different this time."}, law_id)
check("staff can't approve what they haven't seen", decide(admin, law_id, "approve", rev=seen)["error"] == "changed" and opened(bo, law_id)["company"]["about"] == law["about"])
save(amy, edit, law_id)
rev = queue(admin, law_id)["rev"]
save(amy, edit, law_id)
check("sending the same again changes nothing", queue(admin, law_id)["rev"] == rev)
check("sending back needs a reason", decide(admin, law_id, "return", " ")["error"] == "bad_reason")
check("staff send the change back", decide(admin, law_id, "return", "Please name the licence.")["ok"])
m = mine(amy, law_id)
check("the owner reads why, and the approved version is still on view", m["state"] == "returned" and m["note"] == "Please name the licence." and opened(bo, law_id)["company"]["about"] == law["about"])
save(amy, {**edit, "about": "Wills and family matters, licence 123."}, law_id)
check("the owner mends it and staff approve", decide(admin, law_id, "approve")["ok"] and opened(bo, law_id)["company"]["about"].endswith("licence 123."))
check("taking down needs a reason, then nobody sees it", decide(admin, law_id, "take_down")["error"] == "bad_reason"
      and decide(admin, law_id, "take_down", "A member complained.")["ok"] and names(bo) == [] and opened(bo, law_id)["ok"] is False)
check("the owner keeps the words and reads why", mine(amy, law_id)["note"] == "A member complained." and mine(amy, law_id)["draft"]["name"] == "Amy Law LLC")
check("there is nothing more to take down", decide(admin, law_id, "take_down", "Again please")["error"] == "nothing")
check("staff can approve it after all", decide(admin, law_id, "approve")["ok"] and names(bo) == ["Amy Law LLC"])
history = [h["action"] for h in queue(admin, law_id)["history"]]
check("staff see what happened, newest first", history[:4] == ["approved", "taken_down", "approved", "sent"], history)
check("the record holds no contact details", "8111" not in sql("-c", "select coalesce(string_agg(action || coalesce(note, ''), ' '), '') from public.company_changes"))

# --- Hidden by the owner, suspended, removed ----------------------------------------------------------------------------
check("the owner hides it and shows it again, without a check", amy.rpc("company_show", target=law_id, show=False)["ok"] and names(bo) == []
      and opened(bo, law_id)["ok"] is False and amy.rpc("company_show", target=law_id, show=True)["ok"] and names(bo) == ["Amy Law LLC"])
admin.rpc("set_member_status", target=amy.id, new_status="rejected")
check("a suspended member's company is off view at once", names(bo) == [] and opened(bo, law_id)["ok"] is False)
check("and they can't use the feature", amy.rpc("companies_list")["ok"] is False and amy.rpc("my_companies")["ok"] is False and save(amy, law, law_id)["ok"] is False)
save_waiting = sql("-c", f"update public.companies set draft = live, state = 'waiting' where id = '{law_id}' returning 1")
check("theirs aren't counted as waiting", admin.rpc("companies_waiting") == 0)
sql("-c", f"update public.companies set draft = null, state = 'approved' where id = '{law_id}'")
admin.rpc("set_member_status", target=amy.id, new_status="approved")
check("approved again: back as it was", names(bo) == ["Amy Law LLC"])

# --- Who may do what ------------------------------------------------------------------------------------------------------
check("another member can't change, hide or delete it", [save(bo, law, law_id)["error"], bo.rpc("company_show", target=law_id, show=False)["error"],
      bo.rpc("company_delete", target=law_id)["error"]] == ["not_found"] * 3)
check("staff can't change a member's words", save(admin, {**law, "name": "Hacked"}, law_id)["error"] == "not_found")
check("a member can't check or see the staff list", bo.rpc("companies_to_check")["error"] == "not_admin"
      and bo.rpc("company_check", target=law_id, seen_rev=1, decision="take_down", reason="Because")["error"] == "not_admin")
for t, col in (("companies", "id"), ("company_changes", "action"), ("company_fields", "key")):
    codes = [http("GET", f"{REST}/{t}", token=p.token)[0] for p in (bo, dev)] + [http("GET", f"{REST}/{t}")[0], bo.post(t, {})[0],
             http("PATCH", f"{REST}/{t}?{col}=not.is.null", {col: None}, bo.token)[0], http("DELETE", f"{REST}/{t}?{col}=not.is.null", token=bo.token)[0]]
    check(f"nobody reads or writes the table {t} directly", all(c in (401, 403) for c in codes), codes)
calls = {"companies_list": {}, "company_open": {"target": law_id}, "my_companies": {}, "company_save": {"target": None, "content": law},
         "company_show": {"target": law_id, "show": False}, "company_delete": {"target": law_id}, "companies_waiting": {},
         "companies_to_check": {}, "company_check": {"target": law_id, "seen_rev": 1, "decision": "approve", "reason": None}}
codes = [http("POST", f"{REST}/rpc/{f}", a)[0] for f, a in calls.items()]
check("a visitor can call none of the functions", all(c in (401, 403, 404) for c in codes), codes)
helpers = {"_co_clean": {"c": law}, "_co_line": {"t": "x"}, "_co_text": {"t": "x"}, "_co_phone": {"t": "x"}, "_co_log": {"company": law_id, "what": "sent", "why": None},
           "_co_fields": {}, "_co_off": {}, "_perm_lock": {"r": "member", "k": "x"}}
codes = [http("POST", f"{REST}/rpc/{f}", a, bo.token)[0] for f, a in helpers.items()]
check("a member can call none of the helpers", all(c in (401, 403, 404) for c in codes), codes)
s, signed = http("POST", AUTH + "/signup", {"email": "new@demo.test", "password": "Test-pass-1234", "data": {"name": "New Person", "phone": "+65 8111 1111", "nationality": "SG", "consent": True}})
check("somebody who isn't approved yet sees nothing", http("POST", REST + "/rpc/companies_list", {}, signed["access_token"])[1]["ok"] is False
      and http("POST", REST + "/rpc/company_open", {"target": law_id}, signed["access_token"])[1]["ok"] is False)
own_id = save(admin, {**law, "name": "Admin Trading"})["id"]
check("an admin can't approve their own company, another admin can", decide(admin, own_id, "approve")["error"] == "own_company" and decide(admin2, own_id, "approve")["ok"])
dev_id = save(dev, {**law, "name": "Dev Works"})["id"]
check("the Developer may, so a club with one person at the top isn't stuck", decide(dev, dev_id, "approve")["ok"])
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "clients.view", "on": False}], reason="No client list")
o = queue(admin, law_id)["owner"]
check("staff without the Clients list don't get the member's email or phone here", o["email"] is None and o["phone"] is None and o["name"] == "Amy Registered", o)
dev.rpc("permissions_save", changes=[{"role": "admin", "key": "clients.view", "on": True}], reason="Back again")
check("members can lose the permission on the Permissions page, and only that one more", dev.rpc("permissions_save", changes=[
      {"role": "member", "key": "companies.use", "on": False}], reason="Staff try it first")["ok"] and bo.rpc("companies_list")["ok"] is False
      and names(admin) == ["Admin Trading", "Amy Law LLC", "Dev Works"]
      and dev.rpc("permissions_save", changes=[{"role": "member", "key": "companies.check", "on": True}], reason="Try")["error"] == "locked")
dev.rpc("permissions_save", changes=[{"role": "member", "key": "companies.use", "on": True}], reason="Back again")

# --- What may be typed ----------------------------------------------------------------------------------------------------
refused = {
    "no name": {"name": " "}, "a long name": {"name": "x" * 81}, "no type": {"fields": []}, "an unknown type": {"fields": ["spying"]},
    "four types": {"fields": ["legal", "finance", "it", "other"]}, "types that aren't a list": {"fields": "legal"}, "no words": {"about": "short"},
    "too many words": {"about": "x" * 1001}, "no service": {"services": []}, "a service without a name": {"services": [{"name": "", "about": "What?"}]},
    "11 services": {"services": [{"name": f"Service {i}"} for i in range(11)]}, "services that aren't a list": {"services": {"name": "x"}},
    "a phone without its country": {"phone": "8111 0001"}, "a phone with letters": {"phone": "+65 CALL-ME"}, "a short phone": {"phone": "+65 12"},
    "words in WhatsApp": {"whatsapp": "ask me"}, "an email without @": {"email": "amy.example"}, "an email that adds a receiver": {"email": "a?bcc=x@demo.example"},
    "a script as website": {"website": "javascript:alert(1)"}, "a website with a user name": {"website": "https://anchorclub.com@evil.example"},
    "a file as website": {"website": "file:///etc/passwd"}, "a website with a quote": {"website": 'https://a.example/"onclick="x'},
    "a website with spaces": {"website": "https://a.example/a b"}, "a website that is one word": {"website": "localhost"}, "a long area": {"area": "x" * 81}}
bad = {k: r for k, v in refused.items() if (r := save(bo, {**law, "name": "Bo Test", **v})).get("error") != "not_valid"}
check(f"{len(refused)} wrong entries are refused with a reason", not bad, bad)
check("nothing at all, a list or a huge text is refused", [save(bo, c)["ok"] for c in (None, [], "x", {"name": "x" * 50000})] == [False] * 4)
messy = save(bo, {"name": "  Bo\u202e  Build\u200b  ", "fields": ["construction", "construction", "property"], "about": "Line one here\r\n\r\n\r\n\r\nLine\ttwo  ",
                  "services": [{"name": " Paint "}, {"name": "", "about": ""}], "phone": "+65-(8222) 0001", "area": "", "website": "HTTPS://Example.com",
                  "owner_id": amy.id, "secret": "x", "live": True})
d = mine(bo, messy["id"])["draft"]
check("untidy typing is tidied, and what isn't asked for is dropped", d == {"name": "Bo Build", "fields": ["property", "construction"], "about": "Line one here\n\nLine two",
      "services": [{"name": "Paint"}], "phone": "+65 8222 0001", "website": "HTTPS://Example.com"}, d)
check("the same company twice is refused", save(bo, {**law, "name": "bo build"})["error"] == "same_name")
with ThreadPoolExecutor(8) as pool:
    many = list(pool.map(lambda i: save(bo, {**law, "name": f"Bo {i}"}), range(8)))
check("no more than 5 each, also with 8 taps at once", sum(x["ok"] for x in many) == 4 and len(bo.rpc("my_companies")["companies"]) == 5
      and {x["error"] for x in many if not x["ok"]} == {"too_many"}, many)
check("staff see the longest wait first", [c["draft"]["name"] for c in admin.rpc("companies_to_check")["companies"] if c["state"] == "waiting"][0] == "Bo Build")
sql("-c", f"insert into public.company_changes (company_id, action) select '{messy['id']}', 'sent' from generate_series(1, 60)")
check("60 changes to one company are enough for a day", save(bo, {**law, "name": "Bo Build 2"}, messy["id"])["error"] == "too_fast")
check("the owner deletes one", bo.rpc("company_delete", target=messy["id"])["ok"] and mine(bo, messy["id"]) is None and queue(admin, messy["id"]) is None)

# --- The switch -------------------------------------------------------------------------------------------------------------
check("off: gone for members", dev.set("companies", False)["ok"] and "companies.use" not in bo.rpc("my_permissions") and "companies.use" not in bo.rpc("points_my")["permissions"])
check("off: every call of a member is refused, the owner's and the Developer's too", [p.rpc(f, **a)["ok"] for p in (bo, amy, dev) for f, a in list(calls.items())[:6]] == [False] * 18)
waits = next(c for c in admin.rpc("companies_to_check")["companies"] if c["state"] == "waiting")
check("off: staff can still check", decide(admin, waits["id"], "approve")["ok"])
check("on again: everything is there, the newly approved one too", dev.set("companies", True)["ok"] and names(bo) == sorted(["Admin Trading", "Amy Law LLC", waits["draft"]["name"], "Dev Works"], key=str.lower), names(bo))

# --- An account that is removed, and running files again ----------------------------------------------------------------------
total = lambda: sql("-c", "select count(*) from public.companies")
kept = json.dumps(amy.rpc("my_companies"), sort_keys=True)
dev.set("companies", False)
step(STEP, admin, "companies_to_check")
check("running 018 again keeps companies, the switch and permissions", names(bo) == ["refused"] and dev.set("companies", True)["ok"]
      and json.dumps(amy.rpc("my_companies"), sort_keys=True) == kept)
step("supabase/migrations/017_feature_switches.sql", dev, "features_list")
check("running 017 again does no harm", len(dev.rpc("features_list")["features"]) == 4 and "Amy Law LLC" in names(bo))
sql("-1", "-f", UNDO)
time.sleep(1)
check("the way back: the functions, switch and permissions are gone", all(http("POST", f"{REST}/rpc/{f}", a, dev.token)[0] == 404 for f, a in calls.items())
      and all(set(p.rpc("my_permissions")) == set(before[p.id]) for p in everyone) and len(dev.rpc("features_list")["features"]) == 3)
check("the way back: what members typed is kept, and still closed", int(total()) > 0 and http("GET", REST + "/companies", token=dev.token)[0] in (401, 403))
sql("-1", "-f", UNDO)
check("the way back can be run twice", True)
out = step(STEP, dev, "companies_list")
check("018 after it brings every company back", "AGAIN" not in out and json.dumps(amy.rpc("my_companies"), sort_keys=True) == kept)
sql("-c", f"delete from auth.users where id = '{amy.id}'")
check("a removed member's companies go with the account", "Amy Law LLC" not in names(bo) and queue(admin, law_id) is None)
sql("-c", "create or replace function public._perm_lock(r text, k text) returns boolean language sql immutable as $$ select case when r = 'member' and k <> 'points.send' then false end $$")
check("known trap: 014 run again takes it from members, and 018 run again mends it", "companies.use" not in bo.rpc("my_permissions")
      and "AGAIN" not in step(STEP, dev, "companies_list") and "companies.use" in bo.rpc("my_permissions"))
check("schema.sql, for a new project, holds the same step", own(open(STEP, encoding="utf-8").read()) in open("supabase/schema.sql", encoding="utf-8").read())
finish()
