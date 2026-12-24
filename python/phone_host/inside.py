"""The engine called from inside its own process, through ASGI: no port is opened."""
import asyncio, logging
from urllib.parse import quote

from . import raised

log = logging.getLogger(__name__)
ASGI = {"version": "3.0"}
STOP_SECONDS = 30
LARGEST = 64 * 1024 ** 2   # an answer's body, in bytes. The bridge copies it, and a small phone hasn't room for much more


class TooBig(Exception):
    """The engine's answer is over LARGEST."""


def stopping(error):
    """Whether error is this task being cancelled, as the host does when it stops. A CancelledError the engine raised
    itself is an error like any other: taken for a stop, it would leave whoever waits with nothing."""
    return isinstance(error, asyncio.CancelledError) and asyncio.current_task().cancelling() > 0


class Inside:
    def __init__(self, app):
        self.app, self._life = app, None

    async def start(self):
        """Run the engine's start and keep it running. Raises what the engine raised; a start it refuses is a
        SystemExit."""
        self._inbox, up = asyncio.Queue(), asyncio.get_running_loop().create_future()

        async def send(message):
            if not up.done():
                up.set_result(message["type"])

        async def live():   # returns the error: a SystemExit raised out of a task would end the event loop
            try:
                await self.app({"type": "lifespan", "asgi": ASGI, "state": {}}, self._inbox.get, send)
            except BaseException as e:
                if stopping(e):
                    raise
                return e
        self._life = asyncio.create_task(live())
        await self._inbox.put({"type": "lifespan.startup"})
        await asyncio.wait({up, self._life}, return_when=asyncio.FIRST_COMPLETED)
        if up.done() and up.result() == "lifespan.startup.complete":
            return
        # it said it failed (in words that hold the traceback, so they aren't used), and raises next
        await asyncio.wait({self._life}, timeout=STOP_SECONDS)
        raise self._error() or RuntimeError("the engine ended as it started")

    @property
    def ended(self):
        """Whether nothing of it runs any more: its start failed whole, or its stop is done."""
        return self._life is None or self._life.done()

    def _error(self):
        """What the engine's life ended with: an error, or None (none, cancelled, or not ended yet)."""
        return self._life.result() if self._life.done() and not self._life.cancelled() else None

    async def stop(self):
        await self._inbox.put({"type": "lifespan.shutdown"})
        await asyncio.wait({self._life}, timeout=STOP_SECONDS)
        if error := self._error():
            log.error("The engine's stop failed: %s", raised(error))

    async def ask(self, method, path, query="", body=b"", type="application/json", once=None) -> tuple[int, str, bytes]:
        """(status, content type, body). path is plain text, query as in a URL. once: the same for the same POST sent again,
        which the engine then does once (its X-Sanguity-Once). RuntimeError, from what the engine raised, when it didn't
        answer whole. TooBig as soon as the body is over LARGEST: no more of it is taken then."""
        headers = {"host": "localhost", "x-sanguity": "1", "content-type": type, "content-length": str(len(body)),
                   **({"x-sanguity-once": once} if once else {})}
        scope = {"type": "http", "asgi": ASGI, "http_version": "1.1", "method": method, "scheme": "http", "path": path,
                 "raw_path": quote(path).encode(), "query_string": query.encode(), "root_path": "",
                 "headers": [(k.encode(), v.encode()) for k, v in headers.items()], "client": None, "server": None,
                 "sanguity.listener": "phone"}   # the mark phone mode answers to; nothing from a network can set it
        asked, over, status, kind, parts, size = False, asyncio.Event(), 0, "", [], 0

        async def receive():
            nonlocal asked
            if not asked:
                asked = True
                return {"type": "http.request", "body": body, "more_body": False}
            await over.wait()
            return {"type": "http.disconnect"}

        async def send(message):
            nonlocal status, kind, size
            if message["type"] == "http.response.start":
                status = message["status"]
                kind = next((v.decode("latin-1") for k, v in message.get("headers", ()) if k.lower() == b"content-type"), "")
            elif message["type"] == "http.response.body" and not over.is_set():
                part = message.get("body", b"")
                size += len(part)
                if size <= LARGEST:
                    parts.append(part)
                else:
                    parts.clear()
                if size > LARGEST or not message.get("more_body"):
                    over.set()
            if size > LARGEST:
                raise TooBig   # each time, or the engine would go on making it
        error = None
        try:
            await self.app(scope, receive, send)
        except BaseException as e:   # SystemExit too: it may end one request, not the app
            if stopping(e):
                raise
            error = e
        if size > LARGEST:
            raise TooBig
        if not over.is_set():
            raise RuntimeError("the engine didn't answer whole") from error
        if error:   # raised once the answer was sent, as Starlette does with an error's 500: the answer stands
            log.error("A request failed: %s", raised(error))
        return status, kind, b"".join(parts)
