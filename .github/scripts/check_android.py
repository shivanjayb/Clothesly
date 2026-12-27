#!/usr/bin/env python3
"""Checks an app bundle and an APK the way Google Play does.

    check_android.py app-release.aab app-release.apk

16 KB: from February 1, 2027, Google Play refuses updates whose 64-bit native
libraries only fit 4 KB memory pages.
https://developer.android.com/guide/practices/page-sizes

Permissions: a plugin can add one without anybody noticing, and each one shows
on the store page. A new one that is meant to be there is added to PERMISSIONS.
"""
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


bundle, apk = sys.argv[1:]
libraries(bundle)
with zipfile.ZipFile(bundle) as z:
    config = z.read("BundleConfig.pb")
    size = sum(i.compress_size for i in z.infolist())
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

for problem in problems:
    print(f"::error::{problem}")
sys.exit(bool(problems))
