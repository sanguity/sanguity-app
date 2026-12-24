"""Pictures and words by the phone's own code, for the engine (server/ocr.py's `picture_of` and `words`): Android's decoders and
Tesseract, in the walled-off reader (android/.../Pictures.kt, cpp/reader.c, cpp/words.c), and an iPhone's PDFKit, ImageIO and
Vision, in the reader's thread (ios/Runner/Eyes.swift). Either raises ValueError for what it can't read.

A file crafted to break a decoder may break this too, so what's given out is only what the engine checks again: a text, or a
PNG that was made here."""
import ctypes, errno, functools, importlib.util, mmap, sys

MOST_PIXELS = 60_000_000    # a picture of more isn't decoded: an A4 page at 600 dpi has 35 million
MOST_HELD = 200 * 10**6     # bytes a decoder may have to hold of a whole picture, though a smaller one is asked for
SIDE = 4096                 # pixels: the longest side of a page's picture...
MOST_PNG = 12 * 2**20       # ... and the most bytes, or it's made smaller: the engine takes no more (phone_documents.py)
FRAMES = {n for n in range(0xC0, 0xD0) if n not in (0xC4, 0xC8, 0xCC)}   # the markers of a JPEG that say its size
PROGRESSIVE = {0xC2, 0xC6, 0xCA, 0xCE}
IPHONE = sys.platform == "ios"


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
    if kind == "gray":
        width, height = picture.width, picture.height
        if not (0 < width * height <= MOST_PIXELS and width > 0 and len(data) == width * height):
            raise ValueError("not as many pixels as it says, or too many")
    elif kind not in ("jpg", "png") or (looked := look(data, 0, len(data))) is None or looked[0] != kind:
        raise ValueError("not a picture words are read in")
    else:
        width, height = looked[1:]
    return (_iphone_words if IPHONE else _android_words)(kind, data, width, height, turn)


def picture_of(file, page: int, width: int) -> bytes:
    """A page, from 0, of a PDF or a picture as a PNG `width` pixels wide: less where the picture is smaller itself, or its page
    very long. file: the open file `fd` from `at`, `size` bytes, whose `name` says its type. A photo stands as it was taken."""
    if page < 0 or width < 1 or not 0 < file.size < 2**31:
        raise ValueError("no such page")
    pdf = file.name.lower().endswith(".pdf")
    held = mmap.mmap(file.fd, 0, access=mmap.ACCESS_COPY)   # (nothing writes to it, but ctypes wants it so)
    if file.at + file.size > len(held):
        raise ValueError("the file ends before that")
    if not pdf:
        look(held, file.at, file.at + file.size)
    start = ctypes.byref(ctypes.c_char.from_buffer(held, file.at))
    width = min(width, SIDE)
    while len(png := (_iphone_page if IPHONE else _android_page)(start, file, pdf, page, width)) > MOST_PNG:   # a photo's grain
        if (width := width * 2 // 3) < 200:
            raise ValueError("too large however small it's made")
    return png


def look(data, at, end):
    """(kind, width, height) of a JPEG or a PNG from `at` to `end`, before any decoder has it; None for another kind of file.
    ValueError for one that's cut short, which decoders fill up with grey, that has too many pixels, or that would have to be
    held whole and is too big for that."""
    try:
        if data[at:at + 2] == b"\xff\xd8":
            kind, (width, height, held) = "jpg", _jpeg(data, at + 2, end)
        elif data[at:at + 8] == b"\x89PNG\r\n\x1a\n":
            kind, (width, height, held) = "png", _png(data, at + 8, end)
        else:
            return None
    except IndexError:
        raise ValueError("it ends in the middle of its header") from None
    if not 0 < width * height <= MOST_PIXELS or held > MOST_HELD:
        raise ValueError("no pixels, or too many")
    return kind, width, height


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
        if marker == 0x01 or 0xD0 <= marker <= 0xD8:   # these say nothing more
            at += 2
            continue
        if marker == 0xD9:
            break
        if marker in FRAMES:
            height, width, parts = _number(data, at + 5, 2), _number(data, at + 7, 2), data[at + 9]
            held = 0
            if marker in PROGRESSIVE and parts:   # it's in several goes, so all of it is held, in blocks of 8 x 8 numbers
                each = [(data[i] >> 4, data[i] & 15) for i in range(at + 11, min(at + 11 + 3 * parts, end), 3)]
                most = max((a for a, _ in each), default=1) or 1, max((d for _, d in each), default=1) or 1
                held = sum((width * a // (8 * most[0]) + a) * (height * d // (8 * most[1]) + d) for a, d in each) * 128
            size = width, height, held
        if marker == 0xDA and size:   # the pixels, up to the marker of its end, which can't be among them
            if data.find(b"\xff\xd9", at, end) < 0:
                break
            return size
        at += 2 + _number(data, at + 2, 2)
    raise ValueError("not a whole JPEG")


def _png(data, at, end):
    if data[at + 4:at + 8] == b"IHDR" and at + 25 <= end:
        width, height, depth, laced = _number(data, at + 8, 4), _number(data, at + 12, 4), data[at + 16], data[at + 20]
        while at + 12 <= end:
            if data[at + 4:at + 8] == b"IEND":
                return width, height, width * height * (8 if depth == 16 else 4) if laced else 0
            at += 12 + _number(data, at, 4)
    raise ValueError("not a whole PNG")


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
    for name, takes in (("reader_page", [ctypes.c_void_p, ctypes.c_int64, ctypes.c_int, ctypes.c_int64, ctypes.c_int, ctypes.c_int, out]),
                        ("reader_grey", [ctypes.c_char_p, ctypes.c_int64, ints, ints, out]), ("reader_english", [out])):
        getattr(lib, name).argtypes, getattr(lib, name).restype = takes, ctypes.c_int64
    lib.reader_free.argtypes, lib.reader_free.restype = [ctypes.c_void_p], None
    return lib


@functools.cache
def _tesseract():
    lib = ctypes.CDLL("libwords.so")
    lib.words_in.argtypes = [ctypes.c_char_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_char_p, ctypes.c_int,
                             ctypes.POINTER(ctypes.c_void_p)]
    lib.words_in.restype = ctypes.c_int
    lib.words_free.argtypes, lib.words_free.restype = [ctypes.c_void_p], None
    return lib


def _asked(what, *args):
    """What a function of libreader.so gives out."""
    out = ctypes.c_void_p()
    return _given(what(*args, ctypes.byref(out)), out, _reader().reader_free)


def _android_page(start, file, pdf, page, width):
    if page and not pdf:
        raise ValueError("Android reads a picture's first page only")
    return _asked(_reader().reader_page, start, file.size, file.fd if pdf else -1, file.at, page, width)


def _android_words(kind, data, width, height, turn):
    if kind != "gray":
        wide, high = ctypes.c_int(), ctypes.c_int()
        data = _asked(_reader().reader_grey, data, len(data), ctypes.byref(wide), ctypes.byref(high))
        width, height = wide.value, high.value
    return _tesseracts(data, width, height, turn, _asked(_reader().reader_english))


def _tesseracts(grey, width, height, turn, english):
    out = ctypes.c_void_p()
    error = _tesseract().words_in(grey, width, height, turn, english, len(english), ctypes.byref(out))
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
    lib.eyes_page.argtypes = [ctypes.c_void_p, ctypes.c_int64, ctypes.c_int, ctypes.c_int, ctypes.c_int, out]
    lib.eyes_words.argtypes = [ctypes.c_char_p, ctypes.c_int64, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, out]
    lib.eyes_page.restype = lib.eyes_words.restype = ctypes.c_int64
    lib.eyes_free.argtypes, lib.eyes_free.restype = [ctypes.c_void_p], None
    return lib


def _iphone_page(start, file, pdf, page, width):
    out = ctypes.c_void_p()
    return _given(_eyes().eyes_page(start, file.size, pdf, page, width, ctypes.byref(out)), out, _eyes().eyes_free)


def _iphone_words(kind, data, width, height, turn):
    out = ctypes.c_void_p()
    length = _eyes().eyes_words(data, len(data), kind == "gray", width, height, turn, ctypes.byref(out))
    return _given(length, out, _eyes().eyes_free).decode("utf-8", "replace").strip()
