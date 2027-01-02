"""The check's own jobs for the walled-off reader: {"hello": true}, and what else hello takes. scripts/test_android_reader.sh puts
this in the copy of the app it installs, in the place of python/reader_start.py, which it keeps as reader_start_app: any other job
goes on to that. The app people install has none of it. The check itself (reader_check.py) asks the same in the app's process."""
import base64, ctypes, importlib, json, os, struct, sys, types

HELLO_BYTES = 1 << 16   # a hello is small: a job longer than this is a real one


def main(job_fd, files_fd, out_fd):
    import reader_start_app as app
    if asked := hello_asked(job_fd):
        app.ready()
        return hello(asked, files_fd, out_fd, app.seal)
    app.main(job_fd, files_fd, out_fd)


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


def hello(job, files_fd, out_fd, seal):
    """Answers with what this process is, whether every importer is there, and what it can reach of what "tries" names, after
    importing the engine's modules in "imports", which other jobs need, and with what eyes.py makes of the files as "eyes" asks: with
    no more memory than the engine leaves a reader. With "processes" it counts how many it can start. Those tries come before it's
    sealed as every reader is (reader_start.py), so it's the rest of the wall that refuses them; all else comes after. With "doors"
    it tries what the seal is to refuse, before and after. With "watched" the phone's log has whatever else is refused by it, such as
    what Android's own threads ask for; "stirred" is for how many seconds those are kept busy first. With "hang" it says who it is
    and never ends, and with "crash" it breaks as a bad file may have it."""
    frame(out_fd, b"u")
    tried = {"tries": tries(job.get("tries") or {}, files_fd), "processes": job.get("processes") and processes()}
    if job.get("doors"):
        try:
            tried["doors"] = sealed_doors(seal)
        except Exception as e:
            return frame(out_fd, b"c", f"{type(e).__name__}, line {e.__traceback__.tb_next.tb_lineno}")
    else:
        seal()
    if job.get("watched"):   # not on Android 9, whose Linux can't
        tried["watched"] = ctypes.CDLL("libreader.so").reader_seal(1) == 0
    began = kb("VmSize")
    if job.get("crash"):
        ctypes.string_at(0)
    if job.get("hang"):
        frame(out_fd, b"m", {"pid": os.getpid(), "uid": os.getuid()})
        while True:
            pass
    if job.get("stirred"):
        stir(job["stirred"])
    try:
        if job.get("eyes"):
            capped()
        os.lseek(files_fd, 1, os.SEEK_SET)   # its own place in the file, not the app's
        frame(out_fd, b"o", {"python": sys.version.split()[0], "pid": os.getpid(), "uid": os.getuid(), **importers(), **local_time(),
                             "imported": [importlib.import_module(name).__name__ for name in job.get("imports", ())],
                             **tried, "eyes": [seen(files_fd, **asked) for asked in job.get("eyes", ())],
                             "peak_kb": kb("VmHWM"), "taken_kb": kb("VmPeak") - began})
    except Exception as e:
        frame(out_fd, b"c", type(e).__name__)
    os.close(out_fd)


def stir(seconds):
    """Has Android's runtime clean up its memory and write down what its threads do, as Android itself may ask of any app, and gives
    its threads some time."""
    import signal, time
    for asked in (signal.SIGUSR1, signal.SIGQUIT):   # both are for a thread of the runtime's, and blocked in all others
        os.kill(os.getpid(), asked)
        time.sleep(seconds / 2)


def capped():
    """The engine's own limit, which its reader sets before a job (server/reader.py): of address space, over what there is now."""
    import resource
    from server import reader
    reader._cap_memory()
    if resource.getrlimit(resource.RLIMIT_AS)[0] == resource.RLIM_INFINITY:
        raise RuntimeError("there's no limit")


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


def kb(what):
    """This process's memory: VmHWM is the most it had, VmSize the address space it has now, and VmPeak the most of that."""
    with open("/proc/self/status") as f:
        return next((int(line.split()[1]) for line in f if line.startswith(f"{what}:")), 0)


def by_c(call, s, place):
    """bind or connect of a socket, asked of C: it's Android that has to answer, and not anything of Python's."""
    lib = ctypes.CDLL("libc.so" if hasattr(sys, "getandroidapilevel") else None, use_errno=True)
    address = struct.pack("=H", s.family) + place
    if getattr(lib, call)(s.fileno(), address, len(address)):
        raise OSError(ctypes.get_errno(), call)


def tries(what, files_fd=None, asked=None):
    """{"kind: what": "yes", or why not}, for all that `what` names. The app's own process is asked the same, to show what the
    wall refuses and what would have failed anyway. There Python has no sockets and no programs (no_network in python/main.py), so
    `asked` does it, the check's own C (ways.c): 0, or the phone's error."""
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

    def by_ways(kind, name, n=0):
        if error := asked(kind, name, n):
            raise OSError(error, kind)

    def network(address):
        if asked:
            return by_ways("network", *address)
        with socket.socket(socket.AF_INET) as s:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_SNDTIMEO, struct.pack("ll", 5, 0))   # seconds: connect's, too
            by_c("connect", s, struct.pack(">H4s8x", address[1], socket.inet_aton(address[0])))

    def local(name):
        if asked:
            return by_ways("local", name)
        with socket.socket(socket.AF_UNIX) as s:
            by_c("connect", s, b"\0" + name.encode())

    def service(name):   # asked by one of the phone's own programs, which stays behind the wall
        if asked:
            return by_ways("service", name)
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


# ---------------------------------------------------------------- what the seal (cpp/seal.c) refuses

# What C has no function for, or not on every phone, by its number
NEW = {"io_uring_setup": 425, "io_uring_enter": 426, "io_uring_register": 427, "pidfd_open": 434, "clone3": 435, "pidfd_getfd": 438}
RAW = {"x86_64": {"execveat": 322, **NEW}, "aarch64": {"execveat": 281, **NEW}}
UNSEEN = {"io_uring_setup", "io_uring_enter", "io_uring_register", "clone3"}   # "there's no such call", it says to these


def sealed_doors(seal):
    """What each door says before the process is sealed and after, also to a thread that was there before and to one that came later."""
    import threading
    doors, held, newer = Doors(), {}, {}
    sealed = threading.Event()

    def older():
        sealed.wait()
        held.update(doors.tried(raw=False))
    thread = threading.Thread(target=older, daemon=True)   # an error here mustn't leave the process waiting for it
    thread.start()
    said = {"before": doors.tried()}
    try:
        seal()
        said["after"] = doors.tried()
    finally:
        sealed.set()
        thread.join()
    thread = threading.Thread(target=lambda: newer.update(doors.tried(raw=False)))
    thread.start()
    thread.join()
    return {**said, "older": held, "newer": newer, "threads": filters()}


def filters():
    """How many filters each thread of this process has, where the phone's Linux says so: one number, if all have the same."""
    out = set()
    for task in os.listdir("/proc/self/task"):
        with open(f"/proc/self/task/{task}/status") as f:
            out.update(int(line.split()[1]) for line in f if line.startswith("Seccomp_filters:"))
    return sorted(out)


class Doors:
    """Ways out of a process. Each error is the kernel's own, by its number: one Python came up with, as no_network's in
    python/main.py, has none, and would show here as its kind. Some need a socket that was open before."""

    def __init__(self):
        import socket
        self.c = ctypes.CDLL("libc.so" if hasattr(sys, "getandroidapilevel") else None, use_errno=True)
        self.pair = socket.socketpair()
        self.loose = [socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) for _ in range(2)]

    def asked(self, name, *args):
        ctypes.set_errno(0)
        if getattr(self.c, name)(*args) < 0:
            raise OSError(ctypes.get_errno(), name)

    def tried(self, raw=True):
        """{a door: "yes", or why not}. raw: those Android may answer with a signal too, which only Python's main thread can take."""
        import errno, socket, subprocess
        nobody = b"\0nobody-has-this-name"
        address = struct.pack("=H", socket.AF_UNIX) + nobody

        def forked():
            if not (pid := os.fork()):
                os._exit(0)
            os.waitpid(pid, 0)

        def ran():
            subprocess.run([next(p for p in ("/system/bin/true", "/bin/true") if os.path.exists(p))], check=True)

        def spawned():
            path = next(p for p in ("/system/bin/true", "/bin/true") if os.path.exists(p))
            os.waitpid(os.posix_spawn(path, [path], {}), 0)

        nothing = 2 ** 22 + 1   # no process has this number
        tries = {
            "socket: internet": lambda: socket.socket(socket.AF_INET, socket.SOCK_STREAM).close(),
            "socket: internet, 6": lambda: socket.socket(socket.AF_INET6, socket.SOCK_DGRAM).close(),
            "socket: local": lambda: socket.socket(socket.AF_UNIX, socket.SOCK_STREAM).close(),
            "socket: kernel": lambda: socket.socket(16, socket.SOCK_RAW).close(),   # AF_NETLINK
            "socketpair": lambda: [s.close() for s in socket.socketpair()],
            "connect": lambda: by_c("connect", self.loose[0], nobody),
            "sendto": lambda: self.asked("sendto", self.loose[0].fileno(), b"x", 1, 0, address, len(address)),
            "sendmsg": lambda: self.pair[0].sendmsg([b"x"]),
            "bind": lambda: self.asked("bind", self.loose[1].fileno(), address, 2),   # to a name Linux makes up; the same again is fine
            "listen": lambda: self.asked("listen", self.pair[0].fileno(), 1),
            "accept": lambda: self.asked("accept", self.pair[0].fileno(), None, None),
            "fork": forked,
            "a program": ran,
            **({"a program, spawned": spawned} if hasattr(os, "posix_spawn") else {}),   # Android's Python has none
            "exec": lambda: os.execv("/no/such/program", ["it"]),
            "ptrace": lambda: self.asked("ptrace", 16, nothing, None, None),   # PTRACE_ATTACH
            "process_vm_readv": lambda: self.asked("process_vm_readv", nothing, None, 0, None, 0, 0),
            "process_vm_writev": lambda: self.asked("process_vm_writev", nothing, None, 0, None, 0, 0),
        }
        said = {what: outcome(lambda do: do(), do, errno.errorcode) for what, do in tries.items()}
        return {**said, **(self.raw() if raw else {})}

    def raw(self):
        """By number. SIGSYS: Android's own filter, which every app has, ends the app for it."""
        import errno, signal
        took = []
        was = signal.signal(signal.SIGSYS, lambda *_: took.append(True))
        try:
            out = {}
            for name, number in RAW[os.uname().machine].items():
                took.clear()
                ctypes.set_errno(0)
                args = (-100, ctypes.c_char_p(b"/no/such/program"), None, None, 0) if name == "execveat" else (0, None, 0, 0, 0)
                got = self.c.syscall(ctypes.c_long(number), *args)
                error = ctypes.get_errno()
                out[name] = "SIGSYS" if took else "yes" if got >= 0 else errno.errorcode.get(error, str(error))
            return out
        finally:
            if was is not None:   # Android's crash handler has it, which Python can't put back: this process ends soon
                signal.signal(signal.SIGSYS, was)
