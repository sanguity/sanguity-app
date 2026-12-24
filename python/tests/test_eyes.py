"""phone_host/eyes.py: what's looked at before any decoder has a file, and what's asked of the phone's own code, here a library
made up in its place. With `bash scripts/build_tesseract.sh host` the real Tesseract reads the page too. The decoders themselves
need a phone: scripts/reader_check/papers.py."""
import ctypes, errno, os, struct, subprocess, sys, tempfile, types, unittest, zlib
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(HERE)
sys.path[:0] = [HERE, os.path.join(ROOT, "scripts", "reader_check")]

import papers   # noqa: E402
from phone_host import eyes   # noqa: E402

PAPERS = os.path.join(ROOT, "testdata", "papers")
TESSERACT = os.path.join(ROOT, "build", "tesseract")


def picture(**about):
    return types.SimpleNamespace(**{"kind": "gray", "data": b"\xff" * 12, "width": 4, "height": 3, "turn": 0, **about})


def jpeg(width, height, marker, *factors):
    """The head of a JPEG and its end, with nothing between them."""
    parts = b"".join(bytes([i, f, 0]) for i, f in enumerate(factors))
    frame = struct.pack(">BHHB", 8, height, width, len(factors)) + parts
    return b"\xff\xd8\xff" + bytes([marker]) + struct.pack(">H", 2 + len(frame)) + frame + b"\xff\xda\0\2 pixels \xff\xd9"


class Looking(unittest.TestCase):
    def look(self, data):
        return eyes.look(data, 0, len(data))

    def test_the_papers(self):
        for name, says in (("page.jpg", ("jpg", 1240, 1754)), ("held.jpg", ("jpg", 1754, 1240)), ("page.png", ("png", 1240, 1754)),
                           ("big.jpg", ("jpg", 7000, 8571)), ("papers.pdf", None)):
            self.assertEqual(self.look(papers.load(PAPERS, name)), says, name)

    def test_one_thats_cut_anywhere_is_refused(self):
        for name in ("held.jpg", "page.png"):
            data = papers.load(PAPERS, name)
            for size in [*range(8, 700), *range(700, len(data) - 2, 997), len(data) - 13]:
                with self.assertRaises(ValueError, msg=f"{name} cut at {size}"):
                    self.look(data[:size])

    def test_only_its_own_part_of_the_file_counts(self):
        data = papers.load(PAPERS, "page.jpg")
        with self.assertRaises(ValueError):
            eyes.look(data, 0, len(data) // 2)
        self.assertEqual(eyes.look(b"..." + data, 3, 3 + len(data)), ("jpg", 1240, 1754))

    def test_too_many_pixels(self):
        self.assertEqual(self.look(papers.blank(6000, 10_000)), ("png", 6000, 10_000))
        for data in (papers.blank(6000, 10_001), papers.blank(40_000, 40_000, depth=1), jpeg(60_000, 60_000, 0xC0, 0x11), jpeg(4, 0, 0xC0, 0x11)):
            with self.assertRaises(ValueError):
                self.look(data)

    def test_one_that_has_to_be_held_whole_may_be_less(self):
        self.look(jpeg(7000, 8500, 0xC0, 0x11, 0x11, 0x11))   # one line after the other
        self.look(jpeg(7000, 8500, 0xC2, 0x22, 0x11, 0x11))   # 178 MB
        with self.assertRaises(ValueError):
            self.look(jpeg(7000, 8500, 0xC2, 0x11, 0x11, 0x11))   # 357 MB
        with self.assertRaises(ValueError):
            self.look(papers.blank(6000, 9000, laced=True, kind=6))
        with self.assertRaises(ValueError):   # nonsense for its parts is no way round it, and breaks nothing
            self.look(jpeg(7000, 8500, 0xC2, 0x00, 0xFF, 0xFF, 0xFF, 0xFF))


class Asking(unittest.TestCase):
    """What the phone's code is asked, and what comes of its answers."""

    def ask(self, answer, name="a.pdf", data=b"%PDF", page=0, width=800):
        asked = []

        def draw(start, file, pdf, page, width):
            asked.append((ctypes.string_at(start, file.size), pdf, page, width))
            return answer(width)
        with tempfile.TemporaryFile() as f, mock.patch.object(eyes, "_android_page", draw):
            f.write(b"xyz" + data)
            f.flush()
            file = types.SimpleNamespace(fd=f.fileno(), at=3, size=len(data), name=name)
            return eyes.picture_of(file, page, width), asked

    def test_a_page(self):
        self.assertEqual(self.ask(lambda width: b"png", page=2, name="A.PDF"), (b"png", [(b"%PDF", True, 2, 800)]))
        png = papers.load(PAPERS, "page.png")
        self.assertEqual(self.ask(lambda width: b"png", "a.png", png, width=90_000), (b"png", [(png, False, 0, eyes.SIDE)]))

    def test_one_thats_too_large_is_made_smaller(self):
        png, asked = self.ask(lambda width: bytes(width * 20_000))
        self.assertLessEqual(len(png), eyes.MOST_PNG)
        self.assertEqual([a[3] for a in asked], [800, 533])
        with self.assertRaises(ValueError):
            self.ask(lambda width: bytes(eyes.MOST_PNG + 1))

    def test_no_decoder_gets_one_thats_refused(self):
        for page, width, name, data in ((-1, 800, "a.pdf", b"%PDF"), (0, 0, "a.pdf", b"%PDF"), (0, 800, "a.pdf", b""),
                                        (0, 800, "a.jpg", papers.load(PAPERS, "page.jpg")[:9000])):
            with self.assertRaises(ValueError):
                self.ask(lambda width: self.fail("it was asked"), name, data, page, width)

    def test_a_file_shorter_than_was_said(self):
        with tempfile.TemporaryFile() as f:
            f.write(b"%PDF")
            f.flush()
            with self.assertRaises(ValueError):
                eyes.picture_of(types.SimpleNamespace(fd=f.fileno(), at=0, size=5, name="a.pdf"), 0, 800)

    def test_words_are_looked_for_only_in_whole_pictures(self):
        png = papers.load(PAPERS, "page.png")
        with mock.patch.object(eyes, "_android_words", lambda *args: args):
            self.assertEqual(eyes.words(picture()), ("gray", b"\xff" * 12, 4, 3, 0))
            self.assertEqual(eyes.words(picture(kind="png", data=png, turn=90)), ("png", png, 1240, 1754, 90))
            for wrong in ({"turn": 45}, {"width": 5}, {"width": -4, "height": -3}, {"data": b""}, {"kind": "tif"}, {"kind": "jpg", "data": png},
                          {"kind": "png", "data": png[:-20]}, {"width": 0, "data": b""}):
                with self.assertRaises(ValueError, msg=wrong):
                    eyes.words(picture(**wrong))

    def test_what_its_errors_mean(self):
        freed = []
        self.assertEqual(eyes._given(3, ctypes.create_string_buffer(b"abcdef"), freed.append), b"abc")
        self.assertEqual(len(freed), 1)
        for error, kind in ((errno.EINVAL, ValueError), (errno.EIO, ValueError), (errno.ENOMEM, MemoryError)):
            with self.assertRaises(kind):
                eyes._given(-error, None, freed.append)
        self.assertEqual(len(freed), 1)


class Giving(unittest.TestCase):
    """What the engine gets, in a process of its own: a made-up engine whose server/ocr.py is `source`."""

    def run_it(self, source, code):
        with tempfile.TemporaryDirectory() as folder:
            os.mkdir(os.path.join(folder, "server"))
            for name, text in (("__init__", ""), ("ocr", source)):
                with open(os.path.join(folder, "server", f"{name}.py"), "w", encoding="utf-8") as f:
                    f.write(text)
            code = f"import sys; sys.path[:0] = [{HERE!r}, {folder!r}]\nfrom phone_host import eyes\n" \
                   f"sys.meta_path.insert(0, eyes.once_imported)\n{code}"
            done = subprocess.run([sys.executable, "-B", "-c", code], capture_output=True, text=True, timeout=60)
        self.assertEqual(done.stderr, "")
        return done.stdout.split()

    def test_an_engine_that_asks_for_both(self):
        self.assertEqual(self.run_it("picture_of = words = None", """if True:
            import server
            print("server.ocr" in sys.modules)
            from server import ocr
            print(ocr.picture_of is eyes.picture_of, ocr.words is eyes.words, eyes.once_imported in sys.meta_path)"""),
                         ["False", "True", "True", "False"])

    def test_an_engine_from_before(self):
        self.assertEqual(self.run_it("other = 1", "from server import ocr; print([n for n in vars(ocr) if n[0] != '_'])"), ["['other']"])

    def test_an_engine_without_that_part_fails_as_it_did(self):
        self.assertEqual(self.run_it("import nothing_like_it", """if True:
            try:
                import server.ocr
            except ImportError as e:
                print(e.name)"""), ["nothing_like_it"])


@unittest.skipUnless(os.path.exists(os.path.join(TESSERACT, "host", "libwords.so")), "bash scripts/build_tesseract.sh host makes it")
class Tesseract(unittest.TestCase):
    """cpp/words.c with the real Tesseract, for this computer."""

    def setUp(self):
        load, library = ctypes.CDLL, os.path.join(TESSERACT, "host", "libwords.so")
        self.enterContext(mock.patch.object(eyes.ctypes, "CDLL", lambda name: load(library if name == "libwords.so" else name)))
        self.english = papers.load(os.path.join(TESSERACT, "assets"), "eng.traineddata")
        self.addCleanup(eyes._tesseract.cache_clear)

    def words(self, grey, width, height, turn=0):
        return eyes._tesseracts(grey, width, height, turn, self.english)

    def test_the_page_however_it_lies(self):
        grey, wide, high = zlib.decompress(papers.load(PAPERS, "page.grey")), papers.WIDTH, papers.HEIGHT
        for turn in (0, 90, 180, 270):
            papers.has(self.words(grey, wide, high, turn), "Hemoglobin", "11.4")
            # A quarter back, against the clock: it takes a quarter more to stand upright
            grey, wide, high = b"".join(grey[x::wide] for x in reversed(range(wide))), high, wide

    def test_more_than_it_takes_is_made_smaller(self):
        grey = zlib.decompress(papers.load(PAPERS, "page.grey"))
        rows = (bytes(b for b in grey[y * 1240:(y + 1) * 1240] for _ in range(4)) for y in range(1754))
        papers.has(self.words(b"".join(row * 4 for row in rows), 4960, 7016), "Hemoglobin", "11.4")

    def test_what_has_no_words(self):
        for width, height in ((1, 1), (3, 3), (9, 2000), (40_000, 20)):
            self.assertEqual(self.words(b"\xff" * (width * height), width, height), "")

    def test_what_it_cant_take(self):
        with self.assertRaises(ValueError):
            self.words(b"\xff" * 40_000, 40_000, 1)   # nothing would be left of its one row
        with self.assertRaises(OSError), mock.patch.object(self, "english", b"not its data"):
            self.words(b"\xff" * 100, 10, 10)


if __name__ == "__main__":
    unittest.main()
