"""What reads a person's files for the engine (its server/sandbox.py's `reader`): on Android a process of its own, walled off
from the app, or nothing at all; on an iPhone, which allows no other process, a thread of the engine's."""
import os, sys


def reader_for_this_phone():
    # By any of its marks: a Python made for Android may call it "linux"
    if sys.platform == "android" or hasattr(sys, "getandroidapilevel") or "ANDROID_ROOT" in os.environ:
        from .android_reader import start
        return start
    if sys.platform in ("ios", "linux", "darwin"):   # the last two: the computers the tests run on
        from server.reader import in_thread
        return in_thread
    return refuse


def refuse(job_fd, files_fd):
    """No reader: the engine then says that nothing was read."""
    raise OSError("no reader for this system")
