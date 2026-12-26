"""A member uses the real Android app on a made-up phone: taps, types, speaks and gets called. Run by run_phone_try.sh."""
import os, re, subprocess, sys, time, xml.etree.ElementTree as ET

from chat_files_phone import FilePhone as Phone
from chat_phone import key
from local_project import PW, Person, check, finish, sql

APK, PICTURES = sys.argv[1], sys.argv[2]
APP = "club.anchorclub.anchorclub_mobile"
os.makedirs(PICTURES, exist_ok=True)


def adb(*a, timeout=60):
    return subprocess.run(["adb", *a], capture_output=True, timeout=timeout).stdout


def shell(cmd, **k):
    return adb("shell", cmd, **k).decode(errors="replace")


def picture(name):
    with open(f"{PICTURES}/{name}.png", "wb") as f:
        f.write(adb("exec-out", "screencap", "-p"))


trouble = None


def seen():
    """What stands on the screen: words, whether it is a field, and its middle. As a screen reader gets it."""
    global trouble
    said = shell("rm -f /sdcard/w.xml; uiautomator dump /sdcard/w.xml 2>&1")
    out = []
    try:
        for n in ET.fromstring(adb("exec-out", "cat", "/sdcard/w.xml")).iter("node"):
            x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", n.get("bounds")))
            words = " | ".join(w for w in (n.get("text"), n.get("content-desc"), n.get("hint")) if w)
            if words or n.get("class", "").endswith("EditText"): out.append((words, n.get("class", "").endswith("EditText"), ((x1 + x2) // 2, (y1 + y2) // 2), n.get("enabled") == "true"))
    except ET.ParseError:
        if said != trouble:
            print("    the screen can't be read:", said.strip()[:200], flush=True)
        trouble = said
    return out


def find(words, wait=30, field=False):
    """Waits for [words] (a pattern). Its place, or None."""
    end = time.time() + wait
    while True:
        for w, f, at, on in seen():
            if f >= field and on and re.search(words, w):
                return at
        if time.time() > end:
            return None
        time.sleep(0.5)


def tap(at):
    shell(f"input tap {at[0]} {at[1]}")


def press(words, wait=30, field=False):
    at = find(words, wait, field)
    if at:
        tap(at)
    return at


def write(text, tries=3):
    """Types it. On a slow made-up phone a key gets lost now and then: then the box is emptied and it is typed again."""
    shell("input text '" + text.replace(" ", "%s") + "'")
    if text != PW and tries > 1 and not find(re.escape(text), 5, field=True):
        shell("input keyevent 123; input keyevent " + "67 " * (len(text) + 5))
        write(text, tries - 1)


def until(fn, wait=30):
    end = time.time() + wait
    while time.time() < end:
        if fn():
            return True
        time.sleep(0.5)
    return False


def part(name, fn):
    """One part of the try. When it breaks, the others still run."""
    print(f"-- {name}", flush=True)
    if adb("get-state").strip() != b"device":
        print("The made-up phone itself is gone")
        sys.exit(3)
    try:
        fn()
    except Exception as e:
        check(name, False, repr(e))
    picture(re.sub(r"\W+", "-", name.lower()))


def start():
    return shell(f"am start -W -n {APP}/.MainActivity")


gallen, amy, bob = Person("gallen@demo.test", "Gallen Tan", "is_admin"), Person("amy@demo.test", "Amy Four"), Person("bob@demo.test", "Bob Five")
for p in (gallen, bob):
    p.rpc("chat_agree", rev=1)
club = key()
assert gallen.rpc("chat_open", chat=club, name="Tea circle", colour=0, who="all", people=[amy.id, bob.id])["ok"]
G, B = Phone(gallen), Phone(bob)
got = lambda: (B.pull(), B.words(club))[1]
kinds = lambda: sql("-c", f"select kind from public.chat_facts where chat_id = '{club}' and sender = '{amy.id}' order by no").split()

print(adb("install", "-r", APK, timeout=200).decode())
adb("logcat", "-c")


def login():
    start()
    fields = []
    until(lambda: fields.extend(at for _, f, at, _ in seen() if f) or len(fields) >= 2, 60)
    check("the login page shows its two fields", len(fields) >= 2, seen())
    tap(fields[0]); time.sleep(1); write("amy@demo.test")
    tap(fields[1]); time.sleep(1); write(PW)
    shell("input keyevent 66")
    check("log in: the member's own pages open", find(r"^Me$|\bMe\b", 40), seen())
    time.sleep(3)


def receive():
    for _ in range(4):  # back to Home
        if press(r"\bHome$|^Home\b", 2): break
        shell("input keyevent 4"); time.sleep(1)
    picture("home-page")
    press(r"^Receive", 20)
    time.sleep(5)
    check("Receive opens", find(r"^Receive points", 5), seen())
    picture("receive-page")


def rules():
    press(r"\bChat$|^Chat\b", 30)
    check("chat says first that it never asks for a password", press(r"^I understand$", 30), seen())
    check("chat opens on Android: its locked store works", press(r"Tea circle", 40), seen())
    if press(r"Read the chat rules to write", 20):
        time.sleep(2)
        for _ in range(4):
            if press(r"I will keep to them", 3): break
            shell("input swipe 500 1500 500 500 200")
    check("the member said yes to the rules and can write", find(r"Record a voice message", 20), seen())


def to_chat():
    """The group's page, from wherever the app is."""
    for _ in range(5):
        here = " ".join(w for w, *_ in seen())
        if "Record a voice message" in here or "Send voice message" in here: return
        if re.search(r"\bChat$|\bHome\b", here):
            press(r"\bChat$|^Chat\b", 5); press(r"^Tea circle", 20); time.sleep(1)
        else:
            shell("input keyevent 4"); time.sleep(1)


def words():
    press("", 20, field=True); time.sleep(1)
    write("Hello from a real app")
    check("Send shows", press(r"^Send$", 15), seen())
    check("the message is on the other phone", until(lambda: "Hello from a real app" in got()), got())
    G.pull(); G.say(club, "Good to see you Amy")
    check("an answer comes in by itself", find(r"Good to see you Amy", 15), seen())


def closed():
    press("", 20, field=True); time.sleep(1)
    write("Closed right after Send")
    at = find(r"^Send$", 15)
    shell(f"input tap {at[0]} {at[1]}; am force-stop {APP}")
    check("the app is closed", shell(f"pidof {APP}").strip() == "")
    start()
    check("closed right after Send: it arrives, once", until(lambda: got().count("Closed right after Send") == 1, 40), got())
    time.sleep(5)
    check("and not twice", got().count("Closed right after Send") == 1, got())


def offline():
    to_chat()
    find(r"Record a voice message", 20)
    shell("svc wifi disable; svc data disable"); time.sleep(4)
    press("", 20, field=True); time.sleep(1)
    write("Written without a connection")
    at = find(r"^Send$", 15)
    shell(f"input tap {at[0]} {at[1]}; am force-stop {APP}")
    time.sleep(2)
    check("nothing went out", "Written without a connection" not in got())
    shell("svc wifi enable; svc data enable"); time.sleep(12)
    start()
    check("written without a connection, app closed, connection back: it arrives", until(lambda: got().count("Written without a connection") == 1, 60), got())


def allow():
    press(r"While using the app|^Allow$|Only this time", 8)


MIC = []


def voice():
    to_chat()
    at = find(r"Record a voice message", 20)
    MIC.append(at)
    tap(at); allow()
    time.sleep(6)
    picture("while-recording")
    tap(at)  # Send stands where the microphone was
    check("a voice message is sent", until(lambda: "voice" in kinds(), 30), kinds())
    B.pull(); B.fetch()
    m = [m for m in B.msgs.values() if m["kind"] == "voice"]
    check("the other phone fetches its sound", m and len(B.disk.get(m[0]["id"], b"")) > 1000, m)
    print("   ", [(x["data"], len(B.disk.get(x["id"], b""))) for x in m])
    check("it plays", press(r"Play voice message", 20), seen())
    time.sleep(3)


def call():
    to_chat()
    before = len(kinds())
    tap(find(r"Record a voice message", 20) or MIC[0])
    time.sleep(5)
    adb("emu", "gsm", "call", "5551234"); time.sleep(4)
    picture("a-call-comes-in")
    adb("emu", "gsm", "accept", "5551234"); time.sleep(3)
    adb("emu", "gsm", "cancel", "5551234"); time.sleep(3)
    start()
    at = find(r"^Send voice message$", 20)
    check("a call during a recording: what was said is kept, unsent", at and len(kinds()) == before and find(r"Play voice message", 5), seen())
    picture("kept-after-the-call")
    if at: tap(at)
    check("and can still be sent", until(lambda: len(kinds()) == before + 1, 30), kinds())


def photo():
    to_chat()
    adb("push", "mobile/assets/logo.png", "/sdcard/Pictures/anchor.png")
    shell("content call --uri content://media --method scan_volume --arg external_primary")
    shell("am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Pictures/anchor.png")  # Android 10 and older
    time.sleep(3)
    press(r"Send a photo or a document", 20); press(r"A photo from this phone", 10); time.sleep(4)
    picture("choosing-a-photo")
    check("the phone's own photo picker shows the photo", press(r"Photo taken|anchor|^Photo\b", 15), seen())
    time.sleep(2); press(r"^(Add|Done|Add \(1\))$", 3)
    check("it is shown once more before it goes", press(r"^Send$", 20), seen())
    check("a photo is sent", until(lambda: "file" in kinds(), 30), kinds())
    B.pull(); B.fetch()
    m = [m for m in B.msgs.values() if m["kind"] == "file"]
    check("the other phone fetches it", m and len(B.disk.get(m[0]["id"], b"")) > 1000, m)


def scan():
    for _ in range(3):
        if find(r"^Scan$|\bScan$", 2): break
        shell("input keyevent 4"); time.sleep(1)
    press(r"^Scan$|\bScan$", 10); allow(); time.sleep(5)
    check("the camera page stays open", shell(f"pidof {APP}").strip() != "")


for name, fn in (("Log in", login), ("Chat rules", rules), ("Write and get an answer", words), ("Closed right after Send", closed),
                 ("No connection", offline), ("Voice message", voice), ("A call during a recording", call), ("A photo", photo), ("Receive points", receive), ("Scan", scan)):
    part(name, fn)

log = adb("logcat", "-d", timeout=60).decode(errors="replace")
with open(f"{PICTURES}/log.txt", "w") as f:
    f.write("\n".join(l for l in log.splitlines() if re.search(r"flutter|AndroidRuntime|anchorclub|DEBUG|libc ", l)))
bad = [l for l in log.splitlines() if re.search(r"Unhandled Exception|Fatal signal", l) or "FATAL EXCEPTION" in l]
check("nothing crashed", not bad, bad[:5])
finish()
