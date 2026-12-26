"""A phone that also sends and fetches files (step 028). What is in the storage here is noise of the right length: the server can't look into it."""
import hashlib, os, secrets, urllib.error, urllib.request

from chat_phone import Phone, key
from local_project import AUTH

STORE = f"http://127.0.0.1:{os.environ['STORE_PORT']}"


def store(method, path, token, data=None, kind="application/octet-stream"):
    req = urllib.request.Request(f"{STORE}/{path}", method=method, data=data, headers={"Content-Type": kind} | ({"Authorization": "Bearer " + token} if token else {}))
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


put = lambda who, path, data, kind="application/octet-stream": store("POST", f"object/chat-files/{path}", who and who.token, data, kind)
get = lambda who, path: store("GET", f"object/authenticated/chat-files/{path}", who and who.token)
def bin_(who, *paths):
    import json
    return store("DELETE", "object/chat-files", who and who.token, json.dumps({"prefixes": list(paths)}).encode(), "application/json")


class FilePhone(Phone):
    """disk: message -> what was fetched. have_print: files in the folder, by print."""

    def __init__(self, person, name="Phone", id=None):
        super().__init__(person, name, id)
        self.disk, self.folder = {}, {}

    def start(self, chat, data, id=None, type="image/jpeg", kind="file", size=None, print=None):
        i = id or key()
        r = self.p.rpc("chat_file_start", chat=chat, id=i, kind=kind, type=type, size=size or len(data), print=print or hashlib.sha256(data).hexdigest())
        return r | {"id": i}

    def push(self, chat, id, type="image/jpeg", body="", kind="file", k=None, **more):
        return self.p.rpc("chat_push_file", phone=self.id, chat=chat, id=id, kind=kind, body=body, salt=secrets.token_hex(16), reply_to=None, key=k or "ab" * 32, more={"type": type, **more})

    def share(self, chat, data, type="image/jpeg", body="", kind="file", **more):
        s = self.start(chat, data, type=type, kind=kind)
        if "path" not in s:
            return s
        assert put(self.p, s["path"], data + b"x" * 28)[0] == 200
        self.folder[hashlib.sha256(data).hexdigest()] = data
        return self.push(chat, s["id"], type=type, body=body, kind=kind, **more) | {"id": s["id"], "path": s["path"]}

    def fetch(self, ack=True):
        r = self.p.rpc("chat_files", phone=self.id)
        for f in r["files"]:
            status, data = get(self.p, f["path"])
            assert status == 200, (status, data)
            self.disk[f["message"]] = data[:-28]
            self.folder[f["print"]] = data[:-28]
        if ack and r["files"]:
            assert self.p.rpc("chat_file_ack", phone=self.id, messages=[f["message"] for f in r["files"]])["ok"]
        return r
