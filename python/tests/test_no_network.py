"""Nothing that runs in the app's Python reaches the network (no_network in main.py): main.py in a process of its own, as on a
phone (phone.py), with the engine of engine.txt. On a phone: integration_test/first_opening_test.dart. Fictional files only."""
import glob, os, re, socket, sys, tempfile, time, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402

KEY = b"k" * 32   # nobody's
LABS = b"Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n"
REFUSED = "OSError: Nothing in this app reaches the network"
POOL = "BrokenInterpreterPool: A thread initializer failed, the thread pool is not usable anymore"   # what a pool makes of it
# Run before main.py. Each way out is tried at once, or once there's a file "go" in the app's folder, and what came of it is said
TRIES = """
import _ctypes, ctypes, http.client, multiprocessing.util, os, socket, subprocess, sys, threading, time, urllib.request
PORT, UNIX = {port}, {unix!r}
# Made before main.py, as none can be after it: so what's done with one is tried by itself
tcp, tcp_ex, tcp_bind, udp, udp_too = (socket.socket(type=kind) for kind in [socket.SOCK_STREAM] * 3 + [socket.SOCK_DGRAM] * 2)
local = socket.socket(socket.AF_UNIX)
C = ctypes.CDLL(None)
def ended(pid, status=None):
    assert os.waitpid(pid, 0)[1] == 0
def forked(pid):
    pid or os._exit(0)
    ended(pid)
def replaced():
    try:
        os.execv("/no/such/program", ["it"])
    except FileNotFoundError:   # it was looked for
        pass
WAYS = dict(
    urllib=lambda: urllib.request.urlopen(f"http://127.0.0.1:{{PORT}}/", timeout=0.5),
    urllib_by_name=lambda: urllib.request.build_opener().open(f"http://localhost:{{PORT}}/", timeout=0.5),
    http_client=lambda: http.client.HTTPConnection("127.0.0.1", PORT, timeout=5).connect(),
    connect=lambda: tcp.connect(("127.0.0.1", PORT)),
    connect_ex=lambda: tcp_ex.connect_ex(("127.0.0.1", PORT)),
    connect_unix=lambda: local.connect(UNIX),
    sendto=lambda: udp.sendto(b"x", ("127.0.0.1", PORT)),
    sendmsg=lambda: udp_too.sendmsg([b"x"], [], 0, ("127.0.0.1", PORT)),
    bind=lambda: tcp_bind.bind(("127.0.0.1", 0)),
    socket=lambda: socket.socket().close(),
    socket_v6=lambda: socket.socket(socket.AF_INET6).close(),
    socket_listening=lambda: socket.socket().listen(),
    socket_of_a_number=lambda: socket.socket(fileno=os.dup(tcp.fileno())).close(),
    getaddrinfo=lambda: socket.getaddrinfo("localhost", 1),
    gethostbyname=lambda: socket.gethostbyname("localhost"),
    gethostbyname_ex=lambda: socket.gethostbyname_ex("localhost"),
    gethostbyaddr=lambda: socket.gethostbyaddr("127.0.0.1"),
    getnameinfo=lambda: socket.getnameinfo(("127.0.0.1", 1), 0),
    program=lambda: subprocess.run([sys.executable, "-I", "-c", ""], check=True),
    program_by_its_module=lambda: ended(multiprocessing.util.spawnv_passfds(b"/bin/sh", [b"sh", b"-c", b""], ())),
    program_by_a_shell=lambda: os.system(""),
    program_spawned=lambda: ended(os.posix_spawn("/bin/sh", ["sh", "-c", ""], {{}})),
    program_instead=replaced,
    fork=lambda: forked(os.fork()),
    fork_with_a_terminal=lambda: forked(os.forkpty()[0]),
    c=lambda: C.connect,
    c_by_index=lambda: C["sendto"],
    c_of_python=lambda: ctypes.pythonapi.PyRun_SimpleString,
    c_as_data=lambda: ctypes.c_int.in_dll(C, "environ"),
    c_by_its_address=lambda: _ctypes.dlsym(C._handle, "connect"),
    c_called_as_ours=lambda: ctypes.c_int.in_dll(C, Alike("environ")),
)
class Alike(str):   # a name that says it's one of those the app asks for
    def __hash__(self): return hash("reader_start")
    def __eq__(self, other): return other == "reader_start"
def by_its_module():
    import _interpreters
    _interpreters.create()
def by_the_library():
    import concurrent.interpreters
    concurrent.interpreters.create()
def by_its_name():
    from concurrent.interpreters import create
    create()
def by_a_pool():
    import concurrent.futures
    with concurrent.futures.InterpreterPoolExecutor(1) as pool:
        pool.submit(print).result()
WAYS.update(interpreter=by_its_module, interpreter_by_the_library=by_the_library, interpreter_by_its_name=by_its_name,
            interpreter_by_a_pool=by_a_pool)
def tries():
    for name, way in WAYS.items():
        try:
            way()
            said = "went"
        except TimeoutError:
            said = "went"   # nobody answers there
        except Exception as error:
            said = type(error).__name__ + ": " + str(error)
        print("WAY", name, said, file=sys.stderr, flush=True)
    print("WAY over", file=sys.stderr, flush=True)
def later():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.01)
    tries()
{when}
"""
LATER = "threading.Thread(target=later, daemon=True).start()"   # when: once the engine is open and there's that file
# Run before main.py. As each module of ours, the engine's or a package's is first looked for: whether the network is shut by then
WHEN = """
import _socket, sys
trying = []
def hook(event, args):
    if event == "import" and not trying:
        top = args[0].split(".")[0]
        if top not in sys.stdlib_module_names and top != "main":
            trying.append(top)
            try:
                _socket.getaddrinfo(b"127.0.0.1", 1)
                said = "open"
            except OSError:
                said = "shut"
            print("AT", args[0], said, file=sys.stderr, flush=True)
            trying.clear()
sys.addaudithook(hook)
"""


class NoNetwork(unittest.TestCase):
    def setUp(self):
        self.home = self.enterContext(tempfile.TemporaryDirectory())
        self.there = self.enterContext(socket.create_server(("127.0.0.1", 0)))
        self.port = self.there.getsockname()[1]
        self.unix = self.enterContext(socket.socket(socket.AF_UNIX))
        self.unix.bind(os.path.join(self.home, "there"))
        self.unix.listen()

    def phone(self, first):
        phone = Phone(self.home, first)
        self.addCleanup(phone.end)
        self.addCleanup(phone.process.kill)
        self.assertEqual(phone.hear()[1]["event"], "loaded", "".join(phone.err))
        self.assertEqual(phone.open(KEY)[0], 200)
        return phone

    def tries(self, when):
        return TRIES.format(port=self.port, unix=os.path.join(self.home, "there"), when=when)

    def ways(self, phone):
        until = time.monotonic() + 60
        while "WAY over\n" not in list(phone.err):
            self.assertLess(time.monotonic(), until, "".join(phone.err))
            time.sleep(0.02)
        return dict(line.strip().split(" ", 2)[1:] for line in list(phone.err) if line.startswith("WAY ") and line != "WAY over\n")

    def came(self):
        """Whether anything reached the test's own port."""
        self.there.settimeout(0.5)
        try:
            self.there.accept()[0].close()
            return True
        except TimeoutError:
            return False

    def test_each_way_out_is_refused(self):
        """With the engine open and a file read: asyncio's own sockets, the reader and the engine go on, before and after."""
        phone = self.phone(self.tries(LATER))
        self.read_a_file(phone)
        self.assertEqual(phone.err, [])   # nothing the app does itself is refused
        open(os.path.join(self.home, "go"), "w").close()
        ways = self.ways(phone)
        self.assertEqual(ways.pop("interpreter_by_a_pool"), POOL)
        self.assertGreater(len(ways), 10)
        self.assertEqual(ways, dict.fromkeys(ways, REFUSED))
        self.assertFalse(self.came())
        self.read_a_file(phone)
        said = [line for line in phone.err if line.startswith("Python was kept")]
        self.assertEqual(set(said), {f"Python was kept from the network: {way}\n" for way in (
            "urllib.Request", "socket.__new__", "subprocess.Popen", "_posixsubprocess.fork_exec", "os.system", "os.posix_spawn", "os.exec", "os.fork",
            "os.forkpty", "ctypes.dlsym connect", "ctypes.dlsym sendto", "ctypes.dlsym PyRun_SimpleString", "ctypes.dlsym environ",
            "ctypes.dlsym/handle connect", "socket.connect", "socket.sendto", "socket.sendmsg", "socket.bind", "socket.getaddrinfo", "socket.gethostbyname",
            "socket.gethostbyaddr", "socket.getnameinfo", "cpython.PyInterpreterState_New")})   # by its kind, and never where to
        self.assertEqual(len(said), len(ways) + 1)   # the pool's
        self.assertEqual([line for line in phone.err if not line.startswith(("WAY ", "Python was kept", "CRITICAL concurrent.futures: "))], [])

    def test_no_other_interpreter_on_android(self):
        """There serious_python has the library, with a way of its own to make one, before main.py runs (its _sp_bootstrap.py)."""
        phone = self.phone("""
from concurrent import interpreters
import concurrent.futures.interpreter
def create(*args, real=interpreters.create, **more):
    return real(*args, **more)
interpreters.create = create
""" + self.tries(LATER))
        open(os.path.join(self.home, "go"), "w").close()
        ways = self.ways(phone)
        self.assertEqual({name: said for name, said in ways.items() if name.startswith("interpreter")},
                         {"interpreter": REFUSED, "interpreter_by_the_library": REFUSED, "interpreter_by_its_name": REFUSED,
                          "interpreter_by_a_pool": POOL})

    def test_each_way_out_is_open_before_it(self):
        """So that the test above can fail."""
        ways = self.ways(self.phone(self.tries("tries()")))
        ways.pop("socket_v6")   # not every computer has it
        ways.pop("gethostbyaddr")
        self.assertEqual(ways, dict.fromkeys(ways, "went"))
        self.assertTrue(self.came())

    def test_another_interpreter_from_c(self):
        """By a name C was asked for before: Python itself ends the process then, as that can't be refused in any other way."""
        phone = self.phone("""
import ctypes, os, threading, time
new = ctypes.pythonapi.PyInterpreterState_New
def later():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.01)
    new()
threading.Thread(target=later, daemon=True).start()
""")
        open(os.path.join(self.home, "go"), "w").close()
        self.assertNotEqual(phone.process.wait(60), 0)
        phone.end()
        self.assertEqual(phone.err[0], "Python was kept from the network: cpython.PyInterpreterState_New\n")

    def test_what_the_app_asks_of_c_gets_through(self):
        """All that phone_host/ and the engine ask ctypes for, by name, in the app's own process. Here the phone's own parts aren't there, which
        C says and not Python. A name that's missing in main.py's OURS would keep files from being read, and maybe the app from opening."""
        ours = set()
        for folder in ("phone_host", "engine/server"):
            for path in glob.glob(os.path.join(HERE, folder, "**", "*.py"), recursive=True):
                with open(path, encoding="utf-8") as f:
                    source = f.read()
                if "ctypes" in source:
                    ours.update(re.findall(r"(?:\blib|pythonapi|_library\(\)|_reader\(\)|_tesseract\(\)|_eyes\(\))\.(\w+)", source),
                                re.findall(r"getattr\(ctypes\.CDLL\(\w+\), \"(\w+)\"", source),
                                *(re.findall(r'"(\w+)"', names) for names in re.findall(r"for name, takes in (\(.*?\)):\n", source, re.S)))
        self.assertLessEqual({"reader_start", "reader_stop", "reader_page", "reader_english", "words_in", "eyes_page", "eyes_words",
                              "os_proc_available_memory", "PyThreadState_SetAsyncExc"}, ours)
        ours.add("__system_property_get")   # platform.android_ver
        phone = self.phone(f"""
import ctypes, os, sys, threading, time
def later():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.01)
    for name in {sorted(ours)!r}:
        try:
            getattr(ctypes.PyDLL(None), name)
            said = "there"
        except Exception as error:
            said = type(error).__name__
        print("WAY", name, said, file=sys.stderr, flush=True)
    print("WAY over", file=sys.stderr, flush=True)
threading.Thread(target=later, daemon=True).start()
""")
        open(os.path.join(self.home, "go"), "w").close()
        self.assertEqual(self.ways(phone), {name: "there" if name.startswith("Py") else "AttributeError" for name in ours})
        self.assertEqual([line for line in phone.err if not line.startswith("WAY ")], [])

    def test_which_phone_it_is_was_asked_before(self):
        """Python asks a phone's C for its system and version, which some packages want to know as they're imported. Once is enough for all."""
        phone = self.phone("""
import ctypes, os, sys
its = os.uname
def uname():
    try:
        ctypes.CDLL(None).getpid
        said = "open"
    except OSError:
        said = "shut"
    print("ASKED", said, file=sys.stderr, flush=True)
    return its()
os.uname = uname
""")
        self.read_a_file(phone)
        self.assertEqual(phone.err, ["ASKED open\n"])

    def test_cffi_is_not_there(self):
        """It would ask C for anything by name without the hook. What's compiled with it, as cryptography is, goes on."""
        phone = self.phone("""
import os, sys, threading, time
def later():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.01)
    try:
        from cffi import FFI
        FFI().dlopen(None)
        said = "went"
    except Exception as error:
        said = type(error).__name__
    print("WAY cffi", said, file=sys.stderr, flush=True)
    print("WAY over", file=sys.stderr, flush=True)
threading.Thread(target=later, daemon=True).start()
""")
        self.read_a_file(phone)
        open(os.path.join(self.home, "go"), "w").close()
        self.assertEqual(self.ways(phone), {"cffi": "ModuleNotFoundError"})

    def test_what_python_asked_an_iphone_by_is_gone(self):
        """Python's own _ios_support holds functions of Objective-C, which reach all of Apple's code, once the iPhone was asked for its system."""
        phone = self.phone("""
import os, sys, threading, time, types
sys.modules["_ios_support"] = types.ModuleType("_ios_support")
def later():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.01)
    print("WAY held", "_ios_support" in sys.modules, file=sys.stderr, flush=True)
    print("WAY over", file=sys.stderr, flush=True)
threading.Thread(target=later, daemon=True).start()
""")
        open(os.path.join(self.home, "go"), "w").close()
        self.assertEqual(self.ways(phone), {"held": "False"})

    def read_a_file(self, phone):
        self.assertEqual(phone.settled(phone.add(phone.person("Ada Test"), {"labs.csv": LABS}))["state"], "review")

    def test_it_is_there_before_anything_else(self):
        """Before the host, the engine and every package are even looked for."""
        phone = self.phone(WHEN)
        self.read_a_file(phone)
        at = [line.split()[1:] for line in list(phone.err) if line.startswith("AT ")]
        self.assertEqual([name for name, said in at if said != "shut"], [])
        self.assertLessEqual({"phone_host", "phone_host.host", "server", "server.main", "server.net", "server.reader", "fastapi", "cryptography", "pydantic_core"},
                             {name for name, _ in at})


if __name__ == "__main__":
    unittest.main()
