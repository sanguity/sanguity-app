"""The host: takes the app's frames, asks the engine, and sends the answers and the news back: loaded (the engine is in
memory, and what's on the phone), ready (it's open), zone (the one the days go by now) and failed (it couldn't be
loaded). It answers what's under /host/ itself (opening.py). The app sends one piece of news too, zone, with the phone's new
one (zone.py), and hears zone back.

One event loop, in a thread of its own, does all of it, so nothing here needs a lock: what Dart's thread calls only
hands the work over. An answer goes to the port its request came from, or, once a new screen has a new port, nowhere. One
that can't be sent, or is too big, is answered with an error in its place: the screen would wait for ever.
"""
import asyncio, contextlib, json, logging, threading, time
from collections.abc import Callable

from . import BROKE_SAID, FAILED_SAID, NO_SPACE_SAID, raised, times, zone
from .frames import pack, unpack
from .inside import STOP_SECONDS
from .opening import Opening, no_space

SESSION = "engine"   # this host's label among a new Dart session's ports
BROKE = "application/json", json.dumps({"detail": BROKE_SAID}).encode()   # an answer's type and body
log = logging.getLogger(__name__)


class Host:
    """load returns the engine, not started (main.py); it's called in the host's thread, and again by a new session after a
    load that failed. send(port, data) hands one frame to Dart. engine is the engine's commit, told with "ready"."""

    def __init__(self, port: int, send: Callable[[int, bytes], None], load: Callable, engine: str):
        self._port, self._send, self._load, self._engine = port, send, load, engine
        self._opening, self._ending, self._tasks = None, False, set()
        self._loop = asyncio.new_event_loop()
        self._loop.set_exception_handler(
            lambda loop, about: log.error("Left over in the event loop: %s", type(about.get("exception")).__name__))
        self._thread = threading.Thread(target=self._run, name="engine", daemon=True)

    # called from any thread, and back at once

    def start(self):
        self._thread.start()
        self._soon(self._say_what_is_there)

    def handle(self, port: int, data: bytes):
        """One frame, from the screen on port."""
        self._soon(self._take, port, data)

    def restarted(self, ports: dict[str, int]):
        """A new Dart session (Android closed the screen but kept the process): its ports, by label. It's told "loaded" at
        once, and "ready" too if the engine is open; if the last load failed, there's another. Dart may repeat the signal:
        on a port that isn't new it only repeats the news, and never loads the engine."""
        if SESSION in ports:
            self._soon(self._move, ports[SESSION])

    def stop(self):
        """Stop the engine and the thread, and wait for both. For the tests, which open many: a phone ends the app's
        process instead, and the engine's next start copes with that."""
        if self._thread.is_alive():
            if self._opening:
                with contextlib.suppress(TimeoutError):
                    asyncio.run_coroutine_threadsafe(self._opening.stop(), self._loop).result(STOP_SECONDS + 5)
            self._soon(self._loop.stop)
            self._thread.join(STOP_SECONDS)

    def _soon(self, do, *args):
        with contextlib.suppress(RuntimeError):   # the loop is closed: the app is stopping
            self._loop.call_soon_threadsafe(do, *args)

    # in the host's thread

    def _run(self):
        while True:
            try:
                self._loop.run_forever()
                break
            except BaseException as e:   # a SystemExit out of a task of the engine's own
                log.error("The event loop goes on after: %s", raised(e))
        self._ending = True
        for task in asyncio.all_tasks(self._loop):
            task.cancel()
        self._loop.run_until_complete(asyncio.sleep(0))
        self._loop.close()

    def _task(self, coro):
        task = self._loop.create_task(coro)
        self._tasks.add(task)   # the loop itself keeps only a weak reference
        task.add_done_callback(self._tasks.discard)

    def _say_what_is_there(self):
        """Loads the engine first if it isn't yet, which holds everything else up."""
        try:
            if not self._opening:
                self._opening = Opening(self._load(), self._engine, lambda news: self._tell(self._port, news))
            all_news = self._opening.news()
        except BaseException as e:   # SystemExit too
            log.error("The engine wasn't loaded: %s", raised(e))
            all_news = [{"event": "failed", "said": NO_SPACE_SAID if no_space(e) else FAILED_SAID}]
        times.mark("says loaded")
        for news in all_news:
            self._tell(self._port, news)
        self._tell(self._port, times.news())

    def _move(self, port):
        new, self._port = port != self._port, port
        if self._opening or new:
            self._say_what_is_there()

    def _take(self, port, data):
        if port != self._port:
            return   # the screen that asked is gone
        try:
            head, body = unpack(data)
            if head.get("event") == "zone":   # at once, so the next request goes by it; those under way go on
                name = head.get("name")
                self._tell(port, {"event": "zone", "zone": name if zone.take(name) else None})
                return
            if type(head.get("id")) is not int:
                raise ValueError("no id")
        except (ValueError, RecursionError):   # nobody to answer
            log.error("A damaged frame was dropped")
            return
        self._task(self._answer(port, head, body))

    async def _answer(self, port, head, body):
        try:
            asked = [head[k] for k in ("method", "path", "query", "type")]
            if not self._opening or not all(isinstance(x, str) for x in asked):
                raise ValueError("not a request, or too early for one")
            method, path, query, kind = asked
            self._count = getattr(self, "_count", 0) + 1
            step = "/".join(path.split("/")[:6]) if self._count <= 25 else None
            if step:
                times.mark(f"{method} {step} begins")
            cpu = time.process_time()
            once = head.get("once")
            if once is not None and not isinstance(once, str):   # left out, the request could be done twice
                raise ValueError("not a request")
            if path.startswith("/host/"):   # the host's own, never the engine's
                status, said = await self._opening.answer(method, path, body, lambda: port == self._port)
                kind, said = "application/json", json.dumps(said).encode()
            else:
                status, kind, said = await self._opening.ask(method, path, query, body, kind, once)
            if step:
                times.mark(f"{method} {step} done", f"cpu {time.process_time() - cpu:.2f}")
                self._tell(port, times.news())
        except BaseException as e:   # a CancelledError of the engine's own too: someone waits for an answer
            if self._ending:
                raise
            log.error("A request failed: %s", raised(e.__cause__ or e))
            status, kind, said = 500, "", b""
        if status >= 500 and not kind.startswith("application/json"):   # "Internal Server Error" isn't for a person
            kind, said = BROKE
        if not self._tell(port, {"id": head["id"], "status": status, "type": kind}, said):
            # someone waits for it, so a small one goes in its place
            self._tell(port, {"id": head["id"], "status": 500, "type": BROKE[0]}, BROKE[1])

    def _tell(self, port, head, body=b"") -> bool:
        """False if it couldn't be packed or sent."""
        if port != self._port:
            return True   # the screen that asked is gone
        try:
            self._send(port, pack(head, body))
            return True
        except Exception as e:   # often Dart is gone, and no new session yet
            log.error("Something for the app couldn't be sent: %s", raised(e))
            return False
