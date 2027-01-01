#!/usr/bin/env python3
"""Checks an app bundle and an APK the way Google Play does.

    check_android.py app-release.aab app-release.apk

16 KB: from February 1, 2027, Google Play refuses updates whose 64-bit native
libraries only fit 4 KB memory pages.
https://developer.android.com/guide/practices/page-sizes

Permissions: a plugin can add one without anybody noticing, and each one shows
on the store page. A new one that is meant to be there is added to PERMISSIONS.

Code: from February 15, 2027, Google Play may show an app less often, or refuse
its updates, when it holds 10 MB of code (DEX) or more and less than 25% of it is
shrunk, optimized and obfuscated. R8 takes unused code out to stay far below that.
It can't see what is found by name, so this looks whether all of that is still there.
https://developer.android.com/google/play/vitals/code-optimization
"""
import json
import os
import re
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

PAGE = 16 * 1024
APP = "io.github.shivanjayb.clothesly"
PERMISSIONS = {
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",  # ML Kit
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.POST_NOTIFICATIONS",  # the morning reminder
    "android.permission.RECEIVE_BOOT_COMPLETED",  # the morning reminder
    "android.permission.WAKE_LOCK",  # ML Kit
    f"{APP}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",  # AndroidX
}
LOAD, RELRO = 1, 0x6474E552
MOST_CODE = 10_000_000  # bytes, before compressing
# Kept whole by android/app/proguard-rules.pro, which says why.
WHOLE = ("io.github.shivanjayb.", "io.flutter.", "com.github.dart_lang.", "com.baseflow.", "com.llfbandit.", "com.tekartik.",
         "dev.fluttercommunity.", "com.google.", "org.tensorflow.", "androidx.work.", "androidx.room.", "androidx.datastore.")
# In the manifest only for Google Play services to read. No such class was ever in the app.
NO_CLASS = {"com.google.android.gms.metadata.ModuleDependencies"}

problems = []


def segments(elf):
    """(type, offset, virtual address, size in the file, size in memory, alignment) of every program header."""
    if elf[:4] != b"\x7fELF" or elf[4] != 2:
        raise ValueError("not a 64-bit library")
    start, = struct.unpack_from("<Q", elf, 0x20)
    size, count = struct.unpack_from("<HH", elf, 0x36)
    for i in range(count):
        kind, _, offset, address, _, on_file, in_memory, align = struct.unpack_from("<IIQQQQQQ", elf, start + i * size)
        yield kind, offset, address, on_file, in_memory, align


def fits(elf):
    """What is wrong with this library on 16 KB pages, or None."""
    parts = list(segments(elf))
    loads = [p for p in parts if p[0] == LOAD]
    if any(align < PAGE for *_, align in loads):
        return f"aligned to {min(p[5] for p in loads)} bytes"
    for _, _, address, _, size, _ in (p for p in parts if p[0] == RELRO):
        end = address + size
        # Rounding a part-filled page down leaves the rest writable; only the
        # end of its own segment may stop short.
        if end % PAGE and not any(a <= address and end >= a + m for _, _, a, _, m, _ in loads):
            return "its read-only part ends in the middle of a page"
    return None


def libraries(path):
    with zipfile.ZipFile(path) as z:
        names = [n for n in z.namelist() if re.search(r"(^|/)lib/(arm64-v8a|x86_64)/[^/]+\.so$", n)]
        if not names:
            problems.append(f"{path}: no 64-bit libraries, which Google Play needs")
        for name in sorted(names):
            wrong = fits(z.read(name))
            print(f"{'BAD ' if wrong else 'ok  '} {name}{': ' + wrong if wrong else ''}")
            if wrong:
                problems.append(f"{name}: {wrong}")


def number(data, at):
    value = shift = 0
    while True:
        byte = data[at]
        value |= (byte & 0x7F) << shift
        at, shift = at + 1, shift + 7
        if byte < 0x80:
            return value, at


def field(data, wanted):
    """One field of a protocol buffer: bytes, a number, or b"" when it is not there."""
    at, found = 0, b""
    while at < len(data):
        key, at = number(data, at)
        kind = key & 7
        if kind == 0:
            value, at = number(data, at)
        elif kind == 2:
            length, at = number(data, at)
            value, at = data[at:at + length], at + length
        else:
            at += 8 if kind == 1 else 4
            continue
        if key >> 3 == wanted:
            found = value
    return found


def tool(name):
    home = Path(os.environ["ANDROID_HOME"], "build-tools")
    return str(max(home.glob(f"*/{name}"), key=lambda p: [int(n) for n in re.findall(r"\d+", p.parent.name)]))


def classes(dex):
    """The classes in a .dex file, by name, with which of them can be made without giving them anything.
    https://source.android.com/docs/core/runtime/dex-format"""
    def at(where):
        return struct.unpack_from("<I", dex, where)[0]

    strings, types, protos, methods, defined = ((at(o + 4), at(o)) for o in (0x38, 0x40, 0x48, 0x58, 0x60))

    def text(i):
        _, start = number(dex, at(strings[0] + 4 * i))
        return dex[start:dex.index(b"\0", start)].decode("utf-8", "replace")

    names = [text(at(types[0] + 4 * i)) for i in range(types[1])]
    empty = set()  # methods that are a constructor and ask for nothing
    for i in range(methods[1]):
        _, proto, name = struct.unpack_from("<HHI", dex, methods[0] + 8 * i)
        if not at(protos[0] + 12 * proto + 8) and text(name) == "<init>":
            empty.add(i)
    found = {}
    for i in range(defined[1]):
        kind, *_, data, _ = struct.unpack_from("<8I", dex, defined[0] + 32 * i)
        makes = False
        if data:
            counts = []
            for _ in range(4):
                count, data = number(dex, data)
                counts.append(count)
            for _ in range(2 * (counts[0] + counts[1])):  # its fields
                _, data = number(dex, data)
            method = 0
            for _ in range(counts[2]):
                step, data = number(dex, data)
                method += step
                makes |= method in empty
                for _ in range(2):
                    _, data = number(dex, data)
        found[names[kind][1:-1].replace("/", ".")] = makes
    return found


def code(path):
    """Its size, and what Android and C++ look up by name but R8 took out."""
    with zipfile.ZipFile(path) as z:
        parts = [z.read(n) for n in z.namelist() if re.search(r"(^|/)classes\d*\.dex$", n)]
        there = {name: makes for part in parts for name, makes in classes(part).items()}
        size = sum(map(len, parts))
        print(f"{'BAD ' if size >= MOST_CODE else 'ok  '} {path}: {size / 1e6:.1f} MB of code in {len(there)} classes")
        if size >= MOST_CODE:
            problems.append(f"{path} holds {size / 1e6:.1f} MB of code; from 10 MB on, Google Play wants it shrunk, optimized and obfuscated")
        # C++ finds classes by names like com/google/android/gms/…/zzbg. ML Kit's libraries also hold
        # their makers' own names for them, under com/google/mediapipe and others, which no app has.
        named = {m.decode().replace("/", ".") for n in z.namelist() if re.search(r"lib/(arm64-v8a|x86_64)/(?!libapp)[^/]+\.so$", n)
                 for m in re.findall(rb"(?<=[\0L])(?:com/google/android/gms|com/github/dart_lang|io/flutter|org/tensorflow)/[\w/$]+(?=[\0;])", z.read(n))}
    gone = sorted(named - set(there))
    if gone:
        problems.append(f"{path}: C++ looks for {len(gone)} classes that are gone, such as {', '.join(gone[:5])}")
    return there, len(named)


bundle, apk = sys.argv[1:]
libraries(bundle)
with zipfile.ZipFile(bundle) as z:
    config = z.read("BundleConfig.pb")
    size = sum(i.compress_size for i in z.infolist())
    names = set(z.namelist())
    notes = "BUNDLE-METADATA/com.android.tools/r8.json"
    r8 = json.loads(z.read(notes)) if notes in names else {}
# Google Play makes the downloads from the bundle, and zips them the way it says.
page = field(field(field(config, 2), 2), 2)  # optimizations.uncompress_native_libraries.alignment
page = {1: "4 KB", 2: "16 KB", 3: "64 KB"}.get(page, "4 KB")
print(f"{'BAD ' if page == '4 KB' else 'ok  '} downloads are zipped on {page} pages; the bundle is {size / 1e6:.1f} MB")
if page == "4 KB":
    problems.append("the bundle asks for downloads zipped on 4 KB pages")

aligned = subprocess.run([tool("zipalign"), "-c", "-P", "16", "4", apk], capture_output=True, text=True)
print("ok   the APK is zipped on 16 KB pages" if not aligned.returncode else "BAD  the APK is not zipped on 16 KB pages")
if aligned.returncode:
    problems.append("zipalign: the APK's libraries do not start on a 16 KB page")

shown = subprocess.run([tool("aapt2"), "dump", "badging", apk], capture_output=True, text=True, check=True).stdout
asked = set(re.findall(r"^uses-permission(?:-sdk-23)?: name='([^']+)'", shown, re.M))
target = int(re.search(r"targetSdkVersion:'(\d+)'", shown)[1])
print(f"     target SDK {target}, permissions: {', '.join(sorted(p.split('.')[-1] for p in asked))}")
for extra in sorted(asked - PERMISSIONS):
    problems.append(f"new permission: {extra}")
if target < 36:
    problems.append(f"targets SDK {target}; Google Play asks for 36")

if not r8.get("options", {}).get("isShrinkingEnabled"):
    problems.append("R8 didn't shrink the code: isMinifyEnabled in android/app/build.gradle.kts")
if "BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map" not in names:
    problems.append("the bundle has no mapping file, so crash reports in Play Console can't be read")
code(bundle)
there, named = code(apk)
wanted, tag = set(), ""  # classes Android makes itself, or a library does from their name in the manifest
tree = subprocess.run([tool("aapt2"), "dump", "xmltree", "--file", "AndroidManifest.xml", apk], capture_output=True, text=True, check=True).stdout
for part in re.split(r"\n\s*E: ", tree):
    tag = part.split()[0]
    name, value = (re.search(rf':{key}\(0x\w+\)="([^"]*)"', part) for key in ("name", "value"))
    if name and (tag in ("activity", "service", "receiver", "provider") or value and value[1] == "androidx.startup"
                 or name[1].startswith(("com.google.firebase.components:", "backend:"))):
        wanted.add(name[1].split(":")[-1])
wanted -= NO_CLASS
for name in sorted(wanted):
    if not there.get(name):
        problems.append(f"{name} is in the manifest, but {'its empty constructor' if name in there else 'the class'} is gone")
print(f"     looked for {len(wanted)} classes that the manifest names and {named} that C++ names")
# Everything R8 took out, as it wrote it down for this build.
taken = Path(bundle).resolve().parents[2] / "mapping/release/usage.txt"
if not taken.exists():
    problems.append(f"no {taken}, so nobody knows what R8 took out")
else:
    # Names with $$ or lambda$ are made up while building, so nothing asks for them.
    lost, inside = [], ""
    for line in taken.read_text().splitlines():
        if not line.startswith(" "):
            inside = line.rstrip(":")
        if inside.startswith(WHOLE) and not re.search(r"\$\$|lambda\$", inside + line) and not line.endswith(":"):
            lost.append(line if line == inside else f"{inside}: {line.strip()}")
    print(f"{'BAD ' if lost else 'ok  '} R8 left {len(WHOLE)} packages whole")
    if lost:
        problems.append(f"R8 took {len(lost)} things out of packages that must stay whole (proguard-rules.pro), such as " + "; ".join(lost[:5]))

for problem in problems:
    print(f"::error::{problem}")
sys.exit(bool(problems))
