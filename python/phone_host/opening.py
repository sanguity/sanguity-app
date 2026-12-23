"""Opening the engine with the keys the app hands over, and bringing a backup back: the requests the host answers itself.

  POST /host/open      {"keys": [base64, the current one first]}; {} once it's open, or 503 with why: "space", "key" (not on
                       this phone, or not these records'), "newer" (records a newer version made) or "failed"
  POST /host/restore   {"words"}, with the file in its place (main.py); {"keys"}, or 400 with why: "words", "file" or
                       "newer"; 409 while the phone holds records that are open, or, with why "busy", while the engine
                       opens or another restore runs; 507 with too little room

One engine runs at a time, and nothing is restored while one opens or runs. An open asked for meanwhile waits its turn, and
then goes by what it finds: an engine that's open with the same current key is what it asked for. One that's open with
another key is refused, since the app would take its own for the one the records are kept with. A restore never waits: a
second one would clear what the first has just brought back.

No key is kept here, and nothing here logs more than an error's type.
"""
import asyncio, errno, json, logging, sqlite3
from base64 import b64decode, b64encode
from collections.abc import Callable

from . import (BROKE_SAID, FAILED_SAID, NEWER_RECORDS_SAID, NO_KEY_SAID, NO_ROOM_SAID, NO_SPACE_SAID, NOT_RESTORED_SAID,
               OPEN_RECORDS_SAID, RESTORE_BUSY_SAID)
from .inside import STOP_SECONDS, Inside, stopping

log = logging.getLogger(__name__)


def no_space(error):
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


class NoKeys(ValueError):
    why = "key"


def _why_not_open(error):
    if no_space(error):   # first: it can be what stopped a key from being tried
        return {"detail": NO_SPACE_SAID, "why": "space"}
    why = getattr(error, "why", None)
    said = {"key": NO_KEY_SAID, "newer": NEWER_RECORDS_SAID}.get(why)
    return {"detail": said, "why": why} if said else {"detail": FAILED_SAID, "why": "failed"}


def _why_not_restored(error):
    """(status, answer). The engine's own refusals have words for the person."""
    why, said = getattr(error, "why", None), getattr(error, "said", None)
    if said and why in ("words", "file", "newer"):
        return 400, {"detail": said, "why": why}
    if said and getattr(error, "status", None) == 507:
        return 507, {"detail": said}
    log.error("The restore failed: %s", type(error).__name__)
    return (507, {"detail": NO_ROOM_SAID}) if no_space(error) else (500, {"detail": NOT_RESTORED_SAID})


class Opening:
    """engine: what main.py's load returns. tell sends the app one piece of news. All of it runs in the host's event loop,
    but for the engine's slow work on files."""

    def __init__(self, engine, commit: str, tell: Callable[[dict], None]):
        self._engine, self._commit, self._tell = engine, commit, tell
        self._inside = None   # the engine while it's open
        self._there = None   # what was there as an opening began, until it ends
        self._turn, self._under_way = asyncio.Lock(), 0   # opens and restores, those that wait included
        self._asking = set()   # the tasks that wait for the engine's answer

    def news(self) -> list[dict]:
        """For a new screen. An opening moves the records' folders about, so meanwhile it's what was there before."""
        there, opened = self._there or self._look(), self._inside is not None
        return [{"event": "loaded", **there, "open": opened}, *([self._ready()] if opened else [])]

    def _look(self):
        return {"records": self._engine.holds_records(), "restored": self._engine.restored_waiting()}

    def _ready(self):
        return {"event": "ready", "engine": self._commit}

    async def ask(self, *request):
        """The engine's answer (Inside.ask)."""
        if not self._inside:
            raise RuntimeError("the engine isn't open")
        task = asyncio.current_task()
        self._asking.add(task)
        try:
            return await self._inside.ask(*request)
        finally:
            self._asking.discard(task)

    async def answer(self, method: str, path: str, body: bytes, wanted: Callable[[], bool]) -> tuple[int, dict]:
        """(status, answer) for a path under /host/. wanted: whether the screen that asked is still there."""
        if method != "POST" or path not in ("/host/open", "/host/restore"):
            return 404, {"detail": BROKE_SAID}
        if path == "/host/restore" and self._under_way:
            return 409, {"detail": RESTORE_BUSY_SAID, "why": "busy"}
        self._under_way += 1
        try:
            async with self._turn:
                if not wanted():
                    return 500, {"detail": BROKE_SAID}   # to nobody
                return await (self._open(body) if path == "/host/open" else self._restore(body))
        finally:
            self._under_way -= 1

    async def stop(self):
        if self._inside:
            await self._inside.stop()

    # with the turn

    async def _open(self, body):
        try:
            keys = [b64decode(k, validate=True) for k in json.loads(body)["keys"]]
            if not keys:
                raise NoKeys
            if not self._inside:
                await self._start(keys)
            elif not self._engine.opened_with(keys[0]):
                raise ValueError("it's open with another key")
        except BaseException as e:   # SystemExit: the engine refuses to start
            if stopping(e):
                raise
            log.error("The engine didn't start: %s", type(e).__name__)
            return 503, _why_not_open(e)
        self._tell(self._ready())
        return 200, {}

    async def _start(self, keys):
        self._there = self._look()
        try:
            await asyncio.to_thread(self._engine.before_start, keys)
            inside = Inside(self._engine.app)
            await inside.start()
            self._inside = inside
        finally:
            self._there = None

    async def _restore(self, body):
        try:
            words = json.loads(body)["words"]
            if not isinstance(words, str):
                raise TypeError("the words aren't text")
            if self._inside and not await self._put_away():
                return 409, {"detail": OPEN_RECORDS_SAID}
            keys = await asyncio.to_thread(self._engine.restore, words)
            return 200, {"keys": [b64encode(k).decode() for k in keys]}
        except BaseException as e:
            if stopping(e):
                raise
            return _why_not_restored(e)

    async def _put_away(self):
        """Stop the engine, unless someone's records are open in it: whether it was stopped. What's being asked is answered
        first, as it may be making the first profile."""
        if await asyncio.to_thread(self._engine.folder_holds):
            return False
        inside, self._inside = self._inside, None   # nothing new is asked of it
        try:
            if self._asking and (await asyncio.wait(self._asking, timeout=STOP_SECONDS))[1]:
                raise TimeoutError("a request goes on")
            if await asyncio.to_thread(self._engine.folder_holds):
                return False
            await inside.stop()
            if not inside.ended:
                raise TimeoutError("the engine goes on")
        finally:
            if not inside.ended:
                self._inside = inside
        self._tell(self.news()[0])   # not open any more
        return True
