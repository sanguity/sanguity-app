"""Run in the app on a simulated iPhone, in its own Python (integration_test/phone_test.dart): what papers.py asks, of the
iPhone's own code by way of phone_host/eyes.py, in a thread, as the engine's reader has one there. Leaves a line for each check at
$SAID, and at last "all of it" if nothing was wrong."""
import os, sys, tempfile, threading, time, traceback, types

HERE = os.path.join(os.environ["REPOSITORY"], "scripts", "reader_check")
lines = []


def memory():
    import resource
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // 1024 ** 2


def look():
    from phone_host import eyes
    sys.path.append(HERE)
    import papers
    papers.FINDS_ITS_WAY = True
    lines.append(f"before the first of them the app had {memory()} MB at most")

    def words(**picture):
        return eyes.words(types.SimpleNamespace(**picture))

    def picture_of(files, at, size, name, page, width):
        with tempfile.TemporaryFile() as f:
            f.write(files)
            f.flush()
            return eyes.picture_of(types.SimpleNamespace(fd=f.fileno(), at=at, size=size, name=name), page, width)
    wrong = 0
    for name, check in papers.CHECKS:
        at = time.monotonic()
        try:
            note = check(words, picture_of, os.path.join(os.environ["REPOSITORY"], "testdata", "papers"))
            lines.append(f"{name}: {time.monotonic() - at:.1f} s, the app had {memory()} MB at most until then" + (f"; {note}" if note else ""))
        except Exception as e:
            wrong += 1
            lines.append(f"FAIL {name}: {type(e).__name__}: {e} (line {traceback.extract_tb(e.__traceback__)[-1].lineno})".replace("\n", " "))
    return wrong


def work():
    try:
        wrong = look()
    except BaseException as e:
        wrong = 1
        lines.append(f"FAIL the check broke: {type(e).__name__}: {e}".replace("\n", " "))
    with open(os.environ["SAID"] + ".part", "w", encoding="utf-8") as f:
        f.write("\n".join([*lines, f"{wrong} went wrong" if wrong else "all of it"]) + "\n")
    os.rename(f.name, os.environ["SAID"])


thread = threading.Thread(target=work)
thread.start()
thread.join()
