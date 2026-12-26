#!/usr/bin/env python3
"""Fails unless the iPhone app, built for a real phone, is one Apple takes:
  - each program in it that uses something Apple wants a reason for has that reason in the PrivacyInfo.xcprivacy beside
    it, and no such file says that anything is collected or anyone followed;
  - every program is for a phone, of the iOS the app is for, and is the app itself or in a framework of its own, each with
    an Info.plist in order;
  - it's for the iPhone only: nothing was laid out or tried for the iPad, and Apple lets an app add
    that one later but not take it away;
  - no file of tests or samples is in it, and Info.plist has the answer on encryption, and says what the camera and Face ID
    are for, and of nothing else: the app asks for no more, the microphone above all;
  - nothing in it but Flutter itself knows how to record sound, and Flutter's camera package for the iPhone, which does, isn't
    there: a page is scanned on Apple's own.
The rules, from Apple's pages of 24 December 2026, are under developer.apple.com/documentation/bundleresources:
describing-use-of-required-reason-api, .../nsprivacyaccessedapitype and placing-content-in-a-bundle.
What a program looks up by a name it makes up while it runs isn't seen.

  python3 scripts/check_iphone.py <Runner.app>     (scripts/archive_iphone.sh builds one, and runs this)
"""

import os
import plistlib
import re
import struct
import sys

XCODES = "CFBundleIcons~ipad"   # Xcode writes it by itself, also into an app for the iPhone only
OLDEST = "15.0"
APPLE = "NSPrivacyAccessedAPICategory"
# Each kind of use: Apple's reasons for it, the names a program asks the phone for, and the words it says to objects
KINDS = {
    # Free space has two reasons in the app: E174.1, as it looks whether there's room for a backup or a restore, and 85F4.1, as
    # it shows the figure if there isn't: "This needs about ... free, and there's ..." (NO_ROOM_SAID in the engine's phone_backup.py)
    "FileTimestamp": (
        {"DDA9.1", "C617.1", "3B52.1", "0A2A.1"},
        r"_(f|l)?stat|_fstatat|_f?getattrlist|_getattrlist(bulk|at)|_NSURL(ContentModification|Creation)DateKey"
        r"|_NSFile(Modification|Creation)Date|.*URLResourceValuesV\d+(contentModificationDate|creationDate).*",
        {"creationDate", "modificationDate", "fileModificationDate"}),
    "SystemBootTime": ({"35F9.1", "8FFB.1", "3D61.1"}, r"_mach_absolute_time", {"systemUptime"}),
    "DiskSpace": (
        {"85F4.1", "E174.1", "7D9E.1", "B728.1"},
        r"_f?statv?fs|_f?getattrlist|_getattrlistat|_NSURLVolume\w*Capacity\w*Key|_NSFileSystem(Free)?Size"
        r"|.*URLResourceValuesV\d+volume\w*Capacity.*", set()),
    "ActiveKeyboards": ({"3EC4.1", "54BD.1"}, r"(?!)", {"activeInputModes"}),
    "UserDefaults": ({"CA92.1", "1C8F.1", "C56D.1", "AC6B.1"}, r"_OBJC_CLASS_\$_NSUserDefaults", set()),
}
PRIVACY = "PrivacyInfo.xcprivacy"
ASKS = {"NSCameraUsageDescription", "NSFaceIDUsageDescription"}   # what the person is asked for, each with why
# The frameworks whose reasons are written here, as they come without
OURS = {f"Frameworks/{name.removesuffix('.xcprivacy')}.framework" for name in os.listdir(
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ios", "PrivacyManifests"))}
NOTHING = {"NSPrivacyTracking": False, "NSPrivacyTrackingDomains": [], "NSPrivacyCollectedDataTypes": []}
SOUND = re.compile(r"_AVMediaTypeAudio|_(OBJC_CLASS_\$_)?AVAudio\w*")
CAMERA_PACKAGE = "camera_avfoundation"
PROGRAM = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf", b"!<ar"}
TESTS = re.compile(r"(^|/)(tests?|samples?|fixtures|integration_test|test_[^/]*|sample[-_][^/]*|[^/]*_test\.[^/]*)(/|$)", re.I)


class Program:
    """What one program says of itself: its kind of processor, phone and iOS, and the names it uses from outside."""

    def __init__(self, data):
        magic, cpu, _, _, count, _, _, _ = struct.unpack_from("<8I", data)
        if magic != 0xFEEDFACF:
            raise ValueError("not a program of 64 bits")
        self.cpu = {0x0100000C: "arm64", 0x01000007: "x86_64"}.get(cpu, hex(cpu))
        self.phone, self.ios, self.names, self.words = None, None, None, set()
        at = 32
        for _ in range(count):
            kind, size = struct.unpack_from("<2I", data, at)
            if kind == 0x2:   # its table of names
                table, many, texts, _ = struct.unpack_from("<4I", data, at + 8)
                self.names = set()
                for i in range(many):
                    name, how = struct.unpack_from("<IB", data, table + 16 * i)
                    if how & 0xEF == 0x01:   # from outside, and no note for a debugger
                        self.names.add(text(data, texts + name))
            elif kind == 0x19:   # a part of it in memory
                for i in range(struct.unpack_from("<I", data, at + 64)[0]):
                    section = at + 72 + 80 * i
                    if data[section:section + 16].rstrip(b"\0") == b"__objc_methname":
                        length, start = struct.unpack_from("<QI", data, section + 40)
                        self.words |= {w.decode("utf-8", "replace") for w in data[start:start + length].split(b"\0")}
            elif kind == 0x32:
                phone, ios = struct.unpack_from("<2I", data, at + 8)
                self.phone, self.ios = {2: "iPhone", 7: "simulator"}.get(phone, f"system {phone}"), version(ios)
            elif kind == 0x25:   # how older tools say it; a simulator on arm64 is newer than that
                self.phone, self.ios = "iPhone", version(struct.unpack_from("<I", data, at + 8)[0])
            at += size
        if self.names is None or self.ios is None:
            raise ValueError("it doesn't say what it uses, or for which iOS it is")

    def uses(self):
        """{kind: the names and words of that kind}"""
        found = {kind: sorted({n for n in self.names if re.fullmatch(names, n)} | self.words & words)
                 for kind, (_, names, words) in KINDS.items()}
        return {kind: names for kind, names in found.items() if names}


def text(data, at):
    return data[at:data.index(b"\0", at)].decode("utf-8", "replace")


def version(number):
    return number >> 16, number >> 8 & 0xFF


def programs(data):
    """The programs in a file, one for each kind of processor."""
    if data[:4] != b"\xca\xfe\xba\xbe":
        return [Program(data)]
    parts = [struct.unpack_from(">5I", data, 8 + 20 * i) for i in range(struct.unpack_from(">I", data, 4)[0])]
    return [Program(data[start:start + size]) for _, _, start, size, _ in parts]


def reasons(path, wrong, name):
    """The kinds of use a PrivacyInfo.xcprivacy gives reasons for. What's not in order in it goes to wrong."""
    with open(path, "rb") as f:
        said = plistlib.load(f)
    listed = said.pop("NSPrivacyAccessedAPITypes", [])
    for key, value in said.items():
        if key not in NOTHING or value != NOTHING[key]:
            wrong.append(f"{name}: {key} is {value!r}, and the app collects nothing and follows nobody")
    kinds = set()
    for use in listed:
        kind, why = use["NSPrivacyAccessedAPIType"].removeprefix(APPLE), use["NSPrivacyAccessedAPITypeReasons"]
        if kind not in KINDS or not why or set(why) - KINDS[kind][0]:
            wrong.append(f"{name}: Apple has no such reasons for {kind}: {', '.join(why) or 'none'}")
        kinds.add(kind)
    return kinds


def described(folder, name, app, seen, wrong):
    """Whether a framework's Info.plist is as Apple wants it."""
    path = os.path.join(folder, "Info.plist")
    if not os.path.exists(path):
        wrong.append(f"{name}: it has no Info.plist")
        return
    with open(path, "rb") as f:
        info = plistlib.load(f)
    number = r"\d+(\.\d+){0,2}"
    for key, right in (
            ("CFBundleIdentifier", lambda v: re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", v) and v not in seen),
            ("CFBundleExecutable", lambda v: v == os.path.basename(folder).removesuffix(".framework")),
            ("CFBundlePackageType", lambda v: v == "FMWK"),
            ("CFBundleShortVersionString", lambda v: re.fullmatch(number, v)),
            ("CFBundleVersion", lambda v: re.fullmatch(number, v)),
            ("MinimumOSVersion", lambda v: v == app)):
        if not right(info.get(key, "")):
            wrong.append(f"{name}: its {key} is {info.get(key)!r}")
    if info.get("CFBundleSupportedPlatforms", ["iPhoneOS"]) != ["iPhoneOS"]:
        wrong.append(f"{name}: its CFBundleSupportedPlatforms is {info['CFBundleSupportedPlatforms']!r}")
    seen.add(info.get("CFBundleIdentifier"))


def look(app):
    """What's wrong with the app, a line for each. Prints what uses what."""
    wrong = []
    files = sorted(os.path.relpath(os.path.join(folder, f), app) for folder, _, names in os.walk(app) for f in names)
    with open(os.path.join(app, "Info.plist"), "rb") as f:
        info = plistlib.load(f)
    if info.get("MinimumOSVersion") != OLDEST:
        wrong.append(f"Info.plist: the app is for iOS {OLDEST}, not {info.get('MinimumOSVersion')}")
    if info.get("UIDeviceFamily") != [1]:
        wrong.append(f"Info.plist: the app is for the iPhone only, UIDeviceFamily [1], not {info.get('UIDeviceFamily')}")
    if ipads := sorted(key for key in info if key.endswith("~ipad") and key != XCODES):
        wrong.append(f"Info.plist: {', '.join(ipads)} is for an iPad")
    if info.get("ITSAppUsesNonExemptEncryption") is not False:
        wrong.append("Info.plist: ITSAppUsesNonExemptEncryption isn't there with the answer no")

    asks = {key for key in info if key.endswith("UsageDescription") and info[key]}
    if asks != ASKS:
        wrong.append(f"Info.plist: the app may ask for {', '.join(sorted(ASKS))}, but it's {', '.join(sorted(asks)) or 'nothing'}")

    used, seen, frameworks = {}, {info["CFBundleIdentifier"]}, set()   # used: {the folder of a program: its uses}
    for name in files:
        path = os.path.join(app, name)
        with open(path, "rb") as f:
            start = f.read(4)
            data = start + f.read() if start in PROGRAM or name.endswith((".so", ".dylib", ".a", ".o", ".fwork")) else b""
        if TESTS.search(name):
            wrong.append(f"{name}: a file of tests or samples")
        if name.endswith(".fwork"):   # Python looks here for where a module's framework is
            if not os.path.isfile(os.path.join(app, data.decode().strip())):
                wrong.append(f"{name}: there's no {data.decode().strip()}")
            continue
        if os.path.basename(name) == PRIVACY:
            reasons(path, wrong, name)
        if not data:
            continue
        framework = re.fullmatch(r"Frameworks/([^/]+)\.framework/\1", name)
        if not framework and name != info["CFBundleExecutable"]:
            wrong.append(f"{name}: a program or library outside a framework")
            continue
        folder = os.path.dirname(name)
        if framework:
            frameworks.add(folder)
        try:
            parts = programs(data)
        except (ValueError, struct.error) as e:
            wrong.append(f"{name}: it can't be read: {e}")
            continue
        for part in parts:
            if (part.cpu, part.phone) != ("arm64", "iPhone"):
                wrong.append(f"{name}: a part for {part.cpu}, {part.phone}")
            elif part.ios > version_of(OLDEST):
                wrong.append(f"{name}: it needs iOS {'.'.join(map(str, part.ios))}")
            if any("XCTest" in n for n in part.names):
                wrong.append(f"{name}: it uses XCTest, so tests are in it")
            for kind, names in part.uses().items():
                used.setdefault(folder, {}).setdefault(kind, set()).update(names)

            sound = sorted(n for n in part.names if SOUND.fullmatch(n))
            if sound and folder != "Frameworks/Flutter.framework":
                wrong.append(f"{name}: it can record or play sound: {', '.join(sound)}")

    folders = {os.path.dirname(f) for f in files}
    for folder in sorted({m[0] for f in files if (m := re.match(rf".*?{CAMERA_PACKAGE}[^/]*", f))}):
        wrong.append(f"{folder}: Flutter's camera package for the iPhone is in it, and that can record sound")
    for folder in sorted({m[0] for f in folders if (m := re.match(r"Frameworks/[^/]+\.framework", f))}):
        described(os.path.join(app, folder), folder, OLDEST, seen, wrong)
        if folder not in frameworks:
            wrong.append(f"{folder}: there's no program in it")

    # The engine is the app's own code, and what it asks the phone goes through Python
    for kind, names in used.get("Frameworks/Python.framework", {}).items():
        used.setdefault("", {}).setdefault(kind, set()).update(names)
    for folder in sorted(used.keys() | {""} | OURS & frameworks):
        name, uses, path = folder or os.path.basename(app), used.get(folder, {}), os.path.join(app, folder, PRIVACY)
        listed = reasons(path, [], name) if os.path.exists(path) else set()
        for kind, names in sorted(uses.items()):
            print(f"  {name}: {kind} ({', '.join(sorted(names))})")
            if kind not in listed:
                wrong.append(f"{name}: no reason is listed for {kind}, which it uses: {', '.join(sorted(names))}")
        if not folder or folder in OURS:
            for kind in sorted(listed - uses.keys()):
                wrong.append(f"{name}: a reason is listed for {kind}, which nothing uses")
    return wrong


def version_of(text):
    return tuple(int(n) for n in text.split("."))


def main():
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        sys.exit(__doc__)
    app = os.path.normpath(sys.argv[1])
    print(f"{os.path.basename(app)}, what in it uses something Apple wants a reason for:")
    wrong = look(app)
    for line in wrong:
        print(f"  FAIL: {line}")
    print("  OK" if not wrong else f"  {len(wrong)} wrong")
    sys.exit(bool(wrong))


if __name__ == "__main__":
    main()
