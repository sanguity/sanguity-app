"""What scripts/check_inside.py finds in an Android app: libraries for 16 KB pages, addresses, what's no part of it, its size.
With small made-up apps: each is right first, and then spoiled in one way."""
import io, os, struct, subprocess, sys, tempfile, unittest, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import check_inside   # noqa: E402

PAGE = 16384


def library(align=PAGE, words=b"", bits=2, at=0):
    """A library as a phone sees it: a head, one part to load, and what's in it."""
    head = b"\x7fELF" + bytes([bits, 1, 1]) + bytes(9)
    head += struct.pack("<HHIQQQIHHHHHH", 3, 183, 1, 0, 64, 0, 0, 64, 56, 1, 0, 0, 0)
    return head + struct.pack("<IIQQQQQQ", 1, 5, 0, at, at, 200, 200, align) + words


class App:
    """An app's package, whose libraries start where asked."""
    def __init__(self):
        self.files = {"AndroidManifest.xml": b"", "classes.dex": b"dex\0https://github.com/sanguity/sanguity-app/issues\0",
                      "assets/flutter_assets/LICENSE": b"", "assets/sitepackages.zip": self.zip({"fastapi/__init__.pyc": b""}),
                      "lib/arm64-v8a/libapp.so": library(words=b"\0https://medlineplus.gov/\0"), "lib/arm64-v8a/libreader.so": library()}
        self.python = {"main.pyc": b"", "start": b"", "phone_host/host.pyc": b"", "engine/commit.txt": b"", "engine/server/net.pyc": b"http://192.168.1.20"}
        self.off, self.packed = {}, set()

    @staticmethod
    def zip(files):
        out = io.BytesIO()
        with zipfile.ZipFile(out, "w") as z:
            for name, data in files.items():
                z.writestr(name, data)
        return out.getvalue()

    def write(self, path):
        with zipfile.ZipFile(path, "w") as z:
            for name, data in {**self.files, "assets/app.zip": self.zip(self.python)}.items():
                info = zipfile.ZipInfo(name)
                if name.endswith(".so"):
                    start = z.fp.tell() + 30 + len(name)
                    gap = -start % PAGE + self.off.get(name, 0)
                    info.extra = struct.pack("<HH", 0xD935, gap + PAGE - 4) + bytes(gap + PAGE - 4)
                z.writestr(info, data, zipfile.ZIP_DEFLATED if name in self.packed else zipfile.ZIP_STORED)


class Inside(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.path = os.path.join(temporary.name, "app.apk")
        self.limits = os.path.join(temporary.name, "sizes.txt")
        self.limit("arm64-v8a 1\nx86_64 1\n")
        self.app = App()

    def limit(self, said):
        with open(self.limits, "w") as f:
            f.write(said)

    def wrong(self):
        self.app.write(self.path)
        return check_inside.check(self.path, self.limits)[1]

    def finds(self, *words):
        wrong = self.wrong()
        self.assertEqual(len(wrong), 1, wrong)
        for word in words:
            self.assertIn(word, wrong[0])

    def test_a_right_one(self):
        self.assertEqual(self.wrong(), [])

    def test_a_library_not_where_a_page_starts(self):
        self.app.off["lib/arm64-v8a/libreader.so"] = 4096
        self.finds("libreader.so", "16 KB")

    def test_a_library_made_for_smaller_pages(self):
        self.app.files["lib/arm64-v8a/libreader.so"] = library(align=4096)
        self.finds("libreader.so", "4096")

    def test_a_library_in_the_wrong_place(self):
        """Large pages asked for, and yet it can't be laid on them."""
        self.app.files["lib/arm64-v8a/libreader.so"] = library(at=0x1000)[:72] + struct.pack("<Q", 0) + library(at=0x1000)[80:]
        self.finds("libreader.so")

    def test_a_library_that_is_packed(self):
        self.app.packed.add("lib/arm64-v8a/libreader.so")
        self.finds("libreader.so", "compressed")

    def test_a_library_that_is_none(self):
        self.app.files["lib/arm64-v8a/libreader.so"] = b"not one"
        self.finds("libreader.so")

    def test_a_library_of_32_bits(self):
        self.app.files["lib/arm64-v8a/libreader.so"] = library(bits=1)
        self.finds("libreader.so", "64")

    def test_a_library_inside_a_zip(self):
        self.app.files["assets/sitepackages.zip"] = App.zip({"cffi/x.so": library(align=4096)})
        self.finds("sitepackages.zip: cffi/x.so", "4096")

    def test_an_address_in_each_of_our_parts(self):
        for said in (b"https://example.org/x", b"wss://example.org", "https://example.org/x".encode("utf-16-le"), b"example.org", b"203.0.113.7"):
            for where in ("lib/arm64-v8a/libapp.so", "lib/arm64-v8a/libreader.so", "classes.dex", "classes2.dex", "resources.arsc"):
                with self.subTest(said=said, where=where):
                    self.app = App()
                    self.app.files[where] = self.app.files.get(where, b"") + b"\0" * 2 + said + b"\0"
                    self.finds(where)
            with self.subTest(said=said, where="Python"):
                self.app = App()
                self.app.python["phone_host/host.pyc"] = b"\0" * 2 + said + b"\0"
                self.finds("phone_host/host.pyc")

    def test_more_after_a_known_address(self):
        for said in (b"https://medlineplus.gov/x", b"https://medlineplus.gov.example.org/", b"https://github.com/other"):
            self.app = App()
            self.app.files["classes.dex"] += said + b"\0"
            self.finds("classes.dex")

    def test_an_address_of_one_part_in_another(self):
        self.app.python["main.pyc"] = b"https://medlineplus.gov/"
        self.finds("main.pyc")

    def test_what_is_no_address(self):
        self.app.files["classes.dex"] += b"com.sanguity.app\0android.app.Activity\0" + b"1.2.3\0io.flutter.plugins\0"
        self.assertEqual(self.wrong(), [])

    def test_a_test(self):
        for name in ("tests/test_host.pyc", "engine/server/test_net.pyc", "phone_host/host_test.pyc", "engine/tests/fixtures/a.pyc", "conftest.pyc"):
            self.app = App()
            self.app.python[name] = b""
            self.finds(name, "test")

    def test_a_test_elsewhere(self):
        self.app.files["assets/sitepackages.zip"] = App.zip({"cffi/tests/a.pyc": b""})
        self.finds("cffi/tests/a.pyc")

    def test_androids_own_names(self):
        """As they are in an app made of the bundle, where the build doesn't shorten them."""
        self.app.files["res/drawable/abc_vector_test.xml"] = b""
        self.assertEqual(self.wrong(), [])

    def test_a_record(self):
        for name in ("MyChart.zip", "a.pdf", "a.ccda", "a.CSV", "a.sanguity"):
            self.app = App()
            self.app.files[f"kotlin/{name}"] = App.zip({"a": b""}) if name.endswith("zip") else b""
            self.finds(name)

    def test_a_record_of_a_kind_the_app_has(self):
        for place, name in (("files", "assets/flutter_assets/assets/labs.json"), ("files", "assets/more.txt"), ("python", "engine/labs.json")):
            self.app = App()
            getattr(self.app, place)[name] = b"{}"
            self.finds(name, "nobody has said")

    def test_a_made_up_person(self):
        for where in ("lib/arm64-v8a/libapp.so", "classes.dex"):
            self.app = App()
            self.app.files[where] += b"\0Quorvelin 1\0"
            self.finds(where, "made up")

    def test_the_size(self):
        self.app.files["kotlin/more"] = bytes(1_100_000)
        self.finds("arm64-v8a", "1 MB")
        self.assertIn("arm64-v8a: 1.2 MB, 1 MB at most", " ".join(check_inside.check(self.path, self.limits)[0]))

    def test_no_limit_for_this_kind_of_phone(self):
        self.limit("# words\nx86_64 1\n")
        self.finds("arm64-v8a", "sizes.txt")

    def test_several_kinds_of_phone_or_none_have_no_limit(self):
        """What a bundle makes for all phones at once, and its main part alone."""
        self.app.files["kotlin/more"] = bytes(1_100_000)
        self.app.files["lib/x86_64/libreader.so"] = library()
        self.assertEqual(self.wrong(), [])
        self.app.files = {name: data for name, data in self.app.files.items() if not name.startswith("lib/")}
        self.assertEqual(self.wrong(), [])

    def test_as_the_build_runs_it(self):
        """Said, and in the run's summary; with a fault it fails."""
        self.app.files["assets/more.txt"] = b""
        self.app.write(self.path)
        summary = self.path + ".md"
        for align, status in ((PAGE, 0), (4096, 1)):
            app = App()
            app.files["lib/arm64-v8a/libreader.so"] = library(align=align)
            app.write(self.path)
            done = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "scripts", "check_inside.py"), self.path], capture_output=True, text=True,
                                  env={**os.environ, "GITHUB_STEP_SUMMARY": summary})
            self.assertEqual(done.returncode, status, done.stdout + done.stderr)
            self.assertEqual("  FAIL: " in done.stdout + done.stderr, bool(status))
        with open(summary, encoding="utf-8") as f:
            self.assertIn("arm64-v8a", f.read())


if __name__ == "__main__":
    unittest.main()
