"""Opening the engine and restoring: requests that come together, over test_host.py's made-up engine, then main.py with the
real engine, each time in a process and folder of its own (phone.py). Fictional names only."""
import asyncio, base64, contextlib, errno, io, json, os, queue, re, shutil, signal, sqlite3, tempfile, threading, time, unicodedata
import unittest
from unittest import mock

from phone import PYTHON, Phone
from test_host import KEY, OTHER, READY, SAVED, WAIT, WORDS, Engine, InProcess, MadeUp, b64, loaded   # it finds phone_host
from phone_host import (BROKE_SAID, DAMAGED_SAID, FAILED_SAID, NEWER_RECORDS_SAID, NO_KEY_SAID, NO_ROOM_SAID, NO_SPACE_SAID,
                        NOT_RESTORED_SAID, OPEN_RECORDS_SAID, RESTORE_BUSY_SAID)

PASSWORD = "Zoë keeps 3 blue spoons"
# What the log says after an error's kind: functions by their module's name, with the line. No path has room there
AT = r", at [\w.<>]+:\d+( < [\w.<>]+:\d+){0,7}"


class OneAtATime(InProcess):
    """Opens and restores that come together. Each needs the others' folders to stay as they are."""
    def setUp(self):
        self.going, self.begun = threading.Event(), threading.Event()
        self.addCleanup(self.going.set)
        self.err = io.StringIO()
        self.enterContext(contextlib.redirect_stderr(self.err))
        self.addCleanup(lambda: self.assertNotIn("Ben", self.err.getvalue()))

    def slow(self, result=None):
        """The engine's work, which lasts until going is set."""
        def do(*_):
            self.begun.set()
            self.going.wait(WAIT)
            return result
        return do

    def begins(self):
        self.assertTrue(self.begun.wait(WAIT))
        self.begun.clear()

    def test_a_second_open_waits_and_the_engine_starts_once(self):
        engine = Engine(before_start=self.slow(), opened_with=lambda key: key == KEY)
        host = self.loaded(engine)
        for id, key in enumerate((KEY, KEY, OTHER)):
            self.opens(host, id, key)
        self.begins()
        self.ask(host, 9)   # the bridge isn't held up
        self.assertEqual(self.hear()[1], self.said(9, 500))
        self.going.set()
        # not the key it's open with: the app would keep only that one
        self.assertEqual(self.answers(3)[0], {0: (200, {}), 1: (200, {}),
                                              2: (503, {"detail": FAILED_SAID, "why": "failed", "restored": False})})
        self.assertEqual(engine.app.starts, 1)

    def test_after_an_open_that_failed_the_one_that_waited_has_its_try(self):
        def before_start(keys):
            self.slow()()
            if keys == [KEY]:
                raise OSError(errno.ENOSPC, WORDS)
        engine = Engine(before_start=before_start)
        host = self.loaded(engine)
        self.opens(host, 0)
        self.opens(host, 1, OTHER)
        self.going.set()
        no = 503, {"detail": NO_SPACE_SAID, "why": "space", "restored": False}
        self.assertEqual(self.answers(2), ({0: no, 1: (200, {})}, [READY]))
        self.assertEqual(engine.app.starts, 1)

    def test_the_pages_kept_go_at_once_whatever_else_goes_on(self):   # at the lock
        engine = Engine(before_start=self.slow())
        host = self.loaded(engine)
        self.opens(host, 0)
        self.begins()
        self.ask(host, 1, path="/host/forget")
        self.assertEqual(self.answers(1), ({1: (200, {})}, []))
        self.assertEqual(engine.forgot, 1)
        self.going.set()
        self.assertEqual(self.answers(1)[0], {0: (200, {})})

    def test_pages_that_cannot_go_are_no_yes(self):
        def forget():
            raise OSError(WORDS)
        host = self.loaded(Engine(forget=forget))
        self.ask(host, 1, path="/host/forget")
        self.assertEqual(self.answers(1)[0], {1: (500, {"detail": BROKE_SAID})})
        self.assertRegex(self.err.getvalue(), rf"^A request failed: OSError{AT}\n$")
        self.assertNotIn(WORDS, self.err.getvalue())

    def test_words_are_read_only_as_the_app_says_whatever_else_goes_on(self):
        engine = Engine(before_start=self.slow())
        host = self.loaded(engine)
        self.opens(host, 0)
        self.begins()
        for id, read in ((1, False), (2, True)):
            self.ask(host, id, json.dumps({"read": read}).encode(), path="/host/words")
            self.assertEqual(self.answers(1), ({id: (200, {})}, []))
            self.assertIs(engine.reads, read)
        for id, odd in ((3, {"read": "no"}), (4, {}), (5, {"read": None})):
            self.ask(host, id, json.dumps(odd).encode(), path="/host/words")
            self.assertEqual(self.answers(1)[0], {id: (500, {"detail": BROKE_SAID})})
        self.assertIs(engine.reads, True)

    def test_a_restore_while_it_opens_is_refused(self):
        engine = Engine(before_start=self.slow())
        host = self.loaded(engine)
        self.opens(host, 0)
        self.begins()
        self.restores(host, 1)
        self.assertEqual(self.answers(1)[0], {1: (409, {"detail": RESTORE_BUSY_SAID, "why": "busy"})})
        self.going.set()
        self.assertEqual(self.answers(1)[0], {0: (200, {})})
        self.assertEqual(engine.restores, 0)

    def test_during_a_restore_another_is_refused_and_an_open_waits(self):
        engine = Engine(restore=self.slow(([OTHER, KEY], False, False)))
        host = self.loaded(engine)
        self.restores(host, 0)
        self.begins()
        self.opens(host, 1, OTHER)
        self.restores(host, 2)
        self.assertEqual(self.answers(1)[0], {2: (409, {"detail": RESTORE_BUSY_SAID, "why": "busy"})})
        self.assertEqual(engine.app.starts, 0)
        self.going.set()
        self.assertEqual(self.answers(2), ({0: (200, {"keys": b64(OTHER, KEY), "kept": False, "records": False}),
                                            1: (200, {})}, [READY]))
        self.assertEqual(engine.app.starts, 1)

    def test_a_profile_being_made_as_a_restore_is_asked_for_is_not_lost(self):
        asked, going = threading.Event(), threading.Event()

        async def answer(body):
            asked.set()
            while not going.is_set():
                await asyncio.sleep(0.01)
            engine.records = True
            return b""
        engine = Engine(MadeUp(answer))
        host = self.loaded(engine)
        self.opens(host, 0)
        self.answers(1)
        self.ask(host, 1)
        self.assertTrue(asked.wait(WAIT))
        self.restores(host, 2)
        time.sleep(0.1)
        self.ask(host, 3)   # nothing new gets in
        self.assertEqual(self.hear()[1], self.said(3, 500))
        going.set()
        self.assertEqual(self.hear()[1], {"id": 1, "status": 200, "type": "text/plain"})
        self.assertEqual(self.answers(1), ({2: (409, {"detail": OPEN_RECORDS_SAID})}, []))
        self.assertEqual(engine.restores, 0)
        self.ask(host, 4)   # still open, and started once
        self.assertEqual(self.hear()[1]["status"], 200)
        self.assertEqual(engine.app.starts, 1)

    def test_an_engine_that_is_slow_to_stop_is_neither_open_nor_run_beside_another(self):
        ending, ended = threading.Event(), threading.Event()
        self.addCleanup(ending.set)

        class Slow(MadeUp):
            async def __call__(self, scope, receive, send):
                if scope["type"] != "lifespan":
                    return await super().__call__(scope, receive, send)
                await receive()
                self.starts += 1
                await send({"type": "lifespan.startup.complete"})
                await receive()
                while not ending.is_set():
                    await asyncio.sleep(0.01)
                ended.set()
        failed = 503, {"detail": FAILED_SAID, "why": "failed", "restored": False}
        engine = Engine(Slow())
        with mock.patch("phone_host.inside.STOP_SECONDS", 0.1):
            host = self.loaded(engine)
            self.opens(host, 0)
            self.answers(1)
            self.restores(host, 1)
            self.assertEqual(self.answers(1), ({1: (500, {"detail": NOT_RESTORED_SAID})}, [loaded()]))
            for id in (2, 4):   # before it has ended, a new screen's too
                self.opens(host, id)
                self.assertEqual(self.answers(1), ({id: failed}, []))
                self.restores(host, id + 1)
                self.assertEqual(self.answers(1), ({id + 1: (500, {"detail": NOT_RESTORED_SAID})}, []))
            self.assertEqual((engine.restores, engine.app.starts), (0, 1))
            ending.set()
            self.assertTrue(ended.wait(WAIT))
            self.ask(host, 6)
            self.assertEqual(self.answers(1)[0], {6: (500, {"detail": BROKE_SAID})})
            self.opens(host, 7)   # a new one
            self.assertEqual(self.answers(1), ({7: (200, {})}, [READY]))
            self.assertEqual(engine.app.starts, 2)

    def test_an_engine_that_ended_by_itself_is_not_open(self):
        end, ended = threading.Event(), threading.Event()

        class Ends(MadeUp):
            async def __call__(self, scope, receive, send):
                await receive()
                self.starts += 1
                await send({"type": "lifespan.startup.complete"})
                while not end.is_set():
                    await asyncio.sleep(0.01)
                ended.set()
        engine = Engine(Ends())
        host = self.loaded(engine)
        self.opens(host, 0)
        self.answers(1)
        end.set()
        self.assertTrue(ended.wait(WAIT))
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, loaded()))
        self.ask(host, 1, port=2)
        self.assertEqual(self.answers(1), ({1: (500, {"detail": BROKE_SAID})}, []))
        end.clear()
        self.opens(host, 2, port=2)
        self.assertEqual(self.answers(1), ({2: (200, {})}, [READY]))
        self.assertEqual(engine.app.starts, 2)
        end.set()

    def test_a_start_that_failed_but_goes_on_has_none_beside_it(self):
        ending, ended = threading.Event(), threading.Event()
        self.addCleanup(ending.set)

        class Lingers(MadeUp):
            alive = most = 0

            async def __call__(self, scope, receive, send):
                await receive()
                self.alive += 1
                self.most = max(self.most, self.alive)
                self.starts += 1
                if self.starts == 1:
                    await send({"type": "lifespan.startup.failed"})
                    while not ending.is_set():
                        await asyncio.sleep(0.01)
                else:
                    await send({"type": "lifespan.startup.complete"})
                    await receive()
                self.alive -= 1
                ended.set()
        engine = Engine(Lingers())
        with mock.patch("phone_host.inside.STOP_SECONDS", 0.1):
            host = self.loaded(engine)
            for id in (0, 1):
                self.opens(host, id)
                self.assertEqual(self.answers(1)[0], {id: (503, {"detail": FAILED_SAID, "why": "failed", "restored": False})})
            self.restores(host, 2)
            self.assertEqual(self.answers(1)[0], {2: (500, {"detail": NOT_RESTORED_SAID})})
            self.assertEqual((engine.app.starts, engine.restores), (1, 0))
            ending.set()
            self.assertTrue(ended.wait(WAIT))
            self.opens(host, 3)
            self.assertEqual(self.answers(1)[0], {3: (200, {})})
        self.assertEqual((engine.app.starts, engine.app.most), (2, 1))

    def test_a_new_screen_while_it_opens_is_told_what_was_there_then_ready(self):
        engine = Engine()
        engine.records = True

        def before_start(keys):
            engine.keys, engine.records = keys, False   # its folders are being moved
            self.slow()()
            engine.records = True
        engine.before_start = before_start
        host = self.loaded(engine)
        self.opens(host, 0)
        self.begins()
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, loaded(records=True)))
        self.opens(host, 1, port=2)
        self.going.set()
        self.assertEqual(self.answers(1)[0], {1: (200, {})})
        self.assertEqual(engine.app.starts, 1)

    def test_an_open_whose_screen_is_gone_when_its_turn_comes_is_not_run(self):   # it may have an older key
        engine = Engine(restore=self.slow(([OTHER], False, False)))
        host = self.loaded(engine)
        self.restores(host, 0)
        self.begins()
        self.opens(host, 1)
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, loaded()))
        self.opens(host, 1, OTHER, port=2)
        self.going.set()
        self.assertEqual(self.answers(1)[0], {1: (200, {})})
        self.assertEqual((engine.app.starts, engine.keys), (1, [OTHER]))

    def test_a_body_that_is_not_what_it_should_be(self):
        engine = Engine()
        host = self.loaded(engine)
        self.addCleanup(lambda: self.assertNotIn(b64(KEY)[0][:8], self.err.getvalue()))
        bad = [b"", b"Ben {", b"[1]", b"\xff", b"[" * 100000, b'{"keys": 3}', b'{"keys": [3]}', b'{"keys": ["Ben"]}',
               b'{"keys": ["\\ud800"]}', b'{"password": 3}', b'{"password": ["Ben"]}', b'{"password": false}', b'{}']
        for n, body in enumerate(bad):
            self.ask(host, n, body, path="/host/open")
            self.assertEqual(self.answers(1)[0], {n: (503, {"detail": FAILED_SAID, "why": "failed", "restored": False})}, body[:20])
            self.ask(host, n, body, path="/host/restore")
            self.assertEqual(self.answers(1)[0], {n: (500, {"detail": NOT_RESTORED_SAID})}, body[:20])
        for path in ("/host/", "/host/close", "/host/open/"):   # none of the engine's
            self.ask(host, 99, path=path)
            self.assertEqual(self.answers(1)[0], {99: (404, {"detail": BROKE_SAID})})
        self.assertEqual((engine.app.starts, engine.restores), (0, 0))

    def test_why_a_restore_was_refused(self):
        class Said(Exception):   # as the engine's CannotRestore and NoRoom are
            def __init__(self, said, **has):
                self.said = said
                self.__dict__.update(has)
        for error, status, answer in (
                (Said("Not that.", why="password"), 400, {"detail": "Not that.", "why": "password"}),
                (Said("Not one.", why="file"), 400, {"detail": "Not one.", "why": "file"}),
                (Said("Newer.", why="newer"), 400, {"detail": "Newer.", "why": "newer"}),
                (Said("3 GB.", status=507), 507, {"detail": "3 GB."}),
                (OSError(errno.ENOSPC, WORDS), 507, {"detail": NO_ROOM_SAID}),
                (OSError(errno.EIO, WORDS), 500, {"detail": NOT_RESTORED_SAID}),
                (SystemExit(WORDS), 500, {"detail": NOT_RESTORED_SAID})):
            def restore(password, replace, error=error):
                raise error
            self.restores(self.loaded(Engine(restore=restore)), 1)
            self.assertEqual(self.answers(1)[0], {1: (status, answer)})

    def test_the_password_reaches_the_engine_as_typed_or_as_none(self):
        engine = Engine(restore=mock.Mock(return_value=([OTHER], False, False)))
        host = self.loaded(engine)
        for n, typed in enumerate((None, "", " Zoe\u0308 and 3 spoons ")):
            self.ask(host, n, json.dumps({"password": typed}).encode(), path="/host/restore")
            self.assertEqual(self.answers(1)[0], {n: (200, {"keys": b64(OTHER), "kept": False, "records": False})})
        self.assertEqual(engine.restore.mock_calls, [mock.call(None, False), mock.call("", False),
                                                     mock.call(" Zoe\u0308 and 3 spoons ", False)])

    def test_a_restore_says_whether_the_records_here_were_kept_and_whether_there_were_any(self):
        for kept, records in ((True, True), (False, True), (False, False)):
            self.restores(self.loaded(Engine(restore=lambda password, replace: ([OTHER, KEY], kept, records))), 1)
            self.assertEqual(self.answers(1)[0], {1: (200, {"keys": b64(OTHER, KEY), "kept": kept, "records": records})})

    def test_only_a_restore_that_says_so_replaces_and_only_true_says_so(self):
        engine = Engine(restore=mock.Mock(return_value=([OTHER], False, True)))
        host = self.loaded(engine)
        for n, said in enumerate(({}, {"replace": False}, {"replace": True})):
            self.ask(host, n, json.dumps({"password": None, **said}).encode(), path="/host/restore")
            self.assertEqual(self.answers(1)[0][n][0], 200)
        self.assertEqual(engine.restore.mock_calls, [mock.call(None, False), mock.call(None, False), mock.call(None, True)])
        for n, wrong in enumerate((1, "true", None, [True]), 3):
            self.ask(host, n, json.dumps({"password": None, "replace": wrong}).encode(), path="/host/restore")
            self.assertEqual(self.answers(1)[0], {n: (500, {"detail": NOT_RESTORED_SAID})})
        self.assertEqual(engine.restore.call_count, 3)

    def looks(self, host, id, body=None):
        self.ask(host, id, json.dumps({"password": None} if body is None else body).encode(), path="/host/look")

    def test_whose_a_backup_is_is_said_while_the_records_stay_open(self):
        engine = Engine(look=mock.Mock(return_value={"names": ["Zoë"], "more": 0, "saved": "2026-12-25T18:02", "said": SAVED}))
        engine.records = True
        host = self.loaded(engine)
        self.looks(host, 0)   # also before it's open
        self.assertEqual(self.answers(1), ({0: (200, {"said": SAVED})}, []))
        self.opens(host, 1)
        self.answers(1)
        self.looks(host, 2, {"password": " 3 spoons "})
        self.assertEqual(self.answers(1), ({2: (200, {"said": SAVED})}, []))   # nothing of an engine that stopped
        self.assertEqual(engine.look.mock_calls, [mock.call(None), mock.call(" 3 spoons ")])
        self.assertEqual((engine.restores, engine.app.starts), (0, 1))

    def test_a_look_is_refused_as_a_restore_is(self):
        class Said(Exception):
            said, why = "Not one.", "file"
        for n, (error, answer) in enumerate(((Said(), (400, {"detail": "Not one.", "why": "file"})),
                                             (OSError(errno.ENOSPC, WORDS), (507, {"detail": NO_ROOM_SAID})),
                                             (FileNotFoundError(WORDS), (500, {"detail": NOT_RESTORED_SAID})))):
            self.looks(self.loaded(Engine(look=mock.Mock(side_effect=error))), n)
            self.assertEqual(self.answers(1)[0], {n: answer})
        engine = Engine(look=mock.Mock())
        self.looks(self.loaded(engine), 1, {"password": 3})
        self.assertEqual(self.answers(1)[0], {1: (500, {"detail": NOT_RESTORED_SAID})})
        engine.look.assert_not_called()

    def test_during_a_restore_there_is_no_look(self):   # it would read the file as that goes
        engine = Engine(restore=self.slow(([OTHER], False, False)), look=mock.Mock())
        host = self.loaded(engine)
        self.restores(host, 0)
        self.begins()
        self.looks(host, 1)
        self.assertEqual(self.answers(1)[0], {1: (409, {"detail": RESTORE_BUSY_SAID, "why": "busy"})})
        self.going.set()
        self.answers(1)
        engine.look.assert_not_called()

    def test_open_records_are_put_away_for_a_restore_that_replaces_them(self):
        engine = Engine(restore=mock.Mock(return_value=([OTHER], False, True)))
        engine.records = True
        host = self.loaded(engine)
        self.opens(host, 0)
        self.answers(1)
        self.restores(host, 1)
        self.assertEqual(self.answers(1), ({1: (409, {"detail": OPEN_RECORDS_SAID})}, []))
        self.assertEqual(engine.restore.call_count, 0)
        self.ask(host, 2, json.dumps({"password": None, "replace": True}).encode(), path="/host/restore")
        self.assertEqual(self.answers(1), ({2: (200, {"keys": b64(OTHER), "kept": False, "records": True})},
                                           [loaded(records=True)]))   # stopped first
        self.ask(host, 3)
        self.assertEqual(self.answers(1)[0], {3: (500, {"detail": BROKE_SAID})})

    def test_a_request_that_does_not_end_stops_a_restore_that_replaces_too(self):
        asked, going = threading.Event(), threading.Event()

        async def answer(body):
            asked.set()
            while not going.is_set():
                await asyncio.sleep(0.01)
            return b""
        engine = Engine(MadeUp(answer))
        engine.records = True
        with mock.patch("phone_host.opening.STOP_SECONDS", 0.1):
            host = self.loaded(engine)
            self.opens(host, 0)
            self.answers(1)
            self.ask(host, 1)
            self.assertTrue(asked.wait(WAIT))
            self.ask(host, 2, json.dumps({"password": None, "replace": True}).encode(), path="/host/restore")
            self.assertEqual(self.answers(1), ({2: (500, {"detail": NOT_RESTORED_SAID})}, []))
        self.assertEqual(engine.restores, 0)
        going.set()
        self.assertEqual(self.hear()[1]["id"], 1)
        self.ask(host, 3)   # it's open as before
        self.assertEqual(self.hear()[1]["status"], 200)

    def test_damage_is_told_by_its_kind(self):
        def error(kind, code=None, behind=None):
            it = kind(WORDS)
            it.__cause__ = behind
            if code is not None:
                it.sqlite_errorcode = code
            return it
        damaged = {"detail": DAMAGED_SAID, "why": "damaged"}
        failed = {"detail": FAILED_SAID, "why": "failed"}
        for e, said in (
                (error(sqlite3.DatabaseError), damaged),   # as the engine says it itself
                (error(sqlite3.DatabaseError, sqlite3.SQLITE_CORRUPT), damaged),
                (error(sqlite3.DatabaseError, sqlite3.SQLITE_NOTADB), damaged),
                (error(sqlite3.OperationalError, sqlite3.SQLITE_CORRUPT | 2 << 8), damaged),   # one of its finer codes
                (error(SystemExit, behind=error(sqlite3.DatabaseError)), damaged),
                (error(sqlite3.OperationalError), failed),   # it couldn't be looked at, which may pass
                (error(sqlite3.OperationalError, sqlite3.SQLITE_IOERR), failed),
                (error(sqlite3.DatabaseError, sqlite3.SQLITE_AUTH), failed),
                (error(sqlite3.IntegrityError), failed),
                (error(sqlite3.DatabaseError, sqlite3.SQLITE_FULL), {"detail": NO_SPACE_SAID, "why": "space"})):
            self.opens(self.loaded(Engine(before_start=mock.Mock(side_effect=e))), 1)
            self.assertEqual(self.answers(1)[0], {1: (503, {**said, "restored": False})}, repr(e.__class__))

    def test_a_refused_open_says_whether_a_restore_is_there_now(self):   # not as it was before
        for before, after in ((True, False), (False, True)):
            def before_start(keys, after=after):
                engine.restored = after
                raise OSError(errno.EIO, WORDS)
            engine = Engine(before_start=before_start)
            engine.restored = before
            self.opens(self.loaded(engine), 1)
            self.assertEqual(self.answers(1)[0], {1: (503, {"detail": FAILED_SAID, "why": "failed", "restored": after})})

    def test_a_refused_open_is_answered_though_that_cannot_be_told(self):
        engine = Engine(before_start=mock.Mock(side_effect=OSError(errno.ENOSPC, WORDS)),
                        restored_waiting=mock.Mock(side_effect=[False, False, OSError(errno.EIO, WORDS)]))
        self.opens(self.loaded(engine), 1)
        self.assertEqual(self.answers(1)[0], {1: (503, {"detail": NO_SPACE_SAID, "why": "space", "restored": False})})

    def test_what_is_there_cannot_be_told(self):   # and the next screen is told
        engine = Engine(restored_waiting=mock.Mock(side_effect=[OSError(errno.EIO, WORDS), False]))
        host = self.host(lambda: engine)
        self.assertEqual(self.hear()[:2], (1, {"event": "failed", "said": FAILED_SAID}))
        host.restarted({"engine": 2})
        self.assertEqual(self.hear()[:2], (2, loaded()))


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
# A restore stops as it writes the unpacked archive, until there's a file at {go}.
WAITS = """
import os, sys, time
def hook(event, args):
    if event == "open" and str(args[0]).endswith("/archive"):
        open({begun!r}, "w").close()
        while not os.path.exists({go!r}):
            time.sleep(0.01)
sys.addaudithook(hook)
"""
# Each time there's a file {go} and the next number: the day the engine takes a reading for, and its today at that moment.
DAYS = """
import itertools, os, sys, threading, time
def say():
    for n in itertools.count():
        while not os.path.exists({go!r} + str(n)):
            time.sleep(0.01)
        from server import clock, summary
        clock.start("2026-12-25T04:30:00+00:00")
        print("DAYS", summary.local_day("2026-12-25T04:30:00Z"), clock.today(), os.environ.get("TZ"), file=sys.stderr, flush=True)
threading.Thread(target=say, daemon=True).start()
"""
ZONE_SAID = "The phone's time zone isn't known\n"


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

    def phone(self, home, first="", **how):
        phone = Phone(home, first, **how)
        self.addCleanup(self.over, phone, home)
        return phone

    def over(self, phone, home):
        """Whatever the test did, no key, name or path is in the log."""
        if phone.process.poll() is None:
            phone.kill()
        said = "".join(phone.err + phone.out)
        for secret in (home, "Ben", PASSWORD, "Fairweather", *b64(KEY, OTHER), KEY.decode(), OTHER.decode(), KEY.hex(),
                       "Traceback"):
            self.assertNotIn(secret, said)

    def loaded(self, home, first="", **there):
        """A phone whose engine is in memory, not open, with there on it (loaded)."""
        phone = self.phone(home, first)
        self.assertEqual(phone.hear(), (phone.port, loaded(**there), b""), "".join(phone.err))
        return phone

    def ready(self, home, first="", keys=(KEY,), **there):
        phone = self.loaded(home, first, **there)
        self.assertEqual(phone.open(*keys), (200, {}), "".join(phone.err))
        self.assertEqual([news["event"] for news in phone.told], ["ready"])
        return phone

    def refused(self, phone, said, why, *keys, restored=False):
        self.assertEqual(phone.open(*keys), (503, {"detail": said, "why": why, "restored": restored}), "".join(phone.err))

    def names(self, phone):
        status, me = phone.ask("GET", "/api/me")
        self.assertEqual(status, 200)
        return [p["name"] for p in me["profiles"]]

    def quiet(self, phone):
        """Nothing on standard output but the versions, once, and nothing at all on standard error."""
        self.assertEqual("".join(phone.err), "")
        self.assertEqual(len(phone.out), 1, phone.out)
        self.assertRegex(phone.out[0], r"^Python 3\.14\.\S+, SQLite \S+, cryptography 48\.0\.0, OpenSSL \d\S+ .*\n$")

    def test_loaded_says_what_is_there_and_nothing_is_made_before_open(self):
        home = self.folder()
        phone = self.loaded(home)
        self.assertEqual(sorted(os.listdir(os.path.join(home, "sanguity"))), ["records", "tmp"])
        phone.kill()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        self.loaded(home, records=True)

    def test_open_then_ready_then_a_profile(self):
        phone = self.loaded(self.folder())
        self.assertEqual(phone.open(KEY), (200, {}))
        with open(os.path.join(PYTHON, "..", "engine.txt"), encoding="ascii") as f:
            engine = f.read().strip()
        if os.path.exists(os.path.join(PYTHON, "engine", "draft.txt")):   # scripts/fetch_engine.sh: it's no release
            engine += " (draft)"
        self.assertEqual(phone.told, [{"event": "ready", "engine": engine}])
        self.assertEqual(self.names(phone), [])
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": "Ben"})[0], 200)
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.quiet(phone)

    def test_a_dose_sent_twice_is_logged_once_and_is_there_after_the_app_was_killed(self):
        with open(os.path.join(PYTHON, "..", "integration_test", "medications_backup.dart"), encoding="ascii") as f:
            file = base64.b64decode("".join(re.findall(r"^    '(.+)'", f.read(), re.M)))
        home = self.folder()
        phone = self.loaded(home)
        with open(os.path.join(home, "sanguity", "tmp", "incoming.sanguity"), "wb") as f:
            f.write(file)
        status, back = phone.ask("POST", "/host/restore", {"password": None})
        self.assertEqual((status, back.get("kept")), (200, False))
        keys = [base64.b64decode(k) for k in back["keys"]]
        self.assertEqual(phone.open(*keys), (200, {}))
        pid = phone.ask("GET", "/api/me")[1]["profiles"][0]["id"]
        meds, doses = f"/api/profiles/{pid}/phone/medications", f"/api/profiles/{pid}/phone/doses"
        row = phone.ask("GET", meds)[1]["any_time"][0]
        dose = {"dose": row["id"], "state": "taken", "seen": row["seen"]}
        first, again = (phone.ask("POST", doses, dose, once="one tap") for _ in range(2))
        self.assertEqual((first[0], again), (201, first))
        status, other = phone.ask("POST", doses, dose, once="another tap")   # that knows nothing of the first
        self.assertEqual((status, len(other["doses"])), (409, 1))
        phone.kill()
        phone = self.loaded(home, records=True)
        self.assertEqual(phone.open(*keys), (200, {}))
        self.assertEqual([d["id"] for d in phone.ask("GET", meds)[1]["any_time"][0]["logged"]], [first[1]["logged_id"]])

    def test_a_lock_forgets_the_pages_kept(self):
        home = self.folder()
        phone = self.loaded(home, """
import threading, time, sys
def later():   # one page kept, and then whether it still is
    while not hasattr(sys.modules.get("server.phone_documents"), "forget"):
        time.sleep(0.01)
    kept = sys.modules["server.phone_documents"]._pictures
    kept["one"] = b"a page"
    print("KEPT", file=sys.stderr, flush=True)
    while kept:
        time.sleep(0.01)
    print("GONE", file=sys.stderr, flush=True)
threading.Thread(target=later, daemon=True).start()
""")
        self.assertEqual(self.said_by(phone, "KEPT"), "KEPT\n")
        self.assertEqual(phone.ask("POST", "/host/forget"), (200, {}))   # not open yet: nothing to refuse
        self.assertEqual(self.said_by(phone, "GONE"), "KEPT\nGONE\n")

    def test_the_engine_reads_words_only_while_the_app_is_on_the_screen(self):
        home = self.folder()
        phone = self.loaded(home, """
import threading, time, sys
def later():
    while not getattr(sys.modules.get("server.phone_words"), "_thread", None):
        time.sleep(0.01)
    paused = sys.modules["server.phone_words"]._paused
    for says in ("READS", "HOLDS", "READS AGAIN"):
        while paused.is_set() != (says == "HOLDS"):
            time.sleep(0.01)
        print(says, file=sys.stderr, flush=True)
threading.Thread(target=later, daemon=True).start()
""")
        self.assertEqual(phone.open(KEY), (200, {}))
        self.said_by(phone, "READS")
        for read, says in ((False, "HOLDS"), (True, "READS AGAIN")):
            self.assertEqual(phone.ask("POST", "/host/words", {"read": read}), (200, {}))
            self.assertIn(says, self.said_by(phone, says))

    def said_by(self, phone, last):
        end = time.monotonic() + WAIT
        while last not in "".join(phone.err) and time.monotonic() < end:
            time.sleep(0.01)
        return "".join(phone.err)

    def test_the_next_start_needs_the_same_key(self):   # stopped as a phone does: killed
        home = self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        phone = self.loaded(home, records=True)
        self.refused(phone, NO_KEY_SAID, "key")
        self.refused(phone, NO_KEY_SAID, "key", OTHER)
        self.assertEqual(phone.open(KEY), (200, {}))
        self.assertEqual(self.names(phone), ["Ben"])
        self.refused(phone, FAILED_SAID, "failed", OTHER)   # it's open, but not with that one
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.assertEqual(os.listdir(home), ["sanguity"])
        self.assertRegex("".join(phone.err), rf"^The engine didn't start: NoKeys{AT}\nThe engine didn't start: NoKey{AT}\n"
                                             r"An open was refused: the engine is open with another key\n$")

    def test_a_new_first_key_then_opens_what_is_there(self):   # as after a restore: the new one, then the old
        home = self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        self.ready(home, keys=(OTHER, KEY), records=True).kill()
        self.assertEqual(self.names(self.ready(home, keys=(OTHER,), records=True)), ["Ben"])

    def test_an_open_that_failed_can_be_tried_again(self):
        phone = self.loaded(self.folder(), BREAKS.format(times=1, error=f"OSError({errno.ENOSPC}, {WORDS!r})"))
        self.refused(phone, NO_SPACE_SAID, "space", KEY)
        self.assertEqual(phone.open(KEY), (200, {}))
        self.assertEqual(self.names(phone), [])

    def test_a_newer_database(self):
        home = self.folder()
        self.ready(home).kill()
        with contextlib.closing(sqlite3.connect(self.database(home))) as db:
            db.execute("PRAGMA user_version=99999")
        self.refused(self.loaded(home), NEWER_RECORDS_SAID, "newer", KEY)

    def test_a_lost_database_is_no_new_start(self):
        home = self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        for end in ("", "-wal", "-shm"):
            with contextlib.suppress(FileNotFoundError):
                os.remove(self.database(home) + end)
        self.refused(self.loaded(home, records=True), DAMAGED_SAID, "damaged", KEY)
        self.assertFalse(os.path.exists(self.database(home)))

    def database(self, home):
        return os.path.join(home, "sanguity", "data", "sanguity.db")

    def backed_up(self, password=None):
        """A backup of a phone with a profile, Zoë, whose key is OTHER."""
        home = self.folder()
        phone = self.ready(home, keys=(OTHER,))
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": "Zoë"})[0], 200)
        if password:
            self.assertEqual(phone.ask("POST", "/api/phone/backup/password", {"password": password})[0], 200)
        status, file = phone.ask("POST", "/api/phone/backup")
        self.assertEqual(status, 200, file)
        phone.kill()
        return os.path.join(home, "sanguity", "tmp", "backup", file["name"])

    def incoming(self, home, file):
        """The app's copy of the file picked, where the host looks for it."""
        return shutil.copy(file, os.path.join(home, "sanguity", "tmp", "incoming.sanguity"))

    def restore(self, phone, password=None, replace=False):
        return phone.ask("POST", "/host/restore", {"password": password, "replace": replace})

    def test_a_look_says_whose_a_backup_is_and_changes_nothing(self):
        """With the records open that it's to replace: they're there still, as is the copy, which the restore then takes."""
        file, home = self.backed_up(PASSWORD), self.folder()
        phone = self.ready(home)
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": "Ben"})[0], 200)
        copy = self.incoming(home, file)
        self.assertEqual([phone.ask("POST", "/host/look", {"password": tried})[1]["why"] for tried in (None, "another")], ["password"] * 2)
        status, told = phone.ask("POST", "/host/look", {"password": PASSWORD})
        self.assertEqual((status, list(told)), (200, ["said"]))
        self.assertRegex(told["said"], "^This backup has the records of “Zoë”[.] It was saved on ")
        self.assertEqual((self.names(phone), os.path.exists(copy)), (["Ben"], True))
        self.assertEqual(self.restore(phone, PASSWORD, replace=True)[0], 200)

    def test_back_up_restore_on_an_empty_phone_and_compare(self):
        file, home = self.backed_up(), self.folder()
        phone = self.loaded(home)
        self.incoming(home, file)
        self.assertEqual(self.restore(phone), (200, {"keys": b64(OTHER), "kept": False, "records": False}))
        self.assertEqual(phone.told, [])   # it was never open
        # the same again, with the file gone, takes nothing back
        self.assertEqual(self.restore(phone), (500, {"detail": NOT_RESTORED_SAID}))
        phone.kill()   # the keys kept, and not opened yet
        phone = self.ready(home, keys=(OTHER,), restored=True)
        self.assertEqual(self.names(phone), ["Zoë"])
        self.assertFalse(phone.ask("GET", "/api/phone/backup")[1]["password"])
        phone.kill()
        self.quiet(phone)
        self.loaded(home, records=True)

    def test_a_backup_with_a_password(self):
        file, home = self.backed_up(PASSWORD), self.folder()
        phone = self.loaded(home)
        self.incoming(home, file)
        for typed, said in ((None, "This backup has a password."), ("", "This backup has a password."),
                            (PASSWORD.lower(), "That password doesn't open this backup. Capital letters and spaces count.")):
            self.assertEqual(self.restore(phone, typed), (400, {"detail": said, "why": "password"}))
        # as another kind of phone types it: the accent apart, and a space after it
        typed = unicodedata.normalize("NFD", PASSWORD) + " "
        self.assertNotEqual(typed.strip(), PASSWORD)
        self.assertEqual(self.restore(phone, typed), (200, {"keys": b64(OTHER), "kept": False, "records": False}))
        self.assertEqual(phone.open(OTHER), (200, {}))
        self.assertEqual(self.names(phone), ["Zoë"])
        self.assertEqual(phone.ask("GET", "/api/phone/backup/password"), (200, {"password": PASSWORD}))
        self.assertIs(phone.ask("DELETE", "/api/phone/backup/password")[1]["password"], False)
        phone.kill()
        self.quiet(phone)

    def test_restore_after_a_refused_name(self):
        file, home = self.backed_up(PASSWORD), self.folder()
        phone = self.ready(home)
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": ""})[0], 400)
        self.incoming(home, file)
        phone.told.clear()
        self.assertEqual(self.restore(phone)[1]["why"], "password")   # and the file is still there
        self.assertEqual(phone.told, [loaded()])
        self.assertEqual(phone.ask("GET", "/api/me")[0], 500)   # so it isn't open
        self.assertEqual(self.restore(phone, PASSWORD), (200, {"keys": b64(OTHER), "kept": False, "records": False}))
        self.assertEqual(phone.open(OTHER, KEY), (200, {}))   # the same process, started again
        self.assertEqual(self.names(phone), ["Zoë"])
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": "Ben"})[0], 200)
        phone.kill()
        self.assertEqual(sorted(self.names(self.ready(home, keys=(OTHER, KEY), records=True))), ["Ben", "Zoë"])

    def test_restore_after_the_last_profile_was_deleted(self):
        file, home = self.backed_up(), self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        self.incoming(home, file)
        self.assertEqual(self.restore(phone)[0], 409)
        with contextlib.closing(sqlite3.connect(self.database(home), isolation_level=None)) as db:
            db.execute("DELETE FROM profiles")   # its folder stays, as when a deletion is stopped part-way
        self.assertEqual(self.restore(phone), (200, {"keys": b64(OTHER), "kept": False, "records": True}))
        self.assertEqual(phone.open(OTHER, KEY), (200, {}))
        self.assertEqual(self.names(phone), ["Zoë"])

    def test_restore_over_open_records_is_refused(self):
        file, home = self.backed_up(), self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        copy = self.incoming(home, file)
        phone.told.clear()
        self.assertEqual(self.restore(phone), (409, {"detail": OPEN_RECORDS_SAID}))
        self.assertEqual((self.names(phone), phone.told), (["Ben"], []))   # still open
        self.assertTrue(os.path.exists(copy))
        phone.kill()
        self.assertEqual(self.names(self.ready(home, records=True)), ["Ben"])

    def test_a_restore_that_replaces_takes_the_place_of_open_records(self):
        file, home = self.backed_up(), self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        with open(self.incoming(home, file), "wb") as f:
            f.write(b"Ben")
        status, said = self.restore(phone, replace=True)   # one that can't be used changes nothing
        self.assertEqual((status, said["why"]), (400, "file"))
        self.assertEqual(phone.open(KEY), (200, {}))
        self.assertEqual(self.names(phone), ["Ben"])
        self.incoming(home, file)
        self.assertEqual(self.restore(phone, replace=True), (200, {"keys": b64(OTHER), "kept": False, "records": True}))
        self.assertEqual(phone.open(OTHER, KEY), (200, {}))
        self.assertEqual(self.names(phone), ["Zoë"])

    def test_a_backup_with_the_same_key_replaces_damaged_records_only_once_that_was_said(self):
        file = self.backed_up()
        home = os.path.abspath(os.path.join(file, *[".."] * 4))
        file = shutil.copy(file, self.folder())
        with open(self.database(home), "r+b") as f:
            f.seek(4096)
            f.write(b"\xff" * (os.path.getsize(self.database(home)) - 4096))
        phone = self.loaded(home, records=True)
        self.refused(phone, DAMAGED_SAID, "damaged", OTHER)
        copy = self.incoming(home, file)
        status, said = self.restore(phone, replace=True)
        self.assertEqual((status, said), (200, {"keys": b64(OTHER), "kept": False, "records": True}))
        self.assertFalse(os.path.exists(copy))
        self.assertEqual(phone.open(OTHER), (200, {}))
        self.assertEqual(self.names(phone), ["Zoë"])

    def test_restore_where_the_key_is_gone(self):
        file, home = self.backed_up(), self.folder()
        phone = self.ready(home)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        phone = self.loaded(home, records=True)
        self.refused(phone, NO_KEY_SAID, "key", OTHER)
        self.incoming(home, file)
        self.assertEqual(self.restore(phone), (200, {"keys": b64(OTHER), "kept": False, "records": True}))
        self.assertEqual(phone.open(OTHER), (200, {}))
        self.assertEqual(self.names(phone), ["Zoë"])

    def test_a_backup_of_the_records_here_does_not_replace_newer_ones(self):   # only the key was lost
        file = self.backed_up()
        home = os.path.abspath(os.path.join(file, *[".."] * 4))
        file = shutil.copy(file, self.folder())   # the next start clears the first
        phone = self.ready(home, keys=(OTHER,), records=True)
        self.assertEqual(phone.ask("POST", "/api/profiles", {"name": "Ben"})[0], 200)
        phone.kill()
        phone = self.loaded(home, records=True)
        self.refused(phone, NO_KEY_SAID, "key", KEY)
        self.incoming(home, file)
        self.assertEqual(self.restore(phone), (200, {"keys": b64(OTHER), "kept": True, "records": True}))
        self.assertEqual(phone.open(OTHER, KEY), (200, {}))
        self.assertEqual(sorted(self.names(phone)), ["Ben", "Zoë"])
        phone.kill()
        self.loaded(home, records=True)

    def test_stopped_as_it_restores_or_opens_it_has_the_old_or_the_restored(self):
        file, first = self.backed_up(), self.folder()
        phone = self.ready(first)
        phone.ask("POST", "/api/profiles", {"name": "Ben"})
        phone.kill()
        kill = KILLS.format(event="open", path="/archive", times=1)
        phone = self.loaded(first, kill, records=True)
        self.incoming(first, file)
        phone.send("POST", "/host/restore", {"password": None})
        self.assertEqual(phone.end(), -signal.SIGKILL)
        phone = self.ready(first, records=True)
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        phone = self.loaded(first, records=True)
        self.incoming(first, file)
        self.assertEqual(self.restore(phone)[0], 200)
        phone.kill()
        for n in (1, 2, 3):   # each time a folder takes another's place, or goes
            home = os.path.join(self.folder(), "home")
            shutil.copytree(first, home)
            phone = self.loaded(home, KILLS.format(event="os.rename", path="", times=n), records=True, restored=True)
            phone.send("POST", "/host/open", {"keys": b64(OTHER, KEY)})
            self.assertEqual(phone.end(), -signal.SIGKILL, n)
            self.assertTrue(phone.news.empty(), n)
            phone = self.phone(home)
            news = phone.hear()[1]
            self.assertTrue(news["records"], n)   # so no new key is ever made
            self.assertEqual(phone.open(OTHER, KEY), (200, {}), n)
            self.assertEqual(self.names(phone), ["Zoë"], n)
            phone.kill()

    def test_files_that_cannot_be_restored(self):
        file, home = self.backed_up(), self.folder()
        phone = self.loaded(home)
        with open(file, "rb") as f:
            whole = f.read()
        for why, bad in (("file", b""), ("file", b"Ben"), ("file", whole[:-100]), ("file", os.urandom(5000)),
                         ("file", whole[:1000] + b"Ben" + whole[1003:]),
                         ("file", whole[:-1] + b"1"), ("newer", whole[:-1] + b"3")):   # a test version's, a later one's
            with open(self.incoming(home, file), "wb") as f:
                f.write(bad)
            status, said = self.restore(phone)
            self.assertEqual((status, said["why"]), (400, why), said)
        os.remove(os.path.join(home, "sanguity", "tmp", "incoming.sanguity"))
        self.assertEqual(self.restore(phone), (500, {"detail": NOT_RESTORED_SAID}))   # no file at all
        self.assertEqual(phone.open(KEY), (200, {}))
        self.assertEqual(self.names(phone), [])

    def test_frames_are_answered_while_a_restore_runs(self):
        file, home, stops = self.backed_up(), self.folder(), self.folder()
        begun, go = os.path.join(stops, "begun"), os.path.join(stops, "go")
        phone = self.loaded(home, WAITS.format(begun=begun, go=go))
        self.incoming(home, file)
        restoring = phone.send("POST", "/host/restore", {"password": None})
        end = time.monotonic() + WAIT
        while not os.path.exists(begun):
            self.assertLess(time.monotonic(), end)
            time.sleep(0.01)
        self.assertEqual(phone.ask("GET", "/api/me"), (500, {"detail": BROKE_SAID}))
        opening = phone.send("POST", "/host/open", {"keys": b64(OTHER)})   # waits
        self.assertEqual(self.restore(phone), (409, {"detail": RESTORE_BUSY_SAID, "why": "busy"}))
        open(go, "w").close()
        self.assertEqual(phone.answer(restoring), (200, {"keys": b64(OTHER), "kept": False, "records": False}))
        self.assertEqual(phone.answer(opening), (200, {}))
        self.assertEqual(self.names(phone), ["Zoë"])

    def test_a_new_screen_during_a_restore_opens_what_was_there(self):   # it never heard of the backup's keys
        file, home, stops = self.backed_up(), self.folder(), self.folder()
        begun, go = os.path.join(stops, "begun"), os.path.join(stops, "go")
        phone = self.loaded(home, WAITS.format(begun=begun, go=go))
        self.incoming(home, file)
        phone.send("POST", "/host/restore", {"password": None})
        end = time.monotonic() + WAIT
        while not os.path.exists(begun):
            self.assertLess(time.monotonic(), end)
            time.sleep(0.01)
        phone.reopen(202)
        self.assertEqual(phone.hear()[:2], (202, loaded()))
        opening = phone.send("POST", "/host/open", {"keys": b64(KEY)})
        open(go, "w").close()
        self.assertEqual(phone.answer(opening), (200, {}))
        self.assertEqual(self.names(phone), [])

    def test_no_key_password_or_path_is_in_the_log(self):   # and see over(), after each of the others
        file, home = self.backed_up(PASSWORD), self.folder()
        phone = self.loaded(home)
        self.incoming(home, file)
        for typed in ("Fairweather", PASSWORD[1:], "", "Fairweather\ud800", "Fairweather" * 10000):
            status, answer = self.restore(phone, typed)
            self.assertEqual((status, answer["why"]), (400, "password"), typed[:20])
            self.assertNotIn("Fairweather", answer["detail"])
        for path in ("open", "restore"):
            for body in (b"", b"{" + b64(KEY)[0].encode(),
                         json.dumps({"password": [PASSWORD], "keys": [PASSWORD, *b64(KEY)]}).encode(),
                         json.dumps({"keys": b64(KEY, KEY)}).encode(), json.dumps({"keys": b64(KEY[1:])}).encode(),
                         json.dumps({"keys": b64(*(bytes([n]) * 32 for n in range(65)))}).encode()):
                self.assertIn(phone.ask("POST", "/host/" + path, body)[0], (500, 503))
        self.assertEqual(self.restore(phone, PASSWORD)[0], 200)
        self.assertEqual(phone.open(OTHER), (200, {}))
        self.assertEqual(self.restore(phone, PASSWORD)[0], 409)
        phone.kill()
        self.assertEqual(len(phone.out), 1)
        for line in phone.err:
            self.assertRegex(line, rf"^(The engine didn't start|The restore failed): [A-Za-z]+{AT}\n$")

    def test_names_are_kept_exactly(self):
        names, phone = ["Zoë 🌻", "نور", "O'Brien-Søndergård"], self.ready(self.folder())
        for name in names:
            self.assertEqual(phone.ask("POST", "/api/profiles", {"name": name})[0], 200)
        self.assertEqual(sorted(self.names(phone)), sorted(names))
        phone.kill()
        self.quiet(phone)

    def days(self, home, *zones):
        """What the engine makes of 04:30 UTC on 25 December, on a phone in the first zone, and then, in the same process, in
        each of the others: its whole standard error."""
        go = os.path.join(self.folder(), "go")
        phone = self.phone(home, DAYS.format(go=go), zone=zones[0])
        self.assertEqual(phone.hear()[1], loaded(zone=zones[0] if zones[0] in ("America/New_York", "Asia/Tokyo") else None))
        self.assertEqual(phone.open(KEY), (200, {}), "".join(phone.err))
        for n, zone in enumerate(zones):
            if n:
                phone.zone(zone)
                self.assertEqual(phone.ask("GET", "/api/me")[0], 200)   # it's taken before the next request
            open(go + str(n), "w").close()
            end = time.monotonic() + WAIT
            while "".join(phone.err).count("DAYS") <= n and time.monotonic() < end:
                time.sleep(0.01)
        phone.kill()
        return "".join(phone.err)

    def test_the_phones_day(self):   # 23:30 in New York: with UTC it would be the next day's
        home = self.folder()
        there, then = "DAYS 2026-12-24 2026-12-24 America/New_York\n", "DAYS 2026-12-25 2026-12-25 Asia/Tokyo\n"
        self.assertEqual(self.days(home, "America/New_York", "Asia/Tokyo"), there + then)
        self.assertEqual(self.days(home, "Asia/Tokyo", "America/New_York"), then + there)

    def test_another_zone_python_does_not_know_ends_the_last_one(self):   # the C library asks the phone from then on
        there = "DAYS 2026-12-24 2026-12-24 America/New_York\n"
        for zone in ("Mars/Olympus", "America", "", "../etc/passwd", "a\0b", "\ud800", None, 5, ["Asia/Tokyo"]):
            with self.subTest(zone):
                self.assertRegex(self.days(self.folder(), "America/New_York", zone),
                                 "^" + there + ZONE_SAID + r"DAYS (\S+) \1 None\n$")

    def test_a_zone_after_one_python_does_not_know(self):
        self.assertRegex(self.days(self.folder(), None, "America/New_York"),
                         ZONE_SAID + r"DAYS (\S+) \1 None\nDAYS 2026-12-24 2026-12-24 America/New_York\n$")

    def test_a_zone_python_does_not_know_stops_nothing(self):   # it goes by the C library's then, as with none
        for zone in ("Mars/Olympus", "America", "", "../etc/passwd", None):
            with self.subTest(zone):
                self.assertRegex(self.days(self.folder(), zone), ZONE_SAID + r"DAYS (\S+) \1 None\n$")

    def test_a_blank_or_200_letter_name_is_refused_in_the_engines_words(self):
        phone = self.ready(self.folder())
        for name, said in (("", "Type a name."), ("  ", "Type a name."), ("B" * 200, "That name is too long. 80 characters at most.")):
            self.assertEqual(phone.ask("POST", "/api/profiles", {"name": name}), (400, {"detail": said}))
        self.assertEqual(self.names(phone), [])

    def test_killed_during_the_first_start_the_next_one_opens(self):
        for ms in (50, 150, 400, 900):
            home = self.folder()
            phone = self.loaded(home)
            phone.send("POST", "/host/open", {"keys": b64(KEY)})
            time.sleep(ms / 1000)
            phone.kill()
            self.opens(home, ms)

    def test_killed_at_known_steps_of_the_first_start_the_next_one_opens(self):   # each surely before "ready"
        for step in (("sqlite3.connect", "sanguity.db", 1),   # no database yet
                     ("sqlite3.connect", "sanguity.db", 2),   # its tables made
                     ("os.rename", "", 1)):   # the pepper made, the settings file not in place, no person
            home = self.folder()
            phone = self.loaded(home, KILLS.format(event=step[0], path=step[1], times=step[2]))
            phone.send("POST", "/host/open", {"keys": b64(KEY)})
            self.assertEqual(phone.end(), -signal.SIGKILL, step)
            self.assertTrue(phone.news.empty(), step)
            self.opens(home, step)

    def opens(self, home, after):
        """The folder of a start cut short opens: no profile, and one built-in person."""
        phone = self.ready(home)
        self.assertEqual(self.names(phone), [], after)
        phone.kill()
        with contextlib.closing(sqlite3.connect(os.path.join(home, "sanguity", "data", "sanguity.db"))) as db:
            self.assertEqual(db.execute("SELECT username, is_admin FROM users").fetchall(), [("phone", 0)], after)

    def test_a_failure_before_the_host_says_so(self):   # once at a native part that can't be loaded, then all is well
        home = self.folder()
        mark = self.unpacked(home)
        phone = self.phone(home, f"""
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
        self.assertFalse(os.path.exists(mark))
        for _ in range(3):   # the same screen's signal, repeated, is no new try
            phone.reopen(phone.port)
        with self.assertRaises(queue.Empty):
            phone.hear(timeout=1)
        phone.reopen(202)
        self.assertEqual(phone.hear()[:2], (202, loaded()))
        self.assertEqual(phone.open(KEY), (200, {}))
        self.assertEqual(self.names(phone), [])
        phone.kill()
        self.assertRegex("".join(phone.err), rf"^The host didn't start: ImportError{AT}\n$")

    def unpacked(self, home):
        """The mark serious_python leaves on Android once the app's Python is unpacked."""
        os.mkdir(os.path.join(home, "flet"))
        mark = os.path.join(home, "flet", ".key")
        open(mark, "w").close()
        return mark

    def test_a_damaged_engine_is_unpacked_again_next_time(self):
        for part in ("server.phone_backup", "phone_host.host"):
            home = self.folder()
            mark = self.unpacked(home)
            phone = self.phone(home, f"""
import sys
class Damaged:
    def find_spec(self, name, *_):
        if name == {part!r}:
            raise EOFError({WORDS!r})
sys.meta_path.insert(0, Damaged())
""")
            self.assertEqual(phone.hear(), (phone.port, {"event": "failed", "said": FAILED_SAID}, b""))
            phone.kill()
            self.assertFalse(os.path.exists(mark))
            self.assertRegex("".join(phone.err), rf"^The (engine wasn't loaded|host didn't start): EOFError{AT}\n$")

    def test_a_whole_one_is_not(self):
        home = self.folder()
        mark = self.unpacked(home)
        self.ready(home).kill()
        self.assertTrue(os.path.exists(mark))

    def test_a_main_that_cannot_run_says_failed_at_once(self):   # missing, or damaged as it was unpacked
        for damaged in (False, True):
            app = self.folder()
            if damaged:
                with open(os.path.join(app, "main.pyc"), "wb") as f:
                    f.write(WORDS.encode())
            elsewhere = f"import sys\nsys.path[:] = [{app!r}, *(p for p in sys.path if p != {PYTHON!r})]"
            home = self.folder()
            mark = self.unpacked(home)
            phone = self.phone(home, elsewhere)
            self.assertEqual(phone.hear(), (phone.port, {"event": "failed"}, b""))   # the app has the words
            self.assertEqual(phone.end(), 1)
            self.assertFalse(os.path.exists(mark))   # so it's unpacked again
            self.assertEqual("".join(phone.err), "Python didn't start: ImportError\n")

    def failed(self, error, said, why):
        """An opening that error stops; the next one is fine."""
        phone = self.loaded(self.folder(), BREAKS.format(times=1, error=error))
        self.refused(phone, said, why, KEY)
        self.assertEqual(phone.open(KEY), (200, {}))
        self.assertEqual(self.names(phone), [])
        return phone

    def test_no_space_says_so(self):
        full = f"type('OperationalError', (Exception,), {{'sqlite_errorcode': {sqlite3.SQLITE_FULL}}})({WORDS!r})"
        self.failed(full, NO_SPACE_SAID, "space")
        phone = self.loaded(self.folder(), BREAKS.format(times=1, error=f"OSError({errno.ENOSPC}, {WORDS!r})") + f"""
def refuses(event, args):   # as the engine refuses a start for another error
    try:
        hook(event, args)
    except OSError:
        raise SystemExit({WORDS!r})
""".replace("def refuses", "sys.addaudithook(lambda *a: refuses(*a))\ndef refuses"))
        self.refused(phone, NO_SPACE_SAID, "space", KEY)

    def test_no_space_for_the_folders_says_so(self):   # before anything is loaded
        phone = self.phone(self.folder(), f"""
import sys
left = [1]
def hook(event, args):
    if event == "os.mkdir" and left[0]:
        left[0] -= 1
        raise OSError({errno.ENOSPC}, {WORDS!r})
sys.addaudithook(hook)
""")
        self.assertEqual(phone.hear(), (phone.port, {"event": "failed", "said": NO_SPACE_SAID}, b""))
        phone.reopen(202)   # Try again, once there's space
        self.assertEqual(phone.hear()[:2], (202, loaded()))

    def test_any_other_failure_says_so(self):   # SystemExit is how the engine refuses a start
        for kind in ("ValueError", "SystemExit"):
            phone = self.failed(f"{kind}({WORDS!r})", FAILED_SAID, "failed")
            phone.kill()
            self.assertRegex("".join(phone.err), rf"^The engine didn't start: {kind}{AT}\n$")
            self.assertIn(" < server.main.lifespan:", phone.err[0])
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
        words = r"ERROR sanguity\.words: phone_words\._loop, line \d+: no exception\n"   # read in the background, may meet it too
        self.assertRegex("".join(phone.err), rf"^({words})*A request failed: ValueError{AT}\n({words})*$")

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
        for _ in range(2):   # the second repeats the news, and the port is still listened to
            phone.reopen(202)
            self.assertEqual(phone.hear()[:2], (202, loaded(records=True, open=True)))
            port, news, _ = phone.hear()
            self.assertEqual((port, news["event"]), (202, "ready"))
        self.assertEqual(self.names(phone), ["Ben"])
        phone.kill()
        self.quiet(phone)   # one line of versions: one start


if __name__ == "__main__":
    unittest.main()
