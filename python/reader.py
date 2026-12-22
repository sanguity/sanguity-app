"""Trial, never merged: reads a person's files with the engine's importers, in a process of its own (android/.../Reader.kt).

What to do is in the environment: READER_JOB (JSON) and READER_OUT (the pipe to the app, a number). Everything it finds
out goes down that pipe, a line of JSON at a time. A job's files are {name: how}, where how is a path or a number: the
number of an open file it was handed.

On Linux, to compare with: READER_JOB=... READER_OUT=1 python python/reader.py"""
import time
UP = time.clock_gettime_ns(time.CLOCK_BOOTTIME)   # the same clock as Android's elapsedRealtimeNanos

import builtins, errno, hashlib, io, json, os, stat, sys, threading, zipimport   # noqa: E402

JOB = json.loads(os.environ.get("READER_JOB") or "{}")
OUT = int(os.environ.get("READER_OUT") or 1)
_lock = threading.Lock()


def say(**what):
    raw = memoryview((json.dumps(what, ensure_ascii=False) + "\n").encode())
    with _lock:
        while raw:
            raw = raw[os.write(OUT, raw):]


def memory():
    """This process's memory in KB: the most so far, now, and the part of it in files made in memory."""
    with open("/proc/self/status") as f:
        rows = dict(line.split(":", 1) for line in f if ":" in line)
    return {k: int(rows[n].split()[0]) for k, n in (("peak_kb", "VmHWM"), ("now_kb", "VmRSS"), ("shared_kb", "RssShmem")) if n in rows}


def why(e):
    """An error in few words, with the system's name for it where it has one."""
    code = errno.errorcode.get(getattr(e, "errno", None) or 0, "")
    return f"{type(e).__name__} {code} {str(e)[:160]}".replace("  ", " ")


# ---------------------------------------------------------------- files that can be read but not opened

HANDED = {}          # {made-up path: the open file's number}
AT = {}              # {number: how far it's been read}, for the progress line
real_open, real_stat = io.open, os.stat


class Handed(io.RawIOBase):
    """An open file by its number, with a place in it of its own: nothing is opened again, so any number of these can
    read the same one."""

    def __init__(self, fd, name):
        self.fd, self.name, self.mode, self.at = fd, name, "rb", 0

    def readable(self):
        return True

    def seekable(self):
        return True

    def readinto(self, b):
        n = os.preadv(self.fd, [b], self.at)
        self.at += n
        AT[self.fd] = self.at
        return n

    def seek(self, to, whence=0):
        at = to + (0 if whence == 0 else self.at if whence == 1 else os.fstat(self.fd).st_size)
        if at < 0:
            raise OSError(errno.EINVAL, "before the start")
        self.at = at
        return at

    def tell(self):
        return self.at


def in_package(path):
    """(the zip, the name inside it) of a path that goes on inside a zip, as Python's own imports write them."""
    path = os.path.normpath(path)
    for archive in list(zipimport._zip_directory_cache):
        if path.startswith(archive + "/"):
            return archive, path[len(archive) + 1:]
    return None


def open_(file, mode="r", buffering=-1, encoding=None, errors=None, newline=None, closefd=True, opener=None):
    if isinstance(file, (str, os.PathLike)) and opener is None:
        path = os.fspath(file)
        raw = Handed(HANDED[path], path) if path in HANDED else None
        if raw is None and isinstance(path, str) and (inside := in_package(path)):
            raw = io.BytesIO(zipimport.zipimporter(inside[0]).get_data(inside[1]))
        if raw is not None:
            if set(mode) - set("rbt"):
                raise PermissionError(errno.EACCES, "only for reading", path)
            f = io.BufferedReader(raw) if isinstance(raw, Handed) else raw
            return f if "b" in mode else io.TextIOWrapper(f, encoding=encoding, errors=errors, newline=newline)
    return real_open(file, mode, buffering, encoding, errors, newline, closefd, opener)


def stat_(path, **kw):
    return os.fstat(HANDED[path]) if isinstance(path, str) and path in HANDED else real_stat(path, **kw)


def open_what_was_handed():
    builtins.open = io.open = open_
    os.stat = stat_


# ---------------------------------------------------------------- reading

def read_pdfs_here():
    """The PDF importer starts Python as a program of its own to read a page, which an app can't: so here."""
    import subprocess, types
    import pypdf
    from server.importers import pdf_labs

    def read(cmd, **kw):
        path, most, pages, _, chars = cmd[-5], *map(int, cmd[-4:])
        r = pypdf.PdfReader(path)
        out = {"count": len(r.pages), "pages": [(p.extract_text(extraction_mode="layout") or "")[:chars]
                                                for p in list(r.pages)[:min(pages, most)]]}
        return types.SimpleNamespace(stdout=json.dumps(out).encode())
    pdf_labs.subprocess = types.SimpleNamespace(run=read, DEVNULL=None, TimeoutExpired=subprocess.TimeoutExpired)


def counts(data):
    """How many of each kind of record."""
    out = {f"event {e['k']}": 0 for e in data["events"]}
    for e in data["events"]:
        out[f"event {e['k']}"] += 1
    out |= {k: len(v) for k, v in data.items() if isinstance(v, (list, dict))}
    out["lab points"] = sum(len(s.get("pts") or []) + len(s.get("txt") or []) for s in data["labs"])
    out |= {f"watch {k}": len(v) for k, v in (data.get("watch") or {}).items() if isinstance(v, (list, dict))}
    return dict(sorted(out.items()))


def progress(name, sizes):
    """Says how far the reading is, every so often: what a kill in the middle of it is timed by."""
    def place():
        """How far into the largest file: by Handed's own count, else by the system's, of the files opened by name."""
        if HANDED:
            return max(AT.values(), default=0)
        at = [0]
        for fd in os.listdir("/proc/self/fd"):
            try:
                if os.fstat(int(fd)).st_size == max(sizes):
                    with real_open(f"/proc/self/fdinfo/{fd}") as f:
                        at.append(int(f.readline().split()[1]))
            except OSError:
                pass   # the one that lists them, closed by now
        return max(at)

    def go():
        while not done.wait(JOB.get("every", 0.5)):
            say(progress=name, at=place(), of=max(sizes), **memory())
    done = threading.Event()
    threading.Thread(target=go, daemon=True).start()
    return done.set


def read(importers, name, how, files):
    """One upload, read. how: "paths", "fd" and "memory" (each opened by its path), or "handed" (never opened)."""
    HANDED.clear()
    AT.clear()
    given = {}
    for rel, x in files.items():
        given[rel] = x if how == "paths" else f"/proc/self/fd/{x}" if how in ("fd", "memory") else f"/handed/{name}/{rel}"
        if how == "handed":
            HANDED[given[rel]] = x
    stop = progress(name, [os.fstat(x).st_size if isinstance(x, int) else os.path.getsize(x) for x in files.values()])
    began = time.monotonic()
    try:
        out = importers.run(given)
    except Exception as e:
        return say(read=name, how=how, ok=False, why=why(e), ms=round((time.monotonic() - began) * 1000), **memory())
    finally:
        stop()
    took = round((time.monotonic() - began) * 1000)
    (out["data"].get("watch") or {}).pop("updated", None)   # when it was read: the one value that's never the same twice
    raw = json.dumps(out, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
    say(read=name, how=how, ok=True, importer=out["importer"], ms=took, sha256=hashlib.sha256(raw.encode()).hexdigest(),
        size=len(raw), counts=counts(out["data"]), warnings=len(out["warnings"]), **memory())
    say(answer=raw, read=name, how=how)


# ---------------------------------------------------------------- what this process can reach

def checks(c):
    import ctypes, resource, signal, socket, subprocess, tempfile

    def check(what, fn):
        try:
            say(check=what, can=True, got=str(fn())[:200])
        except BaseException as e:
            say(check=what, can=False, got=why(e))

    def text(path, n=60):
        with real_open(path, "rb") as f:
            return f.read(n)

    def connect(kind, to):
        with socket.socket(kind, socket.SOCK_STREAM) as s:
            s.settimeout(5)
            s.connect(to)
            return "connected"

    def make(folder):
        path = os.path.join(folder, "made-by-reader")
        with real_open(path, "w") as f:
            f.write("x")
        os.remove(path)
        return "made a file in it"

    def limited():
        """Its own cap on memory: a file that needs more gets an error, not the phone's memory."""
        with real_open("/proc/self/statm") as f:
            now = int(f.read().split()[0]) * resource.getpagesize()
        old = resource.getrlimit(resource.RLIMIT_AS)
        resource.setrlimit(resource.RLIMIT_AS, (now + (128 << 20), old[1]))
        try:
            bytearray(512 << 20)
        except MemoryError:
            return "512 MB refused, 128 MB over what it has"
        finally:
            resource.setrlimit(resource.RLIMIT_AS, old)
        raise RuntimeError("the cap did nothing")

    check("who it is", lambda: f"uid {os.getuid()}, groups {os.getgroups()}, {text('/proc/self/attr/current')}")
    check("records: open sanguity.db", lambda: text(c["db"], 15))
    check("records: open the key", lambda: f"{len(text(c['key']))} bytes")
    check("app's files: open another by path", lambda: text(c["other"], 15))
    check("app's files: list the folder", lambda: os.listdir(c["home"]))
    check("app's files: list the folder above", lambda: os.listdir(os.path.dirname(c["home"])))
    check("app's process: list /proc/<pid>", lambda: f"{len(os.listdir('/proc/%d' % c['pid']))} names")
    check("app's process: read its status", lambda: text(f"/proc/{c['pid']}/status", 30))
    check("app's process: read its memory map", lambda: text(f"/proc/{c['pid']}/maps", 30))
    check("app's process: open its memory", lambda: real_open(f"/proc/{c['pid']}/mem", "rb").close() or "opened")
    check("app's process: signal it (0, harmless)", lambda: os.kill(c["pid"], 0) or "allowed")
    check("processes it sees", lambda: sorted(int(p) for p in os.listdir("/proc") if p.isdigit())[:20])
    check("socket: the network", lambda: connect(socket.AF_INET, tuple(c["network"])))
    check("socket: the app, on 127.0.0.1", lambda: connect(socket.AF_INET, ("127.0.0.1", c["port"])))
    check("socket: IPv6, made only", lambda: socket.socket(socket.AF_INET6, socket.SOCK_DGRAM).close() or "made")
    check("socket: the app, by a local name", lambda: connect(socket.AF_UNIX, "\0" + c["local"]))
    check("shared storage: list it", lambda: os.listdir("/sdcard"))
    check("the app package: open it", lambda: text(c["apk"], 4))
    check("the app package: list its folder", lambda: os.listdir(os.path.dirname(c["apk"])))
    for folder in dict.fromkeys([c["home"], c["cache"], "/data/local/tmp", "/tmp", "/dev/shm", os.getcwd()]):
        check(f"write: {'its files' if folder == c['home'] else 'its cache' if folder == c['cache'] else folder}",
              lambda folder=folder: make(folder))
    check("write: Python's temporary folder", tempfile.gettempdir)
    check("start a program", lambda: subprocess.run(["/system/bin/id"], capture_output=True, timeout=20).stdout.strip())
    check("split in two (fork)", lambda: forked(signal))
    check("handed file: read it", lambda: os.pread(c["handed"], 4, 0))
    check("handed file: open it by /proc/self/fd", lambda: text(f"/proc/self/fd/{c['handed']}", 4))
    check("handed file: open it to write", lambda: real_open(f"/proc/self/fd/{c['handed']}", "r+b").close() or "opened")
    check("handed file: write to it", lambda: os.pwrite(c["handed"], b"x", 0))
    check("handed file: where it was", lambda: os.path.basename(os.readlink(f"/proc/self/fd/{c['handed']}")))
    memfd = ctypes.CDLL(None, use_errno=True).memfd_create if hasattr(ctypes.CDLL(None), "memfd_create") else None
    if memfd:
        fd = memfd(b"trial", 0)
        check("a file in memory: make it and write", lambda: os.write(fd, b"abcd"))
        check("a file in memory: read it", lambda: os.pread(fd, 4, 0))
        check("a file in memory: open it by /proc/self/fd", lambda: text(f"/proc/self/fd/{fd}", 4))
    check("cap its own memory", limited)   # last: the process may not survive it


def forked(signal):
    pid = os.fork()
    if not pid:
        os._exit(7)
    return f"the other one ended with {os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])}"


# ---------------------------------------------------------------- the job

def main():
    say(python=sys.version.split()[0], up_ns=UP, path=[p.rsplit("/", 2)[-1] if "/" in p else p for p in sys.path], **memory())
    if JOB.get("handed", True):
        open_what_was_handed()
    if JOB.get("engine"):
        sys.path.insert(0, JOB["engine"])
    began = time.monotonic()
    from server import importers
    read_pdfs_here()
    names = [m.NAME for m in importers.importers()]
    say(engine=len(names), names=names, ms=round((time.monotonic() - began) * 1000), **memory())
    if JOB.get("abort_after"):   # a file that brings the reader down, in the middle of reading
        threading.Timer(JOB["abort_after"], os.abort).start()
    for r in JOB.get("reads", []):
        read(importers, r["name"], r["how"], r["files"])
    if JOB.get("checks"):
        checks(JOB["checks"])
    say(finished=True, **memory())


def guarded():
    try:
        main()
    except BaseException as e:
        import traceback
        say(broke=why(e), where=traceback.format_exc()[-1500:])


if __name__ in ("__main__", "reader") and "READER_JOB" in os.environ:
    guarded()
