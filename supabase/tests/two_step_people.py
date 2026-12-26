"""Staff with an authenticator app, for the tests that run on a throwaway local project."""
import base64, hashlib, hmac, struct, time

from local_project import AUTH, PW, REST, Person, http


def totp(secret, at=None):
    """The 6 digits an authenticator app shows (RFC 6238)."""
    n = int((at or time.time()) // 30)
    h = hmac.new(base64.b32decode(secret + "=" * (-len(secret) % 8)), struct.pack(">Q", n), hashlib.sha1).digest()
    o = h[-1] & 15
    return f"{(struct.unpack('>I', h[o:o + 4])[0] & 0x7fffffff) % 1_000_000:06d}"


class Staff(Person):
    """One browser or phone of a person. A second one: Staff.also(p)."""
    phones: dict

    @classmethod
    def also(cls, p):
        q = cls.__new__(cls)
        q.id, q.email, q.phones = p.id, p.email, p.phones
        return q

    def __init__(self, email, name, flags=""):
        super().__init__(email, name, flags)
        self.email, self.phones = email, {}

    def login(self, password=PW):
        s, r = http("POST", AUTH + "/token?grant_type=password", {"email": self.email, "password": password})
        self.token, self.refresh = (r["access_token"], r["refresh_token"]) if s == 200 else (None, None)
        return self

    def set_up(self, name="Phone"):
        """The website's set-up: a QR code, then the first code from the app."""
        s, r = http("POST", AUTH + "/factors", {"factor_type": "totp", "friendly_name": name, "issuer": "AnchorClub"}, self.token)
        if s != 200:
            return s, r
        self.phones[r["id"]] = r["totp"]["secret"]
        return self.code(r["id"])

    def code(self, factor=None, digits=None):
        factor = factor or next(iter(self.phones))
        s, c = http("POST", f"{AUTH}/factors/{factor}/challenge", {}, self.token)
        if s != 200:
            return s, c
        s, r = http("POST", f"{AUTH}/factors/{factor}/verify", {"challenge_id": c["id"], "code": digits or totp(self.phones[factor])}, self.token)
        if s == 200:
            self.token, self.refresh = r["access_token"], r["refresh_token"]
        return s, r

    def rest(self, path):
        return f"{REST}/{path}"

    def me(self):
        return self.rpc("two_step_me")
