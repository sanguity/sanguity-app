"""Android's reader as the engine asks for it (phone_host/android_reader.py), with a library made up here in the place of the
app's; and what the reader's process answers to a hello (reader_start.py). The rest needs a phone: scripts/test_android_reader.sh."""
import errno, importlib.util, json, os, re, socket, struct, subprocess, sys, tempfile, unittest, zipfile
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)

from phone_host import android_reader   # noqa: E402

sys.path.insert(0, os.path.join(os.path.dirname(HERE), "scripts"))
import pack_reader   # noqa: E402


class Library:
    """libreader.so: `says` is what reader_start answers."""

    def __init__(self, says):
        self.says, self.asked, self.stopped = says, [], []

    def reader_start(self, job_fd, files_fd):
        self.asked.append((job_fd, files_fd))
        return self.says

    def reader_stop(self, pipe):
        os.fstat(pipe)   # its number is how the reader is known: it must still be open
        self.stopped.append(pipe)


def is_open(fd):
    try:
        os.fstat(fd)
        return True
    except OSError:
        return False


class Starting(unittest.TestCase):
    def start(self, says):
        self.library = Library(says)
        with mock.patch.object(android_reader, "_library", lambda: self.library):
            return android_reader.start(3, 4)

    def pipe(self):
        ends = os.pipe()
        for fd in ends:
            self.addCleanup(lambda fd=fd: is_open(fd) and os.close(fd))
        return ends

    def test_a_refusal_is_an_os_error(self):
        with self.assertRaises(OSError) as e:
            self.start(-errno.EMFILE)
        self.assertEqual(e.exception.errno, errno.EMFILE)
        self.assertEqual(self.library.asked, [(3, 4)])

    def test_the_answer_comes_through_the_pipe(self):
        reading, writing = self.pipe()
        pipe, stop = self.start(reading)
        os.write(writing, b"up")
        self.assertEqual(os.read(pipe, 10), b"up")
        os.close(pipe)
        stop()

    def test_it_can_be_stopped_twice(self):
        reading, _ = self.pipe()
        pipe, stop = self.start(reading)
        stop()
        stop()
        self.assertEqual(self.library.stopped, [reading])
        self.assertFalse(is_open(reading))
        self.assertTrue(is_open(pipe))   # the caller's own to close
        os.close(pipe)

    def test_a_pipe_that_cant_be_copied_is_a_reader_stopped(self):
        reading, _ = self.pipe()
        with mock.patch.object(android_reader.os, "dup", side_effect=OSError(errno.EMFILE, "")), self.assertRaises(OSError):
            self.start(reading)
        self.assertEqual(self.library.stopped, [reading])
        self.assertFalse(is_open(reading))

    def test_a_pipe_closed_first_doesnt_stop_another_reader(self):
        reading, _ = self.pipe()
        pipe, stop = self.start(reading)
        os.close(pipe)
        others = self.pipe()   # may get the number just closed, but never the reader's
        stop()
        self.assertEqual(self.library.stopped, [reading])
        self.assertTrue(all(map(is_open, others)))


class Packing(unittest.TestCase):
    """scripts/pack_reader.py, on made-up zips: what of the app's own Python the reader gets."""
    ZONE = "tzdata/zoneinfo/Europe/Paris"

    def setUp(self):
        self.folder = self.enterContext(tempfile.TemporaryDirectory())

    def pack(self, *site):
        """The files put, with these more in the packages' zip."""
        needed = {p: [] for p in ("app", "site", "lib")}
        for name in pack_reader.NEEDED:
            part, rest = name.split("/", 1)
            needed[part].append("engine/" + rest if part == "app" and rest.removesuffix(".pyc") not in pack_reader.APP else rest)
        paths = []
        for part, names in needed.items():
            paths.append(os.path.join(self.folder, part + ".zip"))
            with zipfile.ZipFile(paths[-1], "w") as z:
                for name in names + list(site if part == "site" else ()):
                    z.writestr(name, importlib.util.MAGIC_NUMBER if name.endswith(".pyc") else b"")
        return set(pack_reader.pack(os.path.join(self.folder, "out"), paths))

    def test_a_package_keeps_its_data(self):
        put = self.pack(self.ZONE, "tzdata/zones", "a/data.cfg")
        self.assertLessEqual({"site/" + self.ZONE, "site/tzdata/zones", "site/a/data.cfg"}, put)

    def test_what_nothing_reads_stays_out(self):
        put = self.pack("a/py.typed", "a/x.pyi", "a/x.h", "a/README.md", "a-1.dist-info/METADATA", "bin/a", "a/tests/x.pyc",
                        "a/__pycache__/x.pyc")
        self.assertEqual(put, set(pack_reader.NEEDED))

    def test_time_zones_without_the_zones_are_refused(self):
        with self.assertRaises(SystemExit):
            self.pack("tzdata/zones")


class Hello(unittest.TestCase):
    """reader_start.main in a process of its own, as on the phone."""

    def run_it(self, job, before="", **env):
        with tempfile.TemporaryFile() as f:
            f.write(job)
            f.flush()
            reading, writing = os.pipe()
            code = f"import sys; sys.path[:0] = [{HERE!r}, {HERE + '/engine'!r}]\n{before}\n" \
                   f"import reader_start; reader_start.main({f.fileno()}, {f.fileno()}, {writing})"
            done = subprocess.run([sys.executable, "-B", "-c", code], pass_fds=(f.fileno(), writing), capture_output=True, timeout=60,
                                  env=os.environ | env)
            os.close(writing)
        with open(reading, "rb") as f:
            raw = f.read()
        frames = []
        while raw:
            size, = struct.unpack("<Q", raw[:8])
            frames.append((raw[8:9], json.loads(raw[9:8 + size] or b"null")))
            raw = raw[8 + size:]
        return frames, done

    def test_hello(self):
        frames, _ = self.run_it(json.dumps({"hello": True, "imports": ["server.uploads"],
                                             "tries": {"open": [__file__, "/not/there"]}}).encode())
        self.assertEqual([kind for kind, _ in frames], [b"u", b"o"])
        said = frames[1][1]
        self.assertEqual(said["missing"], [])
        self.assertEqual(said["imported"], ["server.uploads"])
        self.assertIn("apple-health", said["formats"])
        self.assertEqual(said["tries"][f"open: {__file__}"], "yes")
        self.assertEqual(said["tries"]["open: /not/there"], "ENOENT")

    def test_what_the_wall_is_tried_with_gets_through_without_one(self):
        """Nothing is walled off here. So on a phone it's the wall that refuses these, not tries that can't work."""
        with tempfile.TemporaryDirectory() as folder, socket.create_server(("127.0.0.1", 0)) as net, \
                socket.socket(socket.AF_UNIX) as local:
            name = f"sanguity-reader-test-{os.getpid()}"
            local.bind("\0" + name)
            local.listen()
            tries = {"open": [__file__], "list": [folder], "write": [folder + "/made"], "network": [net.getsockname()],
                     "local": [name]}
            frames, _ = self.run_it(json.dumps({"hello": True, "tries": tries}).encode())
            self.assertEqual(os.listdir(folder), [])
        said = frames[1][1]["tries"]
        self.assertEqual(len(said), 6)   # with the person's files, which are open for writing here
        self.assertEqual(set(said.values()), {"yes"})

    def test_an_importer_that_cant_be_imported_is_named(self):
        frames, done = self.run_it(b'{"hello": true}', "sys.modules['cryptography'] = None")
        self.assertEqual(frames[1][1]["missing"], ["apple_health"])
        self.assertEqual((done.stdout, done.stderr), (b"", b""))   # the engine logs why, and nothing may be logged here

    def test_its_days_go_by_the_phones_zone(self):
        said = self.run_it(b'{"hello": true}', TZ="America/St_Johns")[0][1][1]
        self.assertEqual((said["tz"], said["ahead"]), ("America/St_Johns", [-3.5, -2.5]))

    def test_a_zone_nobody_knows_is_dropped_without_a_word(self):
        frames, done = self.run_it(b'{"hello": true}', TZ="Not/There")
        self.assertIsNone(frames[1][1]["tz"])
        self.assertEqual((done.stdout, done.stderr), (b"", b""))

    def test_a_job_is_the_engines_to_do(self):
        engine = "import types; sys.modules['server.reader'] = r = types.ModuleType('server.reader')\n" \
                 "import server; server.reader = r\n" \
                 "r.serve = lambda job, files, out, alone: __import__('os').write(out, b'\\2\\0\\0\\0\\0\\0\\0\\0o1' if alone else b'')"
        self.assertEqual(self.run_it(b'{"a": 1}', engine)[0], [(b"o", 1)])

    def test_without_the_engines_reader_nothing_is_read(self):
        self.assertEqual(self.run_it(b'{"a": 1}', "sys.modules['server.reader'] = None")[0], [])


class Kept(unittest.TestCase):
    """A release leaves out, or renames, what no Kotlin asks for (proguard-rules.pro)."""

    def test_all_that_the_c_code_looks_up_keeps_its_name(self):
        app = os.path.join(os.path.dirname(HERE), "android", "app")
        with open(os.path.join(app, "src", "main", "cpp", "reader.c"), encoding="utf-8") as c, \
                open(os.path.join(app, "proguard-rules.pro"), encoding="utf-8") as rules:
            sought = re.findall(r'GetStaticMethodID\(env, found, "(\w+)", "\((.*?)\)(.+?)"\)', c.read())
            kept = re.findall(r"static (\S+) (\w+)\((.*?)\);", rules.read())
        short = {"int": "I", "void": "V", "byte": "B"}

        def written(kind):
            name = kind.removesuffix("[]")
            return "[" * (name != kind) + short.get(name, f"L{name.replace('.', '/')};")
        self.assertEqual(sorted(sought), sorted((name, "".join(map(written, filter(None, takes.split(", ")))), written(gives))
                                                for gives, name, takes in kept))
        self.assertGreater(len(sought), 5)


if __name__ == "__main__":
    unittest.main()
