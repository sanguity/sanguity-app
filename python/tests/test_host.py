"""The host: answers over a small made-up ASGI app, then main.py with the real engine, each time in a process and
folder of its own (phone.py). Fictional names only."""
import asyncio, contextlib, errno, hashlib, io, json, os, queue, shutil, signal, sqlite3, sys, tempfile, threading, time, unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from phone import PYTHON, Phone   # noqa: E402
from phone_host.frames import pack, unpack   # noqa: E402
from phone_host.host import BROKE_SAID, FAILED_SAID, NO_SPACE_SAID, Host   # noqa: E402

WORDS = "Ben's words in /data/ben"   # what an exception says, and nobody may repeat
WAIT = 10


class MadeUp:
    """An ASGI app with a start and a stop, and one route: the coroutine function answer(body) -> bytes."""
    def __init__(self, answer=None):
        self.answer, self.starts = answer, 0

    async def __call__(self, scope, receive, send):
        if scope["type"] == "lifespan":
            await receive()
            self.starts += 1
            await send({"type": "lifespan.startup.complete"})
            await receive()
            return await send({"type": "lifespan.shutdown.complete"})
        said = await self.answer((await receive())["body"])
        await send({"type": "http.response.start", "status": 200, "headers": [(b"content-type", b"text/plain")]})
        await send({"type": "http.response.body", "body": said})


class InProcess(unittest.TestCase):
    def open(self, load, port=1):
        """A Host started over load; what it sends is in self.sent."""
        self.sent = queue.Queue()
        host = Host(port, lambda port, data: self.sent.put((port, *unpack(data))), load, "made-up")
        self.addCleanup(host.stop)
        host.start()
        return host

    def hear(self):
        return self.sent.get(timeout=WAIT)

    def ready(self, answer):
        app = MadeUp(answer)
        host = self.open(lambda: app)
        self.assertEqual(self.hear(), (1, {"event": "ready", "engine": "made-up"}, b""))
        return host

    def ask(self, host, id, body=b"", port=1):
        host.handle(port, pack({"id": id, "method": "POST", "path": "/", "query": "", "type": "text/plain"}, body))


class Answers(InProcess):
    def test_fifty_at_once_each_get_their_own(self):   # answered in reverse order, once all are asked
        waiting = []

        async def answer(body):
            mine = asyncio.Event()
            waiting.append(mine)
            if len(waiting) == 50:
                waiting[-1].set()
            await mine.wait()
            waiting.pop()
            if waiting:
                waiting[-1].set()
            return b"answer to " + body
        host = self.ready(answer)
        for n in range(50):
            self.ask(host, n, b"%d" % n)
        got = [self.hear() for _ in range(50)]
        self.assertEqual([head["id"] for _, head, _ in got], list(reversed(range(50))))
        for port, head, body in got:
            self.assertEqual((port, head["status"], body), (1, 200, b"answer to %d" % head["id"]))

    def test_a_40_mb_answer_arrives_whole(self):
        large = os.urandom(1 << 20) * 40

        async def answer(body):
            return large
        self.ask(self.ready(answer), 1)
        self.assertEqual(hashlib.sha256(self.hear()[2]).hexdigest(), hashlib.sha256(large).hexdigest())

    def test_a_route_that_raises_answers_500(self):
        async def answer(body):
            raise SystemExit(WORDS) if body == b"exit" else ValueError(WORDS)
        with contextlib.redirect_stderr(io.StringIO()) as err:
            host = self.ready(answer)
            for n, body in enumerate((b"", b"exit", b"")):   # one that would stop the process stops nothing
                self.ask(host, n, body)
                self.assertEqual(self.hear(), (1, {"id": n, "status": 500, "type": "application/json"},
                                               json.dumps({"detail": BROKE_SAID}).encode()))
        self.assertIn("ValueError", err.getvalue())
        self.assertIn("SystemExit", err.getvalue())
        self.assertNotIn("Ben", err.getvalue())
        self.assertNotIn("Traceback", err.getvalue())

    def test_a_request_the_engine_cancels_answers_500(self):   # taken for the host's own stop, it was never answered
        async def answer(body):
            if body == b"self":   # the whole task, not only an exception
                asyncio.current_task().cancel()
                await asyncio.sleep(0)
            if body:
                raise asyncio.CancelledError(WORDS)
            return b"whole"
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.ready(answer)
            for n, (body, status) in enumerate(((b"error", 500), (b"self", 500), (b"", 200))):
                self.ask(host, n, body)
                head = self.hear()[1]
                self.assertEqual((head["id"], head["status"]), (n, status))

    def test_handle_returns_at_once(self):   # Dart's own thread calls it
        async def answer(body):
            time.sleep(1)   # the event loop itself is busy
            return b""
        host = self.ready(answer)
        self.ask(host, 1)
        time.sleep(0.1)
        began = time.monotonic()
        self.ask(host, 2)
        self.assertLess(time.monotonic() - began, 0.05)
        self.assertEqual([self.hear()[1]["id"] for _ in range(2)], [1, 2])

    def test_a_damaged_frame_is_dropped_and_the_next_answered(self):
        async def answer(body):
            return body
        with contextlib.redirect_stderr(io.StringIO()) as err:
            host = self.ready(answer)
            for bad in (b"", b"\0\0\0\x02{{Ben", pack({"id": "Ben"}), pack({"id": True}), pack({"event": "Ben"})):
                host.handle(1, bad)
            self.ask(host, 7, b"whole")
            self.assertEqual(self.hear(), (1, {"id": 7, "status": 200, "type": "text/plain"}, b"whole"))
        self.assertNotIn("Ben", err.getvalue())

    def test_a_request_with_a_part_missing_is_answered(self):   # it has an id, so someone waits for it
        async def answer(body):
            return body
        with contextlib.redirect_stderr(io.StringIO()):
            self.ready(answer).handle(1, pack({"id": 8, "method": "GET"}))
            self.assertEqual(self.hear()[1]["status"], 500)

    def test_a_request_before_the_engine_is_open_is_answered(self):
        going = threading.Event()

        def load():
            going.wait(WAIT)
            raise ValueError(WORDS)
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.open(load)
            self.ask(host, 9)
            going.set()
            self.assertEqual({self.hear()[1].get("id") for _ in range(2)}, {None, 9})


class Reconnecting(InProcess):
    def test_a_new_session_gets_ready_on_its_new_port_and_the_engine_starts_once(self):
        app = MadeUp()
        host = self.open(lambda: app)
        self.assertEqual(self.hear()[0], 1)
        for port in (2, 3):
            host.restarted({"engine": port})
            self.assertEqual(self.hear(), (port, {"event": "ready", "engine": "made-up"}, b""))
        host.restarted({"another": 4})   # not for this host
        host.stop()
        self.assertTrue(self.sent.empty())
        self.assertEqual(app.starts, 1)

    def test_a_new_session_while_it_opens_gets_ready_once_it_has(self):
        app, going, loads = MadeUp(), threading.Event(), []

        def load():
            loads.append(1)
            going.wait(WAIT)
            return app
        host = self.open(load)
        host.restarted({"engine": 2})
        going.set()
        ports = [self.hear()[0]]
        while ports[-1] != 2:   # the first may have been told just before
            ports.append(self.hear()[0])
        self.assertLessEqual(len(ports), 2)
        self.assertEqual((len(loads), app.starts), (1, 1))

    def test_an_answer_for_the_old_port_does_not_reach_the_new_one(self):
        asked, going, over = threading.Event(), threading.Event(), threading.Event()

        async def answer(body):
            asked.set()
            while not going.is_set():
                await asyncio.sleep(0.01)
            over.set()
            return body
        host = self.ready(answer)
        self.ask(host, 1, b"old")
        self.assertTrue(asked.wait(WAIT))
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, {"event": "ready", "engine": "made-up"}))
        going.set()
        self.assertTrue(over.wait(WAIT))
        self.ask(host, 1, b"new", port=2)   # the new Dart counts from 1 again
        self.assertEqual(self.hear(), (2, {"id": 1, "status": 200, "type": "text/plain"}, b"new"))
        host.stop()
        self.assertTrue(self.sent.empty())

    def test_a_request_of_the_old_port_taken_after_the_move_is_not_run(self):
        ran = []

        async def answer(body):
            ran.append(body)
            return body
        host = self.ready(answer)
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, {"event": "ready", "engine": "made-up"}))
        self.ask(host, 1, b"old", port=1)   # it was on its way
        self.ask(host, 1, b"new", port=2)   # the new Dart counts from 1 again
        self.assertEqual(self.hear(), (2, {"id": 1, "status": 200, "type": "text/plain"}, b"new"))
        host.stop()
        self.assertTrue(self.sent.empty())
        self.assertEqual(ran, [b"new"])

    def test_after_a_failure_a_new_session_tries_again(self):
        app, tries = MadeUp(), []

        def load():
            tries.append(1)
            if len(tries) == 1:
                raise ValueError(WORDS)
            return app
        with contextlib.redirect_stderr(io.StringIO()) as err:
            host = self.open(load)
            self.assertEqual(self.hear(), (1, {"event": "failed", "said": FAILED_SAID}, b""))
            host.restarted({"engine": 2})
            self.assertEqual(self.hear(), (2, {"event": "ready", "engine": "made-up"}, b""))
        self.assertEqual((len(tries), app.starts), (2, 1))
        self.assertNotIn("Ben", err.getvalue())

    def test_a_repeated_signal_never_starts_the_engine_again(self):   # Dart repeats it until it hears something
        app, loading, going, loads = MadeUp(), threading.Event(), threading.Event(), []

        def load():
            loads.append(1)
            loading.set()
            if len(loads) == 1:
                going.wait(WAIT)
                raise ValueError(WORDS)
            return app
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.open(load)
            self.assertTrue(loading.wait(WAIT))   # it keeps the event loop, so the signals wait until it has failed
            for _ in range(3):
                host.restarted({"engine": 1})
            going.set()
            self.assertEqual(self.hear(), (1, {"event": "failed", "said": FAILED_SAID}, b""))
            host.restarted({"engine": 1})   # after it too
            with self.assertRaises(queue.Empty):
                self.sent.get(timeout=0.5)
            self.assertEqual(len(loads), 1)
            host.restarted({"engine": 2})
            self.assertEqual(self.hear()[:2], (2, {"event": "ready", "engine": "made-up"}))
            self.assertEqual((len(loads), app.starts), (2, 1))
            host.restarted({"engine": 2})
            self.assertEqual(self.hear()[:2], (2, {"event": "ready", "engine": "made-up"}))
        self.assertTrue(self.sent.empty())

    def test_after_a_start_the_engine_cancels_a_new_session_tries_again(self):
        async def cancels(scope, receive, send):
            raise asyncio.CancelledError(WORDS)

        async def cancels_itself(scope, receive, send):
            asyncio.current_task().cancel()
            await asyncio.sleep(0)
        apps = [cancels, cancels_itself, MadeUp()]
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.open(lambda: apps.pop(0))
            for port, event in ((1, "failed"), (2, "failed"), (3, "ready")):
                if port > 1:
                    host.restarted({"engine": port})
                got = self.hear()
                self.assertEqual((got[0], got[1]["event"]), (port, event))

    def test_a_port_nobody_listens_on_stops_nothing(self):   # send_bytes raises once Dart is gone
        heard = queue.Queue()

        def send(port, data):
            if port == 1:
                raise RuntimeError("Dart_PostCObject_DL failed")
            heard.put((port, unpack(data)[0]))
        with contextlib.redirect_stderr(io.StringIO()):
            host = Host(1, send, MadeUp, "made-up")
            self.addCleanup(host.stop)
            host.start()
            host.restarted({"engine": 2})
            self.assertEqual(heard.get(timeout=WAIT), (2, {"event": "ready", "engine": "made-up"}))


# Run in the engine's process before main.py. An audit hook sees every database opened, and one that raises stops it.
BREAKS = """
import sys
left = [{times}]
def hook(event, args):
    if event == "sqlite3.connect" and left[0]:
        left[0] -= 1
        raise {error}
sys.addaudithook(hook)
"""
WATCH = """
import sys
def hook(event, args):
    if event in ("socket.connect", "socket.bind", "socket.getaddrinfo"):
        print("NETWORK", event, file=sys.stderr, flush=True)
sys.addaudithook(hook)
"""
# The process kills itself the times-th time the start does event to a path ending so.
KILLS = """
import os, signal, sys
left = [{times}]
def hook(event, args):
    if event == {event!r} and str(args[0]).endswith({path!r}):
        left[0] -= 1
        if not left[0]:
            os.kill(os.getpid(), signal.SIGKILL)
sys.addaudithook(hook)
"""


class Opening(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        def read(*path):
            with contextlib.suppress(OSError), open(os.path.join(PYTHON, *path), encoding="ascii") as f:
                return f.read()
        if read("engine", "commit.txt") != read("..", "engine.txt"):
            raise RuntimeError("python/engine/ isn't the engine engine.txt names: run bash scripts/fetch_engine.sh first")

    def folder(self):
        home = tempfile.mkdtemp(prefix="sanguity-app-test-")
        self.addCleanup(shutil.rmtree, home, ignore_errors=True)
        return home

    def phone(self, home, first=""):
        phone = Phone(home, first)
        self.addCleanup(lambda: phone.process.poll() is None and phone.kill())
        return phone

    def ready(self, home, first=""):
        phone = self.phone(home, first)
        port, news, _ = phone.hear()
        self.assertEqual((port, news.get("event")), (phone.port, "ready"), "".join(phone.err))
        return phone

    def names(self, phone):
        status, me = phone.ask("GET", "/api/me")
        self.assertEqual(status, 200)
        return [p["name"] for p in me["profiles"]]

    def quiet(self, phone):
        """Nothing on standard output but the versions, once, and nothing at all on standard error."""
        self.assertEqual("".join(phone.err), "")
        self.assertEqual(len(phone.out), 1, phone.out)
        self.assertRegex(phone.out[0], r"^Python 3\.14\.\S+, SQLite \S+, cryptography 48\.0\.0, OpenSSL \d\S+ .*\n$")

    def test_ready_then_a_profile_is_made_and_listed(self):
        phone = self.phone(self.folder())
        port, news, _ = phone.hear()
        with open(os.path.join(PYTHON, "..", "engine.txt"), encoding="ascii") as f:
            self.assertEqual((port, news), (phone.port, {"event": "ready", "engine": f.read().strip()}))
        self.assertEqual(self.names(phone), [])
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": "Ben"})[0], 200)
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.quiet(phone)

    def test_the_profile_is_there_after_a_stop_and_a_second_start(self):   # stopped as a phone does: killed
        home = self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        phone = self.ready(home)
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.assertEqual(os.listdir(home), ["sanguity"])

    def test_names_are_kept_exactly(self):
        names, phone = ["Zoë 🌻", "نور", "O'Brien-Søndergård"], self.ready(self.folder())
        for name in names:
            self.assertEqual(phone.ask("POST", "/api/profiles", {"name": name})[0], 200)
        self.assertEqual(sorted(self.names(phone)), sorted(names))
        phone.kill()
        self.quiet(phone)

    def test_a_blank_or_200_letter_name_is_refused_in_the_engines_words(self):
        phone = self.ready(self.folder())
        for name in ("", "  ", "B" * 200):
            self.assertEqual(phone.ask("POST", "/api/profiles", {"name": name}),
                             (400, {"detail": "Profile names are 1 to 80 characters."}))
        self.assertEqual(self.names(phone), [])

    def test_killed_during_the_first_start_the_next_one_opens(self):
        for ms in (50, 150, 400, 900):   # from when the engine is loaded, so in its start itself
            home = self.folder()
            phone = self.phone(home)
            self.assertTrue(phone.loaded.wait(60))
            time.sleep(ms / 1000)
            phone.kill()
            self.opens(home, ms)

    def test_killed_at_known_steps_of_the_first_start_the_next_one_opens(self):   # each surely before "ready"
        for step in (("sqlite3.connect", "sanguity.db", 1),   # no database yet
                     ("sqlite3.connect", "sanguity.db", 2),   # its tables made, no key
                     ("open", "data_key", 3),   # the key just made, nothing encrypted with it
                     ("os.rename", "", 1)):   # the pepper made, the settings file not in place, no person
            home = self.folder()
            phone = self.phone(home, KILLS.format(event=step[0], path=step[1], times=step[2]))
            self.assertEqual(phone.end(), -signal.SIGKILL, step)
            self.assertTrue(phone.news.empty(), step)
            self.assertTrue(phone.loaded.is_set(), step)
            self.opens(home, step)

    def opens(self, home, after):
        """The folder of a start cut short opens: no profile, and one built-in person."""
        phone = self.ready(home)
        self.assertEqual(self.names(phone), [], after)
        phone.kill()
        with contextlib.closing(sqlite3.connect(os.path.join(home, "sanguity", "data", "sanguity.db"))) as db:
            self.assertEqual(db.execute("SELECT username, is_admin FROM users").fetchall(), [("phone", 0)], after)

    def test_a_key_file_left_empty_is_made_again(self):   # stopped between making the file and writing the key in it
        home = self.folder()
        os.makedirs(os.path.join(home, "sanguity", "keys"))
        open(os.path.join(home, "sanguity", "keys", "data_key"), "w").close()
        self.ready(home)

    def test_an_empty_key_file_beside_records_is_not_made_again(self):   # a new key would shut the records for good
        home = self.folder()
        phone, path = self.ready(home), os.path.join(home, "sanguity", "keys", "data_key")
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        with open(path, "rb") as f:
            key = f.read()
        open(path, "w").close()
        phone = self.phone(home)
        self.assertEqual(phone.hear()[1], {"event": "failed", "said": FAILED_SAID})
        phone.kill()
        self.assertFalse(os.path.exists(path))
        with open(path, "wb") as f:
            f.write(key)
        self.assertEqual(self.names(self.ready(home)), ["Ben"])

    def test_a_failure_before_the_host_says_so(self):   # once at a native part that can't be loaded, then all is well
        phone = self.phone(self.folder(), f"""
import sys
class Missing:
    left = 1
    def find_spec(self, name, *_):
        if name == "sqlite3" and self.left:
            self.left -= 1
            raise ImportError({WORDS!r})
sys.meta_path.insert(0, Missing())
""")
        self.assertEqual(phone.hear(), (phone.port, {"event": "failed", "said": FAILED_SAID}, b""))
        for _ in range(3):   # the same screen's signal, repeated, is no new try
            phone.reopen(phone.port)
        with self.assertRaises(queue.Empty):
            phone.hear(timeout=1)
        phone.reopen(202)
        port, news, _ = phone.hear()
        self.assertEqual((port, news["event"]), (202, "ready"))
        self.assertEqual(self.names(phone), [])
        phone.kill()
        self.assertEqual("".join(phone.err), "The host didn't start: ImportError\n")

    def test_a_main_that_cannot_run_logs_only_what_kind(self):   # missing, or damaged as it was unpacked
        for damaged in (False, True):
            app = self.folder()
            if damaged:
                with open(os.path.join(app, "main.pyc"), "wb") as f:
                    f.write(WORDS.encode())
            elsewhere = f"import sys\nsys.path[:] = [{app!r}, *(p for p in sys.path if p != {PYTHON!r})]"
            phone = self.phone(self.folder(), elsewhere)
            self.assertEqual(phone.end(), 1)
            self.assertEqual("".join(phone.err), "Python didn't start: ImportError\n")

    def failed(self, error, said):
        phone = self.phone(self.folder(), BREAKS.format(times=1, error=error))
        self.assertEqual(phone.hear(), (phone.port, {"event": "failed", "said": said}, b""))
        return phone

    def test_no_space_says_so(self):
        for error in (f"OSError({errno.ENOSPC}, {WORDS!r})",
                      f"SystemExit({WORDS!r}) from OSError({errno.ENOSPC}, {WORDS!r})"):
            phone = self.failed(error, NO_SPACE_SAID)
            phone.reopen(202)   # Try again, once there's space
            port, news, _ = phone.hear()
            self.assertEqual((port, news["event"]), (202, "ready"))
            self.assertEqual(self.names(phone), [])

    def test_no_space_in_sqlites_words_says_so(self):
        full = f"type('OperationalError', (Exception,), {{'sqlite_errorcode': {sqlite3.SQLITE_FULL}}})({WORDS!r})"
        self.failed(full, NO_SPACE_SAID)

    def test_any_other_failure_says_so(self):   # SystemExit is how the engine refuses a start
        for kind in ("ValueError", "SystemExit"):
            phone = self.failed(f"{kind}({WORDS!r})", FAILED_SAID)
            phone.reopen(202)   # and a new screen tries again
            self.assertEqual(phone.hear()[:2][0], 202)
            self.assertEqual(self.names(phone), [])
            phone.kill()
            self.assertEqual("".join(phone.err), f"The engine didn't start: {kind}\n")
            self.assertEqual(len(phone.out), 1)

    def test_an_error_in_the_engine_answers_in_the_apps_words(self):
        home = self.folder()
        stop = os.path.join(home, "break")
        phone = self.ready(home, f"import os\n{BREAKS.format(times=10**6, error=f'ValueError({WORDS!r})')}"
                           .replace("and left[0]:", f"and os.path.exists({stop!r}):"))
        open(stop, "w").close()
        self.assertEqual(phone.ask("GET", "/api/me"), (500, {"detail": BROKE_SAID}))
        os.remove(stop)
        self.assertEqual(self.names(phone), [])
        phone.kill()
        self.assertEqual("".join(phone.err), "A request failed: ValueError\n")

    def test_the_engines_own_log_says_only_where_and_what_kind(self):
        phone = self.ready(self.folder(), "import threading, time\n" + f"""
def later():
    import logging
    while not logging.getLogger("sanguity").handlers or "server.main" not in __import__("sys").modules:
        time.sleep(0.01)
    for name in ("sanguity", "sanguity.security", "another"):
        try:
            raise ValueError({WORDS!r})
        except ValueError:
            logging.getLogger(name).exception("about %s", {WORDS!r})
    print({WORDS!r})
    raise KeyError({WORDS!r})
threading.Thread(target=later).start()
""")
        end = time.monotonic() + WAIT
        while "KeyError" not in "".join(phone.err) and time.monotonic() < end:   # its last line
            time.sleep(0.01)
        phone.kill()
        said = "".join(phone.err)
        self.assertNotIn("Ben", said + "".join(phone.out))
        self.assertNotIn("/", said)
        self.assertEqual(said.count("ValueError"), 3, said)
        self.assertEqual(said.count("KeyError"), 1, said)

    def test_nothing_touches_the_network(self):
        phone = self.ready(self.folder(), WATCH)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.quiet(phone)

    def test_the_network_watch_sees_each_way(self):   # so the test above can fail
        phone = self.ready(self.folder(), WATCH + """
import socket
with socket.socket() as s, socket.socket() as t:
    s.bind(("127.0.0.1", 0))
    t.connect_ex(s.getsockname())
socket.getaddrinfo("localhost", 1)
""")
        phone.kill()
        self.assertEqual("".join(phone.err), "NETWORK socket.bind\nNETWORK socket.connect\nNETWORK socket.getaddrinfo\n")

    def test_a_new_screen_reaches_the_same_engine(self):   # Android keeps the process when Back closes the screen
        phone = self.ready(self.folder())
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        for _ in range(2):   # the second repeats "ready", and the port is still listened to
            phone.reopen(202)
            port, news, _ = phone.hear()
            self.assertEqual((port, news["event"]), (202, "ready"))
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.quiet(phone)   # one line of versions: one start


if __name__ == "__main__":
    unittest.main()
