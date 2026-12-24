"""Android's reader for the engine (server/sandbox.py's `reader`): a process for one job, walled off from the app's files, its
key and the network. The work is android/app/src/main/cpp/reader.c's and Reader.kt's."""
import ctypes, functools, os, threading


@functools.cache
def _library():
    """The one the app's screen has loaded already: loaded only here, it would find no Java and refuse."""
    lib = ctypes.CDLL("libreader.so")
    lib.reader_start.argtypes, lib.reader_start.restype = [ctypes.c_int, ctypes.c_int], ctypes.c_int
    lib.reader_stop.argtypes, lib.reader_stop.restype = [ctypes.c_int], None
    return lib


def start(job_fd, files_fd):
    """Asks for a reader, without waiting for it: (the pipe its answer comes from, what ends it). The caller closes the pipe,
    and calls the other in any case, before or after that and as often as it likes. A reader that can't start, or dies, only
    ends the pipe. It has copies of its own of both files. OSError if one can't even be asked for."""
    lib = _library()
    pipe = lib.reader_start(job_fd, files_fd)
    if pipe < 0:
        raise OSError(-pipe, os.strerror(-pipe))
    once = threading.Lock()

    def stop():
        if once.acquire(blocking=False):
            lib.reader_stop(pipe)
            os.close(pipe)
    try:
        # A copy for the caller: this one's number is how the reader is known, so it stays taken until it's stopped
        return os.dup(pipe), stop
    except OSError:
        stop()
        raise
