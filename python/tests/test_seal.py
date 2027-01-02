"""The reader's seal (android/app/src/main/cpp/seal.c), built for this computer and tried in a process of its own: what it refuses,
and that everything else goes on. The same tries as on a phone, and what the check there makes of them (scripts/reader_check/). And that
nothing is read without it; and that the engine reads whole files with it. GitHub runs this on an arm64 computer too, whose filter is
the one most phones have."""
import json, os, platform, shutil, subprocess, sys, tempfile, unittest
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(HERE)
CHECK = os.path.join(ROOT, "scripts", "reader_check")
SOURCE = os.path.join(ROOT, "android", "app", "src", "main", "cpp", "seal.c")
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402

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


def instead(library):
    """Python that has a process take this library for the app's, or, without one, a seal that does nothing."""
    seal = f"its({library!r})" if library else "types.SimpleNamespace(reader_seal=lambda watched: 0)"
    return f"import ctypes, types; its = ctypes.CDLL; ctypes.CDLL = lambda name, *more, **how: " \
           f"{seal} if name == 'libreader.so' else its(name, *more, **how)"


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


def words(review):
    """A review without what's made up anew each time: its mark, and what stands for each answer to a question, for which its place
    does (integration_test/adds.dart does the same)."""
    said = json.loads(json.dumps(review))
    del said["mark"]
    for asked in said["asks"]:
        places = {option["value"]: f"option {place}" for place, option in enumerate(asked["options"])}
        for option in asked["options"]:
            option["value"] = places[option["value"]]
        picked = asked["picked"]
        asked["picked"] = [places.get(one, one) for one in picked] if isinstance(picked, list) else places.get(picked, picked)
    return said


@unittest.skipUnless(CAN, "needs Linux and a compiler")
class Reads(unittest.TestCase):
    """The samples, added as on a phone, but read by sealed processes. Each review has to be the one scripts/samples.py was given, whose
    reader isn't one."""
    # Run before main.py: the engine's reader is a process that starts as Android's does (reader_start.py)
    READER = """
import ctypes, os, signal, sys
from phone_host import reading
spawn = ctypes.CDLL(None).posix_spawn   # asked for before main.py, as Python starts nothing after it
def texts(all):
    return (ctypes.c_char_p * (len(all) + 1))(*all)
def start(job, files):
    mine, its = os.pipe()
    handed = [os.open(f"/proc/self/fd/{{fd}}", os.O_RDONLY) for fd in (job, files)] + [its]
    code = {code!r} + f"import reader_start; reader_start.main({{', '.join(map(str, handed))}})"
    for fd in handed:
        os.set_inheritable(fd, True)
    reader = ctypes.c_int()
    error = spawn(ctypes.byref(reader), os.fsencode(sys.executable), None, None, texts([os.fsencode(sys.executable), b"-B", b"-c", code.encode()]),
                  texts([name + b"=" + value for name, value in os.environb.items()]))
    for fd in handed:
        os.close(fd)
    if error:
        raise OSError(error, "no reader")
    there = [reader.value]
    def stop():   # also twice
        while there:
            os.kill(there[0], signal.SIGKILL)
            os.waitpid(there.pop(), 0)
    print("a sealed reader", file=sys.stderr, flush=True)
    return mine, stop
reading.reader_for_this_phone = lambda: start
"""

    def test_the_samples_as_without_it(self):
        samples = os.path.join(ROOT, "build", "samples")
        try:
            with open(os.path.join(samples, "expected.json"), encoding="utf-8") as f:
                expected = json.load(f)
        except FileNotFoundError:
            self.fail("build/samples/ isn't there: run scripts/samples.py first")
        library, home = (self.enterContext(tempfile.TemporaryDirectory()) for _ in range(2))
        code = f"import sys; sys.path[:0] = [{HERE!r}, {HERE + '/engine'!r}]\n{instead(built(library))}\n"
        phone = Phone(home, self.READER.format(code=code), zone="America/St_Johns")   # as scripts/samples.py
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded", "".join(phone.err))
        self.assertEqual(phone.open(b"k" * 32)[0], 200)
        self.assertGreater(len(expected), 4)
        for name, said in expected.items():
            with self.subTest(name), open(os.path.join(samples, name), "rb") as f:
                readers = phone.err.count("a sealed reader\n")
                job = phone.add(phone.person("Ada Test"), {name: f.read()})
                review = phone.settled(job, 600)
                self.assertEqual(words(review), words(said))
                self.assertGreater(phone.err.count("a sealed reader\n"), readers)
                self.assertEqual(phone.save(job, review)["state"], "saved")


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
