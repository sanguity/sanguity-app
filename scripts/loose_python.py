"""Trial: Python's library, the packages and the app's Python, loose and uncompressed in the app package's assets, taken
from the three zips serious_python put in it. Python then imports them straight from the package. assets/py/ has them as
they are, assets/pyc/ with every module compiled beforehand (the library's already are).
Run it with the Python that's in the app: compiled modules are for one version. Usage: loose_python.py <apk>
(align and sign it afterwards)"""
import importlib._bootstrap_external, importlib.util, io, sys, zipfile

apk = sys.argv[1]
# serious_python's finder of native modules looks for its markers at the top of a zip, wherever in the zip Python's path
# points to: without this no native module is found here.
FINDER = (b"return zi.get_data(member), entry", b"return zi.get_data(zi.prefix + member), entry")


def compiled(name, source):
    code = compile(source, name, "exec", dont_inherit=True)
    return importlib._bootstrap_external._code_to_hash_pyc(code, importlib.util.source_hash(source), False)


with zipfile.ZipFile(apk) as z:
    parts = {part: z.read(f"assets/{name}.zip") for part, name in (("app", "app"), ("site", "sitepackages"), ("lib", "stdlib"))}
with zipfile.ZipFile(apk, "a", zipfile.ZIP_STORED) as z:
    for part, raw in parts.items():
        with zipfile.ZipFile(io.BytesIO(raw)) as inner:
            # __pycache__ is never read inside a zip
            names = [i.filename for i in inner.infolist() if not i.is_dir() and not i.filename.startswith("samples/")
                     and "__pycache__/" not in i.filename]
            for folder in ("py", "pyc"):
                size = 0
                for name in names:
                    data = inner.read(name)
                    if name == "_sp_bootstrap.py":
                        assert data.count(FINDER[0]) == 1
                        data = data.replace(*FINDER)
                    if folder == "pyc" and name.endswith(".py"):
                        name, data = name + "c", compiled(name, data)
                    z.writestr(zipfile.ZipInfo(f"assets/{folder}/{part}/{name}", (1980, 1, 1, 0, 0, 0)), data)
                    size += len(data)
                print(f"assets/{folder}/{part}: {len(names)} files, {size:,} bytes")
