"""Where Python starts in the process that reads a person's files, walled off from the app (android/.../Reader.kt). It's
handed three open files by number: the job, the person's files, and the pipe to answer on. The engine does the reading."""
import base64, importlib, json, os, struct, sys, types

HELLO_BYTES = 1 << 16   # a hello is small: a job longer than this is a real one


def quiet():
    """Nothing a file makes Python say goes in the phone's log: it may hold a name, a value or a path."""
    sys.stdout = sys.stderr = open(os.devnull, "w", encoding="utf-8")


def main(job_fd, files_fd, out_fd):
    quiet()
    from phone_host import zone
    zone.take(os.environ.get("TZ"))   # by the app's own rule, or the two could disagree on a day
    if asked := hello_asked(job_fd):
        return hello(asked, files_fd, out_fd)
    try:
        from server import reader
    except ImportError:   # an engine from before it had one: the pipe's end says that nothing was read
        return os.close(out_fd)
    from phone_host import eyes
    sys.meta_path.insert(0, eyes.once_imported)
    reader.serve(job_fd, files_fd, out_fd, alone=True)


# ---------------------------------------------------------------- the check on simulated phones (scripts/test_android_reader.sh)

def hello_asked(job_fd):
    """The job, if it's only to say hello: {"hello": true}, and what else hello takes."""
    if os.fstat(job_fd).st_size > HELLO_BYTES:
        return None
    try:
        job = json.loads(os.pread(job_fd, HELLO_BYTES, 0))
    except ValueError:
        return None
    return job if isinstance(job, dict) and job.get("hello") is True else None


def frame(out_fd, kind, value=None):
    """As the engine's reader writes them: a length, a kind, a body."""
    body = b"" if value is None else json.dumps(value).encode()
    raw = memoryview(struct.pack("<Q", 1 + len(body)) + kind + body)
    while raw:
        raw = raw[os.write(out_fd, raw):]


def hello(job, files_fd, out_fd):
    """Answers with what this process is, whether every importer is there, and what it can reach of what "tries" names, after
    importing the engine's modules in "imports", which other jobs need, and with what eyes.py makes of the files as "eyes" asks.
    With "processes" it counts how many it can start. With "hang" it says who it is and never ends."""
    frame(out_fd, b"u")
    if job.get("hang"):
        frame(out_fd, b"m", {"pid": os.getpid(), "uid": os.getuid()})
        while True:
            pass
    try:
        os.lseek(files_fd, 1, os.SEEK_SET)   # its own place in the file, not the app's
        frame(out_fd, b"o", {"python": sys.version.split()[0], "pid": os.getpid(), "uid": os.getuid(), **importers(), **local_time(),
                             "imported": [importlib.import_module(name).__name__ for name in job.get("imports", ())],
                             "tries": tries(job.get("tries") or {}, files_fd), "processes": job.get("processes") and processes(),
                             "eyes": [seen(files_fd, **asked) for asked in job.get("eyes", ())], "peak_kb": peak_kb()})
    except Exception as e:
        frame(out_fd, b"c", type(e).__name__)
    os.close(out_fd)


def seen(files_fd, at, size, name=None, page=0, width=0, **picture):
    """A page's PNG, for a file with a name, or else the words in a picture; or the kind of error it came to."""
    from phone_host import eyes
    try:
        if name:
            png = eyes.picture_of(types.SimpleNamespace(fd=files_fd, at=at, size=size, name=name), page, width)
            return {"png": base64.b64encode(png).decode("ascii")}
        return {"words": eyes.words(types.SimpleNamespace(data=os.pread(files_fd, size, at), width=width, **picture))}
    except Exception as e:
        return {"no": type(e).__name__}


def importers():
    """The formats that can be read, and the importers' modules that couldn't be imported: the engine leaves those out."""
    import pkgutil, pypdf   # pypdf: the PDF importer imports it only once it reads one
    from server import importers
    found = importers.importers()
    there = {i.name for i in pkgutil.iter_modules(importers.__path__) if not i.ispkg and not i.name.startswith("_")}
    return {"formats": [m.NAME for m in found], "pypdf": pypdf.__version__, "zone": paris(),
            "missing": sorted(there - importers.NOT_IMPORTERS - {m.__name__.rsplit(".", 1)[-1] for m in found})}


def paris():
    """What Paris is ahead of UTC in July, or None where Python has no time zones: as the app's own Python, so the reader's."""
    import datetime, zoneinfo
    try:
        return str(zoneinfo.ZoneInfo("Europe/Paris").utcoffset(datetime.datetime(2026, 7, 1)))
    except zoneinfo.ZoneInfoNotFoundError:
        return None


def local_time():
    """The phone's zone, and the hours it's ahead of UTC on a winter's and a summer's day, as days are reckoned here."""
    import datetime
    days = [datetime.datetime(2026, month, 1).astimezone().utcoffset() for month in (1, 7)]
    return {"tz": os.environ.get("TZ"), "ahead": [day.total_seconds() / 3600 for day in days]}


def processes():
    """How many it can have at once, 100 at most, after some threads, which count as well."""
    import subprocess, threading
    enough, started = threading.Event(), []
    threads = [threading.Thread(target=enough.wait) for _ in range(8)]
    try:
        for t in threads:
            t.start()
        while len(started) < 100:
            started.append(subprocess.Popen(["/system/bin/sleep", "60"]))
    except BlockingIOError:   # EAGAIN: no more
        pass
    finally:
        enough.set()
        for p in started:
            p.kill()
            p.wait()
    return len(started)


def peak_kb():
    with open("/proc/self/status") as f:
        return next((int(line.split()[1]) for line in f if line.startswith("VmHWM")), 0)


def tries(what, files_fd=None):
    """{"kind: what": "yes", or why not}, for all that `what` names. The app's own process is asked the same, to show what the
    wall refuses and what would have failed anyway."""
    import errno, socket, subprocess

    def opened(path):
        with open(path, "rb") as f:
            f.read(1)

    def listed(path):
        os.listdir(path)

    def written(path):
        with open(path, "x"):
            pass
        os.remove(path)

    def network(address):
        with socket.socket(socket.AF_INET) as s:
            s.settimeout(5)
            s.connect(tuple(address))

    def local(name):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(5)
            s.connect("\0" + name)

    def service(name):   # asked by one of the phone's own programs, which stays behind the wall
        said = subprocess.run(["/system/bin/service", "check", name], capture_output=True, timeout=20).stdout
        if not said.strip().endswith(b": found"):
            raise LookupError("not found")

    out = {}
    for kind, do in (("open", opened), ("list", listed), ("write", written), ("network", network), ("local", local),
                     ("service", service)):
        for one in what.get(kind, ()):
            out[f"{kind}: {one}"] = outcome(do, one, errno.errorcode)
    if files_fd is not None:   # it's there to be read
        out["write: the person's files"] = outcome(lambda fd: os.pwrite(fd, b"x", 0), files_fd, errno.errorcode)
    return out


def outcome(do, one, names):
    try:
        do(one)
        return "yes"
    except Exception as e:
        return names.get(getattr(e, "errno", None), type(e).__name__)
