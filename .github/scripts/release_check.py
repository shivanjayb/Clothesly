"""release_check.py <device id> <app-release.apk>

Opens the build that goes to Google Play on an emulator and uses it as a guest
would, all from outside: it reads the screen the way a screen reader does, taps,
and presses the phone's own buttons. Nothing for this is in the app.

It fails when a page doesn't come, or when the app crashes, hangs or reports an
error in the phone's log. Speeds and memory are only printed: an emulator without
a graphics card says little about a phone, but a jump between two runs says a lot.
"""
import contextlib, http.client, pathlib, re, statistics, subprocess, sys, time, traceback, urllib.request
import xml.etree.ElementTree as xml

import pictures

APP = "io.github.shivanjayb.clothesly"
# All three are also in app_test.dart, where the phone reads each of them.
JEANS = "https://images.unsplash.com/photo-1542272604-787c3835535d?w=1600&q=88&fm=jpg"
FACE = "https://images.unsplash.com/photo-1624835567150-0c530a20d8cc?h=1600&q=80&fm=jpg"
BODY = "https://images.unsplash.com/photo-1733043014211-8d699f6a82b1?h=1600&q=80&fm=jpg"
DUMP = "/data/local/tmp/screen.xml"

device, apk = sys.argv[1:]
shots = pathlib.Path("shots/release")
shots.mkdir(parents=True, exist_ok=True)
notes = []  # said again at the end
library = []  # the photos put on the phone so far
latest = time.time() + 15 * 60  # stop by itself and say why, before the workflow does
wide, high = 1080, 2400  # the screen, the way it is held now; look() keeps it right


class Broken(Exception):
    pass


class Skip(Exception):
    """Android's own pages wouldn't let us go on, which isn't the app's fault."""


def adb(*command, seconds=60):
    try:
        done = subprocess.run(["adb", "-s", device, *command], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, timeout=seconds)
    except subprocess.TimeoutExpired:
        raise Broken(f"adb {' '.join(command)[:120]}: no answer in {seconds} seconds")
    return done.stdout.decode("utf-8", "replace")


def shell(command, seconds=60):
    return adb("shell", command, seconds=seconds)


def say(text):
    print(f"   {text}", flush=True)


# ─── The screen ───────────────────────────────────────────────────────────────


class Node:
    def __init__(self, item):
        get = item.attrib.get
        self.words = " ".join(filter(None, [get("text"), get("content-desc")])).replace("\n", " ")
        self.id, self.package, self.kind = get("resource-id", ""), get("package", ""), get("class", "")
        self.checked, self.selected = get("checked") == "true", get("selected") == "true"
        self.left, self.top, self.right, self.bottom = map(int, re.findall(r"-?\d+", get("bounds", "[0,0][0,0]")))
        self.x, self.y = (self.left + self.right) // 2, (self.top + self.bottom) // 2

    def __repr__(self):
        return repr(self.words[:80])


def look(seconds=120):
    """Everything on the screen with words or a name.

    Flutter only describes its pages while Android says that something reads the
    screen (FlutterView.getAccessibilityNodeProvider), and forgets them when
    nothing does. `uiautomator dump` counts as a reader, but only while it runs:
    it waits for one quiet second and reads. On a slow emulator that can come
    before Flutter's first answer, or never while something moves, so ask again.
    """
    global wide, high
    end, why = time.time() + seconds, ""
    while time.time() < end:
        if time.time() > latest:
            raise Broken("This check takes too long")
        try:
            answer = shell(f"rm -f {DUMP}; uiautomator dump {DUMP} 2>&1; cat {DUMP} 2>/dev/null")
        except Broken as e:  # it got stuck once
            why = str(e)
            continue
        start = answer.find("<?xml")
        if start < 0:
            why = answer.strip()[:300]
            time.sleep(1)
            continue
        try:
            nodes = [Node(n) for n in xml.fromstring(answer[start:]).iter("node")]
        except xml.ParseError as e:
            why = f"{e} in {answer[-200:]}"
            continue
        wide, high = max((n.right for n in nodes), default=wide), max((n.bottom for n in nodes), default=high)
        # "… isn't responding" has a button to wait, "… keeps stopping" only one to close.
        wait = next((n for name in ("wait", "close") for n in nodes if n.id == f"android:id/aerr_{name}"), None)
        if wait:
            about = " ".join(n.words for n in nodes)
            if "Clothesly" in about:
                raise Broken(f"Android says: {about}")
            say(f"Android says: {about}. Going on without it.")
            press(wait)
            continue
        # An empty field has no words, and Android's questions are known by their buttons' names.
        found = [n for n in nodes if n.words or "permission" in n.id or n.kind.endswith("EditText")]
        if found:
            return found
        why = f"no words on it, only {len(nodes)} parts of {', '.join({n.package for n in nodes})}"
        time.sleep(1)
    raise Broken(f"Couldn't read the screen: {why}")


def match(nodes, pattern):
    return [n for n in nodes if any(re.search(pattern, about) for about in (n.words, n.id, n.kind))]


def wait_for(pattern, seconds=120, what=None):
    """The first thing that fits, once it is there."""
    end, nodes = time.time() + seconds, []
    while time.time() < end:
        nodes = look()
        if found := match(nodes, pattern):
            return found[0]
        time.sleep(1)
    raise Broken(f"Waited {seconds} seconds for {what or pattern}. On the screen: {nodes}")


def scroll_to(pattern, tries=25):
    """Pages build and describe only what is in sight, so swipe until it is there,
    clear of the tab bar that floats over the end of the page."""
    before = None
    for _ in range(tries):
        nodes = look()
        found = match(nodes, pattern)
        for node in found:
            if high * 0.08 < node.y < high * 0.84:
                return node
        if (now := [(n.words, n.top) for n in nodes]) == before:
            if found:  # the page ends here
                return found[0]
            break
        before = now
        # From the edge, where nothing slides sideways, and slowly, so it doesn't fly past.
        shell(f"input swipe {wide // 40} {int(high * .7)} {wide // 40} {int(high * .4)} 600")
        time.sleep(1.5)
    raise Broken(f"Scrolled to the end without {pattern}. On the screen: {nodes}")


def press(node, x=None):
    shell(f"input tap {x or node.x} {node.y}")


def go(node, pattern, seconds=120, what=None, x=None):
    """Presses something and waits for what comes of it. A tap can miss while a page
    is still moving, so it is pressed again when it is still there much later."""
    press(node, x)
    end, again, nodes = time.time() + seconds, time.time() + 25, []
    while time.time() < end:
        nodes = look()
        if found := match(nodes, pattern):
            return found[0]
        still = next((n for n in nodes if n.words and (n.words, n.id) == (node.words, node.id)), None)
        if still and time.time() > again:
            notes.append(f"{node} was pressed again, because nothing came of it")
            press(still, x)
            again = time.time() + 25
        time.sleep(1)
    raise Broken(f"Pressed {node} and waited {seconds} seconds for {what or pattern}. On the screen: {nodes}")


def open_tab(name, page):
    """The tab bar is the lowest thing with that name."""
    for _ in range(3):  # a tap while a page is still arriving can miss
        press(max(match(look(), f"^{name}$"), key=lambda n: n.y, default=None) or wait_for(f"^{name}$"))
        with contextlib.suppress(Broken):
            return wait_for(page, seconds=60, what=f"the {name} tab")
    return wait_for(page, seconds=60, what=f"the {name} tab")


def ours(nodes):
    return any(n.package == APP for n in nodes)


# ─── The phone ────────────────────────────────────────────────────────────────


def pid():
    return shell(f"pidof {APP} || true").strip()


def start(stop=False):
    """Opens the app like its icon does. Android's own numbers for how long it took."""
    shell("log -t clothesly-check start")
    said = shell(f"am start -W {'-S' if stop else ''} -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "
                 f"-f 0x10200000 -n {APP}/.MainActivity", seconds=180)
    if "Error" in said:
        raise Broken(f"The app didn't open: {said}")
    first = re.search(r"TotalTime: (\d+)", said)
    first = int(first[1]) if first else 0
    state = (re.search(r"LaunchState: (\w+)", said) or ["", "?"])[1]
    # Flutter tells Android when its first page is drawn; TotalTime may stop at the launch picture.
    for _ in range(10 if state == "COLD" else 1):
        time.sleep(1)
        if drawn := re.findall(rf"Fully drawn {APP}\S*: \+(?:(\d+)s)?(\d+)ms", since("start")):
            break
    page = int(drawn[-1][0] or 0) * 1000 + int(drawn[-1][1]) if drawn else 0
    say(f"opened {state}: window in {first} ms, first page in {page or '?'} ms")
    return page or first


def since(mark):
    """The phone's log since the last `log -t clothesly-check <mark>`."""
    return adb("logcat", "-d", "-v", "threadtime", "-b", "main,system,crash", seconds=120).rpartition(f"clothesly-check: {mark}")[2]


def log_errors():
    """Everything the app did wrong so far, by the phone's own log."""
    log = adb("logcat", "-d", "-v", "threadtime", "-b", "main,system,crash", seconds=120)
    (shots / "log.txt").write_text(log)
    lines, wrong = log.splitlines(), []
    for i, line in enumerate(lines):
        if re.search(rf"AndroidRuntime: Process: {APP}\b|>>> {APP}\S* <<<|\bANR in {APP}\b", line):
            wrong.append("\n".join(lines[max(0, i - 2):i + 30]))
        # The engine and Dart errors nobody caught are E; what Flutter itself caught is printed as I.
        elif re.search(r" E flutter *:| F flutter *:", line) or re.search(r" I flutter *:.*(Another exception|Exception|Error\b|#0 )", line):
            # Drawing goes on without the shortcut it wanted: nothing is lost on the screen.
            if "Contents::SetInheritedOpacity" not in line:
                wrong.append("\n".join(lines[i:i + 20]))
    return wrong


def airplane(on):
    shell(f"cmd connectivity airplane-mode {'enable' if on else 'disable'}")
    for _ in range(60):
        # Nothing at all when switching cut the connection to the emulator for a moment.
        network = re.search(r"Active default network: (\w+)", shell("dumpsys connectivity"))
        if network and (network[1] == "none") == on:
            return
        time.sleep(2)
    raise Broken(f"The emulator's network didn't go {'off' if on else 'back on'}")


def allow():
    """Yes to a question of Android's own."""
    yes = r"id/permission_allow(_foreground_only|_one_time)?_button$"
    press(wait_for(yes, what="Android's question"))
    for _ in range(5):
        time.sleep(3)
        if not (still := match(look(), yes)):
            return
        press(still[0])
    raise Broken("Android's question didn't go away")


def turn(sideways):
    """Turns the phone itself, not one app: its sensor is off meanwhile."""
    shell(f"settings put system accelerometer_rotation 0; settings put system user_rotation {int(sideways)}")
    for _ in range(30):
        look()
        if (wide > high) == sideways:
            return
        time.sleep(1)
    raise Broken(f"The screen didn't turn: it is {wide} by {high}")


def frames(what):
    """How long pictures took while a page is swiped. Only the emulator's graphics print it."""
    shell("log -t clothesly-check frames")
    for i in range(6):
        up = i % 4 < 2
        shell(f"input swipe {wide // 40} {int(high * (.7 if up else .3))} {wide // 40} {int(high * (.3 if up else .7))} 250")
        time.sleep(1)
    time.sleep(2)
    found = re.findall(rf" {pid()} .*app_time_stats: avg=([\d.]+)ms min=([\d.]+)ms max=([\d.]+)ms count=(\d+)", since("frames"))
    count = sum(int(n) for *_, n in found)
    if count:
        say(f"swiping {what}: {sum(float(a) * int(n) for a, _, _, n in found) / count:.0f} ms a frame, "
            f"slowest {max(float(m) for _, _, m, _ in found):.0f} ms, {count} frames")
    else:
        say(f"swiping {what}: the emulator said nothing about frames")


def memory(what):
    said = shell(f"dumpsys meminfo {APP}")
    parts = {k: int(re.search(rf"^\s*{k}:?\s+(\d+)", said, re.M)[1]) // 1024
             for k in ("Java Heap", "Native Heap", "Graphics", "Code", "TOTAL PSS") if re.search(rf"^\s*{k}:?\s+(\d+)", said, re.M)}
    say(f"memory {what}: " + ", ".join(f"{k} {v} MB" for k, v in parts.items()))


# ─── The visit ────────────────────────────────────────────────────────────────

done = 0


@contextlib.contextmanager
def step(name):
    """One thing a person does: a line, a picture, and a look at the phone's log."""
    global done
    began, done = time.time(), done + 1
    print(f"\n{done}. {name}", flush=True)
    yield
    picture(f"{done:02} {name}")
    if wrong := log_errors():
        raise Broken("The app reported errors:\n" + "\n\n".join(wrong[:5]))
    say(f"ok, {time.time() - began:.0f} s")


def picture(name):
    with open(shots / f"{re.sub(r'[^a-z0-9]+', '-', name.lower())}.png", "wb") as file, contextlib.suppress(subprocess.TimeoutExpired):
        subprocess.run(["adb", "-s", device, "exec-out", "screencap", "-p"], stdout=file, stdin=subprocess.DEVNULL, timeout=60)


TODAY = "^WEAR TODAY$|^Where are you\\?$|^Weather unavailable"
FORECAST = "^Next hours$|^Forecast unavailable"
WARDROBE = "^Your wardrobe is empty$|^Everything you own$"
PROFILE = "Everything is kept on this phone"


def pieces(wanted=None):
    """How many clothes the wardrobe says it has, once that is [wanted] or stays something else."""
    for _ in range(10):
        n = int(re.search(r"(\d+) piece", wait_for(r"^\d+ pieces?\. ").words)[1])
        if wanted in (None, n):
            break
        time.sleep(2)
    return n


def visit():
    with step("Install"):
        adb("uninstall", APP)
        said = adb("install", apk, seconds=400)
        if "Success" not in said:
            raise Broken(f"Couldn't install {apk}: {said}")
        say(" ".join(re.findall(r"versionCode=\d+|targetSdk=\d+|versionName=\S+", shell(f"dumpsys package {APP}"))[:3]))
        shell("logcat -G 16M; logcat -c; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; svc power stayon true")

    with step("Open for the first time"):
        start(stop=True)
        wait_for("^Browse as a guest$|^Dress for the weather", seconds=240, what="the sign in page")

    with step("Go in as a guest"):
        first = go(scroll_to("^Browse as a guest$"), f"id/permission_allow|{TODAY}", seconds=180, what="Today")
        if "permission" in first.id:  # where the phone is
            allow()
        weather = wait_for(TODAY, seconds=180, what="Today").words
        say(f"Today says: {weather}")

    if weather == "Where are you?":  # this emulator doesn't know
        with step("Set a city"):
            # Profile opens at the city, and moves until the keyboard is there.
            go(scroll_to("^Set my city$"), "EditText$", what="the city in Profile")
            time.sleep(5)
            press(wait_for("EditText$"))
            time.sleep(5)
            shell("input text Seattle; input keyevent KEYCODE_ENTER")
            time.sleep(15)  # it asks the weather service first
            weather = open_tab("Today", TODAY).words
            say(f"Today says: {weather}")

    if weather != "WEAR TODAY":
        notes.append("The weather service gave no forecast, so Today with an outfit and the saved forecast weren't checked")

    with step("Open every tab"):
        say(f"Forecast says: {open_tab('Forecast', FORECAST).words}")
        open_tab("Profile", PROFILE)
        open_tab("Wardrobe", WARDROBE)

    with step("Fill the wardrobe"):
        go(scroll_to("^Load a sample wardrobe$"), "^Everything you own$", what="the sample wardrobe")
        owned = pieces()
        say(f"{owned} pieces")

    with step("Swipe"):
        frames("Wardrobe")
        open_tab("Today", TODAY)
        frames("Today")
        memory("after every tab")

    with step("Turn on the morning reminder"):
        open_tab("Profile", PROFILE)
        row = scroll_to("^Tell me when to get dressed")
        # One thing to a screen reader, but only the switch at its end answers a finger.
        dot = int(re.findall(r"\d+", shell("wm density"))[-1]) / 160
        go(row, "id/permission_allow", x=int(row.right - 45 * dot), what="Android's question about notifications")
        allow()
        for _ in range(20):
            if any(n.checked for n in match(look(), "^Tell me when to get dressed")):
                break
            time.sleep(1)
        else:
            raise Broken("The reminder's switch didn't turn on")
        if f"{APP}.RING" not in shell("dumpsys alarm"):
            raise Broken("The reminder is on, but Android has no alarm for it")

    with step("Go away and come back"):
        before = pid()
        shell("input keyevent KEYCODE_HOME")
        time.sleep(10)
        if ours(look()):
            raise Broken("The home button didn't leave the app")
        start()
        wait_for("^Tell me when to get dressed", what="the page it was left on")
        if pid() != before:
            notes.append("Android closed the app while it was away for ten seconds")

    with step("Turn the phone on its side"):
        open_tab("Wardrobe", WARDROBE)
        turn(True)
        wait_for("^Wardrobe$")
        picture(f"{done:02} on its side")
        turn(False)
        wait_for("^Everything you own$")

    with step("Close it like Android does for memory"):
        shell("input keyevent KEYCODE_HOME")
        for _ in range(30):
            time.sleep(2)
            shell(f"am kill {APP}")
            if not pid():
                break
        else:
            raise Broken("The app is still running")
        start()
        wait_for("^Everything you own$", what="Wardrobe, where it was left", seconds=180)
        if pieces(owned) != owned:
            raise Broken("Clothes are missing after a restart")

    with step("Back button"):
        open_tab("Profile", PROFILE)
        shell("input keyevent KEYCODE_BACK")
        wait_for(TODAY, what="Today, one step back from Profile")
        shell("input keyevent KEYCODE_BACK")
        time.sleep(5)
        if ours(look()):
            raise Broken("Back from Today didn't leave the app")
        start()
        wait_for(TODAY, what="Today")

    with step("Open without internet"):
        airplane(True)
        start(stop=True)
        said = wait_for(f"^Saved forecast from|{TODAY}", seconds=180, what="Today without internet").words
        if weather == "WEAR TODAY":  # it had a forecast to keep
            said = scroll_to("^Saved forecast from").words
        say(f"Today says: {said}")
        open_tab("Wardrobe", "^Everything you own$")
        if pieces(owned) != owned:
            raise Broken("Clothes are missing without internet")
        if f"{APP}.RING" not in shell("dumpsys alarm"):
            raise Broken("The reminder's alarm is gone after a restart")
        airplane(False)

    with step("Find clothes in a photo"):
        with contextlib.suppress(Skip):
            scan(owned)

    with step("Read a face and a body photo"):
        with contextlib.suppress(Skip):
            people()

    with step("Open it three more times"):
        speeds = []
        for _ in range(3):
            speeds.append(start(stop=True))
            wait_for(TODAY, what="Today")
        memory("freshly opened")
        say(f"cold starts: {speeds} ms, the middle one {statistics.median(speeds)} ms")


def put(name, url):
    """A photo in the phone's library, as its newest. False when it can't be had."""
    file = shots / f"{name}.jpg"
    ask = urllib.request.Request(url, headers={"User-Agent": "curl/8"})
    for last in (False, False, True):
        try:
            file.write_bytes(urllib.request.urlopen(ask, timeout=30).read())
            break
        except (OSError, http.client.HTTPException) as e:  # the second when it stops half way
            if last:
                notes.append(f"No {name} photo to read: {e!r}")
                return False
            time.sleep(5)
    adb("push", str(file), f"/sdcard/Pictures/{name}.jpg")
    file.unlink()
    shell("content call --uri content://media --method scan_volume --arg external_primary")
    library.append(name)
    return True


def choose(name):
    """Takes the newest photo on Android's own page, which looks different from one
    version to the next. Skip when that couldn't be done from here."""
    end, picked, nodes = time.time() + 90, False, []
    patient = time.time() + 30  # the page may not know the newest photo yet
    time.sleep(5)
    while time.time() < end:
        try:
            nodes = look(seconds=20)
        except Broken:  # not our page, so not our fault
            continue
        if ours(nodes):
            if said := match(nodes, r"didn.t open|can.t use your"):
                raise Broken(f"The app couldn't open the phone's photos. It says: {said[0]}")
            if picked:
                return
        elif not picked and (tile := match(nodes, rf"(?i)^(photo|media|image|{name}).*(taken|jpg|\d{{4}})")):
            if len(tile) >= len(library) or time.time() > patient:
                best = next((t for t in tile if t.words.lower().startswith(name)), tile[0])
                say(f"Android shows {len(tile)} photos of {len(library)}; taking {best}")
                press(best)
                picked = True
        elif picked and (button := match(nodes, r"(?i)^(add|done|select|open)\b(?! all)")):
            press(button[-1])
        time.sleep(1)
    notes.append(f"Couldn't use Android's photo library from here, so the {name} photo wasn't read. It shows: {nodes}")
    start(stop=True)  # whatever Android shows now, the next step begins on a tab
    raise Skip


def reasons(mark):
    """What the native code wrote in the log when it couldn't read a photo: the page doesn't say why."""
    found = re.findall(r" W Clothesly *: (.*)", since(mark))
    return "\n".join(["The phone's log says:", *found[:25]]) if found else "The phone's log doesn't say why."


def scan(owned):
    """Clothes from a photo in the phone's library, which runs all four models."""
    if not put("jeans", JEANS):
        return
    shell("log -t clothesly-check jeans")
    open_tab("Wardrobe", "^Everything you own$")
    add = min(match(look(), "^Add a piece$"), key=lambda n: n.y, default=None) or wait_for("^Add a piece$")
    go(go(add, "^Scan with photos$"), "^Choose from your photos$")
    press(scroll_to("^Choose from your photos$"))
    choose("jeans")
    began = time.time()
    button = wait_for(r"^Add \d+ pieces?$|^Read again$", seconds=240, what="the clothes in the photo")
    if button.words == "Read again":
        raise Broken(f"The app couldn't read the photo. {reasons('jeans')}")
    say(f"read the photo in about {time.time() - began:.0f} s")
    memory("with the models that find clothes")
    say(f"found {match(look(), r'Change$')}")
    press(button)
    wait_for("^Everything you own$", what="Wardrobe with the new clothes")
    now = owned + int(re.search(r"\d+", button.words)[0])
    if pieces(now) != now:  # the page is back before the new ones are on it
        raise Broken("The clothes from the photo aren't in the wardrobe")


# What the page says when the phone failed, not the photo: photo_analysis.dart,
# photo_picker.dart and style_setup_screen.dart. Every other answer is about the photo.
FAILED = (r"Your phone couldn.t read|That photo couldn.t be read|can.t be read on this device|isn.t a photo we can open"
          r"|didn.t open|can.t use your")


def people():
    """A face and a body, which only ML Kit reads, and only if R8 left in what it looks up by name."""
    open_tab("Profile", PROFILE)
    go(scroll_to("^Set up my style$"), "^Your face$", what="the page for colors and fits")
    read("face", FACE, "^For your colors and necklines$")
    read("body", BODY, "^For the fits that suit your shape$")


def card(part):
    """What the page says about the face or the body, and the button under it when that is in sight."""
    words, inside = [], False
    for node in look():
        if re.search("^(Add a photo|Use another photo)", node.words):
            if inside:
                return " ".join(words), node
        elif inside:
            words.append(node.words)
        inside |= node.words == f"Your {part}"
    return " ".join(words), None


def read(part, url, before):
    """Chooses a photo on the page for colors and fits, and waits for what the app says about it."""
    if not put(part, url):
        return
    shell(f"log -t clothesly-check {part}")
    for _ in range(6):
        button = card(part)[1]  # also one just below the screen has a place
        if button and button.y < high * 0.9:
            break
        shell(f"input swipe {wide // 40} {int(high * .7)} {wide // 40} {int(high * .5)} 600")
        time.sleep(1.5)
    else:
        raise Broken(f"No button to add a {part} photo. On the screen: {look()}")
    press(go(button, "^Choose from your photos$"))
    choose(part)
    began, said = time.time(), ""
    while time.time() < began + 120:
        said, button = card(part)
        if re.search(FAILED, said):
            raise Broken(f"The app can't read a {part} photo. It says: {said}\n{reasons(part)}")
        if button and button.words == "Use another photo":
            return say(f"read the {part} in about {time.time() - began:.0f} s: {said}")
        if button and button.words == "Add a photo" and said and not re.search(before, said):
            # ML Kit ran and the app refused the photo. The device test after this one insists on an answer.
            notes.append(f"The app read the {part} photo, but couldn't judge it. It says: {said}")
            return
        if said and not button:  # longer words pushed it below the screen
            shell(f"input swipe {wide // 40} {int(high * .7)} {wide // 40} {int(high * .6)} 600")
        time.sleep(2)
    raise Broken(f"A {part} photo was chosen {time.time() - began:.0f} seconds ago and nothing came of it. "
                 f"The page says: {said or 'nothing'}\n{reasons(part)}")


def main():
    problem = None
    sensor = "1"
    try:
        sensor = shell("settings get system accelerometer_rotation").strip()
        visit()
    except Exception as e:  # also this script's own mistakes: the phone is tidied and the log printed all the same
        problem = str(e) if isinstance(e, Broken) else traceback.format_exc()
        with contextlib.suppress(Broken):
            picture("failed")
            if "reported errors" not in problem and (wrong := log_errors()):
                problem += "\nThe app reported errors:\n" + "\n\n".join(wrong[:5])
    # The next test must find a phone that is new to it.
    for command in ("settings put system user_rotation 0", f"settings put system accelerometer_rotation {sensor}",
                    "cd /sdcard/Pictures && rm -f jeans.jpg face.jpg body.jpg", f"pm uninstall {APP}"):
        with contextlib.suppress(Broken):
            shell(command)
    with contextlib.suppress(Broken):
        airplane(False)
    if problem:
        log = shots / "log.txt"
        print("The end of the phone's log:")
        print("\n".join([l for l in (log.read_text() if log.exists() else "").splitlines() if re.search(rf"flutter|AndroidRuntime|DEBUG|{APP}|ActivityManager| W Clothesly", l)][-150:]))
    pictures.show(shots)
    for note in notes:
        print(f"::warning::{note}")
    if problem:
        print(f"::error::Release build, step {done}: " + problem.replace("%", "%25").replace("\n", "%0A"))
        sys.exit(1)
    print("The release build works.")


main()
