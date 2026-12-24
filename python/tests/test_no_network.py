"""Nothing that runs in the app's Python reaches the network (no_network in main.py): main.py in a process of its own, as on a
phone (phone.py), with the engine of engine.txt. On a phone: integration_test/first_opening_test.dart. Fictional files only."""
import os, socket, sys, tempfile, time, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from phone import Phone   # noqa: E402

KEY = b"k" * 32   # nobody's
LABS = b"Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n"
REFUSED = "OSError: Nothing in this app reaches the network"
POOL = "BrokenInterpreterPool: A thread initializer failed, the thread pool is not usable anymore"   # what a pool makes of it
# Run before main.py. Each way out is tried at once, or once there's a file "go" in the app's folder, and what came of it is said
TRIES = """
import http.client, os, socket, sys, threading, time, urllib.request
PORT, UNIX = {port}, {unix!r}
def udp(): return socket.socket(type=socket.SOCK_DGRAM)
WAYS = dict(
    urllib=lambda: urllib.request.urlopen(f"http://127.0.0.1:{{PORT}}/", timeout=0.5),
    urllib_by_name=lambda: urllib.request.build_opener().open(f"http://localhost:{{PORT}}/", timeout=0.5),
    http_client=lambda: http.client.HTTPConnection("127.0.0.1", PORT, timeout=5).connect(),
    connect=lambda: socket.socket().connect(("127.0.0.1", PORT)),
    connect_ex=lambda: socket.socket().connect_ex(("127.0.0.1", PORT)),
    connect_v6=lambda: socket.socket(socket.AF_INET6).connect_ex(("::1", PORT)),
    connect_unix=lambda: socket.socket(socket.AF_UNIX).connect(UNIX),
    sendto=lambda: udp().sendto(b"x", ("127.0.0.1", PORT)),
    sendmsg=lambda: udp().sendmsg([b"x"], [], 0, ("127.0.0.1", PORT)),
    bind=lambda: socket.socket().bind(("127.0.0.1", 0)),
    getaddrinfo=lambda: socket.getaddrinfo("localhost", 1),
    gethostbyname=lambda: socket.gethostbyname("localhost"),
    gethostbyname_ex=lambda: socket.gethostbyname_ex("localhost"),
    gethostbyaddr=lambda: socket.gethostbyaddr("127.0.0.1"),
    getnameinfo=lambda: socket.getnameinfo(("127.0.0.1", 1), 0),
)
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
            "urllib.Request", "socket.connect", "socket.sendto", "socket.sendmsg", "socket.bind", "socket.getaddrinfo", "socket.gethostbyname",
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
        ways.pop("connect_v6")   # not every computer has it
        ways.pop("gethostbyaddr")
        self.assertEqual(ways, dict.fromkeys(ways, "went"))
        self.assertTrue(self.came())

    def test_another_interpreter_from_c(self):
        """Python itself ends the process then: it can't be refused in any other way."""
        phone = self.phone("""
import os, threading, time
def later():
    while not os.path.exists(os.path.join(os.environ["SANGUITY_APP_HOME"], "go")):
        time.sleep(0.01)
    import ctypes
    ctypes.pythonapi.PyInterpreterState_New()
threading.Thread(target=later, daemon=True).start()
""")
        open(os.path.join(self.home, "go"), "w").close()
        self.assertNotEqual(phone.process.wait(60), 0)
        phone.end()
        self.assertEqual(phone.err[0], "Python was kept from the network: cpython.PyInterpreterState_New\n")

    def read_a_file(self, phone):
        status, said = phone.ask("POST", "/api/profiles", {"name": "Ada Test"})
        self.assertEqual(status, 200, said)
        self.assertEqual(phone.settled(phone.add(said["id"], {"labs.csv": LABS}))["state"], "review")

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
