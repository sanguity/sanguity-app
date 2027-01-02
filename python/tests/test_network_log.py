"""What scripts/network_log.py finds in the logs of a simulated phone."""
import os, subprocess, sys, tempfile, unittest

SCRIPT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts", "network_log.py")
HEAD = "1766570000.123  4242  4260 E flet.python: "   # Android's; an iPhone's lines have another
KEPT, BEGINS, ENDS = "Python was kept from the network: socket.connect", "The network is tried on purpose", "The network was tried on purpose"


class NetworkLog(unittest.TestCase):
    def run_on(self, *logs, tried=False):
        """What it says of these logs, each a list of lines: nothing if they're right."""
        with tempfile.TemporaryDirectory() as folder:
            paths = [os.path.join(folder, str(n)) for n in range(len(logs))]
            for path, lines in zip(paths, logs):
                with open(path, "wb") as f:
                    f.write(b"\xff no text\n" + "".join(HEAD + line + "\n" for line in lines).encode())
            done = subprocess.run([sys.executable, "-I", SCRIPT, *["--tried"] * tried, *paths], capture_output=True, text=True)
            self.assertEqual(done.returncode, bool(done.stderr), done.stderr)
            return done.stderr

    def test_right_ones(self):
        self.assertEqual(self.run_on(["ready"]), "")
        self.assertEqual(self.run_on(["ready", BEGINS, KEPT, KEPT, ENDS, "ready"], ["ready"], tried=True), "")

    def test_the_app_asked_for_the_network(self):
        for logs in (["ready", KEPT],), ([KEPT, BEGINS, KEPT, ENDS],), ([BEGINS, KEPT, ENDS, KEPT],), ([BEGINS, KEPT, ENDS], [KEPT]):
            with self.subTest(logs=logs):
                self.assertIn("refused: socket.connect\n", self.run_on(*logs, tried=len(logs[0]) > 2))

    def test_a_name_that_c_was_asked_for(self):
        for kind in ("ctypes.dlsym", "ctypes.dlsym/handle"):
            self.assertIn(f"refused: {kind} objc_msgSend\n", self.run_on(["ready", f"Python was kept from the network: {kind} objc_msgSend"]))
        self.assertIn("refused: socket.connect\n", self.run_on([KEPT + " and more"]))   # no other kind has a name

    def test_a_part_that_never_ended(self):
        for lines in [BEGINS, KEPT], [KEPT, ENDS], [BEGINS, BEGINS, ENDS]:
            self.assertIn("don't fit", self.run_on(lines))

    def test_what_was_tried_isnt_there(self):
        for lines in ["ready"], [BEGINS, ENDS]:
            self.assertIn("shows nothing", self.run_on(lines, tried=True))

    def test_the_words_are_those_that_are_logged(self):
        root = os.path.dirname(os.path.dirname(SCRIPT))
        for path, words in (("python/main.py", KEPT.split("socket")[0]), ("integration_test/first_opening_test.dart", BEGINS), ("integration_test/first_opening_test.dart", ENDS)):
            with open(os.path.join(root, path), encoding="utf-8") as f:
                self.assertIn(words, f.read())


if __name__ == "__main__":
    unittest.main()
