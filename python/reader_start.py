"""Where Python starts in the process that reads a person's files, walled off from the app (android/.../Reader.kt). It's
handed three open files by number: the job, the person's files, and the pipe to answer on. The engine does the reading."""
import ctypes, os, sys


def ready():
    """Nothing a file makes Python say goes in the phone's log: it may hold a name, a value or a path. And the days are those of
    the phone's time zone, by the app's own rule, or the two could disagree on one."""
    sys.stdout = sys.stderr = open(os.devnull, "w", encoding="utf-8")
    from phone_host import zone
    zone.take(os.environ.get("TZ"))


def seal():
    """No sockets, other processes or programs from here on (cpp/seal.c). Raises where that can't be had, and then nothing is read."""
    if wrong := ctypes.CDLL("libreader.so").reader_seal(0):
        raise OSError(-wrong, "not sealed")


def main(job_fd, files_fd, out_fd):
    ready()
    from phone_host import eyes
    sys.meta_path.insert(0, eyes.once_imported)   # before anything of the engine's, which may import what it's for
    from server import reader
    seal()   # before the job or a file is looked at, and for good
    reader.serve(job_fd, files_fd, out_fd, alone=True)
