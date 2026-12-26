"""The app on one phone, for the tests of chat. Without its database: only what it saves and tells the server."""
import secrets, uuid

key = lambda: str(uuid.uuid4())


class Phone:
    """The app on one phone, as docs/chat.md section 5 wants it: it saves a whole answer at once, then tells the server."""

    def __init__(self, person, name="Phone", id=None):
        self.p, self.id, self.name = person, id or key(), name
        self.chats, self.msgs, self.gaps = {}, {}, 0
        self.added = person.rpc("chat_phone_add", phone=self.id, phone_name=name)

    def have(self):
        return [{"chat": c, "stay": x["stay"], "no": x["no"], "gone": x["gone"], "rev": x.get("rev")} for c, x in self.chats.items()]

    def page(self):
        return self.p.rpc("chat_pull", phone=self.id, have=self.have())

    def save(self, r):
        for c in r["chats"]:
            x = self.chats.setdefault(c["id"], {"no": c["from"], "gone": c["gone"], "stay": c["stay"], "info": None})
            if x["stay"] != c["stay"]:
                x.update(stay=c["stay"], no=c["from"])
            if c["missing"]:
                self.gaps += 1
            x.update(state=c["state"], last=c["last"], read=c["read"])
            if "info" in c:
                x.update(info=c["info"], rev=c["info"]["rev"])
        for e in r["events"]:
            m = self.msgs.setdefault(e["id"], {**e, "times": 0})
            m["times"] += 1
            self.chats[e["chat"]]["no"] = max(self.chats[e["chat"]]["no"], e["no"])
        for g in r["gone"]:
            if g["id"] in self.msgs:
                self.msgs[g["id"]].update(body=None, gone=g["by"])
            self.chats[g["chat"]]["gone"] = max(self.chats[g["chat"]]["gone"], g["gone"])
        if not r["more"] and r["open"]:
            for c in r["chats"]:
                if c["state"] in ("open", "closed"):
                    self.chats[c["id"]]["no"] = max(self.chats[c["id"]]["no"], c["last"])

    def ack(self):
        return self.p.rpc("chat_ack", phone=self.id, got=[{"chat": c, "stay": x["stay"], "no": x["no"]} for c, x in self.chats.items()])

    def pull(self, ack=True):
        while True:
            r = self.page()
            if not r["ok"]:
                return r
            self.save(r)
            if ack:
                self.ack()
            if not r["more"]:
                return r

    def say(self, chat, body, id=None, re=None):
        i, salt = id or key(), secrets.token_hex(16)
        r = self.p.rpc("chat_push", chat=chat, id=i, body=body, salt=salt, reply_to=re)
        return r | {"id": i, "body": body, "salt": salt}

    def words(self, chat):
        return [m.get("body") for m in sorted(self.msgs.values(), key=lambda m: m["no"]) if m["chat"] == chat and m["kind"] == "text"]
