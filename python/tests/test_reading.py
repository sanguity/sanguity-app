"""A person's files read for the engine through the app's own host (phone_host/reading.py): main.py in a process of its own, as
on a phone (phone.py), with the engine of engine.txt. On a phone: integration_test/add_test.dart. Fictional files only."""
import os, re, sys, tempfile, time, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402

SERVER = os.path.join(HERE, "engine", "server")


def engine_has(file, words=""):
    try:
        with open(os.path.join(SERVER, file), encoding="utf-8") as f:
            return words in f.read()
    except FileNotFoundError:
        return False


QUEST = os.path.join(os.path.dirname(HERE), "build", "samples", "Quest.pdf")
KEY = b"k" * 32   # nobody's
LABS = b"Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n"
MORE = b"Date,Test,Result,Unit,Range\n2026-04-14,Platelets,210,10*3/uL,150 - 400\n"
# Run before main.py: says when the engine has a reader start and when it's over, and when the app itself reads a file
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


@unittest.skipUnless(engine_has("reader.py"), "the engine in engine.txt has no reader yet")
class Reading(unittest.TestCase):
    def phone(self, first=WATCHED):
        phone = Phone(self.enterContext(tempfile.TemporaryDirectory()), first)
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded")
        self.assertEqual(phone.open(KEY)[0], 200)
        return phone

    def profile(self, phone, name):
        status, said = phone.ask("POST", "/api/profiles", {"name": name})
        self.assertEqual(status, 200, said)
        return said["id"]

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

    @unittest.skipUnless(engine_has("phone_documents.py"), "the engine in engine.txt shows no documents yet")
    @unittest.skipUnless(os.path.exists(QUEST), "scripts/samples.py wasn't run")
    def test_a_page_asked_for_while_a_file_is_read(self):
        """It waits a moment for its turn, then says why there's no page, in the engine's words; the file goes on."""
        phone = self.phone(WATCHED.replace("        return does(*a)", """        while os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "wait")):
            time.sleep(0.05)
        return does(*a)""").replace("import sys, threading", "import os, sys, threading, time"))
        ada, ben = (self.profile(phone, name) for name in ("Ada Test", "Ben Test"))
        with open(QUEST, "rb") as f:
            job = phone.add(ada, {"Quest.pdf": f.read()})
        self.assertEqual(phone.save(job, phone.settled(job))["state"], "saved")
        documents = f"/api/profiles/{ada}/phone/documents"
        page = f"{documents}/{phone.ask('GET', documents)[1]['rows'][0]['id']}/pages"
        wait, before = os.path.join(phone.home, "wait"), len(self.said(phone))
        open(wait, "w").close()
        job = phone.add(ben, {"labs.csv": LABS})
        until = time.monotonic() + 30
        while not any(s.startswith("reads") for s in self.said(phone)[before:]):   # else the page could have the first turn
            self.assertLess(time.monotonic(), until, "the file isn't being read")
            time.sleep(0.05)
        status, said = phone.ask("GET", page)
        self.assertEqual((status, said), (409, {"detail": "A file is being read. Try again when it's done.", "busy": True}))
        os.remove(wait)
        self.assertEqual(phone.settled(job)["state"], "review")
        self.assertEqual(phone.ask("GET", page), (200, {"pages": 2}))

    def test_the_log_has_nothing_of_the_file(self):
        phone = self.phone("")
        phone.settled(phone.add(self.profile(phone, "Ada Test"), {"Adas own.csv": LABS, "odd.pdf": b"%PDF-1.4 Hemoglobin"}))
        phone.process.kill()
        phone.end()
        self.assertIsNone(re.search("hemoglobin|ada|own.csv|odd.pdf|/tmp", "".join(phone.out + phone.err), re.I))


if __name__ == "__main__":
    unittest.main()
