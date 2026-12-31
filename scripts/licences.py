"""The licences of what's in the app and isn't Sanguity's own, for its page Licenses. Flutter's page lists what's written in
Dart, and Flutter itself; this adds Python, its packages and what's built into them.

    python3 scripts/licences.py --sources            whether the sources of the packages, before they're compiled, and of
                                                     Python's library name anybody the list doesn't, which the next one
                                                     asks for; scripts/package_python.sh runs both
    python3 scripts/licences.py Android|iOS          writes assets/licences.json; scripts/package_python.sh runs it
    python3 scripts/licences.py --check <app>...     whether all that's in a built .apk or .app is in its list
    python3 scripts/licences.py --rust [<folder>]... gets the texts for scripts/licences/rust.json, from crates.io

It stops, and names the part, if one has no licence or one that isn't in ALLOWED."""
import csv, email.parser, glob, hashlib, io, json, os, re, sys, tarfile, tokenize, urllib.parse, urllib.request, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEXTS = os.path.join(ROOT, "scripts", "licences")
LIST = "assets/licences.json"
ENGINE = "build/python-app/engine/"
LOOKED = "build/licences-looked.txt"   # left by --sources, asked for by Android|iOS

# The licences that can stand beside the AGPL-3.0 with the app store exception (LICENSE-EXCEPTION.md): they let the app be
# passed on under an app store's rules too. The exception is only for the work of those who gave it, so a GPL of anyone
# else's isn't among them. Not here means nobody has decided yet: that's for the app's owner, not for whoever builds it
ALLOWED = {"0BSD", "APAFML", "Apache-2.0", "Apache-2.0 WITH LLVM-exception", "BSD-2-Clause", "BSD-3-Clause", "CC0-1.0", "HPND", "ISC",
           "LOINC", "MIT", "MIT-0", "PSF-2.0", "Unicode-3.0", "Unicode-DFS-2016", "Unlicense", "Zlib", "bzip2-1.0.6", "public-domain"}
# What packages from before the licences had short names call theirs
OLD_NAMES = {"Apache License, Version 2.0": "Apache-2.0", "BSD": "BSD-2-Clause"}

BOTH, ANDROID, IPHONE = ("Android", "iOS"), ("Android",), ("iOS",)
# What's in the app without a package of its own that says so. A new one, such as a reader of scans, is one line here:
#   name, licence, its text in scripts/licences/ (from the release that's in the app), the phones it's on, and what the check
#   of a built app finds of it there: the names of its libraries or fonts, or on Android the start of its name in Gradle
# Those without such a name are built into Python's or a package's library, where nothing tells them apart
PARTS = [
    ("Parts of others in Python", "MIT AND BSD-2-Clause AND BSD-3-Clause AND HPND AND Zlib AND Unicode-3.0", "python-parts.txt", BOTH, ()),
    ("HACL*", "MIT", "hacl.txt", BOTH, ()),
    ("OpenSSL", "Apache-2.0", "openssl.txt", BOTH, ("crypto_python", "ssl_python")),
    ("SQLite", "public-domain", "sqlite.txt", ANDROID, ("sqlite3_python",)),   # an iPhone has its own, and its own bzip2
    ("bzip2", "bzip2-1.0.6", "bzip2.txt", ANDROID, ()),
    ("XZ (liblzma)", "public-domain", "xz-5.4.txt", ANDROID, ()),
    ("XZ (liblzma)", "0BSD", "xz-5.6.txt", IPHONE, ()),
    ("Zstandard", "BSD-3-Clause", "zstd.txt", BOTH, ()),
    ("libffi", "MIT", "libffi.txt", BOTH, ()),
    ("Argon2", "CC0-1.0 OR Apache-2.0", "argon2.txt", BOTH, ()),
    ("Rust's standard library", "MIT OR Apache-2.0", "rust.txt", BOTH, ()),
    ("dart_bridge", "MIT", "dart-bridge.txt", BOTH, ("dart_bridge",)),
    # What reads the words in pictures (scripts/build_tesseract.sh). An iPhone does that itself
    ("Tesseract", "Apache-2.0", "tesseract.txt", ANDROID, ("words",)),
    ("Tesseract's English data (tessdata_fast)", "Apache-2.0", "tesseract.txt", ANDROID, ()),
    ("Leptonica", "BSD-2-Clause", "leptonica.txt", ANDROID, ()),
    # Flutter draws its pickers' arrows with it. Google gives these icons under the Apache License since their version 3.0.0
    # (25 August 2016), as LICENSE and README.md at github.com/google/material-design-icons say. The file Flutter keeps beside
    # the font names the licence from before that (CC BY 4.0), so it isn't what we go by
    ("Material Icons (Google)", "Apache-2.0", "material-icons.txt", BOTH, ("MaterialIcons-Regular.otf",)),
    ("AndroidX", "Apache-2.0", "apache-2.0.txt", ANDROID, ("androidx.", "surface_util_jni")),
    ("Kotlin", "Apache-2.0", "apache-2.0.txt", ANDROID, ("org.jetbrains.kotlin:", "org.jetbrains:annotations:")),
    ("Kotlin coroutines", "Apache-2.0", "apache-2.0.txt", ANDROID, ("org.jetbrains.kotlinx:kotlinx-coroutines-",)),
    ("Kotlin serialization", "Apache-2.0", "apache-2.0.txt", ANDROID, ("org.jetbrains.kotlinx:kotlinx-serialization-",)),
    ("Guava's ListenableFuture", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.google.guava:listenablefuture:",)),
    ("Guava", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.google.guava:guava:", "com.google.guava:failureaccess:")),
    ("Error Prone's annotations", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.google.errorprone:error_prone_annotations:",)),
    ("J2ObjC's annotations", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.google.j2objc:j2objc-annotations:",)),
    ("AutoValue's annotations", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.google.auto.value:auto-value-annotations:",)),
    ("Dagger", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.google.dagger:dagger:",)),
    ("Jakarta Inject", "Apache-2.0", "apache-2.0.txt", ANDROID, ("jakarta.inject:jakarta.inject-api:", "javax.inject:javax.inject:")),
    ("Kotlin atomicfu", "Apache-2.0", "apache-2.0.txt", ANDROID, ("org.jetbrains.kotlinx:atomicfu:", "org.jetbrains.kotlinx:atomicfu-")),
    # In AndroidX's camera library, which turns the camera's pictures with it
    ("libyuv", "BSD-3-Clause", "libyuv.txt", ANDROID, ("image_processing_util_jni",)),
    ("JSpecify", "Apache-2.0", "apache-2.0.txt", ANDROID, ("org.jspecify:jspecify:",)),
    ("ReLinker", "Apache-2.0", "apache-2.0.txt", ANDROID, ("com.getkeepsafe.relinker:relinker:",)),
]
# The part above that's in a Python package's compiled library. One with a list of its own (an SBOM) needs no line
IN_C = {"argon2-cffi-bindings": "Argon2", "cffi": "libffi"}
# What others wrote in a Python package, and only its sources say so: in the app they're compiled, without their comments.
# The texts are in scripts/licences/inside/<package>.txt
INSIDE = {"cffi": "MIT", "click": "BSD-3-Clause", "pyasn1-modules": "BSD-2-Clause", "pyopenssl": "Apache-2.0",
          "pypdf": "BSD-3-Clause AND APAFML AND MIT AND Unicode-3.0", "uvicorn": "BSD-3-Clause"}
# A line in a comment that may be about somebody's rights; a longer text only counts if it names somebody, or a licence by name
NOTICE, NOTICE_IN_TEXT = (re.compile(rf"(?i)copyright(?! sign)|©|(?<!\w)\(c\)|\b[AL]?GPL|(?-i:\b(?:BSD|MIT)\b)|{more}")
                          for more in ("licen[cs]e", "all rights reserved"))
NAMELESS = re.compile(r"(?i)(copyright|©|\(c\))(copyright|©|\(c\)|by|[\d\s,.:-])*")   # the name is on the next line
# Such lines that were looked at and add nothing to the list: they point to the package's own licence, or to one that's in it
JUDGED = {
    # Python's library, which is under Python's own licence. What it asks for another's sake is in python-parts.txt
    "Python": {
        "contributors and the copyright notice", "Set 'copyright' and 'credits' in builtins", "See C source code for _functools credits/copyright",
        "copyright: Copyright 2008 by Armin Ronacher", "license: Python License", "license: PSFL",
        "SPDX-License-Identifier: PSF-2.0 AND (MIT OR Apache-2.0", "SPDX-FileCopyrightText: Copyright (c) 2015-2021 MagicStack Inc. http://magic.io",
        "(c) Copyright CNRI, All Rights Reserved. NO WARRANTY", "(c) Copyright 2000 Guido van Rossum",
        "Copyright (C) 2000 Luke Kenneth Casson Leighton <lkcl@samba.org>", "Copyright (C) 1999-2001 Gregory P. Ward",
        "Copyright (C) 2000 Bastian Kleineidam", "1) GNU GPLv2",   # or Python's, of which we take the second
        # The system or the file format of that name
        "platforms, but also a BSD style - aka SVR3", "Object File Format) was the base of SVR3 and BSD 4.2 systems",
        "BSD-based systems usually use a size of 104 or 108 and Windows does", 'Shelf implementation using the "BSD" db interface',
        "On some platforms (e.g. DragonFly BSD) setting IPV6_V6ONLY to 0", "On DragonFly BSD, UF_NOUNLINK removal fails with EISDIR, not EPERM"},
    "argon2-cffi": {"SPDX-License-Identifier: MIT"},
    "argon2-cffi-bindings": {"SPDX-License-Identifier: MIT"},
    "cffi": {"license"},
    "cryptography": {"This file is dual licensed under the terms of the Apache License, Version",
                     "2.0, and the BSD License. See the LICENSE file in the root of this repository"},
    "opentelemetry-api": {"Copyright The OpenTelemetry Authors", "SPDX-License-Identifier: Apache-2.0"},
    "pyasn1": {"Copyright (c) 2005-2019, Ilya Etingof <etingof@gmail.com>", "License: https://pyasn1.readthedocs.io/en/latest/license.html"},
    "pyasn1-modules": {"License: http://snmplabs.com/pyasn1/license.html"},
    "pycparser": {"License: BSD"},
    "pyopenssl": {"See LICENSE for details"},
    "pypdf": {"Original license", "The original copyright follows", "The Adobe Glyph List carries the following copyright notice",
              "All rights reserved. This software is available under a BSD license;"},
    "uvicorn": {"https://docs.python.org/3/license.html#psf-license"},   # Python's own is in the list
}
# These given to the Python Software Foundation, whose licence is in the list
PSF = re.compile(r"(?i)licensed to (the )?PSF\b|copyright \(c\) [\d, -]+python software foundation")
# What's in Python's library as its makers give it, and in no app: nobody looks through these, so an app that has one is stopped
NOT_IN_APP = {"curses", "ensurepip", "idlelib", "test", "tkinter", "turtle", "turtledemo", "wsgiref"}
# The files in the engine that aren't Sanguity's own: name, licence, and the file there with its text
OTHERS_DATA = {
    "server/passwords/common.txt.gz": ("Common passwords (SecLists)", "MIT", "server/passwords/README.md"),
    "www/js/growth-lms.json": ("The growth charts' tables of the World Health Organization", "GPL-3.0-only", None),
    "server/wordlist/eff-large.txt": ("The words of the recovery phrase (EFF)", "CC-BY-3.0", None),
    # Sanguity's own words beside LOINC's codes for tests; no table of LOINC's is in the app. Its licence asks what has such
    # codes in it for this notice (section 10), here word for word from the LoincLicense_5.8.txt that comes with LOINC 2.83
    **dict.fromkeys(("condition-presets.json", "explanations.json", "lab-aliases.json", "lab-test-pages.json"),
                    ("LOINC codes", "LOINC", "loinc.txt")),
}
OWN_DATA = {"commit.txt", "draft.txt", "server/directory/providers.json", "server/passwords/README.md",
            "server/wordlist/README.md"}
# Fonts of the app's own page of licences, with their licence there (lib/screens/about_screen.dart)
FONTS = {"Inter.ttf": "Inter-OFL.txt", "InterExt.ttf": "Inter-OFL.txt", "SourceSerif4.ttf": "SourceSerif4-OFL.txt"}
# Libraries in a built app that are its own, or that Flutter's page has: Flutter, and two of its packages
KNOWN = {"app", "App", "reader", "flutter", "Flutter", "dartjni", "objective_c", "python3.14", "Python"}


def allowed(says):
    """Whether a licence as packages write it (SPDX: "MIT OR Apache-2.0") is one of ALLOWED, or leaves that choice."""
    words = re.findall(r"[()]|[^\s()]+", says)

    def either():
        good = both()
        while words[:1] == ["OR"]:
            words.pop(0)
            good = both() or good
        return good

    def both():
        good = one()
        while words[:1] == ["AND"]:
            words.pop(0)
            good = one() and good
        return good

    def one():
        word = words.pop(0)
        if word == "(":
            good = either()
            if words.pop(0) != ")":
                raise ValueError(says)
            return good
        if words[:1] == ["WITH"]:
            word = " ".join((word, words.pop(0), words.pop(0)))
        return word in ALLOWED
    try:
        return either() and not words
    except (IndexError, ValueError):
        return False


def judge(name, says, text, wrong):
    if not says:
        wrong.append(f"{name}: it doesn't say what its licence is")
    elif not allowed(says):
        wrong.append(f"{name}: its licence, {says}, isn't one that's known to go with the app's (ALLOWED)")
    elif not (text or "").strip():
        wrong.append(f"{name}: the text of its licence isn't there")


def read(*path):
    with open(os.path.join(*path), encoding="utf-8", errors="replace") as f:
        return f.read()


def plain(name):
    return re.sub(r"[-_.]+", "-", name).lower()


def crates(info):
    """[(name and version, licence)] of the Rust in a package, by the list its makers put in it."""
    found = []
    for path in sorted(glob.glob(os.path.join(glob.escape(info), "sboms", "*.cyclonedx.json"))):
        for crate in json.loads(read(path)).get("components", []):
            if crate.get("scope") == "excluded" or "download_url=file:" in crate.get("purl", ""):
                continue   # it only helped to build the package, or is the package's own
            said = [one.get("expression") or one.get("license", {}).get("id") or "" for one in crate.get("licenses", [])]
            found.append((f"{crate['name']} {crate['version']}", " AND ".join(f"({s})" for s in said)))
    return found


def each(parts):
    """(folder, name, licence, its text, the files it brought) of each Python package. The files are None if it doesn't say."""
    for info in sorted(glob.glob(os.path.join(glob.escape(parts), "*", "*.dist-info"))):
        about = email.parser.Parser().parsestr(read(info, "METADATA"), headersonly=True)
        says = about["License-Expression"] or about["License"] or ""
        files = [os.path.join(folder, f) for folder, _, names in os.walk(os.path.join(info, "licenses")) for f in names]
        files += [f for f in glob.glob(os.path.join(glob.escape(info), "*")) if re.match(r"(?i)licen[cs]e|copying|notice", os.path.basename(f))
                  and os.path.isfile(f)]
        record = os.path.join(info, "RECORD")
        brought = [os.path.normpath(row[0]) for row in csv.reader(read(record).splitlines()) if row] if os.path.exists(record) else None
        yield info, about["Name"], OLD_NAMES.get(says, says), "\n\n\n".join(read(f) for f in sorted(files)), brought


def packages(parts, rust, wrong):
    """(name, text) of each Python package, and of what others have in it."""
    for info, name, says, text, brought in each(parts):
        judge(name, says, text, wrong)
        yield f"{name} (Python)", text
        if says := INSIDE.get(plain(name)):
            text = read(TEXTS, "inside", f"{plain(name)}.txt")
            judge(f"Work of others in {name}", says, text, wrong)
            yield f"Work of others in {name}", text
        if brought is None:
            wrong.append(f"{name}: it has no RECORD, so nobody can tell which files it brought")
        elif plain(name) not in IN_C and not glob.glob(os.path.join(glob.escape(info), "sboms", "*.cyclonedx.json")):
            wrong += [f"{name}: what's in its {f}? It has no list of that (an SBOM), and no line in IN_C" for f in brought
                      if re.search(r"\.(so|dylib|a)(\.|$)", f)]
        for crate, licence in crates(info):
            texts = [rust["texts"][t] for t in rust["crates"].get(crate, [])]
            judge(f"{crate}, in {name}", licence, "".join(texts), wrong)
            if not texts:
                wrong.append(f"  {crate}: run python3 scripts/licences.py --rust to get its text")
            for text in texts:
                yield f"{crate.split()[0]} (Rust)", text


def flat(text):
    return " ".join(text.split())


def blocks(path):
    """(its lines, what to look for in it) of each comment in a source, with those right under it, and of each long text."""
    lines, last = [], 0
    with open(path, "rb") as f:
        for token in tokenize.tokenize(f.readline):
            if token.type == tokenize.COMMENT:
                if lines and token.start[0] != last + 1:
                    yield lines, NOTICE
                    lines = []
                lines, last = [*lines, token.string], token.start[0]
            elif token.type == tokenize.STRING and token.string.endswith(('"""', "'''")):
                yield token.string.splitlines(), NOTICE_IN_TEXT
    if lines:
        yield lines, NOTICE


def bare(line):
    """A line without what a comment or a text has around its words. The brackets of a (c) belong to them."""
    line = re.sub(r"(?i)^\((?!c\))", "", flat(line).lstrip(" #\"'):.*"))
    return re.sub(r"(?i)(?<!\(c)\)$", "", line.rstrip(" #\"'(:.*")).rstrip(" #\"'(:.*")


def notices(path):
    """The lines of a source that may be about somebody's rights, each with the block it's in."""
    for lines, sought in blocks(path):
        lines = [bare(line) for line in lines]
        whole = flat(" ".join(lines))
        for at, line in enumerate(lines):
            if sought.search(line):
                if NAMELESS.fullmatch(line):
                    line = flat(f"{line} {next(filter(None, lines[at + 1:]), '')}")
                yield line, whole


def look(top, files, name, listed, wrong):
    """Adds to wrong what these files say of somebody's rights and the list doesn't have."""
    for file in sorted(files):
        try:
            for line, whole in notices(os.path.join(top, file)):
                if not (line in listed or line in JUDGED.get(name, ()) or name == "Python" and (PSF.search(whole) or PSF.search(line))):
                    wrong.append(f"{file} in {name}: whose is it? {line}")
        except (tokenize.TokenError, SyntaxError, UnicodeDecodeError):
            wrong.append(f"{file} in {name}: it can't be read")


def python_of(root):
    """The folder of the library of the packager's own Python, of the same release as the app's; None if there's none."""
    found = glob.glob(os.path.join(glob.escape(root), "build/build_python_*/python/lib/python3.*/LICENSE.txt"))
    return os.path.dirname(max(found, key=os.path.getmtime)) if found else None


def sources_in(top):
    return {os.path.relpath(os.path.join(folder, f), top) for folder, _, names in os.walk(top) for f in names if f.endswith(".py")}


def sources(root):
    """What the sources of the packages and of Python's library say of somebody's rights and the list doesn't have: a list of
    words. If there's nothing, a mark is left for collect."""
    parts, wrong, seen = os.path.join(root, "build", "python-parts"), [], 0
    if os.path.exists(mark := os.path.join(root, LOOKED)):
        os.remove(mark)
    for top in sorted(glob.glob(os.path.join(glob.escape(parts), "*"))):
        left = sources_in(top)
        seen += len(left)
        for info, name, _, text, brought in each(parts):
            if os.path.dirname(info) == top:
                name = plain(name)
                its = left.intersection(brought or ())
                left -= its
                look(top, its, name, flat(text + (read(TEXTS, "inside", f"{name}.txt") if name in INSIDE else "")), wrong)
        wrong += [f"{file}: no package brought it" for file in sorted(left)]
    if not seen:
        sys.exit("No sources in build/python-parts: scripts/package_python.sh looks at them before they're compiled")
    top = python_of(root)
    library = {f for f in sources_in(top) if f.split("/")[0].removesuffix(".py") not in {*NOT_IN_APP, "site-packages"}} if top else ()
    if not library:
        sys.exit("No sources of Python's library in build/build_python_*: scripts/package_python.sh gets them")
    look(top, library, "Python", flat(read(top, "LICENSE.txt") + read(TEXTS, "python-parts.txt")), wrong)
    if not wrong:
        with open(mark, "w", encoding="ascii") as f:
            f.write(looked_at(root))
    return list(dict.fromkeys(wrong))


def looked_at(root):
    """A sum of which files the packages have, sources and all, and of which Python there is: as long as the packages in
    build/python-parts are those that were looked at, it stays the same, compiled or not."""
    records = sorted(glob.glob(os.path.join(glob.escape(root), "build/python-parts/*/*.dist-info/RECORD")))
    said = [os.path.relpath(python_of(root) or root, root), *(os.path.relpath(p, root) + "\n" + read(p) for p in records)]
    return hashlib.sha256("\0".join(said).encode()).hexdigest()


def dart(root, wrong):
    """Whether each Dart package has a licence, and one that can go along. Flutter's page has their texts, and leaves out one
    without; they don't say which it is, so it's told by its words."""
    graph = {p["name"]: p for p in json.loads(read(root, ".dart_tool/package_graph.json"))["packages"]}
    where = {p["name"]: p["rootUri"] for p in json.loads(read(root, ".dart_tool/package_config.json"))["packages"]}
    seen, next_ = set(), list(graph["sanguity_app"]["dependencies"])
    while next_:
        if (name := next_.pop()) not in seen:
            seen.add(name)
            next_ += graph[name]["dependencies"]
    for name in sorted(seen - {"sky_engine"}):   # Flutter's own engine: its makers gather the licences of its many parts
        folder = urllib.parse.unquote(urllib.parse.urlparse(urllib.parse.urljoin(f"file://{root}/.dart_tool/", where[name])).path)
        # One of Flutter's own repository may leave it to the repository's
        tried = [os.path.join(folder, "LICENSE"), os.path.join(folder, "..", "..", "LICENSE")]
        text = next((read(f) for f in tried[:2 if "/flutter/packages/" in folder + "/" else 1] if os.path.exists(f)), "")
        judge(f"{name} (Dart)", kind_of(text) if text else "", text, wrong)


def kind_of(text):
    words = " ".join(text.split())
    for said, kind in (("GNU ", "a GNU licence"), ("Mozilla Public License", "MPL"), ("Apache License", "Apache-2.0"),
                       ("Redistribution and use in source and binary forms", "BSD-3-Clause"),
                       ("Permission is hereby granted, free of charge", "MIT")):
        if said in words:
            return kind
    return "unknown"


def engine_data(root, wrong):
    """(name, text) of what's in the engine and not Sanguity's own."""
    top = os.path.join(root, ENGINE)
    for path in sorted(os.path.relpath(os.path.join(folder, f), top) for folder, _, names in os.walk(top) for f in names):
        if path in OTHERS_DATA:
            name, says, file = OTHERS_DATA[path]
            text = read(top if "/" in file else TEXTS, file) if file else ""
            judge(name, says, text, wrong)
            yield name, text
        elif path not in OWN_DATA and not path.endswith((".py", ".pyc")):
            wrong.append(f"{path} in the engine: whose is it? It belongs in OWN_DATA or OTHERS_DATA")


def collect(root, phone):
    """[[names, text]] of all that Flutter's page doesn't have, each text once. Stops if anything is wrong, with all of it."""
    wrong, found = [], []
    rust = json.loads(read(TEXTS, "rust.json"))
    found += packages(os.path.join(root, "build", "python-parts"), rust, wrong)
    if not found:
        sys.exit("No Python packages in build/python-parts: run bash scripts/package_python.sh")
    mark = os.path.join(root, LOOKED)
    if not os.path.exists(mark) or read(mark) != looked_at(root):
        wrong.append("Nobody has looked through the sources of these packages (--sources): run bash scripts/package_python.sh")
    there = {plain(name.removesuffix(" (Python)")) for name, _ in found if name.endswith(" (Python)")}
    for line in read(root, "python/requirements.txt").splitlines():
        if (name := plain(re.split(r"[=<>~!;\[ #]", line)[0])) and name not in there:
            wrong.append(f"{name}: requirements.txt asks for it, and it isn't among the packages")
    # The packager's own Python, of the same release: its licence is the same file, and the check of a built app compares it
    python = read(python_of(root), "LICENSE.txt") if python_of(root) else ""
    judge("Python", "PSF-2.0", python, wrong)
    found.append(("Python", python))
    for name, says, file, phones, _ in PARTS:
        if phone in phones:
            text = read(TEXTS, file)
            judge(name, says, text, wrong)
            found.append((name, text))
    found += engine_data(root, wrong)
    dart(root, wrong)
    if wrong:
        sys.exit("The app can't be built with these:\n" + "\n".join(dict.fromkeys(wrong)))
    texts = {}
    for name, text in found:
        names = texts.setdefault(text, [])
        if name not in names:
            names.append(name)
    return [[names, text] for text, names in texts.items()]


def built(app):
    """{the name of a file in the app: what reads it}, an .apk's or a .app's, with what's in an .apk's own zips of Python."""
    if os.path.isdir(app):
        paths = [os.path.join(folder, f) for folder, _, names in os.walk(app) for f in names]
        return {os.path.relpath(p, app): lambda p=p: read(p).encode() for p in paths}
    files, z = {}, zipfile.ZipFile(app)
    for name in z.namelist():
        files[name] = lambda name=name: z.read(name)
        if name in ("assets/stdlib.zip", "assets/sitepackages.zip"):
            inner = zipfile.ZipFile(io.BytesIO(z.read(name)))
            folder = {"assets/stdlib.zip": "stdlib/", "assets/sitepackages.zip": "site-packages/"}[name]
            files.update({folder + n: lambda inner=inner, n=n: inner.read(n) for n in inner.namelist()})
    return files


def check(app):
    """What's in a built app and not in its list, or missing from it: a list of words."""
    files, wrong = built(app), []

    def at(end):
        """The one file with this end to its name, as text."""
        name = next((n for n in files if n == end or n.endswith("/" + end)), None)
        return files[name]().decode("utf-8", "replace") if name else None
    for file in ("LICENSE", "LICENSE-EXCEPTION.md"):
        if at(f"flutter_assets/{file}") is None:
            wrong.append(f"the app's own {file} isn't in it")
    if (listed := at(f"flutter_assets/{LIST}")) is None:
        return [*wrong, f"{LIST} isn't in it: no licences"]
    listed = json.loads(listed)
    names = {name for some, _ in listed for name in some}
    if at("stdlib/LICENSE.txt") not in [text for some, text in listed if "Python" in some]:
        wrong.append("Python's licence isn't the one of the Python in it")
    library = {m[1] for n in files if (m := re.search(r"(?:^|/)stdlib/([^/.]+)(?:/|\.pyc?$)", n))}
    wrong += [f"{name} of Python's library is in it, and nobody looked through its sources (NOT_IN_APP)"
              for name in sorted(library & NOT_IN_APP)]
    packages_ = {m[1] for n in files if (m := re.search(r"(?:^|/)site-packages/([^/]+)-[^/-]+\.dist-info/", n))}
    if not packages_:
        wrong.append("its Python packages can't be found")
    has = {plain(n.removesuffix(" (Python)")) for n in names if n.endswith(" (Python)")}
    wrong += [f"{name} (Python) isn't in the list" for name in sorted(packages_) if plain(name) not in has]
    # Beside each of Python's modules in the machine's own language is a note with the name of its library
    noted = {os.path.basename(files[n]().decode().strip()).removeprefix("lib").removesuffix(".so")
             for n in files if n.endswith((".soref", ".fwork"))}
    libraries = {m[1] or m[2] for n in files if (m := re.fullmatch(r"lib/[^/]+/lib(.+)\.so|Frameworks/([^/]+)\.framework/.+", n))}
    # The names of what Gradle fetched (android/app/build.gradle.kts). Flutter's own is on its page
    fetched = {n for n in (at("assets/libraries.txt") or "").split() if not n.startswith("io.flutter:")}
    if not fetched and not os.path.isdir(app):
        wrong.append("libraries.txt isn't in it, or is empty: the libraries Gradle put in it can't be told")
    fonts = {os.path.basename(n) for n in files if re.search(r"(?i)\.(ttf|otf|ttc|woff2?)$", n)}
    wrong += [f"{FONTS[f]} isn't in it, and {f} is" for f in sorted(fonts & FONTS.keys()) if at(f"flutter_assets/assets/fonts/{FONTS[f]}") is None]
    for name in sorted((libraries - noted - KNOWN) | fetched | fonts - FONTS.keys()):
        part = next((p for p in PARTS if any(name == c or c[-1] in ".:-" and name.startswith(c) for c in p[4])), None)
        if part is None:
            wrong.append(f"{f'lib{name}.so' if name in libraries else name}: nobody has said what it is (PARTS)")
        elif part[0] not in names:
            wrong.append(f"{part[0]} isn't in the list, and {name} is in the app")
    print(f"  Licences: {len(names)} parts, {len(listed)} texts")
    return list(dict.fromkeys(wrong))


def get_rust(folders):
    """Adds to rust.json the texts of the crates it lacks, from the release of each that's named in the packages."""
    path = os.path.join(TEXTS, "rust.json")
    rust = json.loads(read(path)) if os.path.exists(path) else {"crates": {}, "texts": {}}
    wanted = {crate for f in folders for info in glob.glob(os.path.join(glob.escape(f), "**", "*.dist-info"), recursive=True)
              for crate, _ in crates(info)}
    for crate in sorted(wanted - rust["crates"].keys()):
        name, version = crate.split()
        with urllib.request.urlopen(f"https://static.crates.io/crates/{name}/{name}-{version}.crate") as f:
            files = tarfile.open(fileobj=io.BytesIO(f.read()))
        texts = {m.name.split("/", 1)[1]: files.extractfile(m).read().decode("utf-8") for m in files if m.isfile()
                 and re.search(r"(?i)(^|[-/])(licen[cs]e|copying|copyright)[^/]*$", m.name)}
        # Of several to choose from, the MIT's: the shortest. What's no choice stays: a notice, and Unicode's for its tables
        if any("MIT" in n for n in texts):
            texts = {n: t for n, t in texts.items() if "/" not in n and re.search(r"MIT|COPYRIGHT", n) or "UNICODE" in n}
        texts = {n: t for n, t in texts.items() if "GPL" not in n}
        if not texts:
            sys.exit(f"{crate}: there's no licence in its release")
        rust["crates"][crate] = []
        for _, text in sorted(texts.items()):
            key = hashlib.sha256(text.encode()).hexdigest()[:12]
            rust["texts"][key] = text
            if key not in rust["crates"][crate]:
                rust["crates"][crate].append(key)
        print(crate, *texts)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(rust, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")


def main(args):
    if args[:1] == ["--rust"]:
        get_rust(args[1:] or [os.path.join(ROOT, "build", "python-parts")])
    elif args == ["--sources"]:
        if wrong := sources(ROOT):
            sys.exit("These say something of somebody's rights that the app's list doesn't have. It belongs in scripts/licences/inside/ "
                     "(INSIDE) or, of Python's library, python-parts.txt, or else in JUDGED:\n" + "\n".join(wrong))
        print("Licences: the sources of the packages and of Python's library name nobody the list doesn't")
    elif args[:1] == ["--check"] and args[1:]:
        wrong = [what for app in args[1:] for what in check(app)]
        sys.exit("\n".join(f"  FAIL: {what}" for what in wrong) or 0)
    elif args in (["Android"], ["iOS"]):
        listed = collect(ROOT, args[0])
        with open(os.path.join(ROOT, LIST), "w", encoding="utf-8") as f:
            json.dump(listed, f, ensure_ascii=False)
        print(f"Licences: {len({n for names, _ in listed for n in names})} parts, {len(listed)} texts")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
