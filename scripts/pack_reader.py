"""The walled-off reader's Python (android/.../Reader.kt): loose files for the app's package, compiled, and without what
only people who write programs use. Out of the three zips serious_python makes for the app's own Python.

Run by the Android build (android/app/build.gradle.kts), with the Python of the app's version:
    python3 scripts/pack_reader.py <output folder> <app.zip> <sitepackages.zip> <stdlib.zip>
Checks that a built app has it, in one package or in several, as it has to be:
    python3 scripts/pack_reader.py --check <apk>..."""
import importlib._bootstrap_external, importlib.util, os, shutil, sys, zipfile

# Every package the app's own Python has comes along, so that no job fails for one that was forgotten: a job loads only what it
# imports. Not the programs beside them, nor tests, nor what an installer wrote down, which can't be read inside a package
NOT_SITE = ("bin", "test", "tests")
# Python's library without its tests and what's for people who write programs
TOOLS = {"_pyrepl", "bdb", "cProfile", "code", "compileall", "doctest", "ensurepip", "idlelib", "modulefinder", "pdb",
         "profile", "pstats", "py_compile", "pyclbr", "pydoc", "pydoc_data", "test", "timeit", "tkinter", "trace", "turtle",
         "turtledemo", "unittest", "venv", "webbrowser", "wsgiref", "zipapp"}
KINDS = (".pyc", ".py", ".soref", ".json")   # .soref: where serious_python's finder looks for a native module
# Without one of these a reader wouldn't start, or not read everything
NEEDED = ["app/reader_start.pyc", "app/lab-aliases.json", "app/server/importers/__init__.pyc", "site/pypdf/__init__.pyc",
          "site/cryptography/__init__.pyc", "site/_cffi_backend.soref", "site/pydantic_core/__init__.pyc",
          "site/pydantic_core/_pydantic_core.soref", "lib/_sp_bootstrap.pyc", "lib/encodings/__init__.pyc",
          "lib/zlib.soref"]


def wanted(part, name):
    """Where a file of one of the zips goes, or None if the reader has no use for it."""
    if not name.endswith(KINDS) or "__pycache__" in name.split("/"):
        return None
    top = name.split("/")[0].split(".")[0]
    if part == "app":
        if name.startswith("engine/"):
            return name.removeprefix("engine/")
        return name if top == "reader_start" else None
    if part == "site":
        folders = name.split("/")[:-1]
        return None if any(f in NOT_SITE or f.endswith(".dist-info") for f in folders) else name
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
                to = os.path.join(root, name)
                os.makedirs(os.path.dirname(to), exist_ok=True)
                with open(to, "wb") as f:
                    f.write(data)
                put[name] = len(data)
    if missing := [name for name in NEEDED if name not in put]:
        sys.exit(f"The reader's Python would lack {', '.join(missing)}")
    return put


def check(apks):
    """What's wrong with the reader's Python in an app's packages: a list of words."""
    there, wrong = {}, []
    for apk in apks:
        with zipfile.ZipFile(apk) as z:
            there |= {i.filename.removeprefix("assets/reader/"): i for i in z.infolist() if i.filename.startswith("assets/reader/")}
            native = {name.split("/")[1] for name in z.namelist() if name.startswith("lib/")}
            wrong += [f"no libreader.so for {abi}" for abi in sorted(native) if f"lib/{abi}/libreader.so" not in z.namelist()]
    wrong += [f"{name} isn't there" for name in NEEDED if name not in there]
    if packed := [name for name, i in there.items() if i.compress_type != zipfile.ZIP_STORED]:
        wrong.append(f"{len(packed)} files are compressed, {packed[0]} for one")
    print(f"  The reader's Python: {len(there)} files, {sum(i.file_size for i in there.values()) / 1e6:.1f} MB")
    return wrong


if __name__ == "__main__":
    if sys.argv[1] == "--check":
        wrong = check(sys.argv[2:])
        sys.exit("".join(f"  FAIL: {what}\n" for what in wrong).rstrip() or 0)
    put = pack(sys.argv[1], sys.argv[2:])
    print(f"The reader's Python: {len(put)} files, {sum(put.values()) / 1e6:.1f} MB")
