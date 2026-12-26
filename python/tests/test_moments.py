"""The app ended at once, as a phone does, while an import is at its review, being saved or being undone, at one step of it after
the other: the next start has the records as they were or whole, and says how the import stands. With the app's own host in a
process of its own (phone.py). While a file is unpacked and read: test_reading.py. On a phone, and with a full one:
integration_test/moments.dart. Fictional files only."""
import datetime, json, os, signal, sys, tempfile, unittest
from urllib.parse import quote

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402

KEY = b"k" * 32   # nobody's
# Results day after day, more than a list shows at once, and two medications
FILES = {"summary.json": json.dumps({"resourceType": "Bundle", "type": "collection", "entry": [{"resource": r} for r in [
    *({"resourceType": "Observation", "id": f"result-{n}", "status": "final", "category": [{"coding": [{"code": "laboratory"}]}],
       "code": {"text": test}, "effectiveDateTime": str(datetime.date(2026, 1, 1) + datetime.timedelta(n)),
       "valueQuantity": {"value": 10 + n / 10, "unit": "g/dL"}} for n in range(110) for test in ("Hemoglobin", "Ferritin")),
    *({"resourceType": "MedicationRequest", "id": f"order-{n}", "status": status, "intent": "order", "authoredOn": "2026-03-14",
       "medicationCodeableConcept": {"text": name}, "dosageInstruction": [{"text": "Take 1 tablet daily"}]}
      for n, (name, status) in enumerate([("Fictionamide 10 mg tablet", "active"), ("Quorvane 5 mg tablet", "stopped")]))]]}).encode()}
BENS = b"Date,Test,Result,Unit,Range\n2025-02-01,Ferritin,41,ng/mL,15 - 150\n"
STEPS = 8   # how many moments of a save and of an undo
# Run before main.py. While the app's folder has a file "steps", each statement that writes to the records is counted in it; with
# a number in "ends", the app ends just before that one
STEP = """
import os, signal, threading
from phone_host import reading
real, lock, at = reading.reader_for_this_phone, threading.Lock(), os.environ["SANGUITY_APP_HOME"]
mine = threading.local()   # a transaction that only reads isn't counted: how many there are goes by how often it's asked how things stand
def step(sql):
    word, writes = sql.split(None, 1)[:1], sql.upper().startswith("BEGIN IMMEDIATE")
    if writes or word == ["BEGIN"]:
        mine.writes = writes
    if word == ["COMMIT"]:
        writes = getattr(mine, "writes", False)
    if not writes and word not in (["INSERT"], ["UPDATE"], ["DELETE"], ["REPLACE"]):
        return
    if not os.path.exists(at + "/steps"):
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
        self.save(self.ben, {"labs.csv": BENS})
        self.bens = self.records(self.ben)
        self.none = self.records(self.ada)

    def opened(self):
        phone = Phone(self.home, STEP)
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded")
        self.assertEqual(phone.open(KEY)[0], 200)
        return phone

    def save(self, pid, files):
        job = self.phone.add(pid, files)
        self.assertEqual(self.phone.save(job, self.phone.settled(job))["state"], "saved")

    def records(self, pid):
        """What the screens show of them, each list to its end."""
        out = []
        for what, more in (("timeline", {"next": "after"}), ("labs", {"next": "after"}), ("documents", {"next": "after"}),
                           ("medications", {"now_next": "now", "ended_next": "ended"})):
            path = f"/api/profiles/{pid}/phone/{what}"
            first = self.asked(path)
            out.append(first)
            for its, asks in more.items():
                at = first[its]
                while at is not None:
                    out.append(self.asked(f"{path}?{asks}={quote(str(at))}"))
                    self.assertNotEqual(out[-1][its], at)
                    at = out[-1][its]
        return out

    def asked(self, path):
        status, said = self.phone.ask("GET", path)
        self.assertEqual(status, 200, said)
        return said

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
        job = self.phone.add(self.ada, FILES)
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
        for name in ("Hemoglobin", "Ferritin", "Fictionamide", "Quorvane"):
            self.assertIn(name, json.dumps(whole))
        self.assertGreater(len(whole), len(self.none))   # (more than one page of something)
        self.phone.kill()
        self.phone = self.opened()
        self.assertEqual((self.phone.settled(job)["state"], self.records(self.ada)), ("saved", whole))

    def test_while_it_is_undone(self):
        """All of it is there, and can be undone."""
        self.save(self.ada, FILES)
        total = self.counted(lambda: self.assertEqual(self.phone.ask("POST", self.undo())[0], 200))
        self.save(self.ada, FILES)
        whole, undo = self.records(self.ada), self.undo()
        for step in steps(total):
            its = int(undo.split("/")[-2])
            self.ends_at(step, "POST", undo)
            now = self.records(self.ada)
            # The list of imports says the same as the records do
            self.assertEqual([i["state"] == "undone" for i in self.imports() if i["id"] == its], [now != whole], step)
            if now != whole:   # what follows once it's all gone can be cut short too
                self.assertEqual(now, self.none, step)
                self.save(self.ada, FILES)
                whole, undo = self.records(self.ada), self.undo()
        self.assertEqual(self.phone.ask("POST", undo)[0], 200)
        self.phone.kill()
        self.phone = self.opened()
        self.assertEqual(self.records(self.ada), self.none)


def steps(total):
    return sorted({1, 2, total - 1, total, *(1 + (total - 1) * i // (STEPS - 1) for i in range(STEPS))})


if __name__ == "__main__":
    unittest.main()
