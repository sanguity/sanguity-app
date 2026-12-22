"""The host: takes the app's frames, asks the engine, and sends the answers and the news (ready, failed) back.

One event loop, in a thread of its own, does all of it, so nothing here needs a lock: what Dart's thread calls only
hands the work over. An answer goes to the port its request came from, or, once a new screen has a new port, nowhere.
"""
import asyncio, contextlib, errno, json, logging, sqlite3, threading
from collections.abc import Callable

from . import BROKE_SAID, FAILED_SAID, NO_SPACE_SAID
from .frames import pack, unpack
from .inside import STOP_SECONDS, Inside

SESSION = "engine"   # this host's label among a new Dart session's ports
log = logging.getLogger(__name__)


def _no_space(error):
    """Whether error, or one it came from, is a full disk: the system's, or SQLite's."""
    seen = set()
    while error is not None and id(error) not in seen:
        seen.add(id(error))
        code = getattr(error, "sqlite_errorcode", None) or 0
        if (isinstance(error, OSError) and error.errno in (errno.ENOSPC, errno.EDQUOT)
                or code & 0xff == sqlite3.SQLITE_FULL or code == sqlite3.SQLITE_IOERR_SHMSIZE):
            return True
        error = error.__cause__ or error.__context__
    return False


class Host:
    """load returns the engine's ASGI app; it's called in the host's thread, and again by a new session after a start that
    failed. send(port, data) hands one frame to Dart. engine is the engine's commit, told with "ready"."""

    def __init__(self, port: int, send: Callable[[int, bytes], None], load: Callable, engine: str):
        self._port, self._send, self._load, self._engine = port, send, load, engine
        self._inside, self._opening, self._ending, self._tasks = None, False, False, set()
        self._loop = asyncio.new_event_loop()
        self._loop.set_exception_handler(
            lambda loop, about: log.error("Left over in the event loop: %s", type(about.get("exception")).__name__))
        self._thread = threading.Thread(target=self._run, name="engine", daemon=True)

    # called from any thread, and back at once

    def start(self):
        self._thread.start()
        self._soon(self._open)

    def handle(self, port: int, data: bytes):
        """One frame, from the screen on port."""
        self._soon(self._take, port, data)

    def restarted(self, ports: dict[str, int]):
        """A new Dart session (Android closed the screen but kept the process): its ports, by label. It's told "ready"
        at once if the engine is up; if the last start failed, there's another. Dart may repeat the signal: on a port
        that isn't new it only repeats "ready", and never starts the engine."""
        if SESSION in ports:
            self._soon(self._move, ports[SESSION])

    def stop(self):
        """Stop the engine and the thread, and wait for both. For the tests, which open many: a phone ends the app's
        process instead, and the engine's next start copes with that."""
        if self._thread.is_alive():
            if self._inside:
                with contextlib.suppress(TimeoutError):
                    asyncio.run_coroutine_threadsafe(self._inside.stop(), self._loop).result(STOP_SECONDS + 5)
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
                log.error("The event loop goes on after: %s", type(e).__name__)
        self._ending = True
        for task in asyncio.all_tasks(self._loop):
            task.cancel()
        self._loop.run_until_complete(asyncio.sleep(0))
        self._loop.close()

    def _task(self, coro):
        task = self._loop.create_task(coro)
        self._tasks.add(task)   # the loop itself keeps only a weak reference
        task.add_done_callback(self._tasks.discard)

    def _open(self):
        self._opening = True
        self._task(self._opened())

    async def _opened(self):
        try:
            inside = Inside(self._load())
            await inside.start()
        except BaseException as e:   # SystemExit: the engine refuses to start
            if self._ending:
                raise
            log.error("The engine didn't start: %s", type(e).__name__)
            news = {"event": "failed", "said": NO_SPACE_SAID if _no_space(e) else FAILED_SAID}
        else:
            self._inside, news = inside, self._ready()
        finally:
            self._opening = False
        self._tell(self._port, news)

    def _ready(self):
        return {"event": "ready", "engine": self._engine}

    def _move(self, port):
        new, self._port = port != self._port, port
        if self._inside:
            self._tell(port, self._ready())
        elif new and not self._opening:
            self._open()

    def _take(self, port, data):
        if port != self._port:
            return   # the screen that asked is gone
        try:
            head, body = unpack(data)
            if type(head.get("id")) is not int:
                raise ValueError("no id")
        except (ValueError, RecursionError):   # nobody to answer
            log.error("A damaged frame was dropped")
            return
        self._task(self._answer(port, head, body))

    async def _answer(self, port, head, body):
        try:
            asked = [head[k] for k in ("method", "path", "query", "type")]
            if not self._inside or not all(isinstance(x, str) for x in asked):
                raise ValueError("not a request, or too early for one")
            method, path, query, kind = asked
            status, kind, said = await self._inside.ask(method, path, query, body, kind)
        except BaseException as e:   # a CancelledError of the engine's own too: someone waits for an answer
            if self._ending:
                raise
            log.error("A request failed: %s", type(e.__cause__ or e).__name__)
            status, kind, said = 500, "", b""
        if status >= 500 and not kind.startswith("application/json"):   # "Internal Server Error" isn't for a person
            kind, said = "application/json", json.dumps({"detail": BROKE_SAID}).encode()
        self._tell(port, {"id": head["id"], "status": status, "type": kind}, said)

    def _tell(self, port, head, body=b""):
        if port != self._port:
            return   # the screen that asked is gone
        try:
            self._send(port, pack(head, body))
        except Exception as e:   # Dart is gone, and no new session yet
            log.error("Something for the app couldn't be sent: %s", type(e).__name__)
