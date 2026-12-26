"""People and calls for the tests that run on a throwaway local project (local_project.sh). Everything a person does goes
over HTTP, to the same login and API programs Supabase uses. Standard library only."""
import json, os, subprocess, sys, time, urllib.error, urllib.request

DB_PORT = os.environ["DB_PORT"]
AUTH, REST = f"http://127.0.0.1:{os.environ['AUTH_PORT']}", f"http://127.0.0.1:{os.environ['REST_PORT']}"
PW, PIN = "Test-pass-1234", "482916"
failed = passed = 0


def check(name, ok, detail=""):
    global failed, passed
    failed += not ok
    passed += bool(ok)
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"  -> {detail}"))


def http(method, url, body=None, token=None, prefer="return=representation"):
    req = urllib.request.Request(url, method=method, data=None if body is None else json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json", "Prefer": prefer})
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            text = r.read().decode()
            return r.status, json.loads(text) if text else None
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode() or "null")


def sql(*args):
    r = subprocess.run(["psql", "-h", "127.0.0.1", "-p", DB_PORT, "-U", "postgres", "-d", "postgres", "-qXAt", "-v", "ON_ERROR_STOP=1", *args],
                       capture_output=True, text=True)
    if r.returncode:
        raise SystemExit("SQL failed: " + r.stderr)
    return r.stdout.strip()


def step(file, person, fn):
    """Runs a file as the SQL Editor does, then waits until the API program has read the database again (fn answers)."""
    out = sql("-1", "-f", file)
    for _ in range(50):
        time.sleep(0.2)
        if (person.rpc(fn) or {}).get("ok"):
            break
    return out


def own(text):
    """A step as it stands in schema.sql: without its last lines."""
    return text.split("-- Make the Supabase API see")[0].strip()


def finish():
    print(f"{passed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


class Person:
    def __init__(self, email, name, flags=""):
        # On a busy computer Supabase's own sign-up gives up now and then, sometimes after the account was made.
        for _ in range(5):
            r = http("POST", AUTH + "/signup", {"email": email, "password": PW, "data": {"name": name, "phone": "+65 8111 1111", "nationality": "SG", "consent": True}})[1]
            if "user" not in r: r = http("POST", AUTH + "/token?grant_type=password", {"email": email, "password": PW})[1]
            if "user" in r: break
            time.sleep(1)
        self.id, self.token = r["user"]["id"], r["access_token"]
        sql("-c", f"update public.profiles set status = 'approved' where id = '{self.id}'")
        for f in flags.split():
            sql("-c", f"update public.profiles set {f} = true where id = '{self.id}'")

    def rpc(self, fn, **params):
        return http("POST", f"{REST}/rpc/{fn}", params, self.token)[1]

    def get(self, path):
        return http("GET", f"{REST}/{path}", token=self.token)[1]

    def post(self, path, body):
        return http("POST", f"{REST}/{path}", body, self.token)

    def set(self, key, on, reason="Testing the switch"):
        return self.rpc("feature_set", feature_key=key, turn_on=on, reason=reason)
