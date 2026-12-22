"""Where Python starts inside the app: the engine's folders and phone mode, the log, and the host (phone_host/) on the
bridge. The app sets SANGUITY_APP_PORT (the bridge's port) and SANGUITY_APP_HOME (its private folder: everything is kept
in sanguity/ there). The bridge runs this file as __main__, with no __file__."""
import dart_bridge

early = {}   # a new screen's ports, should it open before the host below can hear of them
dart_bridge.add_session_restart_handler(early.update)

import functools, logging, os, platform, sys, threading   # noqa: E402

import phone_host   # noqa: E402
from phone_host.host import SESSION, Host   # noqa: E402

ENGINE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(phone_host.__file__))), "engine")
HOME = os.path.join(os.environ["SANGUITY_APP_HOME"], "sanguity")
FOLDERS = {"SANGUITY_DATA": "data", "SANGUITY_RECORDS": "records", "TMPDIR": "tmp"}   # the engine needs these to be there
FILES = {"SANGUITY_BUILD": "build", "SANGUITY_WATCH_FILE": "watch/daily.json", "SANGUITY_WATCH_KEYS": "watch-keys/keys.json",
         "SANGUITY_LEGACY_WWW": "www", "SANGUITY_KEY_FILE": "keys/data_key"}
log = logging.getLogger("phone_host.main")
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


def keep_the_log_quiet():
    """Before the engine is imported: it adds handlers of its own only where there are none."""
    handler = OnlyWhere()
    for name in (None, "sanguity", "sanguity.security"):
        logger = logging.getLogger(name)
        logger.addHandler(handler)
        logger.propagate = False
    logging.captureWarnings(True)
    sys.stdout = open(os.devnull, "w", encoding="utf-8")   # the engine prints for a server's log, folders and all
    sys.excepthook = lambda kind, *_: log.error("Python stopped: %s", kind.__name__)
    threading.excepthook = lambda e: log.error("A thread stopped: %s", e.exc_type.__name__)
    sys.unraisablehook = lambda e: log.error("Python went on after: %s", e.exc_type.__name__)


@functools.cache   # once, however often the engine is started
def say_versions():
    import sqlite3, cryptography
    from cryptography.hazmat.backends.openssl import backend
    print(f"Python {platform.python_version()}, SQLite {sqlite3.sqlite_version}, cryptography {cryptography.__version__}, "
          f"{backend.openssl_version_text()}", file=out, flush=True)


def load():
    for path in [*FOLDERS.values(), "keys"]:
        os.makedirs(os.path.join(HOME, path), mode=0o700, exist_ok=True)
    key = os.environ["SANGUITY_KEY_FILE"]
    if os.path.exists(key) and not os.path.getsize(key):
        os.remove(key)   # stopped between making it and writing the key: the engine makes one only where there's none
    if ENGINE not in sys.path:
        sys.path.insert(0, ENGINE)
    from server import main
    say_versions()
    return main.app


def commit():
    try:
        with open(os.path.join(ENGINE, "commit.txt"), encoding="ascii") as f:
            return f.read().strip()
    except OSError:
        return "unknown"


keep_the_log_quiet()
os.environ.update({name: os.path.join(HOME, path) for name, path in (FOLDERS | FILES).items()}, SANGUITY_PHONE="1")
port = int(os.environ["SANGUITY_APP_PORT"])
host = Host(port, dart_bridge.send_bytes, load, commit())


def restarted(ports):
    """A new screen: the bridge passes on what Dart sends only for a port that has a handler."""
    global port
    if SESSION in ports:
        dart_bridge.set_enqueue_handler_func(port, None)
        port = ports[SESSION]
        dart_bridge.set_enqueue_handler_func(port, host.handle)
        host.restarted(ports)


dart_bridge.set_enqueue_handler_func(port, host.handle)
dart_bridge.add_session_restart_handler(restarted)
host.start()
if early:
    restarted(early)
try:
    threading.Event().wait()   # for as long as the app's process lives
except KeyboardInterrupt:   # serious_python's terminate()
    host.stop()
