"""A person's files read for the engine through the app's own host (phone_host/reading.py): main.py in a process of its own, as
on a phone (phone.py), with the engine of engine.txt. On a phone: integration_test/add_test.dart. Fictional files only."""
import contextlib, io, os, re, sys, tempfile, time, types, unittest, zipfile
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402
from phone_host import android_reader, reading   # noqa: E402

SERVER = os.path.join(HERE, "engine", "server")


def engine_has(file, words=""):
    try:
        with open(os.path.join(SERVER, file), encoding="utf-8") as f:
            return words in f.read()
    except FileNotFoundError:
        return False


def quest():
    """A lab's PDF, of two pages. Without it the tests that need it fail: none may pass by not being tried."""
    try:
        with open(os.path.join(os.path.dirname(HERE), "build", "samples", "Quest.pdf"), "rb") as f:
            return f.read()
    except FileNotFoundError:
        raise AssertionError("build/samples/Quest.pdf isn't there: run scripts/samples.py first") from None


KEY = b"k" * 32   # nobody's
LABS = b"Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n"
MORE = b"Date,Test,Result,Unit,Range\n2026-04-14,Platelets,210,10*3/uL,150 - 400\n"
# Run before main.py: says when the engine has a reader start and when it's over, and in which thread the engine's reader works
WATCHED = """
import sys, threading
from phone_host import reading
real = reading.reader_for_this_phone
def say(what):
    print("reader:", what, file=sys.stderr, flush=True)
def watched():
    import server.reader
    does, start = server.reader._serve, real()
    def serving(*a):
        say("reads in " + threading.current_thread().name)
        return does(*a)
    server.reader._serve = serving
    def starting(*files):
        pipe, stop = start(*files)
        say("starts")
        def stopping():
            stop()
            say("over")
        return pipe, stopping
    return starting
reading.reader_for_this_phone = watched
"""
# The same, and nothing is read for as long as there's a file "wait" in the app's folder
HELD = WATCHED.replace("import sys, threading", "import os, sys, threading, time").replace("        return does(*a)", """\
        while os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "wait")):
            time.sleep(0.05)
        return does(*a)""")


class Choosing(unittest.TestCase):
    """Which reader a phone gets: outside Android's wall only where there's no wall to be had, or no phone."""

    def chosen(self, platform, environ=(), **more):
        engine = types.ModuleType("server.reader")
        engine.in_thread = "a thread"
        with mock.patch.dict(sys.modules, {"server": types.ModuleType("server"), "server.reader": engine}), \
                mock.patch.object(reading, "sys", types.SimpleNamespace(platform=platform, **more)), \
                mock.patch.dict(os.environ, dict(environ)):
            return reading.reader_for_this_phone()

    def test_android_by_whatever_name_gets_the_wall(self):
        for name, environ, more in (("android", {}, {}), ("linux", {}, {"getandroidapilevel": lambda: 35}),
                                    ("linux", {"ANDROID_ROOT": "/system"}, {}), ("ios", {"ANDROID_ROOT": "/system"}, {})):
            self.assertIs(self.chosen(name, environ, **more), android_reader.start, (name, environ, more))

    def test_an_iphone_and_the_computers_of_the_tests_get_a_thread(self):
        for name in ("ios", "linux", "darwin"):
            self.assertEqual(self.chosen(name), "a thread", name)

    def test_any_other_system_gets_a_refusal(self):
        for name in ("win32", "linux-android", "Android", ""):
            with self.assertRaises(OSError):   # what the engine takes for a reader that can't start
                self.chosen(name)(3, 4)


class Reading(unittest.TestCase):
    def phone(self, first=WATCHED, home=None):
        phone = Phone(home or self.enterContext(tempfile.TemporaryDirectory()), first)
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded")
        self.assertEqual(phone.open(KEY)[0], 200)
        return phone

    def profile(self, phone, name):
        status, said = phone.ask("POST", "/api/profiles", {"name": name})
        self.assertEqual(status, 200, said)
        return said["id"]

    def being_read(self, phone, since=0):
        """Waits until the engine's reader is at a file."""
        until = time.monotonic() + 30
        while not any(s.startswith("reads") for s in self.said(phone)[since:]):
            self.assertLess(time.monotonic(), until, "the file isn't being read")
            time.sleep(0.05)

    def said(self, phone):
        return [line.split(": ", 1)[1].strip() for line in list(phone.err) if line.startswith("reader: ")]

    def test_a_file_is_read_reviewed_and_added(self):
        phone = self.phone()
        job = phone.add(self.profile(phone, "Ada Test"), {"labs.csv": LABS})
        review = phone.settled(job)
        self.assertEqual(review["state"], "review", review)
        self.assertEqual([g["name"] for g in review["groups"]], ["Lab results"])
        self.assertEqual(phone.save(job, review)["state"], "saved")
        self.assertEqual(set(self.said(phone)), {"starts", "reads in sanguity-reader", "over"})

    def test_with_no_reader_nothing_is_read_and_it_says_so(self):
        """As on an Android phone whose walled-off process can't start: here there's no such library."""
        phone = self.phone(WATCHED.replace("real = reading.reader_for_this_phone", "import types\nreading.sys = types.SimpleNamespace(platform='android')\nreal = reading.reader_for_this_phone"))
        review = phone.settled(phone.add(self.profile(phone, "Ada Test"), {"labs.csv": LABS}))
        self.assertEqual((review["state"], review["said"]),
                         ("failed", "Sanguity couldn't open its file reader on this phone, so nothing was read. Nothing was saved."))
        self.assertEqual(self.said(phone), [])   # above, the same watch hears a reading

    def test_two_peoples_files_are_read_one_after_the_other(self):
        """Android 9 has room for one reader's process: the second file waits its turn, and isn't refused."""
        phone = self.phone()
        pids = [self.profile(phone, name) for name in ("Ada Test", "Ben Test")]
        jobs = [phone.add(pid, {"labs.csv": raw}) for pid, raw in zip(pids, (LABS, MORE))]
        reviews = [phone.settled(job) for job in jobs]
        self.assertEqual([r["state"] for r in reviews], ["review"] * 2, reviews)
        self.assertEqual([r["groups"][0]["rows"][0]["what"] for r in reviews], ["Hemoglobin", "Platelet Count"])
        said = [s for s in self.said(phone) if s in ("starts", "over")]
        self.assertGreaterEqual(len(said), 4)
        self.assertEqual(said, ["starts", "over"] * (len(said) // 2))

    def test_a_page_asked_for_while_a_file_is_read(self):
        """It waits a moment for its turn, then says why there's no page, in the engine's words; the file goes on."""
        if not engine_has("phone_documents.py"):   # goes once engine.txt names one that has them
            print("\n!!! NOT TRIED: a page asked for while a file is read. The engine in engine.txt shows no documents yet !!!",
                  file=sys.stderr, flush=True)
            self.skipTest("the engine in engine.txt shows no documents yet")
        phone = self.phone(HELD)
        ada, ben = (self.profile(phone, name) for name in ("Ada Test", "Ben Test"))
        job = phone.add(ada, {"Quest.pdf": quest()})
        self.assertEqual(phone.save(job, phone.settled(job))["state"], "saved")
        documents = f"/api/profiles/{ada}/phone/documents"
        page = f"{documents}/{phone.ask('GET', documents)[1]['rows'][0]['id']}/pages"
        wait, before = os.path.join(phone.home, "wait"), len(self.said(phone))
        open(wait, "w").close()
        job = phone.add(ben, {"labs.csv": LABS})
        self.being_read(phone, before)   # else the page could have the first turn
        # (a page itself: how many there are may be known already, from reading its words)
        status, said = phone.ask("GET", f"{page}/1?width=400")
        self.assertEqual((status, said), (409, {"detail": "A file is being read. Try again when it's done.", "busy": True}))
        os.remove(wait)
        self.assertEqual(phone.settled(job)["state"], "review")
        self.assertEqual(phone.ask("GET", page), (200, {"pages": 2}))

    def left_plain(self, phone, raw):
        """The files in the app's folder that begin as the person's does."""
        found = []
        for top, _, names in os.walk(phone.home):
            for name in names:
                # (SQLite's own come and go as the engine reads words: one that went isn't left)
                with contextlib.suppress(FileNotFoundError), open(os.path.join(top, name), "rb") as f:
                    if raw[:64] in f.read():
                        found.append(os.path.relpath(os.path.join(top, name), phone.home))
        return found

    def ended_while_reading(self, name, raw):
        """The app ended by the phone while its reader is at a file, then opened again: (the app, the profile, its jobs)."""
        phone = self.phone(HELD)
        pid = self.profile(phone, "Ada Test")
        wait = os.path.join(phone.home, "wait")
        open(wait, "w").close()
        phone.leave(raw)
        self.assertEqual(self.left_plain(phone, raw), [os.path.join("sanguity", "tmp", "adding", "0")])   # so it can be found
        phone.send("POST", f"/api/profiles/{pid}/phone/add", {"names": [name]})
        self.being_read(phone)
        phone.kill()
        os.remove(wait)
        self.assertEqual(self.left_plain(phone, raw), [])
        phone = self.phone(HELD, phone.home)
        self.assertEqual(self.left_plain(phone, raw), [])
        self.assertEqual(os.listdir(os.path.join(phone.home, "sanguity", "tmp")), [])
        return phone, pid, phone.ask("GET", f"/api/profiles/{pid}/jobs")[1]

    def added_again(self, phone, pid, name, raw):
        job = phone.add(pid, {name: raw})
        review = phone.settled(job)
        self.assertEqual(review["state"], "review", review)
        self.assertEqual(phone.save(job, review)["state"], "saved")

    def test_the_app_ended_while_a_pdf_is_read(self):
        """Its import had begun: it says that it was cut short."""
        phone, pid, jobs = self.ended_while_reading("Quest.pdf", quest())
        self.assertEqual(len(jobs), 1, jobs)
        review = phone.settled(f"/api/profiles/{pid}/jobs/{jobs[0]['id']}")
        self.assertEqual((review["state"], review["said"]),
                         ("failed", "This was stopped before it finished, and nothing was saved. Add the files again."))
        self.added_again(phone, pid, "Quest.pdf", quest())

    def test_the_app_ended_while_a_zip_is_unpacked(self):
        """It was still being taken in, so there's no import yet, and nothing of it is left."""
        with zipfile.ZipFile(zipped := io.BytesIO(), "w") as z:
            z.writestr("labs.csv", LABS)
        phone, pid, jobs = self.ended_while_reading("labs.zip", zipped.getvalue())
        self.assertEqual(jobs, [])
        self.added_again(phone, pid, "labs.zip", zipped.getvalue())

    def test_an_engine_without_a_reader_doesnt_open(self):
        """Not one that opens and reads no file, which no check would notice."""
        engine = os.path.join(HERE, "engine")
        phone = Phone(self.enterContext(tempfile.TemporaryDirectory()),
                      f"import sys; sys.path.insert(0, {engine!r}); from server import sandbox; del sandbox.reader")
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "failed")

    def test_the_log_has_nothing_of_the_file(self):
        phone = self.phone("")
        phone.settled(phone.add(self.profile(phone, "Ada Test"), {"Adas own.csv": LABS, "odd.pdf": b"%PDF-1.4 Hemoglobin"}))
        phone.process.kill()
        phone.end()
        self.assertIsNone(re.search("hemoglobin|ada|own.csv|odd.pdf|/tmp", "".join(phone.out + phone.err), re.I))


if __name__ == "__main__":
    unittest.main()
