"""The whole start with the app's Python as it's on a phone: compiled only (compiled.py). Some packages do other things where they can't
read their own source: anyio then imports all of itself at once. Fictional files only."""
import os, sys, tempfile, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from compiled import pack   # noqa: E402
from phone import Phone   # noqa: E402

KEY = b"k" * 32   # nobody's
LABS = b"Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n"


class Compiled(unittest.TestCase):
    def test_the_engine_opens_and_a_file_is_added(self):
        folder, home = (self.enterContext(tempfile.TemporaryDirectory()) for _ in range(2))
        parts = pack(folder)
        self.assertEqual([name for part in parts for _, _, names in os.walk(part) for name in names if name.endswith(".py")], [])
        phone = Phone(home, parts=parts)
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded", "".join(phone.err))
        self.assertEqual(phone.open(KEY)[0], 200)
        status, said = phone.ask("POST", "/api/profiles", {"name": "Ada Test"})
        self.assertEqual(status, 200, said)
        job = phone.add(said["id"], {"labs.csv": LABS})
        review = phone.settled(job)
        self.assertEqual(review["state"], "review", review)
        self.assertEqual(phone.save(job, review)["state"], "saved")
        self.assertEqual(phone.err, [])


if __name__ == "__main__":
    unittest.main()
