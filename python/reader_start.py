"""Where Python starts in the process that reads a person's files, walled off from the app (android/.../Reader.kt). It's
handed three open files by number: the job, the person's files, and the pipe to answer on. The engine does the reading."""
import os, sys


def ready():
    """Nothing a file makes Python say goes in the phone's log: it may hold a name, a value or a path. And the days are those of
    the phone's time zone, by the app's own rule, or the two could disagree on one."""
    sys.stdout = sys.stderr = open(os.devnull, "w", encoding="utf-8")
    from phone_host import zone
    zone.take(os.environ.get("TZ"))


def main(job_fd, files_fd, out_fd):
    ready()
    try:
        from server import reader
    except ImportError:   # an engine from before it had one: the pipe's end says that nothing was read
        return os.close(out_fd)
    reader.serve(job_fd, files_fd, out_fd, alone=True)
