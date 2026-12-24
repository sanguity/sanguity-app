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


def take(name) -> bool:
    """Whether it was set. For one nobody knows, or none, TZ goes: the C library then asks the phone itself, while the zone
    from before would be wrong without a word."""
    known = _known(name)
    if known:
        os.environ["TZ"] = name
    else:
        os.environ.pop("TZ", None)
    if hasattr(time, "tzset"):   # a phone's Python may have none, but its C library looks at TZ each time
        time.tzset()
    return known
