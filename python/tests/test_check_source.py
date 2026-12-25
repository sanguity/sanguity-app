"""scripts/check_source.py, on a small app made here of small sources, as the build makes the real one: it sees each kind of file
that isn't what its source makes. One file is changed at a time, in a copy."""
import contextlib, dis, importlib.util, io, marshal, os, struct, sys, tarfile, tempfile, unittest, zipfile, zipimport

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import check_source   # noqa: E402

METHOD = b'"""Adds."""\nclass Sum:\n    def of(self, *all):\n        return sum(n for n in all)\n'
TAGGED = "one/_fast.cpython-314-aarch64-linux-android.so"


def library(code=b"code", more=b""):
    """A made-up one of 64 bits with one part to load; more: what a phone doesn't load, and Android's build takes out."""
    head = b"\x7fELF\x02\x01" + bytes(10) + struct.pack("<HHIQQQIHHHHHH", 3, 183, 1, 0, 64, 120 + len(code) if more else 0, 0, 64, 56, 1, 64, len(more), 0)
    return head + struct.pack("<IIQQQQQQ", 1, 5, 0, 0, 0, 120 + len(code), 120 + len(code), 16384) + code + more


def pyc(source, name="/tmp/of_the_build/x.py", time=1):
    return importlib.util.MAGIC_NUMBER + struct.pack("<III", 0, time, len(source)) + marshal.dumps(compile(source, name, "exec"))


def zipped(files):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as z:
        for name, data in files.items():
            z.writestr(name, data)
    return out.getvalue()


class App(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.python, self.fetched = (os.path.join(folder.name, n) for n in ("python", "fetched"))
        self.apk = os.path.join(folder.name, "app.apk")
        for name, data in {"start": b"", "main.py": METHOD, "engine/server/labs.py": METHOD, "engine/lab-aliases.json": b"{}",
                           "tests/test_it.py": METHOD}.items():
            self.write(self.python, name, data)
        self.write(self.fetched, "_sp_bootstrap.py", b"finder = 1\n")
        for kind in check_source.KINDS:
            self.write(self.fetched, f"wheels/{kind}/one-1.0-py3-none-any.whl", zipped({
                "one/__init__.py": METHOD, "one/deep/late.py": b"late = 1\n", TAGGED: library(b"fast"), "one/py.typed": b"", "one/words.txt": b"words",
                "one-1.0.dist-info/METADATA": b"Name: one", "one-1.0.dist-info/RECORD": b"one/__init__.py,sha256=ab,9\n"}))
            self.write(self.fetched, f"android/libdart_bridge-android-{kind}-py3.14.so", library(b"bridge", b"names of functions"))
            bundle = zipped({"stdlib/json/__init__.pyc": pyc(b"json = 1\n"), "stdlib/abc.pyc": pyc(b"abc = 1\n"),
                             f"stdlib/_sysconfigdata__android_{kind}.pyc": pyc(b"build = 1\n"), "modules/_sum.cpython-314-android.so": library(b"sum")})
            with tarfile.open(os.path.join(self.fetched, f"android/python-android-dart-3.14.11-{kind}.tar.gz"), "w:gz") as t:
                for name, data in {"./libpythonbundle.so": bundle, "./libpython3.14.so": library(b"python")}.items():
                    info = tarfile.TarInfo(name)
                    info.size = len(data)
                    t.addfile(info, io.BytesIO(data))
        # What the build makes of it all
        self.zips = {
            "app": {"start": b"", "main.pyc": pyc(METHOD), "engine/server/labs.pyc": pyc(METHOD, "another/folder.py", 2), "engine/lab-aliases.json": b"{}"},
            "sitepackages": {
                "one/__init__.pyc": pyc(METHOD), "one/deep/late.pyc": pyc(b"late = 1\n"), "one/deep/__init__.py": b"", "one/_fast.soref": b"libone-_fast.so",
                "one/words.txt": b"words", "one-1.0.dist-info/METADATA": b"Name: one", "one-1.0.dist-info/INSTALLER": b"pip\n", "one-1.0.dist-info/REQUESTED": b"",
                "one-1.0.dist-info/RECORD": b"../../bin/one,sha256=ab,9\none-1.0.dist-info/INSTALLER,sha256=ab,4\none/__init__.py,sha256=ab,9\n"
                                            b"one/__pycache__/__init__.cpython-314.pyc,,\n"},
            "stdlib": {"json/__init__.pyc": pyc(b"json = 1\n"), "abc.pyc": pyc(b"abc = 1\n"), "_sum.soref": b"lib_sum.so", "_sp_bootstrap.py": b"finder = 1\n",
                       **{f"_sysconfigdata__android_{kind}.pyc": pyc(b"build = 1\n") for kind in check_source.KINDS}},
            "extract": {},
        }
        self.files = {"lib/arm64-v8a/libone-_fast.so": library(b"fast"), "lib/arm64-v8a/lib_sum.so": library(b"sum"), "lib/arm64-v8a/libapp.so": b"Dart",
                      "lib/arm64-v8a/libpython3.14.so": library(b"python"), "lib/arm64-v8a/libdart_bridge.so": library(b"bridge"), "classes.dex": b"Kotlin"}
        for part, name in (("app", "app"), ("site", "sitepackages"), ("lib", "stdlib")):
            for n, data in self.zips[name].items():
                if to := check_source.pack_reader.wanted(part, n):
                    to, data = check_source.pack_reader.compiled(f"{part}/{to}", data)
                    self.files[f"assets/reader/{to}"] = data

    def write(self, folder, name, data):
        path = os.path.join(folder, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)

    def wrong(self):
        with open(self.apk, "wb") as f:
            f.write(zipped(self.files | {f"assets/{name}.zip": zipped(files) for name, files in self.zips.items()}))
        with contextlib.redirect_stdout(io.StringIO()):
            return check_source.check(self.apk, *check_source.sources(self.python, self.fetched))

    def sees(self, files, name, data, *words):
        """The app with one file changed, put in, or taken out (None), and then as it was again."""
        before = dict(files)
        files.pop(name, None)
        if data is not None:
            files[name] = data
        with self.subTest(name=name, data=(data or b"")[-20:]):
            wrong = self.wrong()
            self.assertTrue(wrong)
            for word in (name.removeprefix("assets/"), *words):
                self.assertIn(word, " ".join(wrong))
        files.clear()
        files.update(before)

    def test_an_app_of_its_sources(self):
        self.assertEqual(self.wrong(), [])

    def test_one_changed_file(self):
        changed = METHOD.replace(b"sum(", b"max(")
        app, site, lib = (self.zips[name] for name in ("app", "sitepackages", "stdlib"))
        for files, name, data in (
                (app, "main.pyc", pyc(changed)), (app, "engine/server/labs.pyc", pyc(changed)), (app, "engine/lab-aliases.json", b"{ }"),
                (app, "main.pyc", pyc(METHOD.replace(b"Sum", b"Max"))), (app, "main.pyc", pyc(METHOD) + b"more"), (app, "main.pyc", b"\0" + pyc(METHOD)[1:]),
                (app, "main.pyc", pyc(METHOD)[:-9]), (app, "main.pyc", pyc(METHOD)[:16] + marshal.dumps("no code")),
                (site, "one/__init__.pyc", pyc(changed)), (site, "one/words.txt", b"other words"), (site, "one/_fast.soref", b"lib_sum.so"),
                (site, "one/deep/__init__.py", b"import os"), (site, "one-1.0.dist-info/INSTALLER", b"else"),
                (site, "one-1.0.dist-info/RECORD", b"one/more.py,sha256=ab,9\n"), (lib, "abc.pyc", pyc(b"abc = 2\n")), (lib, "_sp_bootstrap.py", b"finder = 2\n"),
                (self.files, "lib/arm64-v8a/libone-_fast.so", library(b"slow")), (self.files, "lib/arm64-v8a/libpython3.14.so", library(b"python") [:-1]),
                (self.files, "lib/arm64-v8a/libdart_bridge.so", library(b"bridgf")), (self.files, "assets/reader/app/server/labs.pyc", pyc(changed)),
                (self.files, "assets/reader/lib/_sp_bootstrap.pyc", pyc(b"finder = 2\n"))):
            self.sees(files, name, data, "isn't what its source makes" if name not in ("one/deep/__init__.py", "one-1.0.dist-info/INSTALLER") else "no source explains it")

    def test_a_file_nothing_explains(self):
        for files, name in ((self.zips["app"], "more.pyc"), (self.zips["app"], "tests/test_it.pyc"), (self.zips["sitepackages"], "two/__init__.pyc"),
                            (self.zips["stdlib"], "sitecustomize.pyc"), (self.zips["extract"], "one.py"), (self.files, "assets/reader/site/two.pyc"),
                            (self.files, "lib/arm64-v8a/libmore.so"), (self.files, "lib/x86/libone-_fast.so"), (self.zips["app"], "main.py")):
            self.sees(files, name, pyc(b"more = 1\n"), "no source explains it")

    def test_a_file_that_isnt_there(self):
        for files, name in ((self.zips["app"], "main.pyc"), (self.zips["app"], "engine/lab-aliases.json"), (self.files, "assets/reader/site/one/words.txt"), (self.zips["sitepackages"], "one/deep/late.pyc"), (self.zips["stdlib"], "_sum.soref"),
                            (self.files, "lib/arm64-v8a/lib_sum.so")):
            self.sees(files, name, None, "isn't there")

    def test_two_files_of_one_name(self):
        self.assertEqual(self.wrong(), [])
        with self.assertWarns(UserWarning), zipfile.ZipFile(self.apk, "a") as z:
            z.writestr("lib/arm64-v8a/lib_sum.so", library(b"sum"))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertIn("more than once", " ".join(check_source.check(self.apk, *check_source.sources(self.python, self.fetched))))

    def one_zip(self, name, data):
        """The app with one of its zips as given, to the last byte: what's said."""
        with open(self.apk, "wb") as f:
            f.write(zipped(self.files | {f"assets/{n}.zip": zipped(files) for n, files in self.zips.items()} | {f"assets/{name}.zip": data}))
        with contextlib.redirect_stdout(io.StringIO()):
            return check_source.check(self.apk, *check_source.sources(self.python, self.fetched))

    def test_a_file_that_a_zips_list_doesnt_name(self):
        """A phone unpacks two of the zips by the head before each file, and not by the list."""
        other = {"main.pyc": pyc(b"other = 1\n")}
        for name in ("app", "extract"):
            good, bad = zipped(self.zips[name]), zipped(other)
            files, listed = (data[:data.index(b"PK\1\2")] if b"PK\1\2" in data else b"" for data in (good, bad))
            rest = good[len(files):]
            # The file is put after those that are listed, and the list says where it begins now
            rest = rest[:-6] + struct.pack("<IH", len(files + listed), 0)
            self.assertIn(b"other", listed)
            with zipfile.ZipFile(io.BytesIO(files + listed + rest)) as z:   # Python's own reading sees nothing of it
                self.assertEqual({n: z.read(n) for n in z.namelist()}, self.zips[name])
            with self.subTest(name):
                self.assertIn(f"{name}.zip has more", " ".join(self.one_zip(name, files + listed + rest)))
        self.assertEqual(self.one_zip("app", zipped(self.zips["app"])), [])

    def second_list(self, good, other):
        """A zip whose list for Python's zipfile is the one of good, and for its zipimport the one of other: that takes a second list,
        of the kind for large files, which stands right before the end, here in the words beside the last file."""
        with zipfile.ZipFile(io.BytesIO(good)) as z:
            start = z.start_dir
        inner = other[other.index(b"PK\1\2"):-22]
        large = struct.pack("<4sQHHIIQQQQ", b"PK\6\6", 44, 45, 45, 0, 0, 1, 1, len(inner), start + other.index(b"PK\1\2"))
        listed = good[start:-22]
        words = inner + large + bytes(20)
        last = listed.rindex(b"PK\1\2")
        listed = listed[:last + 32] + struct.pack("<H", len(words)) + listed[last + 34:] + words
        count = struct.unpack_from("<H", good, len(good) - 12)[0]
        return good[:start] + other + listed + struct.pack("<4sHHHHIIH", b"PK\5\6", 0, 0, count, count, len(listed), start + len(other), 0)

    def test_a_zip_with_two_lists(self):
        good, other = zipped(self.zips["sitepackages"]), zipped({"two.pyc": pyc(b"two = 1\n")})
        both = self.second_list(good, other)
        with zipfile.ZipFile(io.BytesIO(both)) as z:
            self.assertEqual({n: z.read(n) for n in z.namelist()}, self.zips["sitepackages"])
        self.write(self.fetched, "both.zip", both)
        self.assertTrue(zipimport.zipimporter(os.path.join(self.fetched, "both.zip")).find_spec("two"))   # as a phone's Python would
        self.assertIn("sitepackages.zip has more", " ".join(self.one_zip("sitepackages", both)))
        # And the app's own file, out of which the reader takes its Python
        self.assertEqual(self.wrong(), [])
        with open(self.apk, "rb") as f:
            whole = f.read()
        for made in (self.second_list(whole, other), whole[:-2] + struct.pack("<H", 4) + b"more", b"more" + whole, b"no zip"):
            with open(self.apk, "wb") as f:
                f.write(made)
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertIn("one list", " ".join(check_source.check(self.apk, *check_source.sources(self.python, self.fetched))))

    def test_an_instruction_that_equals_another(self):
        """== takes one of Python's quick instructions for the plain one it stands for, though it does something else."""
        source = b"def pounds(kg):\n    return kg * 2.2\n"
        self.write(self.python, "main.py", source)
        code = compile(source, "x.py", "exec")
        inner = next(c for c in code.co_consts if hasattr(c, "co_code"))
        raw = inner.co_code
        plain, quick = (dis._all_opmap[name] for name in ("BINARY_OP", "BINARY_OP_ADD_FLOAT"))
        at = next(n for n in range(0, len(raw), 2) if raw[n] == plain)
        data = pyc(source)
        self.assertEqual(data.count(raw), 1)
        changed = data.replace(raw, raw[:at] + bytes([quick]) + raw[at + 1:])
        self.assertEqual(marshal.loads(changed[16:]), code)
        self.zips["app"]["main.pyc"] = data
        self.assertEqual(self.wrong(), [])
        self.sees(self.zips["app"], "main.pyc", changed, "isn't what its source makes")

    def test_an_empty_folder_in_place_of_a_module(self):
        for files, name in ((self.zips["stdlib"], "abc/__init__.py"), (self.zips["sitepackages"], "one/deep/late/__init__.py"),
                            (self.zips["app"], "main/__init__.py"), (self.files, "assets/reader/lib/abc/__init__.pyc")):
            self.sees(files, name, b"", "no source explains it")


if __name__ == "__main__":
    unittest.main()
