"""Opening the engine with the keys the app hands over, bringing a backup back, forgetting what was shown, and holding back the
reading of words: the requests the host answers itself.

  POST /host/open      {"keys": [base64, the current one first]}; {} once it's open, or 503 with why: "space", "key" (not on
                       this phone, or not these records'), "newer" (records a newer version made), "damaged" (they can't
                       be opened, and won't be the next time either) or "failed"; and with
                       restored: whether a backup brought back is there now that hasn't opened yet
  POST /host/restore   {"password": what was typed, or null, "replace": whether the person said that the backup is to take the
                       place of what's here}, with the file in its place (main.py); {"keys", "kept", "records"}, kept being
                       whether those keys open the records already here, which then stay (never with replace), and records
                       whether there were any; or 400 with why: "password" (it has one, and this isn't it), "file" or
                       "newer"; 409 while the phone holds records that are open and replace isn't true, or, with why
                       "busy", while the engine opens or another restore runs; 507 with too little room
  POST /host/look      {"password": as for a restore}, with the file in its place; {"said"}: whose records are in the backup and
                       when it was saved, in the engine's words, before the person says that it's to take the place of what's
                       here. It changes nothing, and the records may be open meanwhile; or refused as a restore is
  POST /host/forget    {}, once the pages of documents the engine keeps in memory are gone: the app isn't open to the person
                       any more. It waits for nothing, whatever else goes on, and before the engine is open there are none
  POST /host/words     {"read": whether the app is on the screen}; {}: the engine reads the words in documents only while it
                       is, and an engine that has just opened does. The app asks one of these at a time, so the last one holds

One engine runs at a time, and nothing is restored while one opens or runs. An open asked for meanwhile waits its turn, and
then goes by what it finds: an engine that's open with the same current key is what it asked for. One that's open with
another key is refused, since the app would take its own for the one the records are kept with. A restore never waits: a
second one would clear what the first has just brought back.

No key or password is kept here, and nothing here logs an error's words.
"""
import asyncio, errno, json, logging, os, sqlite3
from base64 import b64decode, b64encode
from collections.abc import Callable

from . import (BROKE_SAID, DAMAGED_SAID, FAILED_SAID, NEWER_RECORDS_SAID, NO_KEY_SAID, NO_ROOM_SAID, NO_SPACE_SAID,
               NOT_RESTORED_SAID, OPEN_RECORDS_SAID, RESTORE_BUSY_SAID, raised)
from . import times
from .inside import STOP_SECONDS, Inside, stopping

log = logging.getLogger(__name__)


def _with_those_behind(error):
    seen = set()
    while error is not None and id(error) not in seen:
        seen.add(id(error))
        yield error
        error = error.__cause__ or error.__context__


def _code(error):
    return getattr(error, "sqlite_errorcode", None) or 0


def no_space(error):
    """Whether error, or one it came from, is a full disk: the system's, or SQLite's."""
    return any(isinstance(e, OSError) and e.errno in (errno.ENOSPC, errno.EDQUOT)
               or _code(e) & 0xff == sqlite3.SQLITE_FULL or _code(e) == sqlite3.SQLITE_IOERR_SHMSIZE
               for e in _with_those_behind(error))


def damaged(error):
    """Whether error, or one it came from, says that the records can't be opened as they are: SQLite does, or the engine
    in SQLite's place, by its plain DatabaseError with no code. One of the kinds below that is a look that failed, which may
    work the next time."""
    return any(_code(e) & 0xff in (sqlite3.SQLITE_CORRUPT, sqlite3.SQLITE_NOTADB)
               or type(e) is sqlite3.DatabaseError and not _code(e) for e in _with_those_behind(error))


class NoKeys(ValueError):
    why = "key"


def _why_not_open(error):
    if no_space(error):   # first: it can be what stopped a key from being tried
        return {"detail": NO_SPACE_SAID, "why": "space"}
    why = getattr(error, "why", None)
    said = {"key": NO_KEY_SAID, "newer": NEWER_RECORDS_SAID}.get(why)
    if said:
        return {"detail": said, "why": why}
    return {"detail": DAMAGED_SAID, "why": "damaged"} if damaged(error) else {"detail": FAILED_SAID, "why": "failed"}


def _why_not_restored(error):
    """(status, answer). The engine's own refusals have words for the person."""
    why, said = getattr(error, "why", None), getattr(error, "said", None)
    if said and why in ("password", "file", "newer"):
        return 400, {"detail": said, "why": why}
    if said and getattr(error, "status", None) == 507:
        return 507, {"detail": said}
    log.error("The restore failed: %s", raised(error))
    return (507, {"detail": NO_ROOM_SAID}) if no_space(error) else (500, {"detail": NOT_RESTORED_SAID})


class Opening:
    """engine: what main.py's load returns. tell sends the app one piece of news. All of it runs in the host's event loop,
    but for the engine's slow work on files."""

    def __init__(self, engine, commit: str, tell: Callable[[dict], None]):
        self._engine, self._commit, self._tell = engine, commit, tell
        self._inside, self._up = None, False   # the last engine started; it was told to run, and not yet to stop
        self._there = None   # what was there as an opening began, until it ends
        self._turn, self._under_way = asyncio.Lock(), 0   # opens and restores, those that wait included
        self._asking = set()   # the tasks that wait for the engine's answer

    def news(self) -> list[dict]:
        """For a new screen. An opening moves the records' folders about, so meanwhile it's what was there before. zone is
        the one Python has, so that the app needn't hand over the same."""
        there = self._there or self._look()
        return [{"event": "loaded", **there, "open": self._is_open, "zone": os.environ.get("TZ")},
                *([self._ready()] if self._is_open else [])]

    @property
    def _is_open(self):
        return self._up and not self._inside.ended

    def _none_runs(self):
        """Raises unless the last engine has ended. One that failed to start, or was told to stop, may take its time."""
        if self._inside and not self._inside.ended:
            raise RuntimeError("the last engine goes on")

    def _look(self):
        return {"records": self._engine.holds_records(), "restored": self._engine.restored_waiting()}

    def _ready(self):
        return {"event": "ready", "engine": self._commit}

    async def ask(self, *request):
        """The engine's answer (Inside.ask)."""
        if not self._is_open:
            raise RuntimeError("the engine isn't open")
        task = asyncio.current_task()
        self._asking.add(task)
        try:
            return await self._inside.ask(*request)
        finally:
            self._asking.discard(task)

    async def answer(self, method: str, path: str, body: bytes, wanted: Callable[[], bool]) -> tuple[int, dict]:
        """(status, answer) for a path under /host/. wanted: whether the screen that asked is still there."""
        if method == "POST" and path == "/host/forget":
            await asyncio.to_thread(self._engine.forget)   # (a page being kept just then holds it up)
            return 200, {}
        if method == "POST" and path == "/host/words":
            read = json.loads(body)["read"]
            if not isinstance(read, bool):
                raise TypeError("read is neither true nor false")
            await asyncio.to_thread(self._engine.read_words, read)
            return 200, {}
        if method != "POST" or path not in ("/host/open", "/host/restore", "/host/look"):
            return 404, {"detail": BROKE_SAID}
        if path != "/host/open" and self._under_way:
            return 409, {"detail": RESTORE_BUSY_SAID, "why": "busy"}
        self._under_way += 1
        try:
            async with self._turn:
                if not wanted():
                    return 500, {"detail": BROKE_SAID}   # to nobody
                return await {"/host/open": self._open, "/host/restore": self._restore, "/host/look": self._look_into}[path](body)
        finally:
            self._under_way -= 1

    async def stop(self):
        if self._is_open:
            await self._inside.stop()

    # with the turn

    async def _open(self, body):
        try:
            keys = [b64decode(k, validate=True) for k in json.loads(body)["keys"]]
            if not keys:
                raise NoKeys
            if not self._is_open:
                await self._start(keys)
            elif not self._engine.opened_with(keys[0]):
                log.error("An open was refused: the engine is open with another key")
                return self._refused({"detail": FAILED_SAID, "why": "failed"})
        except BaseException as e:   # SystemExit: the engine refuses to start
            if stopping(e):
                raise
            log.error("The engine didn't start: %s", raised(e))
            return self._refused(_why_not_open(e))
        self._tell(self._ready())
        return 200, {}

    def _refused(self, why):
        """Looked up now: the opening that failed may have put a restore in place, dropped it or finished with it."""
        try:
            restored = self._engine.restored_waiting()
        except Exception as e:   # then nothing more may be brought back over what's here
            log.error("Whether a restore is there can't be told: %s", raised(e))
            restored = False
        return 503, {**why, "restored": restored}

    async def _start(self, keys):
        self._none_runs()
        self._up = False
        self._there = self._look()
        try:
            times.mark("before_start begins")
            await asyncio.to_thread(self._engine.before_start, keys)
            times.mark("before_start done")
            self._inside = Inside(self._engine.app)
            await self._inside.start()
            times.mark("engine started")
            self._up = True
        finally:
            self._there = None

    async def _restore(self, body):
        try:
            asked = json.loads(body)
            password, replace = asked["password"], asked.get("replace", False)
            if not isinstance(password, str | None):
                raise TypeError("the password isn't text")
            if not isinstance(replace, bool):   # nothing but a plain true may cost anyone their records
                raise TypeError("replace is neither true nor false")
            if self._is_open and not await self._put_away(replace):
                return 409, {"detail": OPEN_RECORDS_SAID}
            self._none_runs()
            keys, kept, records = await asyncio.to_thread(self._engine.restore, password, replace)
            return 200, {"keys": [b64encode(k).decode() for k in keys], "kept": kept, "records": records}
        except BaseException as e:
            if stopping(e):
                raise
            return _why_not_restored(e)

    async def _look_into(self, body):
        try:
            password = json.loads(body)["password"]
            if not isinstance(password, str | None):
                raise TypeError("the password isn't text")
            return 200, {"said": (await asyncio.to_thread(self._engine.look, password))["said"]}
        except BaseException as e:
            if stopping(e):
                raise
            return _why_not_restored(e)

    async def _put_away(self, anyway):
        """Tell the engine to stop, unless someone's records are open in it, or then too with anyway: whether it was told.
        From then on it isn't open, even if it takes longer to end than this waits. What's being asked is answered first, as
        it may be making the first profile."""
        if not anyway and await asyncio.to_thread(self._engine.folder_holds):
            return False
        self._up, stops = False, False   # nothing new is asked of it
        try:
            if self._asking and (await asyncio.wait(self._asking, timeout=STOP_SECONDS))[1]:
                raise TimeoutError("a request goes on")
            stops = anyway or not await asyncio.to_thread(self._engine.folder_holds)
        finally:
            self._up = not stops
        if stops:
            await self._inside.stop()
            self._tell(self.news()[0])   # not open any more
        return stops
