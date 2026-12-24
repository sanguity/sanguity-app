"""phone_host/eyes.py: what's looked at before any decoder has a file, and what's asked of the phone's own code, here a library
made up in its place. With `bash scripts/build_tesseract.sh host` the real Tesseract reads the page too. The decoders themselves
need a phone: scripts/reader_check/papers.py."""
import ctypes, errno, gc, itertools, os, struct, subprocess, sys, tempfile, threading, time, types, unittest, weakref, zlib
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


def jpeg(width, height, marker, *factors, first=None, before=b""):
    """The head of a JPEG and its end, with nothing between them. first: how many of its parts are in the first scan, if not all;
    before: what comes ahead of its size."""
    parts = b"".join(bytes([i, f, 0]) for i, f in enumerate(factors))
    first = len(factors) if first is None else first
    scan = bytes([first]) + b"".join(bytes([i, 0]) for i in range(first)) + b"\0\x3f\0"
    return (b"\xff\xd8" + before + segment(marker, struct.pack(">BHHB", 8, height, width, len(factors)) + parts) + segment(0xDA, scan)
            + b" pixels \xff\xd9")


def segment(marker, body):
    return b"\xff" + bytes([marker]) + struct.pack(">H", 2 + len(body)) + body


def small(ending):
    return papers.load(PAPERS, f"small.{ending}")


class Looking(unittest.TestCase):
    def look(self, data):
        return eyes.look(data, 0, len(data))

    def test_the_papers(self):
        for name, says in (("page.jpg", ("jpg", 1240, 1754)), ("held.jpg", ("jpg", 1754, 1240)), ("page.png", ("png", 1240, 1754)),
                           ("big.jpg", ("jpg", 7000, 8571)), ("papers.pdf", None)):
            looked = self.look(papers.load(PAPERS, name))
            self.assertEqual(looked and looked[:3], says, name)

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
        self.assertEqual(eyes.look(b"..." + data, 3, 3 + len(data)), ("jpg", 1240, 1754, 0))

    def test_too_many_pixels(self):
        self.assertEqual(self.look(papers.blank(6000, 10_000)), ("png", 6000, 10_000, 0))
        for data in (papers.blank(6000, 10_001), papers.blank(40_000, 40_000, depth=1), jpeg(60_000, 60_000, 0xC0, 0x11), jpeg(4, 0, 0xC0, 0x11),
                     papers.blank(65_536, 1), papers.blank(1, 65_536)):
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

    def test_a_jpeg_with_its_colours_apart_is_held_whole_too(self):
        with self.assertRaises(ValueError):
            self.look(jpeg(7000, 8500, 0xC0, 0x11, 0x11, 0x11, first=1))   # 357 MB
        self.assertGreater(self.look(jpeg(700, 850, 0xC0, 0x11, 0x11, 0x11, first=2)).held, 3 * 2 * 700 * 850)
        self.assertEqual(self.look(jpeg(700, 850, 0xC0, 0x11, 0x11, 0x11)).held, 0)

    def test_what_no_jpeg_has_ahead_of_its_pixels(self):
        other = segment(0xC0, struct.pack(">BHHB", 8, 100, 100, 1) + b"\0\x11\0")   # what a decoder would be told by one of the two
        self.look(jpeg(700, 850, 0xC0, 0x11, before=segment(0xE1, b"Exif") + segment(0xDB, b"") + b"\xff" + segment(0xFE, b"words")))
        for marker in (0x00, 0x01, 0x02, 0xBF, *range(0xD0, 0xD9), 0xDC, 0xDE, 0xDF, 0xC3, 0xC5, 0xC8, 0xCB, 0xF0, 0xFD):
            for before in (b"\xff" + bytes([marker]) + struct.pack(">H", 2 + len(other)) + other, b"\xff" + bytes([marker])):
                with self.assertRaises(ValueError, msg=hex(marker)):
                    self.look(jpeg(7000, 8568, 0xC2, 0x11, before=before))
        for wrong in (jpeg(700, 850, 0xC0, 0x11, before=other), jpeg(700, 850, 0xC0, 0x11, before=b"\xff\xe0\0\0"),
                      jpeg(700, 850, 0xC0, 0x11, first=0), jpeg(700, 850, 0xC0, 0x11, first=2), jpeg(700, 850, 0xC0)):
            with self.assertRaises(ValueError):
                self.look(wrong)

    def test_the_kinds_the_engine_takes_and_no_other(self):
        for ending in ("gif", "tif", "webp", "bmp"):
            self.assertEqual(self.look(small(ending)), (ending, 0, 0, 0))
        for what, data in papers.STRANGE:
            if data[:4] in (b"II*\0", b"MM\0*"):   # a camera's raw file in a TIFF's clothes
                with self.assertRaises(ValueError, msg=what):
                    self.look(data)
            else:
                self.assertIsNone(self.look(data), what)

    def test_an_iphone_holds_every_png_whole(self):
        with mock.patch.object(eyes, "IPHONE", True):
            self.assertEqual(self.look(papers.blank(4960, 7016, kind=6)).held, 4960 * 7016 * 4)   # A4 at 600 to an inch
            with self.assertRaises(ValueError):
                self.look(papers.blank(6000, 10_000, kind=6))


class Asking(unittest.TestCase):
    """What the phone's code is asked, and what comes of its answers."""

    def ask(self, answer, name="a.pdf", data=b"%PDF", page=0, width=800):
        asked = []

        def draw(start, file, looked, page, width):
            asked.append((ctypes.string_at(start, file.size), looked[:3], page, width))
            return answer(width)
        with tempfile.TemporaryFile() as f, mock.patch.object(eyes, "_android_page", draw):
            f.write(b"xyz" + data)
            f.flush()
            file = types.SimpleNamespace(fd=f.fileno(), at=3, size=len(data), name=name)
            return eyes.picture_of(file, page, width), asked

    def test_a_page(self):
        self.assertEqual(self.ask(lambda width: b"png", page=2, name="A.PDF"), (b"png", [(b"%PDF", ("pdf", 0, 0), 2, 800)]))
        png = papers.load(PAPERS, "page.png")
        self.assertEqual(self.ask(lambda width: b"png", "a.png", png, width=90_000), (b"png", [(png, ("png", 1240, 1754), 0, eyes.SIDE)]))

    def test_one_thats_too_large_is_made_smaller(self):
        png, asked = self.ask(lambda width: bytes(width * 20_000))
        self.assertLessEqual(len(png), eyes.MOST_PNG)
        self.assertEqual([a[3] for a in asked], [800, 533])
        with self.assertRaises(ValueError):
            self.ask(lambda width: bytes(eyes.MOST_PNG + 1))

    def test_no_decoder_gets_one_thats_refused(self):
        for page, width, name, data in ((-1, 800, "a.pdf", b"%PDF"), (0, 0, "a.pdf", b"%PDF"), (0, 800, "a.pdf", b""),
                                        (0, 800, "a.jpg", papers.load(PAPERS, "page.jpg")[:9000]),
                                        *((0, 800, "a.tif", data) for _, data in papers.STRANGE)):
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
            self.assertEqual(eyes.words(picture()), (("gray", 4, 3, 0), b"\xff" * 12, 0))
            self.assertEqual(eyes.words(picture(kind="png", data=png, turn=90)), (("png", 1240, 1754, 0), png, 90))
            self.assertEqual(eyes.words(picture(kind="jpg", data=papers.load(PAPERS, "page.jpg"), width=9, height=9))[0], ("jpg", 1240, 1754, 0))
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


class Ended(BaseException):
    """As the engine's, which it raises in a reader's thread to stop it (server/reader.py)."""


class OnAnIphone(unittest.TestCase):
    """One call at a time, however its waiting thread is stopped, and only with room for it."""

    def setUp(self):
        self.enterContext(mock.patch.object(eyes, "IPHONE", True))
        self.free, self.calls, self.stopped, self.go_on = 0, [], [], threading.Event()
        self.addCleanup(self.go_on.set)
        phone = types.SimpleNamespace(eyes_page=self.page, eyes_words=self.read, eyes_stop=self.stopped.append, eyes_free=lambda out: None)
        self.enterContext(mock.patch.object(eyes, "_eyes", lambda: phone))
        self.enterContext(mock.patch.object(eyes, "_free", lambda: self.free))

    def page(self, start, size, kind, page, width, wide, high, room, out):
        self.calls.append((kind, page, wide, high, room))
        return 0

    def read(self, data, size, kind, width, height, turn, number, out):
        self.calls.append(number)
        self.go_on.wait(20)
        return 0

    def draw(self, name, data, page=0, width=800):
        with tempfile.TemporaryFile() as f:
            f.write(data)
            f.flush()
            return eyes.picture_of(types.SimpleNamespace(fd=f.fileno(), at=0, size=len(data), name=name), page, width)

    def reading(self):
        """A thread that reads words, which is stopped as the engine does it, and what became of it."""
        ended = []

        def work():
            try:
                eyes.words(picture())
                ended.append("read")
            except Ended:
                ended.append("stopped")
        thread = threading.Thread(target=work, daemon=True)
        thread.start()
        return thread, ended

    def until(self, what):
        end = time.monotonic() + 10
        while not what():
            self.assertLess(time.monotonic(), end)
            time.sleep(0.01)

    def stop(self, thread):
        ctypes.pythonapi.PyThreadState_SetAsyncExc(ctypes.c_ulong(thread.ident), ctypes.py_object(Ended))
        thread.join(2)
        self.assertFalse(thread.is_alive())

    def test_the_next_call_waits_until_the_first_has_returned(self):
        first, how = self.reading()
        self.until(lambda: self.calls)
        self.stop(first)
        self.assertEqual((how, self.stopped), (["stopped"], self.calls))   # the phone is told which one
        second, seconds = self.reading()   # its turn doesn't come: the first goes on
        third, _ = self.reading()
        time.sleep(0.3)
        self.assertEqual(len(self.calls), 1)
        self.stop(third)
        self.go_on.set()
        second.join(10)
        self.assertEqual((seconds, len(self.calls)), (["read"], 2))
        time.sleep(0.3)
        self.assertEqual(len(self.calls), 2)   # one that was given up while it waited is never begun
        self.assertFalse(eyes._alone.locked())
        self.assertEqual(self.stopped, self.calls[:1])   # nor is the phone told of it

    def test_stopped_at_any_point_nothing_stays_locked(self):
        def stop_at(n):
            """Raises Ended at the nth step Python takes in this thread, of _one_by_one's or of anything it calls."""
            left = itertools.count(1)

            def step(frame, event, _):
                frame.f_trace_opcodes = True
                if event == "opcode" and next(left) == n:
                    raise Ended
                return step
            return step
        for n in itertools.count(1):
            before = sys.gettrace()
            sys.settrace(stop_at(n))
            try:
                came = eyes._one_by_one(lambda: "a page")
            except Ended:
                came = None
            finally:
                sys.settrace(before)
            if stuck := threading._active_limbo_lock.locked():   # Python's own, without which no thread starts any more
                threading._active_limbo_lock.release()
            self.assertFalse(stuck, f"stopped at step {n}")
            self.until(lambda: not eyes._alone.locked())
            if came:
                break
        self.assertGreater(n, 30)
        self.assertEqual(eyes._one_by_one(lambda: "the next"), "the next")

    def test_nothing_of_a_refused_file_stays(self):
        maps, really = [], eyes.mmap.mmap

        def mapped(*args, **how):
            maps.append(weakref.ref(it := really(*args, **how)))
            return it
        gc.disable()
        self.addCleanup(gc.enable)
        with mock.patch.object(eyes.mmap, "mmap", mapped), mock.patch.object(self, "page", None), self.assertRaises(ValueError):
            with mock.patch.object(eyes, "_eyes", lambda: types.SimpleNamespace(eyes_page=lambda *_: -errno.EINVAL, eyes_free=None)):
                self.draw("a.pdf", b"%PDF")
        self.assertEqual([m() for m in maps], [None])

        class Bytes:
            pass

        def refuses(held):
            self.go_on.wait(20)
            raise ValueError

        def given_up():
            held = Bytes()
            kept.append(weakref.ref(held))
            try:
                eyes._one_by_one(lambda: refuses(held))
            except Ended:
                pass
        kept = []
        thread = threading.Thread(target=given_up, daemon=True)
        thread.start()
        self.until(eyes._alone.locked)
        self.stop(thread)
        self.go_on.set()
        self.until(lambda: kept[0]() is None)   # nobody took what it came to

    def test_what_goes_wrong_is_told_and_the_next_one_works(self):
        with mock.patch.object(self, "calls", None), self.assertRaises(AttributeError):
            self.draw("a.pdf", b"%PDF")
        self.assertEqual(self.draw("a.pdf", b"%PDF"), b"")

    def test_what_its_told_of_a_file(self):
        self.draw("a.png", papers.load(PAPERS, "page.png"))
        self.draw("a.tif", small("tif"), page=1)
        self.assertEqual(self.calls, [(2, 0, 1240, 1754, eyes.MOST_HELD), (4, 1, 0, 0, eyes.MOST_HELD)])
        for ending in ("gif", "webp", "bmp"):   # one picture each, whatever else is in the file: only that was looked at
            with self.assertRaises(ValueError):
                self.draw("a", small(ending), page=1)

    def test_room(self):
        png = papers.load(PAPERS, "page.png")
        needs = 1240 * 1754 * 4 + len(png) + 8 * 800 * 1600
        self.free = needs + eyes.SPARE
        self.draw("a.png", png)
        self.free -= 1
        with self.assertRaises(MemoryError):
            self.draw("a.png", png)
        self.free = eyes.SPARE + 50_000_000   # of these the phone's own code knows the size: it's told how much there may be
        self.draw("a.gif", small("gif"))
        self.assertEqual(self.calls[-1][-1], 50_000_000 - len(small("gif")) - 8 * 800 * 1600)
        self.assertEqual(len(self.calls), 2)
        self.go_on.set()
        with self.assertRaises(MemoryError):
            self.free = eyes.SPARE
            eyes.words(picture())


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

    def test_a_page_past_its_time_gives_what_was_read_by_then(self):
        grey = zlib.decompress(papers.load(PAPERS, "page.grey"))
        rows = [grey[y * 1240:(y + 1) * 1240] for y in range(1754)]
        long, high = b"".join(rows[300:900] * 12), 600 * 12   # its table, over and over
        at = time.monotonic()
        with mock.patch.object(eyes, "SECONDS", 60):
            whole = self.words(long, 1240, high)
        took = time.monotonic() - at
        at = time.monotonic()
        with mock.patch.object(eyes, "SECONDS", took * 0.6):
            some = self.words(long, 1240, high)
        self.assertLess(time.monotonic() - at, took * 0.9)
        self.assertIn("Hemoglobin", some)
        self.assertLess(some.count("Hemoglobin"), whole.count("Hemoglobin"))

    def test_what_it_cant_take(self):
        with self.assertRaises(ValueError):
            self.words(b"\xff" * 40_000, 40_000, 1)   # nothing would be left of its one row
        with self.assertRaises(OSError), mock.patch.object(self, "english", b"not its data"):
            self.words(b"\xff" * 100, 10, 10)


if __name__ == "__main__":
    unittest.main()
