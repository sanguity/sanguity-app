"""The app ended at once, as a phone does, while an import is at its review, being saved or being undone, at one step of it after
the other: the next start has the records as they were or whole, and says how the import stands. With the app's own host in a
process of its own (phone.py). While a file is unpacked and read: test_reading.py. On a phone, and with a full one:
integration_test/moments.dart. Fictional files only."""
import os, signal, sys, tempfile, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402

KEY = b"k" * 32   # nobody's
LABS = b"Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n2026-04-14,Platelets,210,10*3/uL,150 - 400\n"
BENS = b"Date,Test,Result,Unit,Range\n2025-02-01,Ferritin,41,ng/mL,15 - 150\n"
STEPS = 8   # how many moments of a save and of an undo
# Run before main.py. While the app's folder has a file "steps", each statement that writes to the records is counted in it; with
# a number in "ends", the app ends just before that one
STEP = """
import os, signal, threading
from phone_host import reading
real, lock, at = reading.reader_for_this_phone, threading.Lock(), os.environ["SANGUITY_APP_HOME"]
def step(sql):
    words = sql.split(None, 1)
    if not words or words[0].upper() not in ("BEGIN", "INSERT", "UPDATE", "DELETE", "REPLACE", "COMMIT") or not os.path.exists(at + "/steps"):
        return
    with lock:
        with open(at + "/steps", "a") as f:
            f.write(".")
        if os.path.exists(at + "/ends"):
            with open(at + "/ends") as f:
                if os.path.getsize(at + "/steps") >= int(f.read()):
                    os.kill(os.getpid(), signal.SIGKILL)
def counted():
    from server import db
    connect = db.connect
    def connected():
        its = connect()
        its.set_trace_callback(step)
        return its
    db.connect = connected
    return real()
reading.reader_for_this_phone = counted
"""


class Moments(unittest.TestCase):
    def setUp(self):
        self.home = self.enterContext(tempfile.TemporaryDirectory())
        self.phone = self.opened()
        self.ada, self.ben = (self.phone.ask("POST", "/api/profiles", {"name": name})[1]["id"] for name in ("Ada Test", "Ben Test"))
        self.save(self.ben, BENS)
        self.bens = self.records(self.ben)
        self.none = self.records(self.ada)

    def opened(self):
        phone = Phone(self.home, STEP)
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded")
        self.assertEqual(phone.open(KEY)[0], 200)
        return phone

    def save(self, pid, raw):
        job = self.phone.add(pid, {"labs.csv": raw})
        self.assertEqual(self.phone.save(job, self.phone.settled(job))["state"], "saved")

    def records(self, pid):
        """What the screens show of them."""
        out = []
        for what in ("timeline", "labs", "documents"):
            status, said = self.phone.ask("GET", f"/api/profiles/{pid}/phone/{what}")
            self.assertEqual(status, 200, said)
            out.append(said)
        return out

    def imports(self):
        return self.phone.ask("GET", f"/api/profiles/{self.ada}/imports")[1]["imports"]

    def counted(self, do):
        """How many steps it takes."""
        steps = os.path.join(self.home, "steps")
        open(steps, "w").close()
        do()
        n = os.path.getsize(steps)
        os.remove(steps)
        self.assertGreaterEqual(n, STEPS)
        return n

    def ends_at(self, step, method, path, body=None):
        """Asks for it, and the app ends just before this step of it. Then it's opened again."""
        for name, text in (("ends", str(step)), ("steps", "")):
            with open(os.path.join(self.home, name), "w") as f:
                f.write(text)
        self.phone.send(method, path, body)
        self.assertEqual(self.phone.end(), -signal.SIGKILL)
        for name in ("ends", "steps"):
            os.remove(os.path.join(self.home, name))
        self.phone = self.opened()
        self.assertEqual(self.records(self.ben), self.bens, step)
        self.assertEqual(os.listdir(os.path.join(self.home, "sanguity", "tmp")), [], step)

    def undo(self):
        its, = (i for i in self.imports() if i["state"] != "undone")
        return f"/api/profiles/{self.ada}/imports/{its['id']}/undo"

    def waiting(self):
        """The file read again: its import at the review, and what that says."""
        job = self.phone.add(self.ada, {"labs.csv": LABS})
        return job, self.phone.settled(job)

    def test_at_the_review(self):
        """It waits, as it was, and can be added."""
        job, review = self.waiting()
        self.phone.kill()
        self.phone = self.opened()
        self.assertEqual(self.phone.settled(job), review)
        self.assertEqual(self.records(self.ada), self.none)
        self.assertEqual(self.phone.save(job, review)["state"], "saved")

    def test_while_it_is_saved(self):
        """Nothing of it is there, and it's at its review again, as if nobody had tapped."""
        job, review = self.waiting()
        total = self.counted(lambda: self.assertEqual(self.phone.save(job, review)["state"], "saved"))
        self.assertEqual(self.phone.ask("POST", self.undo())[0], 200)
        job, review = self.waiting()
        for step in steps(total):   # the last is the one that keeps it all
            self.ends_at(step, "POST", f"{job}/add", {"mark": review["mark"]})
            self.assertEqual((self.phone.settled(job), self.records(self.ada)), (review, self.none), step)
        self.assertEqual(self.phone.save(job, review)["state"], "saved")
        whole = self.records(self.ada)
        self.assertNotEqual(whole, self.none)
        self.phone.kill()
        self.phone = self.opened()
        self.assertEqual((self.phone.settled(job)["state"], self.records(self.ada)), ("saved", whole))

    def test_while_it_is_undone(self):
        """All of it is there, and can be undone."""
        self.save(self.ada, LABS)
        total = self.counted(lambda: self.assertEqual(self.phone.ask("POST", self.undo())[0], 200))
        self.save(self.ada, LABS)
        whole, undo = self.records(self.ada), self.undo()
        for step in steps(total):
            self.ends_at(step, "POST", undo)
            if (now := self.records(self.ada)) != whole:   # what follows once it's all gone can be cut short too
                self.assertEqual(now, self.none, step)
                self.save(self.ada, LABS)
                whole, undo = self.records(self.ada), self.undo()
        self.assertEqual(self.phone.ask("POST", undo)[0], 200)
        self.phone.kill()
        self.phone = self.opened()
        self.assertEqual(self.records(self.ada), self.none)


def steps(total):
    return sorted({1, 2, total - 1, total, *(1 + (total - 1) * i // (STEPS - 1) for i in range(STEPS))})


if __name__ == "__main__":
    unittest.main()
