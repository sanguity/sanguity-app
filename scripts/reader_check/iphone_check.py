"""Run in the app on a simulated iPhone, in its own Python (integration_test/phone_test.dart): what papers.py asks, of the
iPhone's own code by way of phone_host/eyes.py, in a thread, as the engine's reader has one there. Leaves a line for each check at
$SAID, and at last "all of it" if nothing was wrong."""
import ctypes, os, struct, sys, tempfile, threading, time, traceback, types

HERE = os.path.join(os.environ["REPOSITORY"], "scripts", "reader_check")
lines = []


def memory():
    import resource
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // 1024 ** 2


class Ended(BaseException):
    """As the engine's, which it raises in a reader's thread to stop it."""


def called(data):
    """What ImageIO calls this kind of file."""
    lib, at = ctypes.CDLL(None), ctypes.c_void_p
    for name, gives, takes in (("CFDataCreate", at, [at, ctypes.c_char_p, ctypes.c_long]), ("CGImageSourceCreateWithData", at, [at, at]),
                               ("CGImageSourceGetType", at, [at]), ("CGImageSourceGetCount", ctypes.c_size_t, [at]),
                               ("CFStringGetCString", ctypes.c_bool, [at, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32])):
        getattr(lib, name).restype, getattr(lib, name).argtypes = gives, takes
    source, name = lib.CGImageSourceCreateWithData(lib.CFDataCreate(None, data, len(data)), None), ctypes.create_string_buffer(100)
    kind = source and lib.CGImageSourceGetType(source)
    if not kind or not lib.CFStringGetCString(kind, name, len(name), 0x08000100):   # UTF-8
        return "nothing"
    return f"{name.value.decode()} ({lib.CGImageSourceGetCount(source)})"


def opens(data):
    """Whether ImageIO decodes it, when it's asked straight and not by way of Eyes.swift."""
    lib, at = ctypes.CDLL(None), ctypes.c_void_p
    for name, gives, takes in (("CFDataCreate", at, [at, ctypes.c_char_p, ctypes.c_long]), ("CGImageSourceCreateWithData", at, [at, at]),
                               ("CGImageSourceCreateImageAtIndex", at, [at, ctypes.c_size_t, at]), ("CGImageGetWidth", ctypes.c_size_t, [at])):
        getattr(lib, name).restype, getattr(lib, name).argtypes = gives, takes
    source = lib.CGImageSourceCreateWithData(lib.CFDataCreate(None, data, len(data)), None)
    picture = source and lib.CGImageSourceCreateImageAtIndex(source, 0, None)
    return bool(picture) and lib.CGImageGetWidth(picture) > 0


def allowed(words, picture_of, folder):
    """What the app told the whole process as it started (openOnlyThese in Eyes.swift): the kinds it needs are decoded, and no other."""
    import papers
    for name in ("page.jpg", "two.jpg", "page.png", "small.gif", "small.tif", "small.webp", "small.bmp", "small.heic"):
        assert opens(papers.load(folder, name)), f"{name} isn't decoded any more"
    inside = papers.blank(32, 32)   # an icon of Windows', with that PNG in it: whole, and of no kind that's needed
    icon = struct.pack("<3H4B2H2I", 0, 1, 1, 32, 32, 0, 0, 1, 32, len(inside), 22) + inside
    assert opens(inside), "the PNG in the icon isn't decoded"
    assert not opens(icon), "a kind that wasn't allowed is decoded"
    scan = papers.load(folder, "scan2000.pdf")
    page = papers.whole(picture_of, scan, "scan2000.pdf", 0, 1240)
    papers.has(words(kind="png", data=page, width=papers.size(page)[0], height=papers.size(page)[1], turn=0), "Hemoglobin", "11.4")


def stopped(words, picture_of, folder):
    """The engine stops the thread that waits for words: it ends at once, and the next call works."""
    import papers
    from phone_host import eyes
    ended = []

    def reads():
        try:
            words(kind="jpg", data=papers.load(folder, "big.jpg"), width=7000, height=8571, turn=0)
            ended.append("it was read before it could be stopped")
        except Ended:
            ended.append("stopped")
    thread = threading.Thread(target=reads)
    thread.start()
    while not eyes._alone.locked() and thread.is_alive():
        time.sleep(0.01)
    time.sleep(1)   # it's in the phone's code
    ctypes.pythonapi.PyThreadState_SetAsyncExc(ctypes.c_ulong(thread.ident), ctypes.py_object(Ended))
    at = time.monotonic()
    thread.join(5)
    assert not thread.is_alive() and time.monotonic() - at < 2, "the thread that waits doesn't end"
    waited = time.monotonic() - at
    assert papers.size(papers.whole(picture_of, papers.load(folder, "page.png"), "page.png", 0, 300))[0] == 300
    return f"{ended[0]} after {waited:.1f} s, and the next one was there after {time.monotonic() - at:.1f} s"


def look():
    from phone_host import eyes
    sys.path.append(HERE)
    import papers
    papers.FINDS_ITS_WAY = papers.TIFF = True
    lines.append(f"what the phone says is free for the app: {eyes._free() // 10**6} MB (0: it doesn't say)")
    lines.append(f"before the first of them the app had {memory()} MB at most")

    def words(**picture):
        return eyes.words(types.SimpleNamespace(**picture))

    def picture_of(files, at, size, name, page, width):
        with tempfile.TemporaryFile() as f:
            f.write(files)
            f.flush()
            return eyes.picture_of(types.SimpleNamespace(fd=f.fileno(), at=at, size=size, name=name), page, width)
    folder = os.path.join(os.environ["REPOSITORY"], "testdata", "papers")
    two = papers.load(folder, "two.jpg")
    kinds = {"a photo with a second picture": two, "one of two lenses": papers.stereo(two),
             **{name: papers.load(folder, name) for name in ("page.jpg", "page.png", "small.gif", "small.tif", "small.webp", "small.bmp", "small.heic")}}
    lines.extend(f"ImageIO calls {what}: {called(data)}" for what, data in kinds.items())
    wrong = 0
    for name, check in [*papers.CHECKS, ("the kinds that are decoded", allowed), ("one that's stopped", stopped)]:
        at = time.monotonic()
        try:
            note = check(words, picture_of, folder)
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
