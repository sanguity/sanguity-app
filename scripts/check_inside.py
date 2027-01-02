"""What's inside a built Android app that the manifest doesn't tell: libraries that load on a phone with memory pages of 16 KB, no
address of another machine in our own parts, no test and no record, and no more megabytes than app_sizes.txt allows.
It guards against a mistake, not against a build made to get past it, which can always split or encode an address.
scripts/check_apk.sh runs it:
    python3 -I scripts/check_inside.py <apk> [--main-part]
--main-part: of the parts a bundle comes to a phone in, the one without the libraries"""
import gzip, io, json, os, re, struct, sys, zipfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SIZES = os.path.join(HERE, "app_sizes.txt")
PAGE = 16384

# Every address in our own parts, but for the hospitals' servers (HOSPITALS). Sanguity asks no other machine
# for anything. The first two are opened in the phone's own browser, when a person taps for it; a page about a test is below the first one, and the engine's list has which
TEST_PAGES = "https://medlineplus.gov/"                         # the Timeline and Labs: "about this test"
ISSUES = "https://github.com/sanguity/sanguity-app/issues"      # About Sanguity: "report a problem"
KNOWN = {
    "Dart": {
        TEST_PAGES,
        "github.com",   # said, not opened: where the app's code is, and the page above if no browser opens
        # Flutter's and Dart's own, in what they say to a programmer, and two names of theirs that only look like addresses
        "https://api.flutter.dev/flutter/dart-ui/ChannelBuffers-class.html", "https://api.flutter.dev/flutter/material/Scaffold/of.html",
        "https://docs.flutter.dev/release/breaking-changes/network-policy-ios-android.", "https://pub.dev/",
        # Names of lists of codes in the made-up records (lib/example.dart), as FHIR writes them. Nothing opens them
        "http://loinc.org", "http://hl7.org/fhir/sid/cvx", "https://github.com/sanguity/sanguity/blob/main/docs/fhir-export.md#record-kinds",
        "https://sanguity.com/app/connected", "com.sanguity.app://connected",   # where a hospital's page for signing in leads back to: this app, on Android and on an iPhone
        "com.sanguity.app",   # the start of it, by itself: the app looks whether an address that comes back has it
        "dart.io", "plugins.flutter.io",
        "flutter.io",   # the start of a name the camera's package gives its way to the phone's own side ("flutter.io/cameraPlugin/device")
    },
    "Kotlin": {
        TEST_PAGES, ISSUES,
        # Flutter's and Android's own, in what they say to a programmer; the name of a kind of data in pictures
        "https://developer.android.com/guide/topics/permissions/overview",
        "https://developer.android.com/reference/android/view/View#announceForAccessibility(java.lang.CharSequence",
        "https://docs.flutter.dev/deployment/android#what-are-the-supported-target-architectures",
        "https://docs.flutter.dev/release/breaking-changes/restrict-android-engine-flags-release-mode",
        "https://github.com/flutter/flutter/issues/165510", "http://ns.adobe.com/xap/1.0/",
        # The camera's: Flutter's package says the first in the words of an error, and CameraX writes the second to the phone's log, to
        # ask that a fault of a phone's camera be reported. Neither opens it
        "https://github.com/flutter/flutter/issues/.", "https://issuetracker.google.com/issues/new?component=618491&template=1257717",
        "com.sanguity.app",   # the app's own name
        "sanguity.com",   # looked for in the address a hospital's page leads back to
    },
    "C": {
        "https://android.googlesource.com/toolchain/llvm-project",   # the compiler's, which signs what it makes
        "www.leptonica.com",   # Leptonica's (libwords.so): who made it, in the head of a PNM picture it writes. Nothing opens it
    },
    "Python": set(),
}
# A whole address, whatever comes right before http or ws; a machine's name alone, with one of the usual endings and in small letters, as
# names in code look the same; four numbers
ENDINGS = (rb"com|org|net|gov|edu|mil|int|info|io|dev|cloud|app|ai|co|me|tv|health|eu|uk|us|ca|au|nz|ie|de|at|ch|fr|be|nl|lu|es|pt|it|dk|se|no|fi|is|"
           rb"pl|cz|in|jp|cn|kr|br|mx|za|ru")
ADDRESS = re.compile(rb"(?:(?i:https?|wss?)|(?<![a-zA-Z0-9+.-])(?!file:|content:|android\.resource:|[a-zA-Z0-9+.-]*(?i:https?|wss?):)[a-zA-Z][a-zA-Z0-9+.-]{1,20})"
                     rb"://[^\s\"'<>\\\x00-\x1f\x7f-\xff)`\]]*"
                     rb"|(?<![\w.$/@:-])(?:[a-z0-9-]+\.)+(?:" + ENDINGS + rb")(?:(?!\.?[\w$-])|(?=[\x00-\x7f][\x80-\xff]))"
                     rb"|(?<![\w.-])\d{1,3}(?:\.\d{1,3}){3}(?![\w.-])")
# Four letters of machine code look like "f.tv" by chance: with ten million bytes of it, about once a build. So a name that short is only one
# of these, which there are, and in Dart's part only as a text (is_text). A whole address, "https://f.tv", is found whatever its length
SHORT = {"t.co", "g.co", "x.ai", "t.me", "m.me", "j.mp"}
WIDE = re.compile(rb"(?:[!-~]\0){6,}")   # text with two bytes to a letter

# The hospitals and their servers (scripts/make_hospitals.py): hundreds of addresses, in this file only. They're not named above, but each
# has to be one of https, of a machine with a name that's the same for everybody, and nothing else in the file may be a whole address
HOSPITALS = "assets/flutter_assets/assets/hospitals.Z"
SERVER = re.compile(r"https://(?!(?:[a-z0-9-]+\.)*(?:xn--|(?:(?:local|localdomain|internal|intranet|private|localhost|lan|corp|home|test|example|invalid|arpa)"
                    r"|(?:nip|sslip|xip)\.io|(?:localtest|lvh|traefik)\.me)(?:/|\Z)))"
                    r"(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}(?:/(?!\.\.?(?:/|\Z))[A-Za-z0-9._~-]+)*")

# The zips serious_python makes, and one it leaves empty
ZIPS = {f"assets/{name}.zip": f"{name}.zip: " for name in ("app", "sitepackages", "stdlib", "extract")}
# All the files that aren't code, where ours are. Python's packages and library: only the kinds that records come in are looked for
ASSETS = {
    *ZIPS, "assets/libraries.txt", HOSPITALS,
    "assets/eng.traineddata",   # what Tesseract reads English by. check_apk.sh holds it against the hash it was fetched by
    *(f"assets/flutter_assets/{name}" for name in (
        "AssetManifest.bin", "FontManifest.json", "NativeAssetsManifest.json", "NOTICES.Z", "LICENSE", "LICENSE-EXCEPTION.md",
        "assets/licences.json", "assets/privacy-policy.md", "assets/fonts/Inter.ttf", "assets/fonts/InterExt.ttf",
        "assets/fonts/SourceSerif4.ttf", "assets/fonts/Inter-OFL.txt", "assets/fonts/SourceSerif4-OFL.txt",
        "assets/icons/Lucide-LICENSE.txt", "fonts/MaterialIcons-Regular.otf",
        "shaders/ink_sparkle.frag", "shaders/stretch_effect.frag", "packages/material_ui/shaders/ink_sparkle.frag")),
}
ASSET_FOLDERS = ("assets/reader/", "assets/dexopt/")   # the first is compared with the app's own Python: pack_reader.py --check
PYTHON = {
    "start", "requirements.txt", "engine/commit.txt", "engine/draft.txt", "engine/lab-aliases.json", "engine/lab-test-pages.json",
    "engine/explanations.json", "engine/condition-presets.json", "engine/server/directory/providers.json",
    "engine/server/passwords/README.md", "engine/server/passwords/common.txt.gz", "engine/server/wordlist/README.md",
}
# What Android's build leaves outside assets/: code, the screens' pictures and words, and the parts' versions and licences. NOTICE.md is
# Jakarta Inject's, which CameraX brings (its licence is in the list: scripts/licences.py)
OTHERS = re.compile(r"AndroidManifest\.xml|classes\d*\.dex|resources\.arsc|DebugProbesKt\.bin|kotlin-tooling-metadata\.json|lib/[^/]+/[^/]+\.so"
                    r"|res/(?:[^/]+/)?[^/]+\.(?:xml|png)|kotlin/(?:\w+/)*\w+\.kotlin_builtins|META-INF/(?:[^/]+\.version|services/[^/]+"
                    r"|(?:[^/]+/)+LICENSE\.txt|NOTICE\.md|com/android/build/gradle/app-metadata\.properties|version-control-info\.textproto)")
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
        parts = [struct.unpack_from("<IIQQQQQQ", data, table + n * size) for n in range(count)]
    except struct.error:
        return "is cut short"
    loads = [(offset, address, align) for kind, _, offset, address, _, _, _, align in parts if kind == 1]
    if not loads:
        return "has no part to load"
    if small := [align for _, _, align in loads if align < PAGE or align % PAGE]:
        return f"was made for pages of {small[0]} bytes, not of 16 KB"
    if any((address - offset) % PAGE for offset, address, _ in loads):
        return "has a part that doesn't fit pages of 16 KB"
    # What only the loading may write to (GNU_RELRO) is closed page by page: it ends with a page, or with the part it's in
    ends = [(address, address + size) for kind, _, _, address, _, _, size, _ in parts if kind == 1]
    for start, end in [(address, address + size) for kind, _, _, address, _, _, size, _ in parts if kind == 0x6474e552]:
        if not any(first <= start < last and (end % PAGE == 0 or end >= last) for first, last in ends):
            return "has a part closed to writing that doesn't end where a page of 16 KB does"


def part_of(name):
    """Which of our own parts a file is, for its addresses. The engine isn't one: it names the sources of what it explains, and the
    services a self-hosted Sanguity can use. On a phone its Python is kept from making a connection (python/phone_host/)."""
    if re.fullmatch(r"lib/[^/]+/libapp\.so", name):
        return "Dart"
    if re.fullmatch(r"lib/[^/]+/lib(?:reader|words)\.so", name):
        return "C"
    if re.fullmatch(r"classes\d*\.dex|resources\.arsc", name):
        return "Kotlin"
    if name.startswith("app.zip: ") and not name.startswith("app.zip: engine/"):
        return "Python"


def texts_of_dex(data):
    """What Android's code has for texts, by its own table: the byte before each is its length, which can look like a part of it."""
    if not re.match(rb"dex\n0\d\d\0", data):
        raise ValueError
    count, table = struct.unpack_from("<II", data, 56)
    for place, in struct.iter_unpack("<I", data[table:table + 4 * count]):
        while data[place] & 0x80:
            place += 1
        yield data[place + 1:data.index(b"\0", place + 1)]


def texts_of_pyc(data):
    """The same of compiled Python, but for its instructions. By hand, as marshal only reads what its own version of Python wrote."""
    place = 16

    def take(size):
        nonlocal place
        place += size
        if size < 0 or place > len(data):
            raise ValueError
        return data[place - size:place]

    def number():
        return int.from_bytes(take(4), "little", signed=True)

    def one(quiet=False):
        """The next thing: its texts. quiet: only pass it."""
        kind = chr(take(1)[0] & 0x7f)
        if kind in "zZsutaA":
            text = take(take(1)[0] if kind in "zZ" else number())
            if not quiet:
                yield text
        elif kind == "c":
            take(20)   # five numbers
            for part in ("code", "constants", "names", "variables", "their kinds", "file", "name", "whole name", "line", "lines", "exceptions"):
                if part == "line":
                    take(4)
                else:
                    yield from one(part in ("code", "their kinds", "lines", "exceptions"))
        elif kind in ")([<>":
            for _ in range(take(1)[0] if kind == ")" else number()):
                yield from one()
        elif kind == "{":
            while data[place:place + 1] != b"0":
                yield from one()
            take(1)
        elif kind == ":":
            for _ in range(3):
                yield from one()
        elif kind == "l":
            take(2 * abs(number()))
        elif kind in "irgy":
            take({"i": 4, "r": 4, "g": 8, "y": 16}[kind])
        elif kind not in "0NFTS.":
            raise ValueError
    yield from one()
    if place != len(data):
        raise ValueError


def texts(name, data):
    """What to look for addresses in: the texts, each on a line of its own where the kind of file says where they begin."""
    try:
        if name.endswith(".dex"):
            data = b"\n".join(texts_of_dex(data))
        elif name.endswith(".pyc"):
            data = b"\n".join(texts_of_pyc(data))
    except (ValueError, IndexError, struct.error):
        data = b""
    if name.endswith(".arsc"):   # each text's length is before it, twice
        data = re.sub(rb"(?s)\0([^\x80-\xff]|[\x80-\xff].)\1", b"\0\n", data)
    return data


def among_hospitals(data):
    """What's wrong with the list of hospitals, or None."""
    try:
        head, *lines = gzip.decompress(data).decode().removesuffix("\n").split("\n")
        what, version, servers, organisations, places = head.split("\t")
        if (what, version) != ("hospitals", "2") or len(lines) != int(servers) + int(organisations) + int(places):
            raise ValueError
    except (ValueError, EOFError, OSError, zlib.error):
        return "can't be read, so nobody knows what addresses it has"
    strange = [it for it in lines[:int(servers)] if not SERVER.fullmatch(it)] + [it for it in lines[int(servers):] if "://" in it]
    if strange:
        return f"has {', '.join(strange[:5])}: only whole addresses of https may be in it, and only as servers"


def is_text(data, start, end):
    """Whether so short a name in Dart's part is a text, or in one, and not four bytes of its code or tables that look like it. Before
    a text is its length, doubled and with 0x80; one that has more than the name has some readable letters beside it."""
    first, last = start, end
    while first and 32 <= data[first - 1] < 127:
        first -= 1
    while last < len(data) and 32 <= data[last] < 127:
        last += 1
    return data[start - 1:start] == bytes([128 + 2 * (end - start)]) or last - first >= end - start + 2


def addresses(part, data):
    """The strange ones. Nothing ends a text in Dart's part: the next one's length follows, and if that takes two bytes, the first can be
    any letter or sign. The second has 0x80. So one more letter than a known address is none, before such a byte."""
    found = set()
    for it in ADDRESS.finditer(data):
        said = it[0].decode()
        if part == "Dart" and said[:-1] in KNOWN[part] and data[it.end():it.end() + 1] >= b"\x80":
            said = said[:-1]
        if part in ("Dart", "C") and len(said) == 4:
            if said not in SHORT or part == "Dart" and not is_text(data, *it.span()):
                continue
            said += f" ({data[max(0, it.start() - 12):it.end() + 12]})"   # to see whether it's one after all
        found.add(said)
    wide = b"\n".join(it.replace(b"\0", b"") for it in WIDE.findall(data))
    return sorted((found | {it.decode() for it in ADDRESS.findall(wide)}) - KNOWN[part])


def no_part(name, records):
    """Why a file shouldn't be in the app, going by its name, or None."""
    if TEST.search(name) and not name.startswith("res/"):   # AndroidX has a picture that's called abc_vector_test.xml
        return "is a test, by its name"
    if name.startswith("app.zip: "):
        known = name.endswith(".pyc") or name.removeprefix("app.zip: ") in PYTHON
    else:
        known = ".zip: " in name or name in ASSETS or name.startswith(ASSET_FOLDERS) or OTHERS.fullmatch(name)
    if not known:
        return "is in the app, and nobody has said what it is (ASSETS, OTHERS and PYTHON in scripts/check_inside.py): no record may be in it"
    if name.lower().endswith(records) and name not in ZIPS and not OTHERS.fullmatch(name):
        return "is of a kind that holds records"


def unseen(names, phones, main_part):
    """What has to be in an app and isn't: a check that has seen nothing finds nothing."""
    for phone in sorted(phones):
        for name in (f"lib/{phone}/libapp.so", f"lib/{phone}/libreader.so"):
            if name not in names:
                yield f"{name} isn't in the app"
    if main_part and phones:
        yield f"it has libraries, as in lib/{min(phones)}/libapp.so: this isn't the main part of several"
    if not main_part and not phones:
        yield "it has no library for any kind of phone"
    if "classes.dex" not in names:
        yield "classes.dex isn't in the app"
    if "app.zip: main.pyc" not in names:
        yield "main.pyc isn't in the app's Python"
    if not any(name.startswith("app.zip: phone_host/") and name.endswith(".pyc") for name in names):
        yield "phone_host isn't in the app's Python"


def limits(path):
    with open(path, encoding="utf-8") as f:
        lines = [line.split("#")[0].split() for line in f]
    return {kind: int(most) for kind, most in filter(None, lines)}


def check(apk, sizes=SIZES, main_part=False):
    """What to say of an app, and what's wrong with it: two lists of words."""
    said, wrong, names, phones, libraries, small_pages, records = [], [], set(), set(), 0, 0, kinds()
    with zipfile.ZipFile(apk) as z:
        for name, data, info in files(z):
            names.add(name)
            if found := re.match(r"lib/([^/]+)/", name):
                phones.add(found[1])
            if name.endswith(".so") or data[:4] == b"\x7fELF":
                libraries += 1
                why = None
                if data[:4] != b"\x7fELF":
                    why = "isn't a library"
                elif not (why := unfit(data)) and info:
                    if info.compress_type != zipfile.ZIP_STORED:
                        why = "is compressed: Android loads it straight from the package"
                    elif (at := start_of(z, info)) % PAGE:
                        why = f"begins at byte {at}, which isn't where a page of 16 KB does"
                if why:
                    small_pages += 1
                    wrong.append(f"{name} {why}")
            if why := no_part(name, records):
                wrong.append(f"{name} {why}")
                continue
            if (part := part_of(name)) and not (said_in := texts(name, data)) and name.endswith((".dex", ".pyc")):
                wrong.append(f"{name} can't be read, so nobody knows what addresses it has")
            elif part and (strange := addresses(part, said_in)):
                wrong.append(f"{name} has {', '.join(strange[:5])}: every address in our own parts has to be named (KNOWN in scripts/check_inside.py)")
            if name == HOSPITALS and (why := among_hospitals(data)):
                wrong.append(f"{name} {why}")
            small = data.lower()
            if people := [word.decode() for word in MADE_UP if word in small]:
                wrong.append(f"{name} has something of a made up person of our tests: {', '.join(people)}")
            if part in ("Dart", "Kotlin") and any(word in data for word in TESTING):
                wrong.append(f"{name} has a test in it")
    wrong.extend(unseen(names, phones, main_part))
    said.append(f"Libraries: {libraries}, " + (f"{small_pages} not for pages of 16 KB" if small_pages else "all for pages of 16 KB"))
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
    said, wrong = check(sys.argv[1], main_part=sys.argv[2:] == ["--main-part"])
    for line in said:
        print(f"  {line}")
        if line.startswith("Size") and (summary := os.environ.get("GITHUB_STEP_SUMMARY")):
            with open(summary, "a", encoding="utf-8") as f:
                f.write(f"- The Android app. {line}\n")
    for line in wrong:
        print(f"  FAIL: {line}")
    sys.exit(bool(wrong))
