"""Run inside the app, in the engine's own Python (ReaderCheck.java): asks for walled-off readers as the engine does, and leaves
in `said` a line for each check. The records are there: scripts/test_android_reader.sh made a profile first."""
import os, sys, time

HOME = os.path.join(os.environ["SANGUITY_APP_HOME"], "sanguity")
IN_THE_APP = "__name__" not in globals()   # as ReaderCheck.java runs it. python/tests/test_android_reader.py imports it


def engine_there():
    """Its records, and all of it imported: only then does main.py give it Android's reader. A module is in sys.modules from when its
    import starts, and importing the engine here while the app's own thread still does can deadlock."""
    reader = getattr(sys.modules.get("server.sandbox"), "reader", None)
    return os.path.exists(os.path.join(HOME, "data", "sanguity.db")) and getattr(reader, "__module__", None) == "phone_host.android_reader"


def wait_for_the_engine():
    until = time.monotonic() + 90
    while not engine_there():
        assert time.monotonic() < until, "the engine wasn't there after 90 s"
        time.sleep(0.2)


if IN_THE_APP:   # before any other import: until then the app's Python may not know where all of its own library is
    wait_for_the_engine()

import asyncio, base64, json, platform, select, shutil, socket, struct, tempfile, types   # noqa: E402

import reader_hello   # noqa: E402
from phone_host import android_reader, eyes   # noqa: E402

PACKAGE = "com.sanguity.app"
PAPERS = f"/data/data/{PACKAGE}/cache/reader-check-papers"   # ReaderCheck.java puts them there
MOST_MB = 500   # of memory, for the biggest picture that's read
ANDROID_10 = 29
ISOLATED = range(90_000, 100_000)   # the user numbers Android gives walled-off processes, in each hundred thousand
lines = []


class Reading:
    """A reader asked for a job. Its files are open for writing here, as the engine's may be."""

    def __init__(self, person=b"a person's file", **job):
        with tempfile.TemporaryFile() as f, tempfile.TemporaryFile() as files:
            f.write(json.dumps({"hello": True, **job}).encode())
            f.flush()
            files.write(person)
            files.flush()
            self.asked = time.monotonic()
            self.pipe, self.stop = android_reader.start(f.fileno(), files.fileno())
        self.raw, self.ended = b"", False

    def frame(self, seconds):
        """(its kind, its value) of the next frame, or None at the pipe's end."""
        until = time.monotonic() + seconds
        while True:
            size = struct.unpack("<Q", self.raw[:8])[0] if len(self.raw) >= 8 else None
            if size is not None and len(self.raw) >= 8 + size:
                frame, self.raw = self.raw[8:8 + size], self.raw[8 + size:]
                return frame[:1], json.loads(frame[1:] or "null")
            assert not self.ended or not self.raw, "it ended in the middle of a frame"
            if self.ended:
                return None
            left = until - time.monotonic()
            assert left > 0 and select.select([self.pipe], [], [], left)[0], f"nothing came for {seconds} s"
            piece = os.read(self.pipe, 1 << 16)
            self.raw += piece
            self.ended = not piece

    def done(self):
        os.close(self.pipe)
        self.stop()


def hello(**job):
    """A whole hello, and the seconds until its first word and its answer."""
    r = Reading(**{"watched": "doors" not in job, **job})
    try:
        up, first = r.frame(30), time.monotonic() - r.asked
        assert up == (b"u", None), f"it began with {up}"
        kind, value = r.frame(60)
        took = time.monotonic() - r.asked
        assert kind == b"o", f"it answered {kind} {value}"
        assert r.frame(10) is None, "more came after the answer"
        return value, first, took
    finally:
        r.done()


def hanging():
    """A reader that never ends by itself: it's still there after longer than one that's stopped may take."""
    r = Reading(hang=True)
    assert r.frame(30) == (b"u", None)
    kind, who = r.frame(30)
    assert kind == b"m"
    assert not select.select([r.pipe], [], [], 2)[0], "it ended, or said more, by itself"
    return r, who


def test_hello():
    said, first, took = hello()
    here = reader_hello.importers()
    assert not here["missing"] and len(here["formats"]) > 10, f"the app itself has {here}"
    assert {k: said[k] for k in here} == here, f"the reader has {said}"
    assert said["python"] == platform.python_version(), said["python"]
    return f"{len(said['formats'])} formats; first word after {first:.2f} s, answer after {took:.2f} s, {said['peak_kb'] // 1024} MB at most"


def test_time_zone():
    """scripts/test_android_reader.sh took the phone somewhere that isn't at UTC, in winter or in summer."""
    said, here = hello()[0], reader_hello.local_time()
    assert here["tz"] and 0 not in here["ahead"], f"the app itself has {here}, so this says nothing"
    assert {k: said[k] for k in here} == here, f"the reader has {said['tz']}, {said['ahead']}, and the app {here}"
    return f"{said['tz']}, {said['ahead'][0]} hours from UTC in January and {said['ahead'][1]} in July, as in the app"


def test_more_of_the_engine():
    """What the engine's other jobs for a reader import: a file unpacked, a PDF's pages counted, an export read."""
    wanted = ["server.uploads", "server.ocr", "server.cycle_tracking", "server.export"]
    small, _, least = hello()
    said, _, took = hello(imports=wanted)
    assert said["imported"] == wanted, said["imported"]
    return (f"{', '.join(wanted)} imported; answer after {took:.2f} s and {said['peak_kb'] // 1024} MB at most, the smallest job's "
            f"after {least:.2f} s and {small['peak_kb'] // 1024} MB")


def test_few_processes():
    n = hello(processes=True)[0]["processes"]
    assert 0 < n < 64, f"it could start {n}, with its threads"
    return f"{n} beside its own threads and 8 more, and then no others"


def test_own_place():
    """What the reader does with its place in the person's files, or theirs with it, is nothing to the app's."""
    with tempfile.NamedTemporaryFile() as f, tempfile.TemporaryFile() as job:
        f.write(b"a person's file")
        f.flush()
        job.write(b'{"hello": true}')
        job.flush()
        files = os.open(f.name, os.O_RDONLY)
        try:
            pipe, stop = android_reader.start(job.fileno(), files)
            said = b""
            try:
                while select.select([pipe], [], [], 60)[0] and (piece := os.read(pipe, 1 << 16)):
                    said += piece
            finally:
                os.close(pipe)
                stop()
            assert said[8:9] + said[17:18] == b"uo", "no answer came, so it says nothing"   # each after its length
            at = os.lseek(files, 0, os.SEEK_CUR)
            assert at == 0, f"the app's place in the file is now {at}"
        finally:
            os.close(files)


def test_wall():
    local = "sanguity-reader-check"
    db = "files/sanguity/data/sanguity.db"
    mine = {
        "open": [f"/data/data/{PACKAGE}/{db}", f"/data/user/0/{PACKAGE}/{db}", f"/proc/{os.getpid()}/root/data/data/{PACKAGE}/{db}",
                 f"/data/data/{PACKAGE}/no_backup/data-key"],
        "list": [f"{top}/{PACKAGE}" for top in ("/data/data", "/data/user/0", "/data/user_de/0")],
        "write": [f"/data/data/{PACKAGE}/files/made-by-reader", f"/data/user_de/0/{PACKAGE}/made-by-reader"],
        "local": [local],
        "service": ["android.system.keystore2.IKeystoreService/default" if platform.android_ver().api_level >= 31 else "android.security.keystore"],
    }
    others = {"write": ["/data/local/tmp/made-by-reader"], "network": [["127.0.0.1", 9], ["10.0.2.2", 53]]}   # the app can't write there either, and nobody answers
    with socket.socket(socket.AF_UNIX) as listening:
        error = asked("bind", local, listening.fileno())   # ways.c's, which check.c leaves here
        assert not error, f"the app itself couldn't make a socket of its own: {os.strerror(error)}"
        listening.listen()
        here = reader_hello.tries(mine, asked=asked)   # outside the wall the same tries get through, so they can
        inside = hello(tries={k: mine.get(k, []) + others.get(k, []) for k in {**mine, **others}} | {"service": mine["service"] + ["activity"]})[0]["tries"]
    # One that's open to it, asked for in the same way: so the key store's refusal is no broken question
    assert inside.pop("service: activity") == "yes", "it couldn't ask for any service, so its tries say nothing"
    net = reader_hello.tries(others, asked=asked)
    lines.extend(f"     {what}: walled off {got}, the app itself {(here | net).get(what)}" for what, got in sorted(inside.items()))
    walled_off(inside, here, net)
    return f"{len(inside)} tries refused"


def walled_off(inside, here, net):
    """Fails unless the wall is what kept the reader from each: what it came to there, and in the app itself for what the app may and
    for what it may not either."""
    assert set(here.values()) == {"yes"}, "the app itself couldn't do what it may, so the wall isn't what refused it"
    assert len(inside) == len(here) + len(net) + 1 and "yes" not in inside.values(), "the wall let something through"
    # The app may use the network (for a hospital, lib/hospital/), so its own tries get past Android, and end as nobody's there, or as
    # the phone is in flight mode. EACCES is the wall's own then
    refused = {got for what, got in inside.items() if what.startswith(("network", "local"))}
    assert refused == {"EACCES"}, f"what refused the network or the app's own socket wasn't the wall: {refused}"
    app = {got for what, got in net.items() if what.startswith("network")}
    assert app and app <= {"yes", "ECONNREFUSED", "ENETUNREACH"}, f"Android refused the app itself the network, so the wall isn't what kept the reader from it: {app}"


def test_sealed():
    """What the reader's own seal (cpp/seal.c) refuses from before the job and the person's file are looked at: tried before it and
    after. "older" is a thread that was there before it was sealed, "newer" one that came after."""
    said = hello(doors=True)[0]["doors"]
    lines.extend(f"     {what}: {said['before'][what]} before it's sealed, {got} after" for what, got in said["after"].items())
    lines.append(f"     threads have this many filters: {said['threads']}")
    n = sealed(said)
    return f"{n} ways out refused, in every thread"


def sealed(said):
    """Fails unless it's the seal that shut each door, and in every thread; how many. SIGSYS: Android ends every app for that call."""
    before, after = said["before"], said["after"]
    refused = {what for what, got in before.items() if got in ("EACCES", "EPERM", "SIGSYS")}   # before it was sealed
    mine = {"socket: local", "socketpair", "connect", "sendto", "sendmsg", "bind", "fork", "a program", "exec", "ptrace"}
    assert mine <= set(before) - refused, f"refused before it was sealed: {sorted(mine & refused)}"
    wrong = {what: got for what, got in after.items() if got not in ("SIGSYS", "ENOSYS" if what in reader_hello.UNSEEN else "EPERM")}
    assert not wrong and set(after) == set(before), f"not refused by the seal: {wrong}"
    for who in ("older", "newer"):
        assert len(said[who]) > 15 and set(said[who].values()) == {"EPERM"}, f"not in the {who} thread: {said[who]}"
    assert len(said["threads"]) < 2, f"not every thread has as many filters: {said['threads']}"
    return len(after)


def test_lives_on():
    """Android's own threads in a sealed reader, kept busy."""
    said, _, took = hello(stirred=20)
    return f"still there after {took:.0f} s" + ("" if said["watched"] else ". What's refused isn't in the phone's log: its Linux can't")


def test_broken():
    """A file that breaks the reader: the app knows at once, and the next one starts. Android's crash handler can't write anything
    down, as that takes a socket and a process."""
    r = Reading(crash=True, watched=True)
    try:
        assert r.frame(30) == (b"u", None)
        at = time.monotonic()
        assert r.frame(20) is None, "it went on"
        took = time.monotonic() - at
    finally:
        r.done()
    hello()
    return f"gone after {took:.1f} s"


def test_a_new_one_each_time():
    a, b = hello()[0], hello()[0]
    assert len({a["pid"], b["pid"], os.getpid()}) == 3, "the same process twice"
    assert len({a["uid"], b["uid"], os.getuid()}) == 3, "the same user twice"
    assert all(r["uid"] % 100_000 in ISOLATED for r in (a, b)), "not walled off"
    return f"processes {a['pid']} and {b['pid']}, users {a['uid']} and {b['uid']}"


def test_overlapping():
    """A second reader asked for while the first is still at work: never in the first one's process."""
    first, who = hanging()
    second = Reading()
    third = None
    try:
        if platform.android_ver().api_level >= ANDROID_10:   # both at once
            assert second.frame(40) == (b"u", None)
            said = second.frame(60)[1]
            assert said["pid"] != who["pid"] and said["uid"] != who["uid"], "the same process for both"
            assert not select.select([first.pipe], [], [], 0)[0], "the first ended with the second"
            return f"processes {who['pid']} and {said['pid']} side by side"
        assert second.frame(35) is None, "a second one was started beside the first"
        took = time.monotonic() - second.asked
        assert took < 20, f"it waited {took:.0f} s for its turn: of the engine's 30 s that leaves less than 10 to start in"
        assert not select.select([first.pipe], [], [], 0)[0], "the first ended with the second"
        third = Reading()
        time.sleep(8)
        assert not select.select([third.pipe], [], [], 0)[0], "it didn't wait for the first"
        first.stop()
        # The second still isn't stopped. Had the first one's process been given its job, to turn down, that would live on for it
        assert first.frame(5) is None, "the second one had been handed to the first one's process"
        assert third.frame(20) == (b"u", None)
        said = third.frame(60)[1]
        assert said["pid"] != who["pid"] and said["uid"] != who["uid"], "the same process for both"
        return f"the second refused after {took:.0f} s, the third started once the first was stopped"
    finally:
        for r in (first, second, third):
            if r:
                r.done()


def test_stopped():
    r, _ = hanging()
    at = time.monotonic()
    r.stop()
    assert r.frame(1) is None, "it went on"
    took = time.monotonic() - at
    r.done()   # stopped twice
    r = Reading(hang=True)
    r.stop()   # before it's even there
    while r.frame(1) is not None:
        pass
    r.done()
    hello()
    return f"gone {took * 1000:.0f} ms after it was stopped, and the next one started"


def test_killed():
    r, who = hanging()
    print(f"reader check: kill {who['pid']}", file=sys.stderr, flush=True)   # scripts/test_android_reader.sh does
    assert r.frame(30) is None, "more came"
    r.done()
    hello()
    return "the pipe ended, and the next one started"


def test_a_file_is_added():
    """The whole way, as a screen asks for it: what a person picked is read behind the wall, reviewed and saved."""
    from phone_host.inside import Inside
    from server import main, sandbox
    assert sandbox.reader is android_reader.start, "the engine has another reader than the walled-off one"
    engine = Inside(main.app)

    def ask(method, path, body=None):
        status, _, said = asyncio.run(engine.ask(method, path, body=b"" if body is None else json.dumps(body).encode()))
        assert status < 300, f"{path} answered {status}"
        return json.loads(said)

    pid, began = ask("POST", "/api/profiles", {"name": "Ada Test"})["id"], time.monotonic()
    folder = os.path.join(HOME, "tmp", "adding")
    os.mkdir(folder)
    with open(os.path.join(folder, "0"), "w") as f:
        f.write("Date,Test,Result,Unit,Range\n2026-03-14,Hemoglobin,12.9,g/dL,13.5 - 17.5\n")
    job = f"/api/profiles/{pid}/jobs/{ask('POST', f'/api/profiles/{pid}/phone/add', {'names': ['labs.csv']})['id']}"

    def settled():
        while (said := ask("GET", f"{job}/review"))["state"] in ("reading", "saving"):
            assert time.monotonic() < began + 90, f"still {said['state']}"
            time.sleep(0.1)
        return said

    review = settled()
    assert (review["state"], [g["name"] for g in review["groups"]]) == ("review", ["Lab results"]), review["state"]
    read = time.monotonic() - began
    ask("POST", f"{job}/add", {"mark": review.get("mark")})
    assert (said := settled()["state"]) == "saved", said
    return f"read after {read:.1f} s, saved after {time.monotonic() - began:.1f} s"


took_mb, taken_mb = [], []   # of memory, and of the address space the engine leaves it, each reader that seen asked for


def seen(files, asked):
    """What a new reader's eyes.py makes of the files."""
    said = hello(person=files, eyes=[asked])[0]
    took_mb.append(said["peak_kb"] // 1024)
    taken_mb.append(said["taken_kb"] // 1024)
    answer = said["eyes"][0]
    if "no" in answer:
        raise (ValueError if answer["no"] == "ValueError" else AssertionError)(answer["no"])
    return answer["words"] if "words" in answer else base64.b64decode(answer["png"])


def test_eyes():
    """The papers, each in a reader of its own. And nothing of it in the app itself, which has the same code."""
    from server import reader
    papers = types.ModuleType("papers")
    with open(f"{PAPERS}/papers.py", encoding="utf-8") as f:
        exec(f.read(), papers.__dict__)

    def words(**picture):
        data = picture.pop("data")
        return seen(data, {"at": 0, "size": len(data), **picture})

    def picture_of(files, at, size, name, page, width):
        return seen(files, {"at": at, "size": size, "name": name, "page": page, "width": width})
    wrong = []
    for name, check in papers.CHECKS:
        at, readers = time.monotonic(), len(took_mb)
        try:
            check(words, picture_of, PAPERS)
        except Exception as e:
            wrong.append(f"{name}: {type(e).__name__}: {e}")
        most = max(took_mb[readers:], default=0)
        lines.append(f"     {name}: {time.monotonic() - at:.1f} s, {most} MB at most; {max(taken_mb[readers:], default=0)} MB of the "
                     f"{reader.MEMORY // 1024 ** 2} MB of address space the engine leaves it")
        if most >= MOST_MB:
            wrong.append(f"{name}: {most} MB of memory is too much")
    for name in ("papers.pdf", "page.png"):   # both were read above
        with open(f"{PAPERS}/{name}", "rb") as f:
            file = types.SimpleNamespace(fd=f.fileno(), at=0, size=os.fstat(f.fileno()).st_size, name=name)
            try:
                eyes.picture_of(file, 0, 500)
            except ValueError:
                continue
            raise AssertionError(f"the app itself opened {name}")
    lines.append(f"     the app's own process: {os.getpid()}")   # scripts/test_android_reader.sh looks for it in the phone's log
    assert not wrong, "; ".join(wrong)
    return f"{len(papers.CHECKS)} checks, in {len(took_mb)} readers"


def test_the_engine_reads_a_document():
    """The words of a paper and a page's picture as the engine itself asks for them, its reader's limits and all."""
    from server import handed, sandbox
    assert sandbox.reader is android_reader.start, "the engine has another reader than the walled-off one"

    def asks(what, name, *args, most, on_message):
        with open(f"{PAPERS}/{name}", "rb") as f:
            size, ext = os.fstat(f.fileno()).st_size, name.rsplit(".", 1)[1]
            return sandbox.run(f"server.ocr:{what}", handed.Handed(f.fileno(), 0, size, f"document.{ext}"), *args or (ext,), on_message=on_message,
                               seconds=120, most=most)
    took = []
    for name in ("page.jpg", "papers.pdf", "big.jpg"):
        pages, began = [], time.monotonic()
        end = asks("read_handed", name, most=1 << 20, on_message=pages.append)
        pages = [p for p in pages if "page" in p]   # (how many a PDF has comes before the first, alone)
        assert end.get("state") == "read" and pages[0]["seen"] and "Hemoglobin" in pages[0]["text"], f"{name}: {end}, {len(pages)} pages"
        took.append(f"{name} {time.monotonic() - began:.1f} s")
    png = bytearray()
    asks("drawn", "big.jpg", 0, 2000, most=eyes.MOST_PNG, on_message=png.extend)
    assert png[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">I", png[16:20]) == (2000,), "the biggest paper wasn't drawn"
    return ", ".join(took)


if IN_THE_APP:
    for test in (test_hello, test_time_zone, test_more_of_the_engine, test_wall, test_sealed, test_lives_on, test_broken, test_own_place,
                 test_few_processes, test_a_new_one_each_time, test_overlapping, test_stopped, test_killed, test_a_file_is_added, test_eyes,
                 test_the_engine_reads_a_document):
        try:
            lines.append(f"ok {test.__name__}: {test()}")
        except Exception as e:
            lines.append(f"FAIL {test.__name__}: {type(e).__name__}: {e}")
    shutil.rmtree(PAPERS)
    said = "\n".join(lines)
