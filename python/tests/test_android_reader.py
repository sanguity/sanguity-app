"""Android's reader as the engine asks for it (phone_host/android_reader.py), with a library made up here in the place of the
app's; and what the reader's process does (reader_start.py), with the check's own jobs before it
(scripts/reader_check/reader_hello.py). The rest needs a phone: scripts/test_android_reader.sh."""
import builtins, errno, importlib._bootstrap_external, importlib.util, io, json, os, re, socket, struct, subprocess, sys, tempfile, time, types, unittest, zipfile
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)

from phone_host import android_reader   # noqa: E402

sys.path.insert(0, os.path.join(HERE, "tests"))
from phone import Phone   # noqa: E402

sys.path.insert(0, os.path.join(os.path.dirname(HERE), "scripts"))
import pack_reader   # noqa: E402
import test_seal   # noqa: E402

CHECK = os.path.join(os.path.dirname(HERE), "scripts", "reader_check")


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


def pyc(source):
    return importlib._bootstrap_external._code_to_timestamp_pyc(compile(source, "a.py", "exec", dont_inherit=True))


class Packing(unittest.TestCase):
    """scripts/pack_reader.py, on made-up zips: what of the app's own Python the reader gets."""
    ZONE = "tzdata/zoneinfo/Europe/Paris"

    def setUp(self):
        self.folder = self.enterContext(tempfile.TemporaryDirectory())

    def pack(self, *site):
        """The files put, with these more in the packages' zip."""
        return set(pack_reader.pack(os.path.join(self.folder, "out"), self.zips(*site)))

    def zips(self, *site, start=None):
        """What serious_python makes. start: the Python that reader_start is compiled from, or None for the app's own."""
        needed = {p: [] for p in ("app", "site", "lib")}
        for name in pack_reader.NEEDED:
            part, rest = name.split("/", 1)
            needed[part].append("engine/" + rest if part == "app" and rest.removesuffix(".pyc") not in pack_reader.APP else rest)
        paths = []
        for part, names in needed.items():
            paths.append(os.path.join(self.folder, part + ".zip"))
            with zipfile.ZipFile(paths[-1], "w") as z:
                for name in names + list(site if part == "site" else ()):
                    data = importlib.util.MAGIC_NUMBER if name.endswith(".pyc") else b""
                    if part == "app" and name.removesuffix(".pyc") in pack_reader.APP:
                        with open(os.path.join(HERE, name.removesuffix("c")), "rb") as f:
                            source = f.read()
                        data = pyc(start if start is not None and name == "reader_start.pyc" else source)
                    z.writestr(name, data)
        return paths

    def package(self, **instead):
        """An app's package with the reader's Python as it was packed, but for what's instead: its path."""
        zips, out = self.zips(), os.path.join(self.folder, "out")
        put = pack_reader.pack(out, zips)
        with zipfile.ZipFile(path := os.path.join(self.folder, "app.apk"), "w") as z:
            for part, name in zip(zips, ("app", "sitepackages", "stdlib")):
                z.write(part, f"assets/{name}.zip")
            for name in put:
                if name not in instead:
                    z.write(os.path.join(out, "reader", name), f"assets/reader/{name}")
            for name, data in instead.items():
                z.writestr(f"assets/reader/{name}", data)
        return path

    def wrong(self, **instead):
        with mock.patch("sys.stdout", io.StringIO()):
            return pack_reader.check([self.package(**instead)])

    def test_the_package_as_it_was_packed_is_right(self):
        self.assertEqual(self.wrong(), [])

    def test_another_start_than_the_source_isnt_packed(self):
        with self.assertRaisesRegex(SystemExit, "reader_start"):
            pack_reader.pack(os.path.join(self.folder, "out"), self.zips(start=b"import os\n"))

    def test_another_start_in_the_package_is_found(self):
        wrong = self.wrong(**{"app/reader_start.pyc": pyc(b"import os\n")})
        self.assertEqual(len(wrong), 1, wrong)
        self.assertIn("app/reader_start.pyc", wrong[0])

    def test_the_checks_own_jobs_are_found_in_the_package(self):
        with open(os.path.join(CHECK, "reader_hello.py"), "rb") as f:
            hello = pyc(f.read())
        self.assertIn("the reader's check is in the app: assets/reader/app/reader_start.pyc", self.wrong(**{"app/reader_start.pyc": hello}))
        self.assertIn("the reader's check is in the app: assets/reader/app/reader_start_app.pyc",
                      self.wrong(**{"app/reader_start_app.pyc": pyc(b"")}))

    def test_an_engine_without_a_reader_isnt_packed(self):
        self.assertIn("app/server/reader.pyc", pack_reader.NEEDED)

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
    """The reader's start in a process of its own, as in the copy of the app the check is run on: sealed too, where that can be built."""

    @classmethod
    def setUpClass(cls):
        cls.SEAL = test_seal.instead(test_seal.built(cls.enterClassContext(tempfile.TemporaryDirectory())) if test_seal.CAN else None)

    def run_it(self, job, before="", person=b"", **env):
        with tempfile.TemporaryFile() as f, tempfile.TemporaryFile() as files:
            f.write(job)
            f.flush()
            files.write(person or job)
            files.flush()
            reading, writing = os.pipe()
            code = f"import sys; sys.path[:0] = [{HERE!r}, {HERE + '/engine'!r}]\n{self.SEAL}\n{before}\n" \
                   f"import reader_start; sys.modules['reader_start_app'] = reader_start\n" \
                   f"sys.path.append({CHECK!r}); import reader_hello; reader_hello.main({f.fileno()}, {files.fileno()}, {writing})"
            done = subprocess.run([sys.executable, "-B", "-c", code], pass_fds=(f.fileno(), files.fileno(), writing), capture_output=True, timeout=60,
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

    # In the place of Android's decoders and Tesseract, which are behind phone_host/eyes.py
    EYES = "from phone_host import eyes; eyes._android_words = lambda looked, data, turn: f'Words on a {looked.kind}, {looked.width} wide'"

    def test_the_engine_reads_the_words_in_a_picture_by_eyes(self):
        with open(os.path.join(os.path.dirname(HERE), "testdata", "page.jpg"), "rb") as f:
            page = f.read()
        job = {"target": "server.ocr:read_handed", "args": [{"\0f": [0, len(page), "document.jpg"]}, "jpg"], "settings": {}, "clock": 0}
        frames, done = self.run_it(json.dumps(job).encode(), self.EYES, person=page)
        self.assertEqual((done.stdout, done.stderr), (b"", b""))
        self.assertEqual([kind for kind, _ in frames], [b"u", b"m", b"o"])
        self.assertRegex(frames[1][1]["text"], r"^Words on a jpg, \d+ wide$")
        self.assertEqual(frames[2][1]["state"], "read")

    @unittest.skipUnless(sys.platform == "linux", "only there is a process's address space limited")
    def test_what_eyes_are_asked_has_no_more_memory_than_the_engine_leaves_it(self):
        def said(takes):
            eyes = f"from phone_host import eyes; eyes._android_words = lambda *_: str(len(bytes({takes})))"
            asked = {"hello": True, "eyes": [{"at": 0, "size": 4, "kind": "gray", "width": 2, "height": 2, "turn": 0}]}
            return self.run_it(json.dumps(asked).encode(), eyes, person=b"\xff" * 4)[0][1][1]
        self.assertEqual(said(1000 * 1024 ** 2)["eyes"], [{"words": str(1000 * 1024 ** 2)}])
        self.assertGreater(said(1000 * 1024 ** 2)["taken_kb"], 1000 * 1024)
        self.assertEqual(said(1600 * 1024 ** 2)["eyes"], [{"no": "MemoryError"}])

    def test_without_the_engines_reader_nothing_is_read(self):
        frames, done = self.run_it(b'{"a": 1}', "sys.modules['server.reader'] = None")
        self.assertEqual((frames, done.stdout, done.stderr), ([], b"", b""))
        self.assertNotEqual(done.returncode, 0)


class Wall(unittest.TestCase):
    """What the check makes of the wall (reader_check.py's test_wall), which it tries from the app's own Python as well."""
    # Run before main.py, which then shuts Python off from the network. Files, services and the reader's answers are made up here;
    # what asks for a socket of the app's own does so
    TRY = """
import ctypes, os, sys, threading, time
ways = ctypes.PyDLL({ways!r}).ways   # as check.c has it
ways.argtypes, ways.restype = [ctypes.c_void_p], ctypes.py_object
asked = ways(ctypes.PyDLL(None)._handle)
def wall():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.05)
    try:
        sys.path.append({check!r})
        import reader_check, reader_hello
        reader_check.asked = asked
        def said(what, by_kind):
            return {{f"{{kind}}: {{one}}": by_kind[kind] for kind in what for one in what[kind]}}
        real, app = reader_hello.tries, dict.fromkeys(("open", "list", "service"), "yes")
        reader_hello.tries = lambda what, asked: said(what, {{**app, "write": "EACCES" if "network" in what else "yes", "network": "ECONNREFUSED",
                                                      "local": real({{"local": what["local"]}}, asked=asked).popitem()[1] if "local" in what else ""}})
        def hello(tries):
            seen = said(tries, dict.fromkeys(tries, "EACCES"))
            return {{"tries": {{**seen, "service: activity": "yes", "write: the person's files": "EBADF"}}}}, 0, 0
        reader_check.hello = hello
        came = [reader_check.test_wall(), real({{"network": [["127.0.0.1", {there}], ["127.0.0.1", {nowhere}]], "local": ["nobody-has-this-name"], "service": ["activity"]}}, asked=asked)]
    except Exception as e:
        came = f"{{type(e).__name__}}: {{e}}"
    print("CAME", came, file=sys.stderr, flush=True)
threading.Thread(target=wall, daemon=True).start()
"""
    # As a phone of Android 15 answered, in flight mode
    HERE = {"open: a": "yes", "local: a": "yes"}
    NET = {"write: b": "EACCES", "network: c": "ECONNREFUSED", "network: d": "ENETUNREACH"}
    INSIDE = {"open: a": "ENOENT", "local: a": "EACCES", "write: b": "EACCES", "network: c": "EACCES", "network: d": "EACCES",
              "write: the person's files": "EBADF"}

    @unittest.skipUnless(test_seal.CAN, "only on Linux can a socket have a name without a file, as on Android; and it needs a compiler")
    def test_its_tries_reach_the_phone_from_the_apps_python(self):
        """Python refuses the app's own sockets (no_network in main.py), and it's the phone's answer that the check needs, by ways.c."""
        ways = os.path.join(self.enterContext(tempfile.TemporaryDirectory()), "libways.so")
        subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-shared", "-fPIC", "-o", ways, os.path.join(CHECK, "ways.c"), "-ldl"], check=True)
        home = self.enterContext(tempfile.TemporaryDirectory())
        with socket.create_server(("127.0.0.1", 0)) as net, socket.socket() as shut:
            shut.bind(("127.0.0.1", 0))   # and nobody listens
            there, nowhere = net.getsockname()[1], shut.getsockname()[1]
            phone = Phone(home, self.TRY.format(check=CHECK, ways=ways, there=there, nowhere=nowhere))
            self.addCleanup(phone.end)
            self.addCleanup(phone.process.kill)
            self.assertEqual(phone.hear()[1]["event"], "loaded", "".join(phone.err))
            open(os.path.join(home, "go"), "w").close()
            until = time.monotonic() + 30
            while not (came := [line for line in phone.err if line.startswith("CAME ")]) and time.monotonic() < until:
                time.sleep(0.05)
        self.assertEqual(came, [f"CAME ['15 tries refused', {{\"network: ['127.0.0.1', {there}]\": 'yes', "
                                f"\"network: ['127.0.0.1', {nowhere}]\": 'ECONNREFUSED', "
                                "'local: nobody-has-this-name': 'ECONNREFUSED', 'service: activity': 'ENOENT'}]\n"])
        self.assertEqual([line for line in phone.err if "kept from the network" in line], [])   # the phone's script fails on one

    def walled_off(self, inside={}, here={}, net={}):
        import reader_check
        reader_check.walled_off(self.INSIDE | inside, self.HERE | here, self.NET | net)

    def setUp(self):
        self.enterContext(mock.patch.dict(os.environ, SANGUITY_APP_HOME="/not/there"))
        self.enterContext(mock.patch.object(sys, "path", [*sys.path, CHECK]))

    def test_the_engine_is_there_once_all_of_it_is_imported(self):
        """main.py imports the engine in a thread of its own, and gives it Android's reader when that's done."""
        import reader_check
        sandbox = types.SimpleNamespace(reader=lambda job, files: None)
        with (tempfile.TemporaryDirectory() as home, mock.patch.object(reader_check, "HOME", home),
              mock.patch.dict(sys.modules, {"server.main": types.ModuleType("server.main"), "server.sandbox": sandbox})):
            os.mkdir(os.path.join(home, "data"))
            open(os.path.join(home, "data", "sanguity.db"), "w").close()
            self.assertFalse(reader_check.engine_there())
            sandbox.reader = android_reader.start
            self.assertTrue(reader_check.engine_there())

    def test_it_imports_nothing_the_apps_python_may_not_find_yet(self):
        """The app's Python can be asked before it knows where all of its own library is. Until the engine is there, what it has as it
        starts has to do."""
        class Waits(Exception):
            pass
        asked, its = [], builtins.__import__

        def seen(name, *more, **how):
            asked.append(name)
            return its(name, *more, **how)
        with open(os.path.join(CHECK, "reader_check.py"), encoding="utf-8") as f:
            source = f.read()
        with mock.patch("time.sleep", side_effect=Waits), mock.patch.object(builtins, "__import__", seen), self.assertRaises(Waits):
            exec(source, {})   # with no name, as ReaderCheck.java runs it
        self.assertEqual(asked, ["os", "sys", "time"])

    def test_what_phones_answered_is_right(self):
        self.walled_off()
        self.walled_off(net={"network: c": "yes", "network: d": "yes"})

    def test_anything_else_isnt(self):
        for wrong in ({"inside": {"open: a": "yes"}}, {"inside": {"network: c": "yes"}}, {"here": {"local: a": "ECONNREFUSED"}},
                      {"inside": {"network: c": "OSError"}}, {"inside": {"local: a": "OSError"}},   # Python's refusal, not the wall's
                      {"inside": {"network: c": "EPERM"}}, {"inside": {"local: a": "ECONNREFUSED"}},
                      {"net": {"network: c": "OSError"}}, {"net": {"network: c": "EACCES"}}, {"net": {"network: c": "EPERM"}}):
            with self.subTest(wrong=wrong), self.assertRaises(AssertionError):
                self.walled_off(**wrong)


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
