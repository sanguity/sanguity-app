"""Where Python starts inside the app: the engine's folders and phone mode, the log, and the host (phone_host/) on the
bridge. The app sets SANGUITY_APP_PORT (the bridge's port), SANGUITY_APP_HOME (its private folder: everything is kept in
sanguity/ there) and TZ (the phone's time zone, by its name, for the engine's days). The bridge runs the file `start`, which
runs this one as __main__."""
import dart_bridge
import _interpreters, sys, threading


def broke(what, kind, error=None):
    """One line of the log: what kind of error it was and where in the code, never its words or its traceback, which hold
    paths."""
    said = kind.__name__
    try:
        from phone_host import raised
        said = raised(error) if error is not None else said
    except Exception:   # it's what's missing or damaged
        pass
    print(f"{what}: {said}", file=sys.stderr, flush=True)


# Before anything else is imported, which may fail
sys.excepthook = lambda kind, error, _: broke("Python stopped", kind, error)
threading.excepthook = lambda e: broke("A thread stopped", e.exc_type, e.exc_value)
sys.unraisablehook = lambda e: broke("Python went on after", e.exc_type, e.exc_value)

# The last is another interpreter in this process, which would be without the hook, asked for from C. Python then ends the process
WAYS_OUT = frozenset({"socket.connect", "socket.bind", "socket.sendto", "socket.sendmsg", "socket.getaddrinfo", "socket.getnameinfo",
                      "socket.gethostbyname", "socket.gethostbyaddr", "urllib.Request", "subprocess.Popen", "_posixsubprocess.fork_exec",
                      "os.system", "os.posix_spawn", "os.exec", "os.fork", "os.forkpty", "cpython.PyInterpreterState_New"})
NAMED = frozenset({"ctypes.dlsym", "ctypes.dlsym/handle"})
# All that C is asked for by name: the reader and the eyes (phone_host/), what stops a reader's thread (the engine's reader.py), and
# which Android it is (platform). One that's missing here is in the log, and fails the phones' scripts (scripts/network_log.py)
OURS = frozenset({"reader_start", "reader_stop", "reader_page", "reader_grey", "reader_english", "reader_free", "words_in", "words_free",
                  "eyes_page", "eyes_words", "eyes_stop", "eyes_free", "os_proc_available_memory", "PyThreadState_SetAsyncExc",
                  "__system_property_get"})


def no_network(event, args):
    """Python asks this before each of these, and once added it can't be taken out. It holds for Python code, the engine's and the
    packages', which gets no socket but a local one, no other program or process, and nothing of C but what the app needs (OURS). It
    doesn't hold for compiled code. Only the app's own code asks a hospital for anything (lib/hospital/sender.dart). Nothing inside the
    app needs an exception: the event loop's own two sockets are local ones, made as a pair, and the reader is reached by a pipe. The
    log never says where to."""
    if event in NAMED:
        name = args[1]
        if type(name) is str and name in OURS:
            return
        event += f" {name}" if type(name) is str and name.isidentifier() else " ?"
    elif event not in WAYS_OUT and (event != "socket.__new__" or args[1] == 1):   # AF_UNIX, on Android and an iPhone too
        return
    print(f"Python was kept from the network: {event}", file=sys.stderr, flush=True)
    raise OSError("Nothing in this app reaches the network")


# Which phone it is: some of Python's library and the packages want to know that as they're imported, and Python keeps the answer. An
# iPhone is asked by what reaches all of Apple's code, so it can't be later
import platform   # noqa: E402
platform.uname()
sys.modules.pop("_ios_support", None)   # it holds what it asked that by
# Before the host, the engine or any package is imported
sys.addaudithook(no_network)
# It asks C for anything by name without the hook. The packages need only its compiled part
sys.modules["cffi"] = None
# Python 3.14's own way to make another interpreter doesn't ask the hook, so what makes one asks here. All of Python's library makes
# them by it, also where it's imported before this runs, as serious_python does on Android. The rest of the module stays: anyio
# imports it at every start where it can't read its own source, as in the app
_interpreters.create = lambda *_, **__: no_network("cpython.PyInterpreterState_New", ())

import contextlib, functools, logging, os, queue, types   # noqa: E402

sessions = queue.SimpleQueue()   # each new screen's ports, by label. Dart's thread only leaves them here
dart_bridge.add_session_restart_handler(sessions.put)

FOLDERS = {"SANGUITY_DATA": "data", "SANGUITY_RECORDS": "records", "TMPDIR": "tmp"}
FILES = {"SANGUITY_BUILD": "build", "SANGUITY_WATCH_FILE": "watch/daily.json", "SANGUITY_WATCH_KEYS": "watch-keys/keys.json",
         "SANGUITY_LEGACY_WWW": "www"}
out = sys.stdout


class OnlyWhere(logging.Handler):
    """The whole log. The host's own lines as they are; of anyone else's (the engine's, a library's) only where in the
    code it was and the type of the exception, since the words and a traceback can hold a name, a value or a path."""
    def filter(self, record):   # first: the engine adds a filter of its own here, which takes the exception off
        if record.exc_info and record.exc_info[0]:
            record.broke = record.exc_info[0].__name__
        return super().filter(record)

    def emit(self, record):
        if record.name.startswith("phone_host"):
            line = record.getMessage()
        else:
            line = (f"{record.levelname} {record.name}: {record.module}.{record.funcName}, line {record.lineno}: "
                    f"{getattr(record, 'broke', 'no exception')}")
        print(line, file=sys.stderr, flush=True)


@functools.cache   # once, however often the host is set up
def keep_the_log_quiet():
    """Before the engine is imported: it adds handlers of its own only where there are none."""
    handler = OnlyWhere()
    for name in (None, "sanguity", "sanguity.security"):
        logger = logging.getLogger(name)
        logger.addHandler(handler)
        logger.propagate = False
    logging.captureWarnings(True)
    sys.stdout = open(os.devnull, "w", encoding="utf-8")   # the engine prints for a server's log, folders and all


@functools.cache   # once, however often the engine is loaded
def say_versions():
    import sqlite3, cryptography
    from cryptography.hazmat.backends.openssl import backend
    print(f"Python {platform.python_version()}, SQLite {sqlite3.sqlite_version}, cryptography {cryptography.__version__}, "
          f"{backend.openssl_version_text()}", file=out, flush=True)


def unpack_again():
    """What Android unpacked may be damaged: without this mark serious_python unpacks it anew as the app's next process
    starts. An iPhone has none. The file start does the same."""
    with contextlib.suppress(OSError):
        os.remove(os.path.join(os.environ["SANGUITY_APP_HOME"], "flet", ".key"))


def load(home, engine):
    """The engine in memory, not started, and what the host asks of it (phone_host/opening.py). It makes no data folder:
    before_start does."""
    for name in ("SANGUITY_RECORDS", "TMPDIR"):   # the engine needs these to be there
        os.makedirs(os.path.join(home, FOLDERS[name]), mode=0o700, exist_ok=True)
    if engine not in sys.path:
        sys.path.insert(0, engine)
    try:
        from server import crypto, main, ocr, phone, phone_backup, phone_documents, phone_words, sandbox
        from phone_host import eyes
        from phone_host.reading import reader_for_this_phone
        if not hasattr(sandbox, "reader"):   # setting it would do nothing, and no file would ever be read
            raise ImportError("the engine takes no reader")
        sandbox.reader = reader_for_this_phone()
        if eyes.IPHONE:   # Android's are given in its reader only (reader_start.py), which alone may open a person's file
            eyes.give(ocr)
        say_versions()
    except Exception:
        unpack_again()
        raise
    incoming = os.path.join(home, FOLDERS["TMPDIR"], phone_backup.INCOMING)

    def restore(password, replace):
        os.stat(incoming)   # first: without a file the engine would clear a restore that waits to be opened
        return phone_backup.restore(incoming, password, replace)

    def look(password):
        return phone_backup.look(incoming, password)
    return types.SimpleNamespace(
        app=main.app, holds_records=phone.holds_records, folder_holds=phone.folder_holds,
        restored_waiting=phone_backup.restored_waiting, before_start=phone_backup.before_start, restore=restore, look=look,
        opened_with=lambda key: crypto.keyring.load()[0] == key, forget=phone_documents.forget,
        read_words=lambda read: phone_words.go_on() if read else phone_words.pause())


def commit(engine):
    """Which engine it is, for the page About, and whether it's no release of it."""
    draft = " (draft)" if os.path.exists(os.path.join(engine, "draft.txt")) else ""   # scripts/fetch_engine.sh
    try:
        with open(os.path.join(engine, "commit.txt"), encoding="ascii") as f:
            return f.read().strip() + draft
    except OSError:
        return "unknown"


def listen(host, port):
    """What the screen on port sends goes to the host, with the port: the host may have another screen when it takes it."""
    dart_bridge.set_enqueue_handler_func(port, functools.partial(host.handle, port))


def set_up(port):
    """The host, started, with the screen on port."""
    keep_the_log_quiet()
    import phone_host
    from phone_host import zone
    from phone_host.host import Host
    zone.take(os.environ.get("TZ"))
    engine = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(phone_host.__file__))), "engine")
    home = os.path.join(os.environ["SANGUITY_APP_HOME"], "sanguity")
    os.environ.update({name: os.path.join(home, path) for name, path in (FOLDERS | FILES).items()}, SANGUITY_PHONE="1")
    host = Host(port, dart_bridge.send_bytes, functools.partial(load, home, engine), commit(engine))
    listen(host, port)
    host.start()
    return host


def say_failed(port):
    """What the host says of a load that failed, when there's no host to say it."""
    try:
        from phone_host import FAILED_SAID
        from phone_host.frames import pack
        dart_bridge.send_bytes(port, pack({"event": "failed", "said": FAILED_SAID}))
    except Exception as e:
        broke("Nobody could be told", type(e), e)


def set_up_or_say(port):
    try:
        return set_up(port)
    except Exception as e:
        broke("The host didn't start", type(e), e)
        unpack_again()
        say_failed(port)


def serve(port):
    """For as long as the app's process lives. A new screen gets the host there is, or, if there's none, another try."""
    host = set_up_or_say(port)
    while True:
        ports = sessions.get()
        if "engine" not in ports:   # phone_host.host's SESSION
            continue
        old, port = port, ports["engine"]
        if host is None:
            if port != old:   # else the same screen's signal again: it has been told
                host = set_up_or_say(port)
            continue
        if port != old:   # the bridge passes on what Dart sends only for a port that has a handler
            dart_bridge.set_enqueue_handler_func(old, None)
            listen(host, port)
        host.restarted(ports)


serve(int(os.environ["SANGUITY_APP_PORT"]))
