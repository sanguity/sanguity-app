"""Where Python starts inside the app: the engine's folders and phone mode, the log, and the host (phone_host/) on the
bridge. The app sets SANGUITY_APP_PORT (the bridge's port) and SANGUITY_APP_HOME (its private folder: everything is kept
in sanguity/ there). The bridge runs the file `start`, which runs this one as __main__."""
import dart_bridge
import sys, threading


def broke(what, kind):
    """One line of the log: what kind of error it was, never its words or its traceback, which hold paths."""
    print(f"{what}: {kind.__name__}", file=sys.stderr, flush=True)


sys.excepthook = lambda kind, *_: broke("Python stopped", kind)   # before anything else is imported, which may fail
threading.excepthook = lambda e: broke("A thread stopped", e.exc_type)
sys.unraisablehook = lambda e: broke("Python went on after", e.exc_type)

import functools, logging, os, platform, queue   # noqa: E402

sessions = queue.SimpleQueue()   # each new screen's ports, by label. Dart's thread only leaves them here
dart_bridge.add_session_restart_handler(sessions.put)

FOLDERS = {"SANGUITY_DATA": "data", "SANGUITY_RECORDS": "records", "TMPDIR": "tmp"}   # the engine needs these to be there
FILES = {"SANGUITY_BUILD": "build", "SANGUITY_WATCH_FILE": "watch/daily.json", "SANGUITY_WATCH_KEYS": "watch-keys/keys.json",
         "SANGUITY_LEGACY_WWW": "www", "SANGUITY_KEY_FILE": "keys/data_key"}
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


@functools.cache   # once, however often the engine is started
def say_versions():
    import sqlite3, cryptography
    from cryptography.hazmat.backends.openssl import backend
    print(f"Python {platform.python_version()}, SQLite {sqlite3.sqlite_version}, cryptography {cryptography.__version__}, "
          f"{backend.openssl_version_text()}", file=out, flush=True)


def load(home, engine):
    for path in [*FOLDERS.values(), "keys"]:
        os.makedirs(os.path.join(home, path), mode=0o700, exist_ok=True)
    key = os.environ["SANGUITY_KEY_FILE"]
    if os.path.exists(key) and not os.path.getsize(key):
        os.remove(key)   # stopped between making it and writing the key: the engine makes one only where there's none
    if engine not in sys.path:
        sys.path.insert(0, engine)
    from server import main
    say_versions()
    return main.app


def commit(engine):
    try:
        with open(os.path.join(engine, "commit.txt"), encoding="ascii") as f:
            return f.read().strip()
    except OSError:
        return "unknown"


def listen(host, port):
    """What the screen on port sends goes to the host, with the port: the host may have another screen when it takes it."""
    dart_bridge.set_enqueue_handler_func(port, functools.partial(host.handle, port))


def set_up(port):
    """The host, started, with the screen on port."""
    keep_the_log_quiet()
    import phone_host
    from phone_host.host import Host
    engine = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(phone_host.__file__))), "engine")
    home = os.path.join(os.environ["SANGUITY_APP_HOME"], "sanguity")
    os.environ.update({name: os.path.join(home, path) for name, path in (FOLDERS | FILES).items()}, SANGUITY_PHONE="1")
    host = Host(port, dart_bridge.send_bytes, functools.partial(load, home, engine), commit(engine))
    listen(host, port)
    host.start()
    return host


def say_failed(port):
    """What the host says of a start that failed, when there's no host to say it."""
    try:
        from phone_host import FAILED_SAID
        from phone_host.frames import pack
        dart_bridge.send_bytes(port, pack({"event": "failed", "said": FAILED_SAID}))
    except Exception as e:
        broke("Nobody could be told", type(e))


def set_up_or_say(port):
    try:
        return set_up(port)
    except Exception as e:
        broke("The host didn't start", type(e))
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
