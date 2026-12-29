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
        sh("rm -f /sdcard/u.xml"); sh("uiautomator dump /sdcard/u.xml")
        x = sh("cat /sdcard/u.xml")
        if "<hierarchy" in x:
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

sh("pm disable-user --user 0 com.google.android.inputmethod.latin")
sh("settings put global animator_duration_scale 0.5")
sh("settings put secure immersive_mode_confirmations confirmed")
print(adb("install", "-r", glob.glob("apk/*.apk")[0]))
from PIL import Image
Image.new("RGB", (900, 600), (90, 120, 255)).save("/tmp/shot one.jpg")
adb("push", "/tmp/shot one.jpg", "/sdcard/Pictures/shot one.jpg")
sh("content call --uri content://media --method scan_volume --arg external_primary")
size, dens = {"cover": ("540x1260", 210), "inner": ("984x1092", 187)}[sys.argv[1]]
sh(f"wm size {size}"); sh(f"wm density {dens}"); time.sleep(45)
sh(f"am start -n {APP}/.MainActivity"); time.sleep(12)

def pair():
    tap("Enter Address Instead"); tap("Tailscale name"); write("10.0.2.2:9555")
    tap("6-digit"); write("246810"); sh("input keyevent 66"); time.sleep(6)
    if find("Pair", True): tap("Pair", exact=True); time.sleep(6)
    shot("00-paired"); check("paired", bool(find("Controls") or find("Show controls") or find("Files")))
    if not (find("Controls") or find("Show controls") or find("Files")): (print(adb("logcat", "-d", "-t", "400", "*:W")[-6000:]), os._exit(1))
def panel(tag):
    if not find("Edit quick replies"):
        if not tap("Controls", 2): tap("Show controls"); tap("Controls")
    shot(f"{tag}-panel"); check(f"{tag} panel shows replies", bool(find("continue")))
def files(tag):
    n = find("Files", True)
    if not n: sh("input swipe 270 1000 270 600 400"); time.sleep(1)
    tap("Files", exact=True); shot(f"{tag}-files-home")
    tap("Desktop"); shot(f"{tag}-files-folder"); check(f"{tag} folder lists file", bool(find("Welcome-MacDeck")))
    tap("More for Welcome"); shot(f"{tag}-files-menu"); back()
    back(); check(f"{tag} back goes up one level", bool(find("Downloads")) and bool(find("Drives")))
def openfile():
    tap("Desktop"); tap("Welcome-MacDeck"); time.sleep(4); shot("open-file")
    print("focus after open:", sh("dumpsys window | grep mCurrentFocus").strip())
    if not find("Search this folder"): back(); time.sleep(3)
    tap("More for Welcome"); tap("Share"); time.sleep(4); shot("share"); print("focus after share:", sh("dumpsys window | grep mCurrentFocus").strip())
    back(); time.sleep(3)
def upload():
    before = set(os.listdir(SAND + "/Desktop"))
    for i in (1, 2):
        tap("Send to Mac"); tap("Send Photos"); time.sleep(4); shot(f"picker-{i}")
        tap("Photo taken") or tap("Media item") ; tap("Add") or tap("Done"); time.sleep(8); shot(f"sent-{i}")
    new = sorted(set(os.listdir(SAND + "/Desktop")) - before); print("arrived:", new); check("two photos, two names", len(new) == 2)
    if find("Type Path"): tap("Type Path"); time.sleep(1); shot("typed-path")
def closes():
    if not find("Search this folder"): tap("Files", exact=True)
    for _ in range(4):
        if find("Search this folder"): back()
    check("back closes files, app still open", not find("Search this folder") and APP in sh("dumpsys window | grep mCurrentFocus"))
def commands(tag):
    if not find("Commands", True): sh("input swipe 270 1000 270 600 400"); time.sleep(1)
    tap("Commands", exact=True); shot(f"{tag}-commands")
    tap("Run Free disk"); time.sleep(3); shot(f"{tag}-output"); back()
    tap("Edit Free disk"); shot(f"{tag}-editor"); back()
def once():
    tap("Type a command"); write("echo ran >> ran.txt; wc -l ran.txt"); sh("input keyevent 66"); time.sleep(3)
    if find("Type a command"): tap("Run", exact=True); time.sleep(3)
    shot("run-once"); sh("input keyevent 3"); time.sleep(3); sh(f"am start -n {APP}/.MainActivity"); time.sleep(6)
    f = SAND + "/ran.txt"; lines = len(open(f).readlines()) if os.path.exists(f) else 0
    print("runs:", lines); check("command ran once", lines == 1); back()
    tap("Type a command"); sh("input keyevent --longpress 67"); sh("input keycombination 113 29"); sh("input keyevent 67"); write("ls /nowhere"); sh("input keyevent 66"); time.sleep(3)
    if find("Type a command"): tap("Run", exact=True); time.sleep(3)
    shot("failing"); check("failure is said", bool(find("Failed with code"))); back(); back()
def replies(tag):
    tap("Edit quick replies"); shot(f"{tag}-replies"); back()

step(pair)
for tag, size, dens in [x for x in (("cover", "540x1260", 210), ("inner", "984x1092", 187)) if x[0] == sys.argv[1]]:
    if not find("Controls") and not find("Edit quick"): sh(f"am start -n {APP}/.MainActivity"); time.sleep(6)
    for f in (panel, replies, files):
        step(lambda f=f: f(tag))
    if tag == "cover": step(openfile); step(upload)
    step(closes); step(lambda: panel(tag)); step(lambda: commands(tag))
    if tag == "cover": step(once)
    step(lambda: [back() for _ in range(2) if find("Type a command")])
print("crashes:", adb("logcat", "-d", "-b", "crash")[-3000:])
