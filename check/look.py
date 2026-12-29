import glob, os, re, sys, subprocess, time, xml.etree.ElementTree as ET
SAND = os.path.abspath("mac/demo-server/sandbox-home")
APP = "com.roamresilient.macdeck"
def adb(*a, **k): return subprocess.run(["adb", *a], capture_output=True, text=True, timeout=90, **k).stdout
def sh(c): return adb("shell", c)
def shot(n):
    time.sleep(1.2)
    open(f"shots/{n}.png", "wb").write(subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True).stdout)
def alive():
    if subprocess.run(["adb", "get-state"], capture_output=True, text=True).stdout.strip() != "device":
        print("DEVICE GONE", flush=True); os._exit(1)
def nodes():
    alive()
    for _ in range(6):
        sh("rm -f /sdcard/u.xml"); sh("uiautomator dump --windows /sdcard/u.xml")
        x = sh("cat /sdcard/u.xml")
        if "<node" in x:
            return [n.attrib for n in ET.fromstring(x[x.index("<?xml"):] if "<?xml" in x else x).iter("node")]
        time.sleep(1)
    return []
START = time.time()
def find(t, exact=False):
    seen = nodes()
    if any("isn't responding" in n.get("text", "") for n in seen):
        for n in seen:
            if n.get("text") == "Wait": x, y = centre(n); sh(f"input tap {x} {y}"); time.sleep(3)
        seen = nodes()
    for n in seen:
        for v in (n.get("content-desc", ""), n.get("text", "")):
            if v and (v == t if exact else v.lower().startswith(t.lower())): return n
def centre(n):
    a, b, c, d = map(int, re.findall(r"\d+", n["bounds"])); return (a + c) // 2, (b + d) // 2
def tap(t, tries=2, long=False, exact=False):
    for _ in range(tries):
        n = find(t, exact)
        if n:
            x, y = centre(n)
            sh(f"input swipe {x} {y} {x} {y} 900" if long else f"input tap {x} {y}"); time.sleep(1.5); return True
        time.sleep(1.5)
    print("MISSING", t, [v for n in nodes() for v in (n.get("content-desc"), n.get("text")) if v][:12]); return False
def check(n, ok): print("ok  " if ok else "FAIL", n, flush=True)
def write(s):
    # A letter at a time: this phone draws slowly and drops letters that come at once.
    sh("; ".join("input text '" + ("%s" if c == " " else c) + "'; sleep 0.15" for c in s)); time.sleep(2)
def back(): sh("input keyevent 4"); time.sleep(1.5)
def step(f):
    if APP not in sh("dumpsys window | grep mCurrentFocus") and not find("Files"):
        print("app is not in front:", sh("dumpsys window | grep mCurrentFocus").strip(), flush=True); shot("not-in-front"); sh(f"am start -n {APP}/.MainActivity"); time.sleep(12)
    print(f"-- {time.time() - START:.0f} s", flush=True)
    try: f()
    except Exception as e: print("ERROR", f.__name__, repr(e), flush=True); shot("error-" + f.__name__)

sh("settings put global animator_duration_scale 0.5")
sh("settings put secure immersive_mode_confirmations confirmed")
print(adb("install", "-r", glob.glob("apk/*.apk")[0]))
from PIL import Image
Image.new("RGB", (900, 600), (90, 120, 255)).save("/tmp/shot one.jpg")
adb("push", "/tmp/shot one.jpg", "/sdcard/Pictures/shot one.jpg")
sh("content call --uri content://media --method scan_volume --arg external_primary")
size, dens = {"cover": ("540x1260", 210), "inner": ("984x1092", 187), "keys": ("540x1260", 210)}[sys.argv[1]]
sh(f"wm size {size}"); sh(f"wm density {dens}"); time.sleep(45)
sh(f"am start -n {APP}/.MainActivity"); time.sleep(12)

def pair():
    tap("Enter Address Instead"); tap("Tailscale name"); write("10.0.2.2:9555")
    tap("6-digit"); write("246810"); sh("input keyevent 66"); time.sleep(6)
    if find("Pair", True): tap("Pair", exact=True); time.sleep(6)
    shot("00-paired"); check("paired", bool(find("Controls") or find("Show controls") or find("Files")))
    if not (find("Controls") or find("Show controls") or find("Files")): (print(adb("logcat", "-d", "-t", "400", "*:W")[-6000:]), os._exit(1))
def panel(tag):
    if not find("Types into") and not find("continue"): tap("Controls", exact=True)
    shot(f"{tag}-panel"); check(f"{tag} panel shows replies", bool(find("continue")))
def bring(label):
    """Scrolls the control panel until the label shows."""
    if not find("Types into") and not find("Files", True) and not find("Commands", True): tap("Controls", exact=True)
    for _ in range(7):
        n = find(label, True)
        if n: return True
        a = find("Types into") or find("Volume") or find("Files", True) or find("Lock")
        if not a: break
        x, y = centre(a); sh(f"input swipe {x} {y} {x} {max(y - 130, 60)} 500"); time.sleep(1.5)
    return False
def replies(tag):
    for _ in range(5):
        if find("Edit quick replies"): break
        a = find("yes", True) or find("no", True) or find("run the tests")
        if not a: break
        x, y = centre(a); sh(f"input swipe {x} {y} {max(x - 220, 8)} {y} 500"); time.sleep(1.5)
    shot(f"{tag}-replies-end")
    if tap("Edit quick replies"): shot(f"{tag}-replies"); check(f"{tag} replies sheet", bool(find("New reply"))); back()
def replies_open():
    for _ in range(5):
        if tap("Edit quick replies", 1): return
        a = find("yes", True) or find("no", True) or find("run the tests")
        if a: x, y = centre(a); sh(f"input swipe {x} {y} {max(x - 220, 8)} {y} 500"); time.sleep(1.5)
def files(tag):
    check(f"{tag} files tile found", bring("Files")); shot(f"{tag}-panel-end")
    if not tap("Files", exact=True): return
    shot(f"{tag}-files-home")
    tap("Desktop"); shot(f"{tag}-files-folder"); check(f"{tag} folder lists file", bool(find("Welcome-MacDeck")))
    if tap("More for Welcome"): shot(f"{tag}-files-menu"); back()
    print("shown before back:", [n.get("text") for n in nodes() if n.get("text")][:14])
    back(); print("shown after back:", [n.get("text") for n in nodes() if n.get("text")][:14]); shot(f"{tag}-files-back")
def openfile():
    tap("Desktop"); tap("Welcome-MacDeck"); time.sleep(4); shot("open-file")
    print("focus after open:", sh("dumpsys window | grep mCurrentFocus").strip())
    if not find("Search this folder"): back(); time.sleep(3)
    tap("More for Welcome"); tap("Share"); time.sleep(4); shot("share"); print("focus after share:", sh("dumpsys window | grep mCurrentFocus").strip())
    back(); time.sleep(3)
def upload():
    if not find("More for Welcome"): tap("Desktop")
    before = set(os.listdir(SAND + "/Desktop"))
    for i in (1, 2):
        tap("Send to Mac"); tap("Send Photos"); time.sleep(5); shot(f"picker-{i}")
        if not (tap("Photo taken", 1) or tap("Media item", 1) or tap("Photo", 1)): print("picker shows", [v for n in nodes() for v in (n.get("content-desc"), n.get("text")) if v][:40])
        time.sleep(2)
        tap("Add", 1) or tap("Done", 1); time.sleep(6); shot(f"sent-{i}")
    new = sorted(set(os.listdir(SAND + "/Desktop")) - before); print("arrived:", new); check("two photos, two names", len(new) == 2)
    if find("Type Path"): tap("Type Path"); time.sleep(3); shot("typed-path"); print("picture shows typed path in typed-path.png")
def closes():
    if not find("Search this folder"): return
    for _ in range(4):
        if find("Search this folder"): back()
    check("back closes files, app still open", not find("Search this folder") and APP in sh("dumpsys window | grep mCurrentFocus"))
def commands(tag):
    check(f"{tag} commands tile found", bring("Commands"))
    if not tap("Commands", exact=True): return
    shot(f"{tag}-commands")
    if tap("Run Free disk") or tap("Free disk"): time.sleep(3); shot(f"{tag}-output"); back()
    if tap("Edit Free disk"): shot(f"{tag}-editor"); back()
    print("shown after editor:", [n.get("text") for n in nodes() if n.get("text")][:14])
def close_to(label):
    for _ in range(4):
        if find(label) and not find("Run again"): return True
        back()
    return False
def once():
    tap("Type a command"); write("echo ran >> ran.txt; wc -l ran.txt"); sh("input keyevent 66"); time.sleep(3)
    entered = bool(find("Run again")); check("Enter runs a command", entered)
    if not entered: tap("Run", exact=True); time.sleep(3)
    shot("run-once"); sh("input keyevent 3"); time.sleep(3); sh(f"am start -n {APP}/.MainActivity"); time.sleep(6)
    f = SAND + "/ran.txt"; lines = len(open(f).readlines()) if os.path.exists(f) else 0
    print("runs:", lines); check("command ran once", lines == 1)
    if not close_to("Type a command"): return
    if not find("echo ran"): print("draft was cleared")
    tap("Clear") if find("Clear") else None
    n = find("Type a command"); x, y = centre(n); sh(f"input tap {x} {y}"); time.sleep(1)
    sh("input keyevent 123; " + "input keyevent " + " ".join(["67"] * 40)); time.sleep(1)
    write("ls /nowhere"); shot("failing-typed"); tap("Run", exact=True); time.sleep(4)
    shot("failing"); check("failure is said", bool(find("Failed with code")))
    close_to("Type a command")
def replies_add(tag):
    for _ in range(3):
        if find("Types into"): break
        back() if find("Type a command") else tap("Controls", exact=True)
    sh("true"); tap("Controls", exact=True); tap("Controls", exact=True)
    replies_open()
    for word, how in (("ship it", "Enter"), ("go ahead", "Done")):
        tap("New reply", 1) or tap("ship it", 1); write(word)
        if how == "Enter": sh("input keyevent 66"); time.sleep(2)
        else: shot(f"{tag}-keyboard"); print("keyboard:", [n.get("content-desc") for n in nodes() if "inputmethod" in n.get("package", "")][-8:]); tap("Done", 1, exact=True) or tap("Enter", 1, exact=True)
        ok = bool(find(f"Remove {word}")); check(f"{tag} {how} adds a reply", ok)
        if not ok: tap("Add", exact=True)
    shot(f"{tag}-reply-added")

step(pair)
def keys():
    """Does Enter, and the keyboard's own key, do what the button next to the field does?"""
    panel("keys"); replies("keys"); replies_open()
    for word, how in (("ship it", "Enter"), ("go ahead", "key")):
        tap("New reply", 1); write(word); shot(f"{how}-before")
        if how == "Enter": sh("input keyevent 66")
        else:
            keys = [n for n in nodes() if "inputmethod" in n.get("package", "") and n.get("clickable") == "true"]
            print("keys:", [(n.get("content-desc"), n["bounds"]) for n in keys][-6:]); sh("input tap 495 1165")
        time.sleep(4); shot(f"{how}-after"); print(how, "leaves", [v for n in nodes() for v in (n.get("content-desc"), n.get("text")) if v and "inputmethod" not in n.get("package", "")][:30], flush=True)
        if find(word, True) and not find(f"Remove {word}"): tap("Add", exact=True); shot(f"{how}-added")
if sys.argv[1] == "keys": step(keys); sys.exit()
for tag, size, dens in [x for x in (("cover", "540x1260", 210), ("inner", "984x1092", 187)) if x[0] == sys.argv[1]]:
    if not find("Controls") and not find("Edit quick"): sh(f"am start -n {APP}/.MainActivity"); time.sleep(6)
    for f in (panel, replies, files):
        step(lambda f=f: f(tag))
    if tag == "cover": step(openfile); step(upload)
    step(closes); step(lambda: panel(tag)); step(lambda: commands(tag))
    if tag == "cover": step(once)
    step(lambda: replies_add(tag))
print("crashes:", adb("logcat", "-d", "-b", "crash")[-3000:])
