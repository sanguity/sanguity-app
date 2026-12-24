"""The walled-off reader's Python (android/.../Reader.kt): loose files for the app's package, compiled, and without what
only people who write programs use. Out of the three zips serious_python makes for the app's own Python.

Run by the Android build (android/app/build.gradle.kts), with the Python of the app's version:
    python3 scripts/pack_reader.py <output folder> <app.zip> <sitepackages.zip> <stdlib.zip>
Checks that a built app has it, in one package or in several, as it has to be:
    python3 scripts/pack_reader.py --check <apk>..."""
import importlib._bootstrap_external, importlib.util, io, marshal, os, shutil, sys, zipfile

# Every package the app's own Python has comes along, so that no job fails for one that was forgotten: a job loads only what it
# imports. With their data files, whatever they're called. Not the programs beside them, nor tests, nor what an installer wrote
# down, which can't be read inside a package, nor what's for programmers or a compiler
NOT_SITE = ("bin", "test", "tests")
NOT_SITE_KINDS = (".pyi", ".typed", ".h", ".md")
# Python's library without its tests and what's for people who write programs
TOOLS = {"_pyrepl", "bdb", "cProfile", "code", "compileall", "doctest", "ensurepip", "idlelib", "modulefinder", "pdb",
         "profile", "pstats", "py_compile", "pyclbr", "pydoc", "pydoc_data", "test", "timeit", "tkinter", "trace", "turtle",
         "turtledemo", "unittest", "venv", "webbrowser", "wsgiref", "zipapp"}
APP = ("reader_start", "phone_host/__init__", "phone_host/eyes", "phone_host/zone")   # of the app's own, beside the engine
CHECKS = (b"reader_hello", b"reader_start_app", b"reader_check")   # what only the copy scripts/test_android_reader.sh installs has
KINDS = (".pyc", ".py", ".soref", ".json")   # of the engine and the library. .soref: where serious_python's finder looks for a native module
# Without one of these a reader wouldn't start, or not read everything
NEEDED = [*(f"app/{name}.pyc" for name in APP), "app/lab-aliases.json", "app/server/reader.pyc", "app/server/importers/__init__.pyc", "site/pypdf/__init__.pyc",
          "site/cryptography/__init__.pyc", "site/_cffi_backend.soref", "site/pydantic_core/__init__.pyc",
          "site/pydantic_core/_pydantic_core.soref", "lib/_sp_bootstrap.pyc", "lib/encodings/__init__.pyc",
          "lib/zlib.soref"]
NEEDED_WITH = {"site/tzdata/": "site/tzdata/zoneinfo/Europe/Paris"}   # if the app has the first, the second too


def wanted(part, name):
    """Where a file of one of the zips goes, or None if the reader has no use for it."""
    if "__pycache__" in name.split("/") or not name.endswith(KINDS) and part != "site":
        return None
    top = name.split("/")[0].split(".")[0]
    if part == "app":
        if name.startswith("engine/"):
            return name.removeprefix("engine/")
        return name if name.rsplit(".", 1)[0] in APP else None
    if part == "site":
        folders = name.split("/")[:-1]
        useless = name.endswith(NOT_SITE_KINDS) or any(f in NOT_SITE or f.endswith(".dist-info") for f in folders)
        return None if useless else name
    return name if top not in TOOLS else None


def compiled(name, data):
    if name.endswith(".pyc"):
        if data[:4] != importlib.util.MAGIC_NUMBER:
            sys.exit(f"{name} was compiled for another version of Python than {sys.version.split()[0]}")
        return name, data
    if name.endswith(".py"):
        code = compile(data, name, "exec", dont_inherit=True)
        return name + "c", importlib._bootstrap_external._code_to_hash_pyc(code, importlib.util.source_hash(data), False)
    return name, data


def is_the_source(name, data):
    """Whether one of the app's own, compiled, says what python/ does. By a Python of the app's version, as pack runs in."""
    with open(os.path.join(os.path.dirname(__file__), "..", "python", name + ".py"), "rb") as f:
        return marshal.loads(data[16:]) == compile(f.read(), name, "exec", dont_inherit=True)


def lacking(there):
    """The names a reader's Python needs that aren't there."""
    return [n for n in NEEDED if n not in there] + [n for top, n in NEEDED_WITH.items()
                                                    if n not in there and any(t.startswith(top) for t in there)]


def pack(out, zips):
    """{file: size} of what was put in out/reader/."""
    root = os.path.join(out, "reader")
    shutil.rmtree(root, ignore_errors=True)
    put = {}
    for part, path in zip(("app", "site", "lib"), zips, strict=True):
        with zipfile.ZipFile(path) as z:
            for info in z.infolist():
                if info.is_dir() or not (name := wanted(part, info.filename)):
                    continue
                name, data = compiled(f"{part}/{name}", z.read(info))
                if part == "app" and name.removeprefix("app/").removesuffix(".pyc") in APP and not is_the_source(info.filename.rsplit(".", 1)[0], data):
                    sys.exit(f"{info.filename} isn't what python/ has now: run bash scripts/package_python.sh Android again")
                to = os.path.join(root, name)
                os.makedirs(os.path.dirname(to), exist_ok=True)
                with open(to, "wb") as f:
                    f.write(data)
                put[name] = len(data)
    if missing := lacking(put):
        sys.exit(f"The reader's Python would lack {', '.join(missing)}")
    return put


def checks_in(z, inside=""):
    """The files of an open package, and of the zips in it, that are the check's of the reader, or name it."""
    found = []
    for name in z.namelist():
        data = z.read(name)
        if any(c in name.encode() or c in data for c in CHECKS):
            found.append(inside + name)
        if name.endswith(".zip"):
            with zipfile.ZipFile(io.BytesIO(data)) as more:
                found += checks_in(more, f"{inside}{name}: ")
    return found


def check(apks):
    """What's wrong with the reader's Python in an app's packages: a list of words. The zips it was made of are there as well."""
    there, wrong, all_of_it = {}, [], {}   # all_of_it: {name: its checksum in the app's own Python, or None if it's compiled for the reader}
    for apk in apks:
        with zipfile.ZipFile(apk) as z:
            there |= {i.filename.removeprefix("assets/reader/"): i for i in z.infolist() if i.filename.startswith("assets/reader/")}
            native = {name.split("/")[1] for name in z.namelist() if name.startswith("lib/")}
            for part, name in (("app", "app"), ("site", "sitepackages"), ("lib", "stdlib")):
                if f"assets/{name}.zip" in z.namelist():
                    with zipfile.ZipFile(io.BytesIO(z.read(f"assets/{name}.zip"))) as made_of:
                        goes = [(wanted(part, i.filename), i.CRC) for i in made_of.infolist() if not i.is_dir()]
                    all_of_it |= {f"{part}/{g}c" if g.endswith(".py") else f"{part}/{g}": None if g.endswith(".py") else crc
                                  for g, crc in goes if g}
            wrong += [f"the reader's check is in the app: {name}" for name in checks_in(z)]
            wrong += [f"no {lib} for {abi}" for abi in sorted(native) for lib in ("libreader.so", "libwords.so")
                      if f"lib/{abi}/{lib}" not in z.namelist()]
    wrong += [f"{name} isn't there" for name in lacking(there)]
    if not all_of_it:
        wrong.append("the app's own Python isn't there to compare with")
    if differ := sorted(set(all_of_it) ^ set(there)):
        wrong.append(f"{len(differ)} files are in the app's own Python or the reader's, and not in both, {differ[0]} for one")
    # pack compared the app's own with the source, so these are the source's too
    if other := sorted(name for name, crc in all_of_it.items() if crc is not None and name in there and there[name].CRC != crc):
        wrong.append(f"{len(other)} files aren't as the app's own Python has them, {other[0]} for one")
    # Python can't unpack what it needs before it has imported how to. A package's data file is only read after that
    if packed := [name for name, i in there.items() if i.compress_type != zipfile.ZIP_STORED and name.endswith(KINDS)]:
        wrong.append(f"{len(packed)} modules are compressed, {packed[0]} for one")
    print(f"  The reader's Python: {len(there)} files, {sum(i.file_size for i in there.values()) / 1e6:.1f} MB")
    return wrong


if __name__ == "__main__":
    if sys.argv[1] == "--check":
        wrong = check(sys.argv[2:])
        sys.exit("".join(f"  FAIL: {what}\n" for what in wrong).rstrip() or 0)
    put = pack(sys.argv[1], sys.argv[2:])
    print(f"The reader's Python: {len(put)} files, {sum(put.values()) / 1e6:.1f} MB")
