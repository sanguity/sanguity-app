"""Inside: what the engine is given, and what becomes of what it sends or raises. A small made-up ASGI app."""
import asyncio, contextlib, io, os, sys, unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from phone_host.inside import LARGEST, Inside, TooBig   # noqa: E402

WORDS = "Ben's words"


def run(coro):
    return asyncio.run(asyncio.wait_for(coro, 10))


def life(start=None, stop=None):
    """An app that has only a start and a stop; each may raise. It says so first, as Starlette does."""
    async def app(scope, receive, send):
        for step, error in (("startup", start), ("shutdown", stop)):
            assert (await receive())["type"] == f"lifespan.{step}"
            if error:
                await send({"type": f"lifespan.{step}.failed", "message": f"Traceback: {error}"})
                raise error
            await send({"type": f"lifespan.{step}.complete"})
    return Inside(app)


class Asking(unittest.TestCase):
    def test_the_scope_the_engine_gets(self):
        seen = {}

        async def app(scope, receive, send):
            seen.update(scope, message=await receive())
            await send({"type": "http.response.start", "status": 201, "headers": [(b"Content-Type", b"text/x")]})
            await send({"type": "http.response.body", "body": b"a", "more_body": True})
            await send({"type": "http.response.body", "body": b"b"})
        self.assertEqual(run(Inside(app).ask("POST", "/a/é b", "q=1%202", b"body", "text/y")), (201, "text/x", b"ab"))
        self.assertEqual(seen["message"], {"type": "http.request", "body": b"body", "more_body": False})
        self.assertEqual(seen["sanguity.listener"], "phone")
        self.assertEqual((seen["type"], seen["method"], seen["path"], seen["raw_path"], seen["query_string"]),
                         ("http", "POST", "/a/é b", b"/a/%C3%A9%20b", b"q=1%202"))
        self.assertEqual((seen["client"], seen["server"]), (None, None))
        self.assertEqual(dict(seen["headers"]), {b"host": b"localhost", b"x-sanguity": b"1", b"content-type": b"text/y",
                                                 b"content-length": b"4"})

    def test_what_is_sent_again_is_marked_as_the_same(self):
        heads = []

        async def app(scope, receive, send):
            heads.append(dict(scope["headers"]).get(b"x-sanguity-once"))
            await send({"type": "http.response.start", "status": 201, "headers": []})
            await send({"type": "http.response.body", "body": b""})
        for more in ({}, {"once": None}, {"once": "a1"}):
            run(Inside(app).ask("POST", "/", **more))
        self.assertEqual(heads, [None, None, b"a1"])

    def test_an_error_after_the_whole_answer_keeps_the_answer(self):   # what was done, was done
        async def app(scope, receive, send):
            await send({"type": "http.response.start", "status": 200, "headers": []})
            await send({"type": "http.response.body", "body": b"done"})
            raise ValueError(WORDS)
        with contextlib.redirect_stderr(io.StringIO()) as err:
            self.assertEqual(run(Inside(app).ask("GET", "/")), (200, "", b"done"))
        self.assertIn("ValueError", err.getvalue())
        self.assertNotIn(WORDS, err.getvalue())

    def test_an_answer_too_big_is_stopped_as_it_comes(self):   # whole, it would take the memory first
        for swallows in (False, True):
            sent = []

            async def app(scope, receive, send):
                await receive()
                await send({"type": "http.response.start", "status": 200, "headers": []})
                for n in range(256):
                    sent.append(n)
                    try:
                        await send({"type": "http.response.body", "body": bytes(1 << 20), "more_body": n < 255})
                    except Exception:
                        if not swallows:
                            raise
                        self.assertEqual((await receive())["type"], "http.disconnect")
                        return
            with self.subTest(swallows=swallows), self.assertRaises(TooBig):
                run(Inside(app).ask("GET", "/"))
            self.assertEqual(len(sent), LARGEST // (1 << 20) + 1)

    def test_no_whole_answer_raises(self):   # SystemExit too, which would otherwise end the event loop
        def app(error):
            async def app(scope, receive, send):
                await send({"type": "http.response.start", "status": 200, "headers": []})
                await send({"type": "http.response.body", "body": b"half", "more_body": True})
                if error:
                    raise error
            return app
        for error in (None, ValueError(WORDS), SystemExit(WORDS)):
            with self.assertRaises(RuntimeError) as raised:
                run(Inside(app(error)).ask("GET", "/"))
            self.assertIs(raised.exception.__cause__, error)


class Living(unittest.TestCase):
    def test_a_start_and_a_stop(self):
        async def go():
            inside = life()
            await inside.start()
            await inside.stop()
        run(go())

    def test_a_start_that_fails_raises_what_the_engine_raised(self):
        for error in (OSError(28, WORDS), SystemExit(WORDS)):
            async def go():
                try:
                    await life(start=error).start()
                except BaseException as e:   # noqa: B036  (SystemExit is one of the two)
                    return e
            self.assertIs(run(go()), error)

    def test_an_app_that_ends_without_a_word_raises(self):
        async def app(scope, receive, send):
            return
        with self.assertRaises(RuntimeError):
            run(Inside(app).start())

    def test_a_stop_that_fails_says_only_what_kind(self):
        async def go():
            inside = life(stop=ValueError(WORDS))
            await inside.start()
            await inside.stop()
        with contextlib.redirect_stderr(io.StringIO()) as err:
            run(go())
        self.assertIn("ValueError", err.getvalue())
        self.assertNotIn(WORDS, err.getvalue())


if __name__ == "__main__":
    unittest.main()
