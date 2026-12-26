"""The host: what it answers, and new screens, over a small made-up engine, which test_opening.py uses too. Fictional names
only."""
import asyncio, base64, contextlib, hashlib, io, json, os, queue, sys, threading, time, unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from phone_host import BROKE_SAID, FAILED_SAID   # noqa: E402
from phone_host.frames import pack, unpack   # noqa: E402
from phone_host.host import Host   # noqa: E402
from phone_host.inside import LARGEST   # noqa: E402

WORDS = "Ben's words in /data/ben"   # what an exception says, and nobody may repeat
WAIT = 10
SAVED = "This backup has the records of “Zoë”."
KEY, OTHER = b"k" * 32, b"o" * 32   # nobody's
READY = {"event": "ready", "engine": "made-up"}


os.environ["TZ"] = "UTC"   # this process's phone's, as phone.py's
time.tzset()


def loaded(records=False, restored=False, open=False, zone="UTC"):
    return {"event": "loaded", "records": records, "restored": restored, "open": open, "zone": zone}


def b64(*keys):
    return [base64.b64encode(k).decode() for k in keys]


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


class Engine:
    """What main.py's load returns, made up. what: "before_start" and so on; each can be given, and may raise or wait."""
    def __init__(self, app=None, **what):
        self.app, self.keys, self.restores = app or MadeUp(), [], 0
        self.records = self.restored = False
        for name, do in what.items():
            setattr(self, name, do)

    def holds_records(self):
        return self.records

    def folder_holds(self):
        return self.records

    def restored_waiting(self):
        return self.restored

    def before_start(self, keys):
        self.keys = keys

    def opened_with(self, key):
        return self.keys[0] == key

    def restore(self, password, replace):
        self.restores += 1
        return [OTHER], False, self.records

    def look(self, password):
        return {"names": ["Zoë"], "more": 0, "saved": "2026-12-25T18:02", "said": SAVED}

    def forget(self):
        self.forgot = getattr(self, "forgot", 0) + 1

    def read_words(self, read):
        self.reads = read


class InProcess(unittest.TestCase):
    def host(self, load, port=1):
        """A Host started over load; what it sends is in self.sent."""
        self.sent = queue.Queue()
        host = Host(port, lambda port, data: self.sent.put((port, *unpack(data))), load, "made-up")
        self.addCleanup(host.stop)
        host.start()
        return host

    def hear(self):
        return self.sent.get(timeout=WAIT)

    def loaded(self, engine):
        host = self.host(lambda: engine)
        self.assertEqual(self.hear(), (1, loaded(engine.records, engine.restored), b""))
        return host

    def ready(self, answer=None, **what):
        host = self.loaded(Engine(MadeUp(answer), **what))
        self.opens(host, 0)
        self.assertEqual([self.hear()[1] for _ in range(2)], [READY, self.said(0, 200)])
        return host

    def ask(self, host, id, body=b"", port=1, path="/"):
        host.handle(port, pack({"id": id, "method": "POST", "path": path, "query": "", "type": "text/plain"}, body))

    def opens(self, host, id, *keys, port=1):
        self.ask(host, id, json.dumps({"keys": b64(*(keys or [KEY]))}).encode(), port, "/host/open")

    def restores(self, host, id, port=1):
        self.ask(host, id, json.dumps({"password": WORDS}).encode(), port, "/host/restore")

    def said(self, id, status):
        return {"id": id, "status": status, "type": "application/json"}

    def answers(self, count):
        """The next count answers, {id: (status, JSON)}, and the news among them."""
        got, news = {}, []
        while len(got) < count:
            _, head, body = self.hear()
            if "event" in head:
                news.append(head)
            else:
                got[head["id"]] = head["status"], json.loads(body)
        return got, news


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

    def broke(self, id):
        return 1, self.said(id, 500), json.dumps({"detail": BROKE_SAID}).encode()

    def test_an_answer_over_64_mb_says_so_in_its_place(self):
        async def answer(body):
            return bytes(LARGEST + int(body))
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.ready(answer)
            self.ask(host, 1, b"1")
            port, head, body = self.hear()
            self.assertEqual((port, head, body[:1000]), self.broke(1))   # not all of it, or a failure would print it
            self.ask(host, 2, b"0")
            _, head, body = self.hear()
        self.assertEqual((head["id"], head["status"], len(body)), (2, 200, 64 * 1024 ** 2))

    def test_an_answer_that_cannot_be_packed_or_sent_says_so_in_its_place(self):   # the screen would wait for ever
        async def answer(body):
            return body

        def refuse(do, error):
            def done(*args):
                if any(b"Ben" in a for a in args if isinstance(a, bytes)):
                    raise error(WORDS)
                return do(*args)
            return done
        for part, error in (("pack", MemoryError), ("pack", UnicodeError), ("send", RuntimeError)):
            with self.subTest(part, error=error), self.assertLogs("phone_host", "ERROR") as log:
                host = self.ready(answer)
                with (mock.patch("phone_host.host.pack", refuse(pack, error)) if part == "pack" else
                      mock.patch.object(host, "_send", refuse(host._send, error))):
                    self.ask(host, 1, b"Ben's")
                    self.assertEqual(self.hear(), self.broke(1))
                    self.ask(host, 2, b"whole")
                    self.assertEqual(self.hear()[2], b"whole")
            self.assertNotIn("Ben", "".join(log.output))
            self.assertIn(error.__name__, "".join(log.output))

    def test_with_nobody_to_send_to_it_is_only_logged(self):
        async def answer(body):
            return body
        host = self.ready(answer)
        send, tries = host._send, []

        def gone(port, data):
            tries.append(unpack(data)[0])
            raise RuntimeError(WORDS)
        host._send = gone
        with self.assertLogs("phone_host", "ERROR") as log:
            self.ask(host, 1)
            host._soon(host._tell, 1, READY)   # an event has nobody waiting, so there's no word in its place
            end = time.monotonic() + WAIT
            while len(tries) < 3 and time.monotonic() < end:
                time.sleep(0.01)
            time.sleep(0.1)
        self.assertCountEqual(tries, [{**self.said(1, 200), "type": "text/plain"}, self.said(1, 500), READY])
        self.assertNotIn("Ben", "".join(log.output))
        host._send = send
        self.ask(host, 2, b"whole")
        self.assertEqual(self.hear()[2], b"whole")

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

    def test_a_request_whose_mark_is_no_text_is_refused_and_not_done(self):   # done without it, it could be done twice
        done = []

        async def answer(body):
            done.append(body)
            return b""
        host = self.ready(answer)
        with contextlib.redirect_stderr(io.StringIO()):
            host.handle(1, pack({"id": 5, "method": "POST", "path": "/", "query": "", "type": "text/plain", "once": 7}))
            self.assertEqual(self.hear()[1], self.said(5, 500))
        self.assertEqual(done, [])

    def test_a_request_before_the_engine_is_open_is_answered(self):
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.loaded(Engine())
            self.ask(host, 9)
            self.assertEqual(self.hear()[1], self.said(9, 500))

            def load():
                raise ValueError(WORDS)
            host = self.host(load)
            self.assertEqual(self.hear()[1]["event"], "failed")
            for id, path in ((1, "/"), (2, "/host/open"), (3, "/host/restore")):
                self.ask(host, id, path=path)
                self.assertEqual(self.hear()[1], self.said(id, 500))


class Zones(InProcess):
    """The phone's time zone, as it changes while the host runs."""
    def setUp(self):
        self.addCleanup(time.tzset)
        self.enterContext(mock.patch.dict(os.environ, TZ="America/New_York"))
        time.tzset()

    def zone(self, host, name, port=1):
        host.handle(port, pack({"event": "zone", "name": name}))

    async def day(self, body):
        return time.strftime("%d", time.localtime(1798173000)).encode()   # 25 December 2026, 04:30 UTC

    def test_the_screen_is_told_that_one_nobody_knows_was_not_set(self):
        host = self.loaded_in("America/New_York")
        with self.assertLogs("phone_host", "ERROR") as log:
            self.zone(host, "Mars/Olympus")
            self.assertEqual(self.hear(), (1, {"event": "zone", "zone": None}, b""))
        self.assertNotIn("TZ", os.environ)
        self.assertNotIn("Mars", "".join(log.output))
        self.zone(host, "America/New_York")
        self.assertEqual(self.hear()[1], {"event": "zone", "zone": "America/New_York"})

    def test_the_next_request_goes_by_it_and_the_screen_is_told(self):
        host = self.host(lambda: Engine(MadeUp(self.day)))
        self.assertEqual(self.hear()[1], loaded(zone="America/New_York"))
        self.opens(host, 0)
        self.answers(1)
        self.ask(host, 1)
        self.assertEqual(self.hear()[2], b"24")
        self.zone(host, "Asia/Tokyo")
        self.zone(host, "Asia/Tokyo")   # it has that one
        self.ask(host, 2)
        for _ in range(2):
            self.assertEqual(self.hear(), (1, {"event": "zone", "zone": "Asia/Tokyo"}, b""))
        self.assertEqual(self.hear()[2], b"25")
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, loaded(open=True, zone="Asia/Tokyo")))

    def test_a_request_being_answered_is_answered(self):
        asked, going = threading.Event(), threading.Event()

        async def answer(body):
            asked.set()
            while not going.is_set():
                await asyncio.sleep(0.01)
            return await self.day(body)
        host = self.host(lambda: Engine(MadeUp(answer)))
        self.hear()
        self.opens(host, 0)
        self.answers(1)
        self.ask(host, 1)
        self.assertTrue(asked.wait(WAIT))
        self.zone(host, "Asia/Tokyo")
        self.assertEqual(self.hear()[1], {"event": "zone", "zone": "Asia/Tokyo"})
        going.set()
        self.assertEqual(self.hear(), (1, {"id": 1, "status": 200, "type": "text/plain"}, b"25"))
        self.assertEqual(host._opening._engine.app.starts, 1)

    def test_only_the_screens_own_port_is_heard(self):
        host = self.loaded_in("America/New_York")
        self.zone(host, "Asia/Tokyo", port=2)
        host.restarted({"engine": 3})
        self.zone(host, "Asia/Tokyo", port=1)   # the old screen's, on its way
        self.assertEqual(self.hear()[:2], (3, loaded(zone="America/New_York")))
        host.stop()
        self.assertTrue(self.sent.empty())
        self.assertEqual(os.environ["TZ"], "America/New_York")

    def loaded_in(self, zone):
        host = self.host(Engine)
        self.assertEqual(self.hear()[1], loaded(zone=zone))
        return host


class Reconnecting(InProcess):
    def told_open(self, port):
        self.assertEqual([self.hear()[:2] for _ in range(2)], [(port, loaded(open=True)), (port, READY)])

    def test_a_new_session_is_told_on_its_new_port_and_the_engine_starts_once(self):
        engine = Engine()
        host = self.loaded(engine)
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, loaded()))   # not open: only this
        self.opens(host, 1, port=2)
        self.assertEqual([self.hear()[0] for _ in range(2)], [2, 2])
        for port in (3, 4):
            host.restarted({"engine": port})
            self.told_open(port)
        host.restarted({"another": 5})   # not for this host
        host.stop()
        self.assertTrue(self.sent.empty())
        self.assertEqual(engine.app.starts, 1)

    def test_a_new_session_while_it_loads_is_told_once_it_has(self):
        going, loads = threading.Event(), []

        def load():
            loads.append(1)
            going.wait(WAIT)
            return Engine()
        host = self.host(load)
        host.restarted({"engine": 2})
        going.set()
        ports = [self.hear()[0]]
        while ports[-1] != 2:   # the first may have been told just before
            ports.append(self.hear()[0])
        self.assertLessEqual(len(ports), 2)
        self.assertEqual(len(loads), 1)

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
        self.told_open(2)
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
        self.told_open(2)
        self.ask(host, 1, b"old", port=1)   # it was on its way
        self.ask(host, 1, b"new", port=2)   # the new Dart counts from 1 again
        self.assertEqual(self.hear(), (2, {"id": 1, "status": 200, "type": "text/plain"}, b"new"))
        host.stop()
        self.assertTrue(self.sent.empty())
        self.assertEqual(ran, [b"new"])

    def test_after_a_failed_load_a_new_session_tries_again(self):
        engine, tries = Engine(), []

        def load():
            tries.append(1)
            if len(tries) == 1:
                raise ValueError(WORDS)
            return engine
        with contextlib.redirect_stderr(io.StringIO()) as err:
            host = self.host(load)
            self.assertEqual(self.hear(), (1, {"event": "failed", "said": FAILED_SAID}, b""))
            host.restarted({"engine": 2})
            self.assertEqual(self.hear(), (2, loaded(), b""))
        self.assertEqual((len(tries), engine.app.starts), (2, 0))
        self.assertNotIn("Ben", err.getvalue())

    def test_a_repeated_signal_never_loads_the_engine_again(self):   # Dart repeats it until it hears something
        loading, going, loads = threading.Event(), threading.Event(), []

        def load():
            loads.append(1)
            loading.set()
            if len(loads) == 1:
                going.wait(WAIT)
                raise ValueError(WORDS)
            return Engine()
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.host(load)
            self.assertTrue(loading.wait(WAIT))   # it keeps the event loop, so the signals wait until it has failed
            for _ in range(3):
                host.restarted({"engine": 1})
            going.set()
            self.assertEqual(self.hear(), (1, {"event": "failed", "said": FAILED_SAID}, b""))
            host.restarted({"engine": 1})   # after it too
            with self.assertRaises(queue.Empty):
                self.sent.get(timeout=0.5)
            self.assertEqual(len(loads), 1)
            for _ in range(2):
                host.restarted({"engine": 2})
                self.assertEqual(self.hear()[:2], (2, loaded()))
            self.assertEqual(len(loads), 2)
        self.assertTrue(self.sent.empty())

    def test_after_a_start_the_engine_cancels_another_open_tries_again(self):
        async def cancels(scope, receive, send):
            raise asyncio.CancelledError(WORDS)

        async def cancels_itself(scope, receive, send):
            asyncio.current_task().cancel()
            await asyncio.sleep(0)
        engine = Engine()
        with contextlib.redirect_stderr(io.StringIO()):
            host = self.loaded(engine)
            for n, (app, status) in enumerate(((cancels, 503), (cancels_itself, 503), (MadeUp(), 200))):
                engine.app = app
                self.opens(host, n)
                self.assertEqual(self.answers(1)[0][n][0], status)

    def test_a_port_nobody_listens_on_stops_nothing(self):   # send_bytes raises once Dart is gone
        heard = queue.Queue()

        def send(port, data):
            if port == 1:
                raise RuntimeError("Dart_PostCObject_DL failed")
            heard.put((port, unpack(data)[0]))
        with contextlib.redirect_stderr(io.StringIO()):
            host = Host(1, send, Engine, "made-up")
            self.addCleanup(host.stop)
            host.start()
            host.restarted({"engine": 2})
            self.assertEqual(heard.get(timeout=WAIT), (2, loaded()))


if __name__ == "__main__":
    unittest.main()
