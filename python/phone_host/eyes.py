"""Pictures and words by the phone's own code, for the engine (server/ocr.py's `picture_of` and `words`): Android's decoders and
Tesseract, in the walled-off reader (android/.../Pictures.kt, cpp/reader.c, cpp/words.c), and an iPhone's PDFKit, ImageIO and
Vision, in the reader's thread (ios/Runner/Eyes.swift). Either raises ValueError for what it can't read.

A file crafted to break a decoder may break this too, so what's given out is only what the engine checks again: a text, or a
PNG that was made here."""
import _thread, collections, ctypes, errno, functools, importlib.util, itertools, mmap, sys, threading

MOST_PIXELS = 60_000_000    # a picture of more isn't decoded: an A4 page at 600 dpi has 35 million
LONGEST = 65_535            # pixels: a side of one
MOST_HELD = 200 * 10**6     # bytes a decoder may have to hold of a whole picture, though a smaller one is asked for
SPARE = 300 * 10**6         # bytes that have to stay free on an iPhone, where all this is in the app itself
ENOUGH = 15_000_000         # pixels words are read in, at most (cpp/words.c, Eyes.swift)
SECONDS = 60                # for the words of a page, on Android: what was read by then is what it says
SIDE = 4096                 # pixels: the longest side of a page's picture...
MOST_PNG = 12 * 2**20       # ... and the most bytes, or it's made smaller: the engine takes no more (phone_documents.py)
# The markers a JPEG can have ahead of its pixels: those that say its size, and the others. Which of them have no length, or are
# passed over, isn't the same for every decoder, so with any other this one and theirs could read two different pictures
FRAMES = {0xC0, 0xC1, 0xC2, 0xC9, 0xCA}   # without those that hardly anything reads: with no loss, or in steps of size
PROGRESSIVE = {0xC2, 0xCA}
AHEAD = {0xC4, 0xCC, 0xDB, 0xDD, *range(0xE0, 0xF0), 0xFE}
KINDS = ("pdf", "jpg", "png", "gif", "tif", "webp", "bmp")   # what the engine takes (its ocr.TYPES), in the order Eyes.swift has too
RAW = {50706: None, 262: (32803, 34892)}   # what a camera's raw file has that's a TIFF else: any DNGVersion, or pixels as they're taken
IPHONE = sys.platform == "ios"
Looked = collections.namedtuple("Looked", "kind width height held")   # no width and height: only the decoder knows them


def give(ocr):
    """Has the engine use these. An engine from before it asked for one is left alone."""
    for name, do in (("picture_of", picture_of), ("words", words)):
        if hasattr(ocr, name):
            setattr(ocr, name, do)


class _Giving:
    """What server.ocr is imported by, in the place of its own loader: that one's work, and then give."""

    def __init__(self, loader):
        self._loader = loader

    def __getattr__(self, name):
        return getattr(self._loader, name)

    def create_module(self, spec):
        return self._loader.create_module(spec)

    def exec_module(self, module):
        self._loader.exec_module(module)
        give(module)


class once_imported:
    """As give, as soon as a job imports server.ocr: it brings much along that most jobs in a reader have no use for. It's the
    first in sys.meta_path until then: sys.meta_path.insert(0, eyes.once_imported)."""

    @staticmethod
    def find_spec(name, path=None, target=None):
        if name != "server.ocr":
            return None
        sys.meta_path.remove(once_imported)
        if spec := importlib.util.find_spec(name):
            spec.loader = _Giving(spec.loader)
        return spec


def words(picture) -> str:
    """The words in a picture: `kind` "jpg", "png" or "gray" (a byte for each pixel, 0 is black), `data`, `width`, `height`, and
    `turn`, how far it has to be turned clockwise to stand upright: 0, 90, 180 or 270. A JPEG is taken as it's stored: what its
    camera noted of how it was held doesn't count. "" where there are none."""
    kind, data, turn = picture.kind, bytes(picture.data), picture.turn
    if turn not in (0, 90, 180, 270):
        raise ValueError("a picture is turned by a quarter, a half or three quarters")
    looked = Looked(kind, picture.width, picture.height, 0)
    if kind == "gray":
        width, height = picture.width, picture.height
        if not (0 < width * height <= MOST_PIXELS and width > 0 and len(data) == width * height):
            raise ValueError("not as many pixels as it says, or too many")
    elif kind not in ("jpg", "png") or (looked := look(data, 0, len(data))) is None or looked[0] != kind:
        raise ValueError("not a picture words are read in")
    return (_iphone_words if IPHONE else _android_words)(looked, data, turn)


def picture_of(file, page: int, width: int) -> bytes:
    """A page, from 0, of a PDF or a picture as a PNG `width` pixels wide: less where the picture is smaller itself, or its page
    very long. file: the open file `fd` from `at`, `size` bytes, whose `name` says its type. A photo stands as it was taken."""
    if page < 0 or width < 1 or not 0 < file.size < 2**31:
        raise ValueError("no such page")
    pdf = file.name.lower().endswith(".pdf")
    held = mmap.mmap(file.fd, 0, access=mmap.ACCESS_COPY)   # (nothing writes to it, but ctypes wants it so)
    if file.at + file.size > len(held):
        raise ValueError("the file ends before that")
    looked = Looked("pdf", 0, 0, 0) if pdf else look(held, file.at, file.at + file.size)
    if looked is None:
        raise ValueError("not a kind of picture that's opened")
    start = ctypes.byref(ctypes.c_char.from_buffer(held, file.at))
    width = min(width, SIDE)
    while len(png := (_iphone_page if IPHONE else _android_page)(start, file, looked, page, width)) > MOST_PNG:   # a photo's grain
        if (width := width * 2 // 3) < 200:
            raise ValueError("too large however small it's made")
    return png


def look(data, at, end):
    """What a picture from `at` to `end` is, before any decoder has it: Looked, or None for a kind the engine doesn't take. Of a
    JPEG and a PNG also its sides, which the decoder has to find too, and the bytes it has to hold. ValueError for one of these
    that's cut short, which decoders fill up with grey, that has too many pixels, or that would have to be held whole and is
    too big for that; and for a camera's raw file that says it's a TIFF."""
    try:
        if data[at:at + 2] == b"\xff\xd8":
            kind, (width, height, held) = "jpg", _jpeg(data, at + 2, end)
        elif data[at:at + 8] == b"\x89PNG\r\n\x1a\n":
            kind, (width, height, held) = "png", _png(data, at + 8, end)
        elif data[at:at + 4] in (b"II*\0", b"MM\0*"):
            _tiff(data, at, end)
            return Looked("tif", 0, 0, 0)
        else:
            kind = ("gif" if data[at:at + 6] in (b"GIF87a", b"GIF89a") else "bmp" if data[at:at + 2] == b"BM"
                    else "webp" if data[at:at + 4] == b"RIFF" and data[at + 8:at + 12] == b"WEBP" else None)
            return kind and Looked(kind, 0, 0, 0)
    except IndexError:
        raise ValueError("it ends in the middle of its header") from None
    if not 0 < width * height <= MOST_PIXELS or max(width, height) > LONGEST or held > MOST_HELD:
        raise ValueError("no pixels, or too many")
    return Looked(kind, width, height, held)


def _number(data, at, size):
    return int.from_bytes(data[at:at + size], "big")


def _jpeg(data, at, end):
    size = None
    while at + 4 <= end:
        if data[at] != 0xFF:
            break
        marker = data[at + 1]
        if marker == 0xFF:
            at += 1
            continue
        length = _number(data, at + 2, 2)
        if marker in FRAMES and size is None:
            height, width, parts = _number(data, at + 5, 2), _number(data, at + 7, 2), data[at + 9]
            if not parts or length != 8 + 3 * parts:
                break
            each = [(data[i] >> 4, data[i] & 15) for i in range(at + 11, min(at + 11 + 3 * parts, end), 3)]
            most = max((a for a, _ in each), default=1) or 1, max((d for _, d in each), default=1) or 1
            size, goes = (width, height), marker in PROGRESSIVE
        elif marker == 0xDA and size:   # the pixels, up to the marker of its end, which can't be among them
            if not 0 < data[at + 4] <= parts or data.find(b"\xff\xd9", at, end) < 0:
                break
            if not goes and data[at + 4] == parts:
                return *size, 0
            # It comes in several goes, or a colour after the other, so all of it is held, in blocks of 8 x 8 numbers
            return *size, sum((size[0] * a // (8 * most[0]) + a) * (size[1] * d // (8 * most[1]) + d) for a, d in each) * 128
        elif marker not in AHEAD or length < 2:
            break
        at += 2 + length
    raise ValueError("not a whole JPEG")


def _png(data, at, end):
    if data[at + 4:at + 8] == b"IHDR" and at + 25 <= end:
        width, height, depth, laced = _number(data, at + 8, 4), _number(data, at + 12, 4), data[at + 16], data[at + 20]
        while at + 12 <= end:
            if data[at + 4:at + 8] == b"IEND":
                return width, height, width * height * (8 if depth == 16 else 4) if laced or IPHONE else 0   # ImageIO holds any
            at += 12 + _number(data, at, 4)
    raise ValueError("not a whole PNG")


def _tiff(data, at, end):
    """Nothing, or ValueError for a camera's raw file, whose decoders are others. What this doesn't know one by, such as a maker's
    name, ImageIO does, which Eyes.swift asks."""
    order = "little" if data[at] == 0x49 else "big"

    def number(i, size):
        return int.from_bytes(data[i:i + size], order)
    first = at + number(at + 4, 4)
    many = number(first, 2)
    if data[at + 8:at + 10] == b"CR" or many > 1000 or first + 2 + 12 * many > end:
        raise ValueError("not a scan's TIFF")
    for i in range(first + 2, first + 2 + 12 * many, 12):
        tag, says = number(i, 2), number(i + 8, 2 if number(i + 2, 2) == 3 else 4)
        if tag in RAW and (RAW[tag] is None or says in RAW[tag]):
            raise ValueError("a camera's raw file")


def _given(length, out, free):
    """The bytes the phone's code left at `out`, or what its error means."""
    if length == -errno.ENOMEM:
        raise MemoryError
    if length < 0:
        raise ValueError("the phone can't read this")
    try:
        return ctypes.string_at(out, length)
    finally:
        free(out)


# ---------------------------------------------------------------- Android, in the walled-off reader

@functools.cache
def _reader():
    """libreader.so, which is loaded there already."""
    lib, out = ctypes.CDLL("libreader.so"), ctypes.POINTER(ctypes.c_void_p)
    ints = ctypes.POINTER(ctypes.c_int)
    for name, takes in (("reader_page", [ctypes.c_void_p, ctypes.c_int64, ctypes.c_int, ctypes.c_int64, *[ctypes.c_int] * 4, out]),
                        ("reader_grey", [ctypes.c_char_p, ctypes.c_int64, ints, ints, out]), ("reader_english", [out])):
        getattr(lib, name).argtypes, getattr(lib, name).restype = takes, ctypes.c_int64
    lib.reader_free.argtypes, lib.reader_free.restype = [ctypes.c_void_p], None
    return lib


@functools.cache
def _tesseract():
    lib = ctypes.CDLL("libwords.so")
    lib.words_in.argtypes = [ctypes.c_char_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_int,
                             ctypes.POINTER(ctypes.c_void_p)]
    lib.words_in.restype = ctypes.c_int
    lib.words_free.argtypes, lib.words_free.restype = [ctypes.c_void_p], None
    return lib


def _asked(what, *args):
    """What a function of libreader.so gives out."""
    out = ctypes.c_void_p()
    return _given(what(*args, ctypes.byref(out)), out, _reader().reader_free)


def _android_page(start, file, looked, page, width):
    pdf = looked.kind == "pdf"
    if page and not pdf or looked.kind == "tif":   # (it would take one for a camera's)
        raise ValueError("Android reads a picture's first page only, and no TIFF")
    return _asked(_reader().reader_page, start, file.size, file.fd if pdf else -1, file.at, page, width, looked.width, looked.height)


def _android_words(looked, data, turn):
    kind, width, height, _ = looked
    if kind != "gray":
        wide, high = ctypes.c_int(width), ctypes.c_int(height)
        data = _asked(_reader().reader_grey, data, len(data), ctypes.byref(wide), ctypes.byref(high))
        width, height = wide.value, high.value
    return _tesseracts(data, width, height, turn, _asked(_reader().reader_english))


def _tesseracts(grey, width, height, turn, english):
    out = ctypes.c_void_p()
    error = _tesseract().words_in(grey, width, height, turn, english, len(english), int(SECONDS * 1000), ctypes.byref(out))
    if error == 0:
        try:
            return ctypes.string_at(out).decode("utf-8", "replace").strip()
        finally:
            _tesseract().words_free(out)
    if error == -errno.EINVAL:
        raise ValueError("no words can be looked for in this")
    raise MemoryError if error == -errno.ENOMEM else OSError(-error, "Tesseract didn't start")


# ---------------------------------------------------------------- an iPhone

@functools.cache
def _eyes():
    """The app itself has them."""
    lib, out = ctypes.CDLL(None), ctypes.POINTER(ctypes.c_void_p)
    lib.eyes_page.argtypes = [ctypes.c_void_p, ctypes.c_int64, *[ctypes.c_int] * 5, ctypes.c_int64, out]
    lib.eyes_words.argtypes = [ctypes.c_char_p, ctypes.c_int64, *[ctypes.c_int] * 5, out]
    lib.eyes_stop.argtypes, lib.eyes_stop.restype = [ctypes.c_int], None
    lib.eyes_page.restype = lib.eyes_words.restype = ctypes.c_int64
    lib.eyes_free.argtypes, lib.eyes_free.restype = [ctypes.c_void_p], None
    return lib


_alone = threading.Lock()   # held by the one call that's in the phone's code
_numbers = itertools.count(1)


def _one_by_one(call, stop=None):
    """What call() gives, once every one before it has returned. The engine ends a reader's thread by raising something in it,
    wherever it is, but nothing ends the phone's code from outside: so that's called in a thread of its own, which nothing is raised
    in, and which lets the next one go ahead when it has really returned. This one only waits, in short steps: it can be stopped at
    any time, and then a call that hasn't begun never does, and for one that has there's stop().
    So this thread takes no lock that anyone else needs. Thread.start() would: threading's own, which stays taken if this one is
    stopped just then, and no thread could start any more."""
    given_up, begun, came, over = [], [], [], _thread.allocate_lock()
    over.acquire()   # until the call has returned. Nobody else knows this one

    def work():
        try:
            while not _alone.acquire(timeout=0.1):
                if given_up:
                    return
            try:
                begun.append(True)
                if not given_up:
                    came.append((call(), None))
            except BaseException as e:   # it's raised below
                came.append((None, e))
            finally:
                _alone.release()
            if given_up:   # an error holds on to all it went through, the file too, and this list with it
                came.clear()
        finally:
            over.release()
    try:
        _thread.start_new_thread(work, ())
        while not over.acquire(timeout=0.1):
            pass
    except BaseException:
        given_up.append(True)
        came.clear()
        if stop and begun:
            stop()
        raise
    said, error = came.pop()
    try:
        if error:
            raise error
        return said
    finally:
        error = None


def _free():
    """How many bytes the app may still take before the phone ends it; 0 where that isn't known, as on a simulated one."""
    ask = getattr(ctypes.CDLL(None), "os_proc_available_memory", None)
    if ask is None:
        return 0
    ask.argtypes, ask.restype = [], ctypes.c_size_t
    return ask()


def _room(needed):
    """How many bytes of a picture may be held, beside what else is needed. MemoryError if there's no room now: later there may be."""
    if not (free := _free()):
        return MOST_HELD
    if free < needed + SPARE:
        raise MemoryError
    return min(MOST_HELD, free - needed - SPARE)


def _iphone_page(start, file, looked, page, width):
    if page and looked.kind not in ("pdf", "tif"):   # what else is in the file, nobody has looked at
        raise ValueError("such a picture has one page")

    def call():
        room = _room(looked.held + file.size + 8 * width * min(SIDE, 2 * width))   # a copy of the file, and its page twice
        out = ctypes.c_void_p()
        return _given(_eyes().eyes_page(start, file.size, KINDS.index(looked.kind), page, width, looked.width, looked.height, room,
                                        ctypes.byref(out)), out, _eyes().eyes_free)
    return _one_by_one(call)


def _iphone_words(looked, data, turn):
    number, (kind, width, height, held) = next(_numbers), looked

    def call():
        _room(held + len(data) + 8 * min(width * height, ENOUGH))
        out = ctypes.c_void_p()
        return _given(_eyes().eyes_words(data, len(data), 0 if kind == "gray" else KINDS.index(kind), width, height, turn, number,
                                         ctypes.byref(out)), out, _eyes().eyes_free)
    return _one_by_one(call, lambda: _eyes().eyes_stop(number)).decode("utf-8", "replace").strip()
