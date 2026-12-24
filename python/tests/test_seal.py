"""The reader's seal (android/app/src/main/cpp/seal.c), built for this computer and tried in a process of its own: what it refuses,
and that everything else goes on. The same tries as on a phone, and what the check there makes of them (scripts/reader_check/). And that
nothing is read without it."""
import json, os, platform, shutil, subprocess, sys, tempfile, unittest
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(HERE)
CHECK = os.path.join(ROOT, "scripts", "reader_check")
SOURCE = os.path.join(ROOT, "android", "app", "src", "main", "cpp", "seal.c")
sys.path.insert(0, HERE)

TRIES = """
import ctypes, json, os, signal, socket, sys, tempfile, threading
sys.path.insert(0, sys.argv[1])
import reader_hello
set_to = signal.signal
signal.signal = lambda *it: (set_to(*it), None)[1]   # as Python says it where Android's crash handler had the signal
kept = socket.socketpair()
wrong = []
said = reader_hello.sealed_doors(lambda: wrong.append(ctypes.CDLL(sys.argv[2]).reader_seal(0) if sys.argv[2:] else None))
kept[0].send(b"still")   # sendto, with no address
said["kept"] = kept[1].recv(10).decode()
with tempfile.TemporaryFile() as f:
    f.write(b"files")
    f.seek(0)
    said["files"] = f.read().decode()
said["wrong"] = wrong
if sys.argv[2:]:
    said["again"] = ctypes.CDLL(sys.argv[2]).reader_seal(1)   # as the check has it watched
print(json.dumps(said))
"""
CAN = sys.platform == "linux" and platform.machine() in ("x86_64", "aarch64") and bool(shutil.which("cc"))


def built(folder):
    """The seal as a library for this computer."""
    library = os.path.join(folder, "libseal.so")
    subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-shared", "-fPIC", "-o", library, SOURCE], check=True)
    return library


@unittest.skipUnless(CAN, "needs Linux and a compiler")
class Sealed(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        library = built(cls.enterClassContext(tempfile.TemporaryDirectory()))
        cls.said, cls.unsealed = cls.tried(library), cls.tried()

    @staticmethod
    def tried(*library):
        done = subprocess.run([sys.executable, "-c", TRIES, CHECK, *library], capture_output=True, text=True, timeout=60)
        assert done.returncode == 0, done.stderr
        return json.loads(done.stdout)

    def setUp(self):   # reader_check is made to run in the app
        self.enterContext(mock.patch.dict(os.environ, SANGUITY_APP_HOME="/not/there"))
        self.enterContext(mock.patch.object(sys, "path", [*sys.path, CHECK]))
        import reader_check, reader_hello
        self.sealed, self.unseen = reader_check.sealed, reader_hello.UNSEEN

    def test_every_door_is_shut_in_every_thread(self):
        self.assertEqual(self.said["wrong"], [0])
        self.assertEqual(self.said["after"], {what: "ENOSYS" if what in self.unseen else "EPERM" for what in self.said["before"]})
        for who in ("older", "newer"):   # a thread from before, and one from after
            self.assertEqual(self.said[who], {what: "EPERM" for what in self.said[who]})
        self.assertGreater(self.sealed(self.said), 20)

    def test_without_it_they_are_open(self):
        """Nor does the check on the phone take them for shut."""
        named = [what for what in self.said["older"]]   # the rest a computer may refuse too, as a container does
        for said in (self.said["before"], *(self.unsealed[when] for when in ("before", "after", "older", "newer"))):
            self.assertNotIn("EPERM", [said[what] for what in named], said)
        for said in (self.unsealed, *({**self.said, one: self.unsealed[one]} for one in ("after", "older", "newer")),
                     {**self.said, "before": self.said["after"]}, {**self.said, "threads": [1, 2]}):
            with self.assertRaises(AssertionError):
                self.sealed(said)

    def test_the_rest_goes_on(self):
        self.assertEqual((self.said["kept"], self.said["files"], self.said["again"]), ("still", "files", 0))


class NeverWithout(unittest.TestCase):
    """reader_start.main: sealed once the engine is there, and before the job or the file is touched."""

    def main(self, answer):
        import reader_start
        done = []
        library = mock.Mock(reader_seal=lambda watched: done.append("sealed") or answer)
        server = mock.Mock(reader=mock.Mock(serve=lambda *a, **k: done.append("read")))
        with (mock.patch.object(reader_start, "ready"), mock.patch.object(reader_start.ctypes, "CDLL", return_value=library),
              mock.patch.dict(sys.modules, {"server": server, "server.reader": server.reader}), mock.patch.object(sys, "meta_path", [*sys.meta_path])):
            try:
                reader_start.main(3, 4, 5)
            except OSError as e:
                done.append(e.errno)
        return done

    def test_sealed_and_then_read(self):
        self.assertEqual(self.main(0), ["sealed", "read"])

    def test_nothing_is_read_where_it_cant_be(self):
        self.assertEqual(self.main(-22), ["sealed", 22])


if __name__ == "__main__":
    unittest.main()
