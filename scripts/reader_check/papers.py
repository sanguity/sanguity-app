"""What the phone's own code has to make of the papers in testdata/papers/ (scripts/make_papers.py), and of files made to break
it: tried through walled-off readers on Android (reader_check.py), and in the app on an iPhone (integration_test/phone_test.dart).

Each of CHECKS is called with words(kind=, data=, width=, height=, turn=) and picture_of(files, at, size, name, page, width), which
raise ValueError as phone_host/eyes.py's do, and the folder of the papers. Python's own library is all there is."""
import hashlib, struct, zlib

WIDTH, HEIGHT = 1240, 1754   # the page's
# Whether words that stand on their head are read too, and in the same order. An iPhone does (iphone_check.py), Tesseract doesn't: so
# on an iPhone these checks don't prove that a picture's turn is passed on rightly
FINDS_ITS_WAY = False
TIFF = False   # whether a page of a TIFF can be drawn: on an iPhone


def load(folder, name):
    with open(f"{folder}/{name}", "rb") as f:
        return f.read()


def has(said, *wanted):
    lacks = [w for w in wanted if w not in said]
    assert not lacks, f"{lacks} isn't in: {said[:300]!r}"


def size(png):
    assert png[:16] == b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR", "not a PNG"
    return struct.unpack(">II", png[16:24])


def blank(width, height, laced=False, kind=0, depth=8):
    """A PNG of one colour: kind 0 is grey, 6 has red, green, blue and how much shines through. Laced: in seven goes."""
    def chunk(name, body):
        return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
    bits = depth * {0: 1, 6: 4}[kind]
    goes = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)] if laced else [(0, 0, 1, 1)]
    pack, body = zlib.compressobj(1), []
    for x, y, across, down in goes:
        wide, high = -(-(width - x) // across), -(-(height - y) // down)
        row = b"\0" + b"\xff" * ((wide * bits + 7) // 8)
        while high > 0:
            some = min(high, max(1, (1 << 20) // len(row)))
            body.append(pack.compress(row * some))
            high -= some
    body.append(pack.flush())
    head = struct.pack(">IIBBBBB", width, height, depth, kind, 0, 0, laced)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", b"".join(body)) + chunk(b"IEND", b"")


def whole(picture_of, data, name, page=0, width=1080):
    return picture_of(data, 0, len(data), name, page, width)


def tiff(more):
    """A TIFF of 64 x 64 grey pixels, with more of these entries, {tag: (type, value)}, or others in their place."""
    entries = {256: (3, 64), 257: (3, 64), 258: (3, 8), 259: (3, 1), 262: (3, 1), 273: (4, 1000), 277: (3, 1), 278: (3, 64), 279: (4, 4096), **more}
    body = b"".join(struct.pack("<HHI", tag, kind, 1) + struct.pack("<I", value) for tag, (kind, value) in sorted(entries.items()))
    return (b"II*\0" + struct.pack("<IH", 8, len(entries)) + body + bytes(4)).ljust(1000, b"\0") + b"\x80" * 4096


# What the phones have decoders for and the engine doesn't take, or what only says it's something else
STRANGE = [("a Photoshop file", b"8BPS\0\1" + bytes(6) + struct.pack(">HIIHH", 1, 64, 64, 8, 1) + bytes(12) + b"\0\0" + b"\x80" * 4096),
           ("a HEIC", b"\0\0\0\x18ftypheic\0\0\0\0mif1heic" + bytes(400)), ("a camera's raw file", tiff({50706: (1, 1)})),
           ("one that says only what its pixels are", tiff({262: (3, 32803)})), ("a Canon's", b"II*\0\x10\0\0\0CR\2\0" + bytes(400)),
           ("a PDF for a picture", b"%PDF-1.4\n" + bytes(400)), ("an icon", b"\0\0\1\0\1\0" + bytes(400))]


def stereo(two):
    """two.jpg as a camera with two lenses says it: both pictures are of one kind, and belong together."""
    mpf = two.index(b"MPF\0") + 4   # where its places are counted from
    says = two.index(struct.pack("<HHI", 0xB002, 7, 32), mpf) + 8   # the list: 16 bytes for each picture
    entries = mpf + struct.unpack("<I", two[says:says + 4])[0]
    assert two[entries:entries + 4] == struct.pack("<L", 0x030000), "two.jpg isn't as it was made"
    return two[:entries] + struct.pack("<L", 0x20020002) + two[entries + 4:entries + 16] + struct.pack("<L", 0x020002) + two[entries + 20:]


def in_order(said):
    """Whether the page was read from its top to its bottom."""
    places = [said.find(w) for w in ("Laboratory", "Hemoglobin", "appointment")]
    return -1 not in places and places == sorted(places)


def page_words(words, folder):
    for name, kind, sides, turn in (("page.jpg", "jpg", (WIDTH, HEIGHT), 0), ("page.png", "png", (WIDTH, HEIGHT), 0),
                                    ("lying.jpg", "jpg", (HEIGHT, WIDTH), 90), ("held.jpg", "jpg", (HEIGHT, WIDTH), 90),
                                    ("page.grey", "gray", (WIDTH, HEIGHT), 0), ("two.jpg", "jpg", (WIDTH, HEIGHT), 0)):
        data = load(folder, name)
        said = words(kind=kind, data=zlib.decompress(data) if kind == "gray" else data, width=sides[0], height=sides[1], turn=turn)
        has(said, "Hemoglobin", "11.4")
        assert in_order(said), f"{name} isn't read from top to bottom: {said[:600]!r}"
    said = words(kind="jpg", data=load(folder, "lying.jpg"), width=HEIGHT, height=WIDTH, turn=270)
    note = "turned the wrong way it's " + ("not read" if "Hemoglobin" not in said else "read in the SAME order" if in_order(said) else "read in another order")
    assert FINDS_ITS_WAY or "Hemoglobin" not in said, note + ", so its turn says nothing"
    data = blank(600, 800)
    said = words(kind="png", data=data, width=600, height=800, turn=0)
    assert said == "", f"on an empty sheet it read {said!r}"
    return note + (": that its turn is passed on rightly isn't proven here" if "SAME" in note else "")


def pages(words, picture_of, folder):
    pdf = load(folder, "papers.pdf")

    def read(png):
        return words(kind="png", data=png, width=size(png)[0], height=size(png)[1], turn=0)
    scan = whole(picture_of, pdf, "papers.pdf", 0, 1240)
    has(read(scan), "Hemoglobin", "11.4")
    third = whole(picture_of, pdf, "papers.pdf", 2, 1080)
    assert size(third) == (1080, 1512), f"the third page is {size(third)}"   # of 500 x 700, what's to be seen of it
    has(read(third), "The third page")
    second = picture_of(b"before it" + pdf + b"after it", 9, len(pdf), "papers.pdf", 1, 800)   # one of several in the open file
    assert size(second)[0] == 800, f"the second page is {size(second)}"
    has(read(second), "The second page")


def photos(words, picture_of, folder):
    held = whole(picture_of, load(folder, "held.jpg"), "held.jpg", 0, 1000)
    assert size(held)[0] == 1000 and size(held)[1] in (1414, 1415), f"the photo is {size(held)}"
    has(words(kind="png", data=held, width=1000, height=size(held)[1], turn=0), "Hemoglobin")   # so it stands upright
    for data in (load(folder, "two.jpg"), stereo(load(folder, "two.jpg"))):   # its first picture, and no other
        assert size(whole(picture_of, data, "two.jpg", 0, 1000)) == (1000, 1415), "a photo with a second picture in it isn't drawn"
        try:
            whole(picture_of, data, "two.jpg", 1)
        except ValueError:
            continue
        raise AssertionError("a photo's second picture was drawn")
    page = load(folder, "page.png")
    some = picture_of(b"before it" + page + b"after it", 9, len(page), "page.png", 0, 2000)
    assert size(some) == (WIDTH, HEIGHT), f"it was made larger than it is: {size(some)}"
    for ending in ("gif", "webp", "bmp", *(["tif"] if TIFF else [])):
        assert size(whole(picture_of, load(folder, f"small.{ending}"), f"a.{ending}")) == (120, 80), f"a small {ending} isn't drawn"
    long = whole(picture_of, blank(300, 9000), "a.png", 0, 300)
    assert size(long)[1] <= 4096, f"a long page is {size(long)}"


def refused(words, picture_of, folder):
    jpg, png, pdf = (load(folder, name) for name in ("page.jpg", "page.png", "papers.pdf"))
    noise = b"".join(hashlib.sha256(bytes([i])).digest() for i in range(256))
    bomb = blank(40_000, 40_000, depth=1)
    bad = [("a PNG of 40,000 x 40,000", bomb, "a.png", 0), ("half a JPEG", jpg[:len(jpg) // 2], "a.jpg", 0), ("half a PNG", png[:len(png) // 2], "a.png", 0),
           ("a PDF with a password", load(folder, "locked.pdf"), "a.pdf", 0), ("random bytes for a PDF", noise, "a.pdf", 0),
           ("random bytes for a JPEG", noise, "a.jpg", 0), ("a JPEG's first bytes and random ones", jpg[:300] + noise, "a.jpg", 0),
           ("a page that isn't there", pdf, "a.pdf", 3), ("nothing at all", b"", "a.pdf", 0),
           ("too much to hold whole", blank(6000, 9000, laced=True, kind=6), "a.png", 0),
           ("a JPEG that says its size twice", jpg[:2] + b"\xff\0" + jpg[2:], "a.jpg", 0), ("a very long one", blank(70_000, 1), "a.png", 0),
           *((what, data, "a.tif", 0) for what, data in STRANGE)]
    for what, data, name, page in bad:
        try:
            whole(picture_of, data, name, page)
        except ValueError:
            pass
        else:
            raise AssertionError(f"{what} gave a page")
        kind = name[2:]
        if kind in ("pdf", "tif") or page:
            continue
        try:
            said = words(kind=kind, data=data, width=1000, height=1000, turn=0)
        except ValueError:
            continue
        raise AssertionError(f"{what} gave words: {said[:100]!r}")
    assert size(whole(picture_of, jpg, "page.jpg", 0, 600))[0] == 600, "after all those the next one didn't work"
    has(words(kind="jpg", data=jpg, width=WIDTH, height=HEIGHT, turn=0), "Hemoglobin")


def biggest(words, picture_of, folder):
    """The most that's allowed, of the kinds that take the most memory."""
    big = load(folder, "big.jpg")
    has(words(kind="jpg", data=big, width=7000, height=8571, turn=0), "Hemoglobin")
    assert size(whole(picture_of, big, "big.jpg", 0, 2000))[0] == 2000
    laced = blank(6000, 8300, laced=True, kind=6)   # 200 MB of pixels
    assert size(whole(picture_of, laced, "a.png", 0, 2000))[0] == 2000
    assert words(kind="png", data=laced, width=6000, height=8300, turn=0) == ""


CHECKS = [("words", lambda words, picture_of, folder: page_words(words, folder)), ("pages of a PDF", pages), ("photos", photos),
          ("what can't be read", refused), ("the biggest", biggest)]
