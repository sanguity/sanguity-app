"""Whether the Python inside a built Android app is what its sources make: the app's own and the engine's files, the packages', and
Python's own library, each compared to the last byte, or, where it was compiled, with its source compiled again; of a library, all
that a phone loads. And that nothing is among them that no source explains, nor anything in the zips that their lists don't name.
scripts/check_source.sh fetches the sources anew and runs it, with the Python that compiled what's in the app:
    python3 -I scripts/check_source.py <folder with android/, wheels/ and _sp_bootstrap.py> <apk>...

What it doesn't compare is the code that isn't Python's: Dart's and Kotlin's, Flutter's own, Android's, and what reads pictures. Of
the libraries those come as, only the names are looked at (OTHERS)."""
import glob, io, marshal, os, re, struct, sys, tarfile, types, zipfile, zlib
from collections import Counter
from importlib.util import MAGIC_NUMBER

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import pack_reader   # noqa: E402
from check_packages import LEFT_OUT   # noqa: E402

KINDS = ("arm64-v8a", "x86_64")   # the zips have the packages and the library of the first
# The libraries that aren't Python's: the app's Dart code, Flutter, scripts/build_tesseract.sh's and the reader's (android/app/src/main/cpp),
# Dart's way to call Android, and CameraX's two
OTHERS = {"libapp.so", "libflutter.so", "libwords.so", "libreader.so", "libdartjni.so", "libimage_processing_util_jni.so",
          "libsurface_util_jni.so"}
TAG = re.compile(r"\.(?:cpython-[^/]+|abi3)\.so$")   # a module of compiled code, by the end of its name


class Source(bytes):
    """What a compiled file was made of, and not the file itself."""


def same_code(one, other):
    """== takes Python's quick instructions for the plain ones they stand for, though a changed one does something else: so the
    instructions are compared as they are, first and from the inside out, as == can crash on made-up ones. It also passes over what a
    function is called in a traceback, how much room it needs, and which of its names are of what kind."""
    inner, others = ([c for c in code.co_consts if isinstance(c, types.CodeType)] for code in (one, other))
    return (len(inner) == len(others) and all(map(same_code, inner, others)) and one._co_code_adaptive == other._co_code_adaptive
            and one == other and all(getattr(one, name) == getattr(other, name) for name in (
                "co_qualname", "co_stacksize", "co_varnames", "co_cellvars", "co_freevars")))


def loaded(library):
    """All of a library that a phone puts in memory, or None if it isn't one of 64 bits: Android's build takes the rest out, which only
    tells a programmer what is where."""
    if library[:6] != b"\x7fELF\x02\x01" or len(library) < 64:
        return None
    try:
        table, = struct.unpack_from("<Q", library, 32)
        size, count = struct.unpack_from("<HH", library, 54)
        parts = [struct.unpack_from("<IIQQQQQQ", library, table + n * size) for n in range(count)]
    except struct.error:
        return None
    # The head of the file says where the list of what was taken out is, and how long: so those three numbers may differ
    library = library[:40] + bytes(8) + library[48:60] + bytes(4) + library[64:]
    # (kind, flags, offset, address, physical address, size in the file, size in memory, alignment) of each. 1: it's loaded
    return parts, [library[part[2]:part[2] + part[5]] for part in parts if part[0] == 1]


def made_of(name, data, source):
    """Whether data is the file itself, or is compiled from it."""
    if not isinstance(source, Source):
        return data == source or name.endswith(".so") and (part := loaded(data)) is not None and part == loaded(source)
    if data[:4] != MAGIC_NUMBER:
        return False
    said = io.BytesIO(data[16:])
    try:
        code = marshal.load(said)
    except (ValueError, EOFError, TypeError):
        return False
    return isinstance(code, types.CodeType) and not said.read(1) and same_code(code, compile(source, name, "exec", dont_inherit=True))


def compiled(files):
    """As the packager leaves them: a .pyc in place of each .py."""
    return {name + "c" if name.endswith(".py") else name: Source(data) if name.endswith(".py") else data for name, data in files.items()}


def split(files):
    """What of a phone's Python stays a file, and what Android keeps as a library: ({name: data}, {library: data}). In place of a
    module of compiled code there's a .soref, which names its library."""
    stay, libraries = {}, {}
    for name, data in files.items():
        if TAG.search(name):
            library = "lib" + TAG.sub("", name).replace("/", "-") + ".so"
            libraries[library], stay[TAG.sub(".soref", name)] = data, library.encode()
        elif name.endswith(".so"):
            libraries[name.split("/")[-1]] = data
        else:
            stay[name] = data
    return stay, libraries


def of_app(python):
    """{name in app.zip: what it's made of}, of python/ with the engine in it."""
    found = {}
    for top, folders, names in os.walk(python):
        folders[:] = [f for f in folders if f not in ("tests", "__pycache__")]
        for name in names:
            path = os.path.join(top, name)
            with open(path, "rb") as f:
                found[os.path.relpath(path, python).replace(os.sep, "/")] = f.read()
    return compiled(found)


def of_packages(folder):
    """The same of the packages' files for one kind of phone, as pip unpacks them."""
    found = {}
    for path in sorted(glob.glob(os.path.join(glob.escape(folder), "*.whl"))):
        with zipfile.ZipFile(path) as z:
            found |= {name: z.read(name) for name in z.namelist() if not name.endswith("/")}
    return compiled({name: data for name, data in found.items() if name not in LEFT_OUT})


def of_library(archives, kind):
    """The same of Python's own library, which comes compiled: ({name: data}, {library: data})."""
    path, = glob.glob(os.path.join(glob.escape(archives), f"python-android-dart-*-{kind}.tar.gz"))
    with tarfile.open(path) as t:
        top = {os.path.basename(m.name): t.extractfile(m).read() for m in t.getmembers() if m.isfile()}
    with zipfile.ZipFile(io.BytesIO(top.pop("libpythonbundle.so"))) as z:
        stay, libraries = split({re.sub("^(?:modules|stdlib)/", "", n): z.read(n) for n in z.namelist() if not n.endswith("/")})
    bridge, = glob.glob(os.path.join(glob.escape(archives), f"libdart_bridge-android-{kind}-*.so"))
    with open(bridge, "rb") as f:
        return stay, libraries | top | {"libdart_bridge.so": f.read()}


def sources(python, fetched):
    """({zip: {name: what it's made of}}, {kind of phone: {library: data}})"""
    library, packages = {}, {}
    for kind in KINDS:
        library[kind] = of_library(os.path.join(fetched, "android"), kind)
        packages[kind] = split(of_packages(os.path.join(fetched, "wheels", kind)))
    with open(os.path.join(fetched, "_sp_bootstrap.py"), "rb") as f:
        lib = library[KINDS[0]][0] | {"_sp_bootstrap.py": f.read()}
    for kind in KINDS[1:]:
        lib |= {n: data for n, data in library[kind][0].items() if n.startswith("_sysconfigdata__android")}
    return ({"app": of_app(python), "sitepackages": packages[KINDS[0]][0], "stdlib": lib, "extract": {}},
            {kind: library[kind][1] | packages[kind][1] for kind in KINDS})


def by_pip(name, data, whole):
    """Whether it's one of the notes pip leaves beside a package, and says no more than it does."""
    folder, _, note = name.rpartition("/")
    if not folder.endswith(".dist-info") or f"{folder}/METADATA" not in whole:
        return False
    if note == "RECORD":   # the package's own list, and what pip put beside it, a command and what it compiled among them
        more = set(data.splitlines()) - set(whole.get(name, b"").splitlines())
        own = re.escape(folder.encode())
        return all(re.fullmatch(rb"%s/(?:INSTALLER|REQUESTED),.*|\.\./\.\./bin/.*|(?:.*/)?__pycache__/[^/]+\.pyc,," % own, line) for line in more)
    return (note, data) in (("INSTALLER", b"pip\n"), ("REQUESTED", b""))


def once(z, what):
    """Of two files with one name, a phone may take the other than the one that's looked at."""
    return [f"{what}{name} is in it more than once" for name, times in Counter(z.namelist()).items() if times > 1]


def plain(data):
    """Whether a zip is, to the last byte, its files one after the other, uncompressed, and one list of them. A phone unpacks some by
    the head before each file, and reads others by the list as Python's import finds it, so nothing may be there that only one of them sees."""
    files, listed = [], []
    at = 0
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            for i in z.infolist():
                name, (year, month, day, hour, minute, second) = i.orig_filename.encode(), i.date_time
                head = struct.pack("<HHHHHIIIH", i.extract_version, i.flag_bits, zipfile.ZIP_STORED, hour << 11 | minute << 5 | second // 2,
                                   (year - 1980) << 9 | month << 5 | day, i.CRC, i.file_size, i.file_size, len(name))
                files.append(b"PK\3\4" + head + bytes(2) + name + z.read(i))
                listed.append(b"PK\1\2" + struct.pack("<BB", i.create_version, i.create_system) + head
                              + struct.pack("<HHHHII", 0, 0, 0, i.internal_attr, i.external_attr, at) + name)
                at += len(files[-1])
    except (zipfile.BadZipFile, struct.error, ValueError, RuntimeError, NotImplementedError, EOFError, OSError, zlib.error):
        return False
    size = sum(map(len, listed))
    return data == b"".join([*files, *listed, struct.pack("<4sHHHHIIH", b"PK\5\6", 0, 0, len(listed), len(listed), size, at, 0)])


def one_list(apk):
    """Whether an app's file ends with its list of files and nothing else, and has no second one, of the kind for large files, which
    Python's import would go by. Between the files and the list there's room for a signature."""
    try:
        with zipfile.ZipFile(apk) as z:
            z.fp.seek(z.start_dir)
            start, end = z.start_dir, z.fp.read()
    except zipfile.BadZipFile:
        return False
    return end[-22:-18] == b"PK\5\6" and struct.unpack("<IIH", end[-10:]) == (len(end) - 22, start, 0) and b"PK\6\6" not in end


def compare(there, whole, what):
    """there: {name: data} of what's in the app. whole: {name: what it's made of}."""
    wrong = []
    modules = [name for name in whole if name.endswith((".pyc", ".soref"))]
    folders = {name.rsplit("/", up)[0] for name in modules for up in range(1, name.count("/") + 1)}
    for name, data in sorted(there.items()):
        if by_pip(name, data, whole):
            continue
        if name in whole:
            if not made_of(name, data, whole[name]):
                wrong.append(f"{what}{name} isn't what its source makes")
        # The build puts an empty one in each folder of modules that has none. Elsewhere it could hide a module of the folder's name
        elif data or not name.endswith("/__init__.py") or name + "c" in whole or name.removesuffix("/__init__.py") not in folders:
            wrong.append(f"{what}{name}: no source explains it")
    # Of the packages, what isn't a module may be left out: package_python.sh has that done
    return wrong + [f"{what}{name} isn't there" for name in sorted(whole)
                    if name not in there and (what != "sitepackages.zip: " or name.endswith((".pyc", ".soref")))]


def check(apk, zips, libraries):
    """What in an app isn't as its sources make it, as sentences."""
    if not one_list(apk):
        return ["it doesn't end with one list of its files, and nothing else"]
    with zipfile.ZipFile(apk) as z:
        wrong, reader, native, seen = once(z, ""), {}, {}, 0
        inside = {name: z.read(name) for name in z.namelist() if name.startswith(("assets/", "lib/"))}
    for name, whole in zips.items():
        if f"assets/{name}.zip" not in inside:
            wrong.append(f"{name}.zip isn't there")
            continue
        if not plain(inside[f"assets/{name}.zip"]):
            wrong.append(f"{name}.zip has more in it than its files and one list of them, or isn't a zip")
            continue
        with zipfile.ZipFile(io.BytesIO(inside[f"assets/{name}.zip"])) as z:
            wrong += once(z, f"{name}.zip: ")
            there = {n: z.read(n) for n in z.namelist() if not n.endswith("/")}
        seen += len(there)
        wrong += compare(there, whole, f"{name}.zip: ")
        # The walled-off reader's own is made of these (pack_reader.py)
        if part := {"app": "app", "sitepackages": "site", "stdlib": "lib"}.get(name):
            reader |= {f"{part}/{to}": data for n, data in there.items() if (to := pack_reader.wanted(part, n))}
    loose = {n.removeprefix("assets/reader/"): data for n, data in inside.items() if n.startswith("assets/reader/")}
    wrong += compare(loose, compiled(reader), "reader/")
    for name, data in inside.items():
        if name.startswith("lib/"):
            _, kind, library = name.split("/", 2)
            native.setdefault(kind, {})[library] = data
    for kind, there in native.items():
        python = {n: data for n, data in there.items() if n not in OTHERS}
        wrong += compare(python, libraries.get(kind, {}), f"lib/{kind}/")
        seen += len(python)
    seen += len(loose)
    if not native:
        wrong.append("it has no libraries")
    print(f"{os.path.basename(apk)}: " + (f"{len(wrong)} of its files of Python not as the sources make them" if wrong else
                                          f"all {seen} files of its Python are as the sources make them"))
    return wrong


def main(fetched, *apks):
    zips, libraries = sources(os.path.join(HERE, "..", "python"), fetched)
    wrong = [f"{os.path.basename(apk)}: {what}" for apk in apks for what in check(apk, zips, libraries)]
    for what in wrong[:40]:
        print(f"  FAIL: {what}")
    if wrong[40:]:
        print(f"  FAIL: and {len(wrong) - 40} more")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]) if len(sys.argv) > 2 else __doc__)
