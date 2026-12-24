"""The phone's time zone, in TZ, by its name: the engine's days go by it. The app hands it over as Python starts and, when it
has changed, at any time after that (host.py)."""
import logging, os, time, zoneinfo

log = logging.getLogger(__name__)


def _known(name):
    """The C library takes any name, and goes by UTC for one it doesn't know, without a word."""
    try:
        zoneinfo.ZoneInfo(name)
        return True
    except Exception:   # each odd name has an error of its own
        log.error("The phone's time zone isn't known")
        return False


def _settle():
    if hasattr(time, "tzset"):   # a phone's Python may have none, but its C library looks at TZ each time
        time.tzset()


def check():
    """As Python starts: without a TZ that's known, the C library asks the phone itself."""
    if not _known(os.environ.get("TZ")):
        os.environ.pop("TZ", None)
        _settle()


def change(name) -> bool:
    """Whether it's another than before. One nobody knows changes nothing."""
    if name == os.environ.get("TZ") or not _known(name):
        return False
    os.environ["TZ"] = name
    _settle()
    return True
