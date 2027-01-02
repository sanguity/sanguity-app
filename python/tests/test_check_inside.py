"""What scripts/check_inside.py finds in an Android app: libraries for 16 KB pages, addresses, what's no part of it, its size.
With small made-up apps: each is right first, and then spoiled in one way."""
import gzip, io, marshal, os, struct, subprocess, sys, tempfile, unittest, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import check_inside   # noqa: E402

PAGE = 16384


def library(align=PAGE, words=b"", bits=2, at=0, size=200, fixed=None):
    """A library as a phone sees it: a head, one part to load, what's in it, and if asked the start and size of what only its
    loading may write to."""
    head = b"\x7fELF" + bytes([bits, 1, 1]) + bytes(9)
    head += struct.pack("<HHIQQQIHHHHHH", 3, 183, 1, 0, 64, 0, 0, 64, 56, 2 if fixed else 1, 0, 0, 0)
    parts = struct.pack("<IIQQQQQQ", 1, 5, 0, at, at, size, size, align)
    if fixed:
        parts += struct.pack("<IIQQQQQQ", 0x6474e552, 4, *[fixed[0]] * 3, *[fixed[1]] * 2, 1)
    return head + parts + words


def dart(*said):
    """Texts as Dart keeps them: no end mark, each after its length, doubled, seven bits to a byte, the last one with 0x80."""
    out = b""
    for text in said:
        left = len(text) * 2
        while left > 127:
            out, left = out + bytes([left & 127]), left >> 7
        out += bytes([left + 128]) + text
    return out


def dex(*said):
    """A .dex with these texts, as Kotlin's compiler leaves them: each after its length, with its place in a table."""
    places, texts = b"", b""
    for text in said:
        places += struct.pack("<I", 112 + 4 * len(said) + len(texts))
        texts += (bytes([len(text)]) if len(text) < 128 else bytes([len(text) & 127 | 128, len(text) >> 7])) + text + b"\0"
    return b"dex\n035\0" + bytes(48) + struct.pack("<II", len(said), 112) + bytes(48) + places + texts


def words_of_android(*said):
    """The texts of resources.arsc: each after its length, twice."""
    return b"\0" + b"".join((bytes([len(t)]) * 2 if len(t) < 128 else bytes([len(t) >> 8 | 128, len(t) & 255]) * 2) + t + b"\0" for t in said)


def pyc(source=""):
    return bytes(16) + marshal.dumps(compile(source, "a.py", "exec"))


def long(address, size):
    """The address made this long, so that the byte of its length is the one that's wanted."""
    return address + b"x" * (size - len(address))


class App:
    """An app's package, whose libraries start where asked."""
    def __init__(self):
        self.files = {"AndroidManifest.xml": b"", "classes.dex": dex(b"https://github.com/sanguity/sanguity-app/issues"),
                      "assets/flutter_assets/LICENSE": b"", "assets/sitepackages.zip": self.zip({"fastapi/__init__.pyc": b""}),
                      "lib/arm64-v8a/libapp.so": library(words=dart(b"a", b"https://medlineplus.gov/", b"b")), "lib/arm64-v8a/libreader.so": library()}
        self.python = {"main.pyc": pyc(), "start": b"", "phone_host/host.pyc": pyc(), "engine/commit.txt": b"",
                       "engine/server/net.pyc": pyc("a = 'http://192.168.1.20'")}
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

    def wrong(self, **more):
        self.app.write(self.path)
        return check_inside.check(self.path, self.limits, **more)[1]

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

    def test_a_part_that_only_its_loading_writes_to(self):
        """The phone closes it to writing page by page: what shares its last page would be closed too."""
        for fixed, good in (((4096, PAGE - 4096), True), ((4096, 36000), True), ((4096, 4096), False), ((4096, 35999), False)):   # to a page's end, or all
            with self.subTest(fixed=fixed):
                self.app = App()
                self.app.files["lib/arm64-v8a/libreader.so"] = library(size=4096 + 36000, fixed=fixed)
                self.assertEqual(self.wrong(), []) if good else self.finds("libreader.so", "16 KB")

    def test_a_part_of_that_kind_that_is_nowhere(self):
        self.app.files["lib/arm64-v8a/libreader.so"] = library(fixed=(5 * PAGE, PAGE))
        self.finds("libreader.so")

    SAID = (b"https://example.org/x", b"wss://example.org", b"example.org", b"sub.example.co.uk", b"example.app", b"example.ai", b"example.ch", b"203.0.113.7")

    def test_an_address_in_each_of_our_parts(self):
        """As each keeps its texts."""
        for said in self.SAID:
            for where, data in (("lib/arm64-v8a/libapp.so", library(words=dart(b"a", said, b"b"))), ("classes.dex", dex(b"a", said, b"b")),
                                ("lib/arm64-v8a/libapp.so", library(words=said.decode().encode("utf-16-le"))),
                                ("lib/arm64-v8a/libreader.so", library(words=b"\0" + said + b"\0")), ("classes2.dex", dex(said)),
                                ("lib/arm64-v8a/libwords.so", library(words=b"\0" + said + b"\0")),
                                ("resources.arsc", words_of_android(b"a", said)), ("resources.arsc", said.decode().encode("utf-16-le"))):
                with self.subTest(said=said, where=where):
                    self.app = App()
                    self.app.files[where] = data
                    self.finds(where)
            for source in (f"a = {said.decode()!r}", f"def f():\n    return [{said!r}, 1]", f"a = ('{said.decode()}', 'é {said.decode()}')"):
                with self.subTest(said=said, source=source):
                    self.app = App()
                    self.app.python["phone_host/host.pyc"] = pyc(source)
                    self.finds("phone_host/host.pyc")
        self.app = App()
        self.app.python["start"] = b"a = 'https://example.org'"
        self.finds("start")

    def test_an_address_of_any_length(self):
        """The byte before a text is its length, and for many lengths a letter, a digit or a sign, as if the address began before."""
        for start in (b"https://example.org/", b"wss://example.org/", b"www.example.org"):
            for size in range(len(start) + 2, 140):
                said = long(start, size) if start.endswith(b"/") else b"a" * (size - len(start) - 1) + b"." + start
                for where, data in (("classes.dex", dex(b"a", said, b"b")), ("resources.arsc", words_of_android(b"a", said, b"b"))):
                    with self.subTest(size=size, where=where):
                        self.app = App()
                        self.app.files[where] = data
                        self.finds(where, "example.org")
                with self.subTest(size=size, where="Python"):
                    self.app = App()
                    self.app.python["main.pyc"] = pyc(f"a = '{said.decode()}'\ndef f():\n    return '{said.decode()}'")
                    self.finds("main.pyc", "example.org")

    def test_darts_next_length_after_an_address(self):
        """Nothing ends a text in Dart's part but the length of the next, whose first byte can be any, as in these bytes of two builds."""
        known = b"changes/network-policy-ios-android.", b"https://docs.flutter.dev/release/breaking-"
        for after in (b"(\x81_MixinApplication367&_Tr", b"\x98didPushRoute(\x81_MixinAppli", b"\x85\xc9\x03\xb9\x03\xbacompactedCompositeSy"):
            self.app = App()
            self.app.files["lib/arm64-v8a/libapp.so"] = library(words=b"\xc8Go to " + known[1] + known[0] + after)
            self.assertEqual(self.wrong(), [])
        for size in range(200):
            for said, good in ((b"https://medlineplus.gov/", True), (b"https://example.org/", False), (b"wss://example.org", False), (b"www.example.org", False)):
                with self.subTest(size=size, said=said):
                    self.app = App()
                    self.app.files["lib/arm64-v8a/libapp.so"] = library(words=dart(b"a", said, b"b" * size, b"c"))
                    self.assertEqual(self.wrong(), []) if good else self.finds("libapp.so", "example.org")

    def test_more_after_a_known_address(self):
        for said in (b"https://medlineplus.gov/x", b"https://medlineplus.gov.example.org/", b"https://github.com/other"):
            self.app = App()
            self.app.files["classes.dex"] = dex(said)
            self.finds("classes.dex")
        for said in (b"https://medlineplus.gov/xy", b"https://medlineplus.gov.example.org/"):
            self.app = App()
            self.app.files["lib/arm64-v8a/libapp.so"] = library(words=dart(said, b"b" * 70))
            self.finds("libapp.so")

    def test_code_that_cant_be_read(self):
        """Then nobody looked for an address in it."""
        for place, name, data in (("files", "classes.dex", b"dex\n035\0"), ("files", "classes.dex", b"other"), ("files", "classes.dex", dex()),
                                  ("files", "classes.dex", dex(b"a")[:-1]), ("python", "main.pyc", b""), ("python", "main.pyc", pyc("a = 1")[:-3]),
                                  ("python", "main.pyc", bytes(16) + b"?")):
            with self.subTest(name=name, data=data):
                self.app = App()
                getattr(self.app, place)[name] = data
                self.finds(name, "can't be read")

    def test_nothing_to_look_at(self):
        """It passes only what it has seen."""
        for name in ("lib/arm64-v8a/libapp.so", "lib/arm64-v8a/libreader.so", "classes.dex"):
            with self.subTest(name=name):
                self.app = App()
                self.app.files[name.replace("lib/arm64-v8a/lib", "lib/arm64-v8a/other").replace("classes", "other")] = self.app.files.pop(name)
                self.assertTrue(any(name in line and "isn't in the app" in line for line in self.wrong()))
        self.app = App()
        self.app.files["lib/x86_64/libapp.so"] = library()
        self.finds("lib/x86_64/libreader.so", "isn't in the app")
        for name in ("main.pyc", "phone_host/host.pyc"):
            self.app = App()
            del self.app.python[name]
            self.finds(name.split("/")[0], "isn't in the app")
        self.app = App()
        self.app.files = {name: data for name, data in self.app.files.items() if not name.startswith("lib/")}
        self.finds("no library")
        with zipfile.ZipFile(self.path, "w"):
            pass
        self.assertEqual(len(check_inside.check(self.path, self.limits)[1]), 4)

    def test_the_main_part_of_a_bundle(self):
        """What a phone gets of a bundle comes in parts. The main one has no library, or nothing was split."""
        self.finds_in_main("lib/arm64-v8a/libapp.so")
        self.app.files = {name: data for name, data in self.app.files.items() if not name.startswith("lib/")}
        self.assertEqual(self.wrong(main_part=True), [])
        del self.app.files["classes.dex"]
        self.finds_in_main("classes.dex")

    def finds_in_main(self, word):
        self.assertTrue(any(word in line for line in self.wrong(main_part=True)))

    def test_an_address_of_one_part_in_another(self):
        self.app.python["main.pyc"] = pyc("a = 'https://medlineplus.gov/'")
        self.finds("main.pyc")

    def test_what_reads_a_pictures_words_says(self):
        """Leptonica's own name for itself, as compiled C has it, and no other there."""
        said = b"\0# Raw PPM file written by leptonica (www.leptonica.com)\n\0"
        self.app.files["lib/arm64-v8a/libwords.so"] = library(words=said)
        self.assertEqual(self.wrong(), [])
        self.app.files["lib/arm64-v8a/libwords.so"] = library(words=said + b"www.example.org\0")
        self.finds("libwords.so", "example.org")

    def test_what_is_no_address(self):
        for word in (b"com.sanguity.app", b"android.app.Activity", b"1.2.3", b"io.flutter.plugins", b"Dispatchers.IO", b"kotlin.Int", b"<@.com", b"a://"):
            with self.subTest(word=word):
                self.app.files["classes.dex"] = dex(word)
                self.assertEqual(self.wrong(), [])

    def test_four_letters_in_machine_code(self):
        """"f.tv" comes about by chance in a part of machine code, and so does "t.co", which there is; a whole address doesn't pass."""
        for said, good in ((b"f.tv", True), (b"t.co", True), (b"https://f.tv/", False), (b"ff.tv", False)):
            with self.subTest(said=said):
                self.app = App()
                self.app.files["lib/arm64-v8a/libapp.so"] = library(words=b"\x01\x9f" + said + b"\x02\xe3")
                self.assertEqual(self.wrong(), []) if good else self.finds("libapp.so", said.decode())

    def test_a_short_name_that_is_a_text(self):
        """Alone, at the start, in the middle and at the end of one, as Dart keeps them; and anywhere in compiled C."""
        for text in (b"t.co", b"t.co/a", b"see t.co now", b"at t.co", long(b"t.co/", 200)):
            with self.subTest(text=text):
                self.app = App()
                self.app.files["lib/arm64-v8a/libapp.so"] = library(words=dart(b"a", text, b"b"))
                self.finds("libapp.so", "t.co")
        self.app = App()
        self.app.files["lib/arm64-v8a/libreader.so"] = library(words=b"\0t.co\0")
        self.finds("libreader.so", "t.co")

    def test_what_the_cameras_parts_say(self):
        """Only these pages of theirs, and only as they say them."""
        for where, said, good in (("classes.dex", b"exists: https://github.com/flutter/flutter/issues/.", True),
                                  ("classes.dex", b"at https://issuetracker.google.com/issues/new?component=618491&template=1257717 with", True),
                                  ("classes.dex", b"https://issuetracker.google.com/issues/new?component=1", False),
                                  ("lib/arm64-v8a/libapp.so", b"flutter.io/cameraPlugin/device", True), ("lib/arm64-v8a/libapp.so", b"https://flutter.io/", False)):
            with self.subTest(said=said):
                self.app = App()
                self.app.files[where] = dex(said) if where.endswith("dex") else library(words=dart(b"a", said, b"b"))
                self.assertEqual(self.wrong(), []) if good else self.finds(where)

    def test_a_test(self):
        for name in ("tests/test_host.pyc", "engine/server/test_net.pyc", "phone_host/host_test.pyc", "engine/tests/fixtures/a.pyc", "conftest.pyc"):
            self.app = App()
            self.app.python[name] = pyc()
            self.finds(name, "test")

    def test_a_test_elsewhere(self):
        self.app.files["assets/sitepackages.zip"] = App.zip({"cffi/tests/a.pyc": b""})
        self.finds("cffi/tests/a.pyc")

    def test_androids_own_names(self):
        """As they are in an app made of the bundle, where the build doesn't shorten them."""
        for name in ("res/drawable/abc_vector_test.xml", "res/Zt.9.png", "META-INF/androidx.core_core.version", "META-INF/services/a.b.C",
                     "META-INF/androidx/annotation/annotation/LICENSE.txt", "kotlin/kotlin.kotlin_builtins", "kotlin-tooling-metadata.json",
                     "META-INF/NOTICE.md", "assets/eng.traineddata"):
            self.app.files[name] = b""
        self.assertEqual(self.wrong(), [])

    def test_a_record(self):
        """Wherever it is. Android's own places take only what Android puts there."""
        for name in ("MyChart.zip", "a.pdf", "a.ccda", "a.CSV", "a.sanguity", "a.json", "a.txt", "labs"):
            for folder in ("kotlin/", "res/raw/", "META-INF/", "META-INF/androidx/", "lib/", ""):
                with self.subTest(name=name, folder=folder):
                    self.app = App()
                    self.app.files[folder + name] = App.zip({"a": b""}) if name.endswith("zip") else b""
                    self.finds(folder + name)
        self.app = App()
        self.app.files["assets/sitepackages.zip"] = App.zip({"cffi/a.pdf": b""})
        self.finds("cffi/a.pdf", "holds records")

    def test_the_line_about_libraries(self):
        """It's of the pages only."""
        for data, whole in ((library(words=dart(b"https://example.org/")), True), (library(align=4096), False)):
            self.app = App()
            self.app.files["lib/arm64-v8a/libapp.so"] = data
            self.assertEqual(len(self.wrong()), 1)
            self.assertEqual(check_inside.check(self.path, self.limits)[0][0],
                             "Libraries: 2, " + ("all for pages of 16 KB" if whole else "1 not for pages of 16 KB"))

    def test_a_record_of_a_kind_the_app_has(self):
        for place, name in (("files", "assets/flutter_assets/assets/labs.json"), ("files", "assets/more.txt"), ("python", "engine/labs.json")):
            self.app = App()
            getattr(self.app, place)[name] = b"{}"
            self.finds(name, "nobody has said")

    HOSPITALS = "assets/flutter_assets/assets/hospitals.Z"

    def test_the_hospitals(self):
        """Their servers needn't be named one by one, and a place of theirs may be called as one of our tests is."""
        good = ("hospitals\t2\t2\t1\t1\nhttps://fhir.example.org/PRD/api/FHIR/R4\nhttps://other.example.org\n"
                "Willowbrook Clinic, www.example.org\t1\t1\n\tOmaha\tNE\n")
        self.app.files[self.HOSPITALS] = gzip.compress(good.encode())
        self.assertEqual(self.wrong(), [])
        for old, new, said in (("https://other", "http://other", "http://other.example.org"), ("https://other", "wss://other", "wss://other"), ("https://other.", "other.", "other.example.org"),
                               ("https://other", "https://me@other", "me@other"), ("other.example.org", "203.0.113.7", "203.0.113.7"), ("example.org\nW", "example.org:81\nW", ":81"),
                               ("other.example.org", "other.example.org/?a", "/?a"), ("Omaha", "http://example.org", "http://example.org"), ("Omaha", "https://example.org", "https://example.org"),
                               ("\t1\t1", "\t1\t2", "can't be read"), ("\t1\t1", "\t2\t1", "can't be read"), ("s\t2", "s\t1", "can't be read"),
                               ("https://other.example.org", "https://a.local", "a.local"), ("https://other.example.org", "https://127.0.0.1.nip.io", "nip.io"),
                               ("https://other.example.org", "https://a.xn--p1ai", "xn--"), ("https://other.example.org", "https://a.test/x", "a.test"),
                               *(("https://other.example.org", f"https://{it}", it) for it in (
                                   "other.example.org/../a", "other.example.org/a/..", "other.example.org/./a", "other.example.org/.", "-a.example.org", "a-.example.org",
                                   "a.-example.org", "a.localdomain", "a.intranet", "a.private/R4", "traefik.me", "10-0-0-1.traefik.me")), ("hospitals", "others", "can't be read")):
            with self.subTest(new=new):
                self.app.files[self.HOSPITALS] = gzip.compress(good.replace(old, new, 1).encode())
                self.finds("hospitals.Z", said)
        for data in (b"", b"https://example.org", gzip.compress(good.encode())[:-9], gzip.compress(b""), gzip.compress(b"\xff")):
            with self.subTest(data=data):
                self.app.files[self.HOSPITALS] = data
                self.finds("hospitals.Z", "can't be read")

    def test_the_hospitals_that_are_shipped(self):
        with open(os.path.join(ROOT, "assets", "hospitals.Z"), "rb") as f:
            self.app.files[self.HOSPITALS] = f.read()
        self.limit("arm64-v8a 4")
        self.assertEqual(self.wrong(), [])

    def test_the_servers_anywhere_else(self):
        """They're allowed in their own file only."""
        for name in ("lib/arm64-v8a/libapp.so", "classes.dex"):
            self.app = App()
            self.app.files[self.HOSPITALS] = gzip.compress(b"hospitals\t2\t1\t1\t1\nhttps://fhir.example.org\nA\t0\t1\n\t\t\n")
            self.app.files[name] = dex(b"https://fhir.example.org") if name.endswith("dex") else library(words=dart(b"https://fhir.example.org"))
            self.finds(name, "fhir.example.org")

    def test_a_made_up_person(self):
        for where in ("lib/arm64-v8a/libapp.so", "classes.dex"):
            self.app = App()
            self.app.files[where] = dex(b"Quorvelin 1") if where.endswith("dex") else library(words=dart(b"Quorvelin 1"))
            self.finds(where, "made up")

    def test_the_size(self):
        self.app.files["kotlin/more.kotlin_builtins"] = bytes(1_100_000)
        self.finds("arm64-v8a", "1 MB")
        self.assertIn("arm64-v8a: 1.2 MB, 1 MB at most", " ".join(check_inside.check(self.path, self.limits)[0]))

    def test_no_limit_for_this_kind_of_phone(self):
        self.limit("# words\nx86_64 1\n")
        self.finds("arm64-v8a", "sizes.txt")

    def test_several_kinds_of_phone_have_no_limit(self):
        """What a bundle makes for all phones at once."""
        self.app.files["kotlin/more.kotlin_builtins"] = bytes(1_100_000)
        for name in ("libapp.so", "libreader.so"):
            self.app.files[f"lib/x86_64/{name}"] = library()
        self.assertEqual(self.wrong(), [])

    def test_as_the_build_runs_it(self):
        """Said, and in the run's summary; with a fault it fails."""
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
        app = App()
        app.files = {name: data for name, data in app.files.items() if not name.startswith("lib/")}
        app.write(self.path)
        for more, status in (([], 1), (["--main-part"], 0)):
            done = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "scripts", "check_inside.py"), self.path, *more], capture_output=True)
            self.assertEqual(done.returncode, status, done.stdout + done.stderr)


if __name__ == "__main__":
    unittest.main()
