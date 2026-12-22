"""Trial: Python's library, the packages and the app's Python, loose and uncompressed in the app package's assets/py/,
taken from the three zips serious_python put in it. Python then imports them straight from the package.
Usage: loose_python.py <apk>     (align and sign it afterwards)"""
import io, sys, zipfile

apk = sys.argv[1]
with zipfile.ZipFile(apk) as z:
    parts = {part: z.read(f"assets/{name}.zip") for part, name in (("app", "app"), ("site", "sitepackages"), ("lib", "stdlib"))}
with zipfile.ZipFile(apk, "a", zipfile.ZIP_STORED) as z:
    for part, raw in parts.items():
        with zipfile.ZipFile(io.BytesIO(raw)) as inner:
            names = [i for i in inner.infolist() if not i.is_dir() and not i.filename.startswith("samples/")]
            for i in names:
                z.writestr(zipfile.ZipInfo(f"assets/py/{part}/{i.filename}", (1980, 1, 1, 0, 0, 0)), inner.read(i))
        print(f"assets/py/{part}: {len(names)} files, {sum(i.file_size for i in names):,} bytes")
