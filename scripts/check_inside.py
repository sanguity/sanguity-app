"""What's inside a built Android app that the manifest doesn't tell: libraries that load on a phone with memory pages of 16 KB, no
address of another machine in our own parts, no test and no record, and no more megabytes than app_sizes.txt allows.
scripts/check_apk.sh runs it:
    python3 -I scripts/check_inside.py <apk>"""
import io, json, os, re, struct, sys, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SIZES = os.path.join(HERE, "app_sizes.txt")
PAGE = 16384

# Every address in our own parts. Sanguity asks no other machine for anything: it has no leave to. The first two are opened in the
# phone's own browser, when a person taps for it; a page about a test is below the first one, and the engine's list has which
TEST_PAGES = "https://medlineplus.gov/"                         # the Timeline and Labs: "about this test"
ISSUES = "https://github.com/sanguity/sanguity-app/issues"      # About Sanguity: "report a problem"
KNOWN = {
    "Dart": {
        TEST_PAGES,
        "github.com",   # said, not opened: where the app's code is, and the page above if no browser opens
        # Flutter's and Dart's own, in what they say to a programmer, and two names of theirs that only look like addresses
        "https://api.flutter.dev/flutter/dart-ui/ChannelBuffers-class.html", "https://api.flutter.dev/flutter/material/Scaffold/of.html",
        "https://docs.flutter.dev/release/breaking-changes/network-policy-ios-android.", "https://pub.dev/",
        "dart.io", "plugins.flutter.io",
    },
    "Kotlin": {
        TEST_PAGES, ISSUES,
        # Flutter's and Android's own, in what they say to a programmer; the name of a kind of data in pictures; a name in Kotlin
        "https://developer.android.com/guide/topics/permissions/overview",
        "https://developer.android.com/reference/android/view/View#announceForAccessibility(java.lang.CharSequence",
        "https://docs.flutter.dev/deployment/android#what-are-the-supported-target-architectures",
        "https://docs.flutter.dev/release/breaking-changes/restrict-android-engine-flags-release-mode",
        "https://github.com/flutter/flutter/issues/165510", "http://ns.adobe.com/xap/1.0/", "Dispatchers.IO",
    },
    "C": {"https://android.googlesource.com/toolchain/llvm-project"},   # the compiler's, which signs what it makes
    "Python": set(),
}
ADDRESS = re.compile(rb"(?i)(?<![a-z0-9+.-])(?!file:|content:|android\.resource:)[a-z][a-z0-9+.-]{1,20}://[^\s\"'<>\\\x00-\x1f\x7f-\xff)`\]]*"
                     rb"|(?<![\w.$/@:-])(?:[a-z0-9-]+\.)+(?:com|org|net|gov|edu|io|dev|cloud|eu|de)(?!\.?[\w$-])"
                     rb"|(?<![\w.-])\d{1,3}(?:\.\d{1,3}){3}(?![\w.-])")
WIDE = re.compile(rb"(?:[!-~]\0){6,}")   # text with two bytes to a letter

# The zips serious_python makes, and one it leaves empty
ZIPS = {f"assets/{name}.zip": f"{name}.zip: " for name in ("app", "sitepackages", "stdlib", "extract")}
# All the files that aren't code, where ours are. Python's packages and library: only the kinds that records come in are looked for
ASSETS = {
    *ZIPS, "assets/libraries.txt",
    *(f"assets/flutter_assets/{name}" for name in (
        "AssetManifest.bin", "FontManifest.json", "NativeAssetsManifest.json", "NOTICES.Z", "LICENSE", "LICENSE-EXCEPTION.md",
        "assets/licences.json", "assets/privacy-policy.md", "assets/fonts/Inter.ttf", "assets/fonts/InterExt.ttf",
        "assets/fonts/Inter-OFL.txt", "assets/icons/Lucide-LICENSE.txt", "fonts/MaterialIcons-Regular.otf",
        "shaders/ink_sparkle.frag", "shaders/stretch_effect.frag", "packages/material_ui/shaders/ink_sparkle.frag")),
}
ASSET_FOLDERS = ("assets/reader/", "assets/dexopt/")   # the first is compared with the app's own Python: pack_reader.py --check
PYTHON = {
    "start", "requirements.txt", "engine/commit.txt", "engine/draft.txt", "engine/lab-aliases.json", "engine/lab-test-pages.json",
    "engine/explanations.json", "engine/condition-presets.json", "engine/server/directory/providers.json",
    "engine/server/passwords/README.md", "engine/server/passwords/common.txt.gz", "engine/server/wordlist/README.md",
}
TEST = re.compile(r"(?i)(?:^|[/ ])(?:tests?|testdata|integration_test|conftest|fixtures?|samples?)(?:[/.]|$)|(?:^|/)test_[^/]*$|_test\.\w+$")
# People and things that only our tests' records and the engine's samples have
MADE_UP = [name.encode() for name in ("quorvelin", "quorvane", "fictionamide", "willowbrook", "ada test")]
TESTING = (b"integration_test", b"flutter_test")   # the packages a test needs, by their names in compiled code


def kinds():
    """The ends of the names of files that hold records: all the engine reads, and what Sanguity keeps its own in."""
    with open(os.path.join(HERE, "..", "testdata", "kinds.json"), encoding="utf-8") as f:
        return tuple({it["ending"] for it in json.load(f)["read"]} - {".txt", ".json"} | {".sanguity", ".db", ".sqlite", ".sqlite3"})


def files(z, inside=""):
    """(name, what's in it, its entry in the app, or None in a zip in it) of every file."""
    for info in z.infolist():
        if info.is_dir():
            continue
        data = z.read(info)
        yield inside + info.filename, data, None if inside else info
        if not inside and info.filename in ZIPS:
            with zipfile.ZipFile(io.BytesIO(data)) as more:
                yield from files(more, ZIPS[info.filename])


def start_of(z, info):
    """Where a file's own bytes begin in the package."""
    z.fp.seek(info.header_offset + 26)
    name, extra = struct.unpack("<HH", z.fp.read(4))
    return info.header_offset + 30 + name + extra


def unfit(data):
    """Why a phone with pages of 16 KB can't load a library, or None."""
    if data[4:6] != b"\x02\x01":
        return "isn't a library of 64 bits"
    try:
        table, = struct.unpack_from("<Q", data, 32)
        size, count = struct.unpack_from("<HH", data, 54)
        loads = [struct.unpack_from("<IIQQQQQQ", data, table + n * size) for n in range(count)]
    except struct.error:
        return "is cut short"
    loads = [(offset, address, align) for kind, _, offset, address, _, _, _, align in loads if kind == 1]
    if not loads:
        return "has no part to load"
    if small := [align for _, _, align in loads if align < PAGE or align % PAGE]:
        return f"was made for pages of {small[0]} bytes, not of 16 KB"
    if any((address - offset) % PAGE for offset, address, _ in loads):
        return "has a part that doesn't fit pages of 16 KB"


def part_of(name):
    """Which of our own parts a file is, for its addresses. The engine isn't one: it names the sources of what it explains, and the
    services a self-hosted Sanguity can use. That the app has no internet permission is what holds there."""
    if re.fullmatch(r"lib/[^/]+/libapp\.so", name):
        return "Dart"
    if re.fullmatch(r"lib/[^/]+/libreader\.so", name):
        return "C"
    if re.fullmatch(r"classes\d*\.dex|resources\.arsc", name):
        return "Kotlin"
    if name.startswith("app.zip: ") and not name.startswith("app.zip: engine/"):
        return "Python"


def addresses(data):
    wide = b"\n".join(it.replace(b"\0", b"") for it in WIDE.findall(data))
    return {it.decode("ascii", "replace") for it in ADDRESS.findall(data) + ADDRESS.findall(wide)}


def no_part(name, records):
    """Why a file shouldn't be in the app, going by its name, or None."""
    if name.startswith("res/"):   # pictures and words of the screens, and AndroidX's own: one is called abc_vector_test.xml
        return None
    if TEST.search(name):
        return "is a test, by its name"
    if name.startswith("app.zip: "):
        known = name.endswith(".pyc") or name.removeprefix("app.zip: ") in PYTHON
    else:
        known = not name.startswith("assets/") or name in ASSETS or name.startswith(ASSET_FOLDERS)
    if not known:
        return "is in the app, and nobody has said what it is (ASSETS and PYTHON in scripts/check_inside.py): no record may be in it"
    if name.lower().endswith(records) and name not in ZIPS and name != "AndroidManifest.xml":
        return "is of a kind that holds records"


def limits(path):
    with open(path, encoding="utf-8") as f:
        lines = [line.split("#")[0].split() for line in f]
    return {kind: int(most) for kind, most in filter(None, lines)}


def check(apk, sizes=SIZES):
    """What to say of an app, and what's wrong with it: two lists of words."""
    said, wrong, phones, libraries, records = [], [], set(), 0, kinds()
    with zipfile.ZipFile(apk) as z:
        for name, data, info in files(z):
            if found := re.match(r"lib/([^/]+)/", name):
                phones.add(found[1])
            if name.endswith(".so") or data[:4] == b"\x7fELF":
                libraries += 1
                if data[:4] != b"\x7fELF":
                    wrong.append(f"{name} isn't a library")
                elif why := unfit(data):
                    wrong.append(f"{name} {why}")
                elif info and info.compress_type != zipfile.ZIP_STORED:
                    wrong.append(f"{name} is compressed: Android loads it straight from the package")
                elif info and (at := start_of(z, info)) % PAGE:
                    wrong.append(f"{name} begins at byte {at}, which isn't where a page of 16 KB does")
            if why := no_part(name, records):
                wrong.append(f"{name} {why}")
                continue
            if (part := part_of(name)) and (strange := sorted(addresses(data) - KNOWN[part])):
                wrong.append(f"{name} has {', '.join(strange[:5])}: every address in our own parts has to be named (KNOWN in scripts/check_inside.py)")
            small = data.lower()
            if names := [word.decode() for word in MADE_UP if word in small]:
                wrong.append(f"{name} has something of a made up person of our tests: {', '.join(names)}")
            if part in ("Dart", "Kotlin") and any(word in data for word in TESTING):
                wrong.append(f"{name} has a test in it")
    said.append(f"Libraries: {libraries}, " + ("not all of them for pages of 16 KB" if any(".so " in w for w in wrong) else "all for pages of 16 KB"))
    if len(phones) == 1:   # an app file. All phones' at once, or an app's main part without them, is only made to look at or to try
        phone, size, most = phones.pop(), os.path.getsize(apk) / 1e6, limits(sizes)
        if phone not in most:
            wrong.append(f"{os.path.basename(sizes)} has no limit for {phone}")
        else:
            said.append(f"Size, {phone}: {size:.1f} MB, {most[phone]} MB at most")
            if size > most[phone]:
                wrong.append(f"the app for {phone} has {size:.1f} MB, and {most[phone]} MB is the most: find what grew, or raise it in {os.path.basename(sizes)}")
    return said, wrong


if __name__ == "__main__":
    said, wrong = check(sys.argv[1])
    for line in said:
        print(f"  {line}")
        if line.startswith("Size") and (summary := os.environ.get("GITHUB_STEP_SUMMARY")):
            with open(summary, "a", encoding="utf-8") as f:
                f.write(f"- The Android app. {line}\n")
    for line in wrong:
        print(f"  FAIL: {line}")
    sys.exit(bool(wrong))
