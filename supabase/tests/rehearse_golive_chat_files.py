"""Going live with steps 026 to 032 on a copy at step 025, run by rehearse_golive_chat_files.sh."""
import json, os, subprocess, time, uuid

from chat_phone import Phone
from local_project import PIN, PW, Person, check, finish, sql, step

STEPS = [("026_phone_app", "app_versions_list", 3), ("027_chat_trial", "chat_trial_get", 3), ("028_chat_files", "chat_care_me", 5), ("029_chat_voice", "chat_care_me", 4),
         ("030_chat_direct", "chat_care_me", 5), ("031_chat_more", "chat_care_me", 6), ("032_close_account", "account_close_me", 4)]
key = lambda: str(uuid.uuid4())
lines = lambda out: [x for x in out.splitlines() if "|" in x]
dev = Person("dev@demo.test", "Dev One", "is_admin is_super_admin is_developer")
admin = Person("admin@demo.test", "Admin Two", "is_admin")
amy, ben = Person("amy@demo.test", "Amy Three"), Person("ben@demo.test", "Ben Four")
people = (dev, admin, amy, ben)
for p in people:
    assert p.rpc("points_set_pin", password=PW, new_pin=PIN)["ok"]
sql("-c", "update public.point_settings set actions_per_minute = 600")
dev.rpc("points_sa_stock", target=admin.id, amount=1000, reason="Stock for the counter", pin=PIN, idem_key=key())
sql("-c", "insert into public.promo_codes (code, description, discount_type, discount_value) values ('BEFORE10', 'From before', 'percentage', 10)")

# Two phones with the app of today (0.12.0) and a group, and one message that waits for a phone that is away.
for p in people: p.rpc("chat_agree", rev=1)
A, B, G = Phone(amy), Phone(ben), Phone(admin)
group = key()
assert admin.rpc("chat_open", chat=group, name="Tea circle", colour=0, who="all", people=[amy.id, ben.id])["ok"]
for q in (A, B, G): q.pull()
A.say(group, "From before"); G.pull()
said = 0
def chat_works():
    """The app of before writes and reads, and nobody loses a word."""
    global said
    said += 1
    sql("-c", "delete from public.chat_rate")
    r = B.say(group, f"Number {said}"); G.pull()
    return r["ok"] and G.words(group)[-2 if said == 1 else -1:][-1] == f"Number {said}" and G.words(group)[0] == "From before"

site_n = 0
def site(tag):
    """The website that is live now, against this state."""
    global site_n
    site_n += 1
    r = subprocess.run(["bun", "supabase/tests/site_calls.ts", f"n{site_n}"], capture_output=True, text=True, env=os.environ | {"PW": PW, "PIN": PIN})
    if r.returncode or not r.stdout.strip():
        check(f"{tag}: the website of before ran", False, (r.stdout + r.stderr)[-600:])
        return {}
    return json.loads(r.stdout.strip().splitlines()[-1])


# How an answer looks: its fields, and whether it was refused. The rows themselves grow from run to run.
def shape(x):
    if isinstance(x, dict): return {k: shape(v) for k, v in x.items()}
    if isinstance(x, list): return [shape(x[0])] if x else []
    return x if isinstance(x, str) and x.startswith("REFUSED") else type(x).__name__


def same(a, b):
    """b has everything that a had. An empty list says nothing, and a field that was empty may be filled."""
    if isinstance(a, dict) and isinstance(b, dict): return all(k in b and same(v, b[k]) for k, v in a.items())
    if isinstance(a, list) and isinstance(b, list): return not a or not b or same(a[0], b[0])
    return a == b or "NoneType" in (a, b) and not any(str(x).startswith("REFUSED") for x in (a, b))


tables = sql("-c", "select relname from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' order by 1").split()
SKIP = {"features", "permission_keys", "role_permissions"}      # these get new rows, and are looked at by themselves
cols = {t: sql("-c", f"select string_agg(quote_ident(attname), ', ' order by attnum) from pg_attribute where attrelid = 'public.{t}'::regclass and attnum > 0 and not attisdropped") for t in tables}
data = lambda: {t: sql("-c", f"select count(*) || md5(coalesce(string_agg(x::text, '|' order by x::text), '')) from (select {cols[t]} from public.{t}) x") for t in tables if t not in SKIP}
logins = lambda: sql("-c", "select md5(string_agg(id::text || email || encrypted_password, '|' order by id)) from auth.users")
calls = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, pg_get_function_arguments(p.oid) || ' > ' || pg_get_function_result(p.oid) || has_function_privilege('authenticated', p.oid, 'execute') || has_function_privilege('anon', p.oid, 'execute') from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f' and proname !~ '^_'").splitlines())
funcs = lambda: dict(x.split("\t") for x in sql("-F", "\t", "-c", "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p where pronamespace = 'public'::regnamespace and prokind = 'f'").splitlines())
rules = lambda: sql("-c", "select string_agg(concat_ws(' ', tablename, policyname, cmd, qual, with_check), E'\\n' order by tablename, policyname) from pg_policies where schemaname = 'public'")
grants = lambda: sql("-c", "select string_agg(role || perm || granted, '|' order by role, perm) from public.role_permissions")
perms = lambda: {p.id: set(p.rpc("my_permissions")) for p in people}
balanced = lambda: dev.rpc("points_admin_audit")["balanced"] is True

open_to_all = lambda: sql("-c", "select string_agg(p.oid::regprocedure::text, ', ' order by 1) from pg_proc p where pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')")
no_guard = lambda: sql("-c", "select string_agg(x, ', ') from (select relname::text x from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity union all select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and prosecdef and not coalesce(array_to_string(proconfig, ',') like '%search_path=%', false)) y")

first = shape(site("025"))
refused = {k: v for k, v in first.items() if isinstance(v, str) and v.startswith("REFUSED")}
check(f"the copy starts at step 025, and the live website's {len(first)} questions and changes work on it", len(first) > 80 and sql("-c", "select count(*) from public.permission_keys") == "44"
      # Those two need Firebase, and a login with two-step login.
      and not [k for k in refused if (k.startswith("dev") or k == "register") and k not in ("dev checkChatAlerts", "dev newRecoveryCodes")], refused)
# Run the same question on the live project (it only reads): equal lines mean that this copy is like it.
FINGERPRINT = """select 'functions', count(*), md5(string_agg(concat_ws(' ', p.oid::regprocedure::text, md5(replace(p.prosrc, chr(13), '')), p.prosecdef::text, p.provolatile::text, array_to_string(proconfig,',')), '|' order by p.oid::regprocedure::text collate "C")) from pg_proc p where pronamespace='public'::regnamespace and proname <> 'rls_auto_enable'
union all select 'columns', count(*), md5(string_agg(concat_ws(' ',table_name,column_name,udt_name,is_nullable,column_default),'|' order by table_name collate "C", column_name collate "C")) from information_schema.columns where table_schema='public'
union all select 'policies', count(*), md5(string_agg(concat_ws(' ',tablename,policyname,cmd,qual,with_check),'|' order by tablename collate "C", policyname collate "C")) from pg_policies where schemaname='public'
union all select 'permissions', count(*), md5(string_agg(key,'|' order by key collate "C")) from public.permission_keys
union all select 'switches', count(*), md5(string_agg(key,'|' order by key collate "C")) from public.features"""
print(sql("-c", FINGERPRINT))
visitor = open_to_all()
start, users, api, was_funcs, was_rules, was_grants, was_perms = data(), logins(), calls(), funcs(), rules(), grants(), perms()
had = was_perms
SEND = "chat_push(uuid,uuid,text,text,uuid)"      # 031 gives it one more field that may be left out; chat_works() proves that old apps can still send
kept_calls = lambda: all(calls().get(k) == v for k, v in api.items() if k != SEND)
for name, fn, ok_lines in STEPS:
    n = name[:3]
    out = step(f"supabase/migrations/{name}.sql", dev, fn)
    check(f"{n}: its own check says OK on all {ok_lines} lines", len(lines(out)) == ok_lines and all("OK" in x for x in lines(out)), out)
    now = data()
    check(f"{n}: every row of the {len(now)} tables, and every login, is exactly as before", now == start and logins() == users, [t for t in now if now[t] != start[t]])
    check(f"{n}: the permissions somebody had stay, every old call is still there for the app, and the points add up", all(had[p] <= x for p, x in perms().items()) and kept_calls() and balanced(),
          [k for k in api if calls().get(k) != api[k]])
    check(f"{n}: chat goes on for an app of before", chat_works())
    had = perms()
    now = shape(site(n))
    odd = {k: (first[k], now.get(k)) for k in first if k not in now or not same(first[k], now[k])}
    check(f"{n}: the live website goes on working", not odd, odd)
    start, users = data(), logins()

switches = dev.rpc("features_list")["features"]
check("after all seven: 46 permissions, 19 switches, all on", sql("-c", "select count(*) from public.permission_keys") == "46" and [f["on"] for f in switches] == [True] * 19, switches)
new = set(open_to_all().split(", ")) - set(visitor.split(", "))
check("a visitor may call one thing more, the question for the newest app; every table has its row rules, every strong function its fixed path", new == {"app_newest(text,integer)"} and not no_guard(), (new, no_guard()))
r = ben.rpc("chat_club", chat=key())
check("the new parts answer", r["ok"] and ben.rpc("account_close_me")["ok"] and {"files", "talk", "more"} <= set(B.pull()["care"]), r)
sql("-c", "delete from public.chats where sort = 'club'")
start = data()
for name, *_ in reversed(STEPS):
    n = name[:3]
    out = sql("-1", "-f", f"supabase/undo/{name}.sql")
    time.sleep(0.7)
    now = data()
    check(f"way back of {n}: every line OK, and every row is as before", (not lines(out) or all("OK" in x for x in lines(out))) and now == start and logins() == users and balanced(), (out, [t for t in now if now[t] != start[t]]))
now = shape(site("back"))
odd = {k: (first[k], now.get(k)) for k in first if k not in now or not same(first[k], now[k])}
check("after every way back: the live website works", not odd, odd)
check("the same permissions and row rules as at 025", perms() == was_perms and grants() == was_grants and rules() == was_rules)
now = funcs()
check("and the same functions", all(now.get(f) == h for f, h in was_funcs.items()), [f for f, h in was_funcs.items() if now.get(f) != h])
left = sorted(set(now) - set(was_funcs))
check("nothing new is left that somebody could call", not [f for f in left if not f.startswith("_")], left)
start = data()
for name, fn, ok_lines in STEPS:
    out = step(f"supabase/migrations/{name}.sql", dev, fn)
    check(f"{name[:3]} again after the ways back: OK", len(lines(out)) == ok_lines and all("OK" in x for x in lines(out)) and data() == start, out)
finish()
