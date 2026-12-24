"""What reads a person's files for the engine (its server/sandbox.py's `reader`): on Android a process of its own, walled off
from the app, or nothing at all; on an iPhone, which allows no other process, a thread of the engine's."""
import sys


def reader_for_this_phone():
    if sys.platform == "android":
        from .android_reader import start
        return start
    from server.reader import in_thread
    return in_thread
