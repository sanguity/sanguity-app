# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow==12.0.0", "pypdf==6.4.0", "cryptography"]
# ///
"""Makes the papers in testdata/papers/ that the phones' readers are tried on: a laboratory's page about nobody, as a photo, a
scan and a PDF. Usage: uv run scripts/make_papers.py. They're kept in the repository, so a run without changes isn't needed."""
import io, os, zlib

from PIL import Image, ImageDraw, ImageFont
from pypdf import PdfReader, PdfWriter
from pypdf.generic import DecodedStreamObject, DictionaryObject, NameObject, NumberObject, RectangleObject

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TO = os.path.join(ROOT, "testdata", "papers")
ROWS = [("Test", "Result", "Unit", "Range"), ("Hemoglobin", "11.4", "g/dL", "12.0 - 15.5"), ("Hematocrit", "35.1", "%", "36.0 - 46.0"),
        ("White cells", "6.2", "10^9/L", "4.0 - 11.0"), ("Platelets", "251", "10^9/L", "150 - 400"), ("Ferritin", "9", "ug/L", "15 - 150")]


def sheet():
    """The page, 150 dots to the inch."""
    page = Image.new("L", (1240, 1754), 250)
    draw = ImageDraw.Draw(page)

    def font(size):
        f = ImageFont.truetype(os.path.join(ROOT, "assets/fonts/Inter.ttf"), size)
        return f
    draw.text((110, 120), "Example Laboratory", fill=20, font=font(46))
    draw.text((110, 200), "A made-up report. It is about nobody.", fill=40, font=font(28))
    draw.line((110, 270, 1130, 270), fill=90, width=3)
    for i, row in enumerate(ROWS):
        for x, text in zip((110, 480, 700, 890), row):
            draw.text((x, 330 + 70 * i), text, fill=20, font=font(30))
    draw.text((110, 820), "The sample was taken in the morning, before breakfast.", fill=30, font=font(28))
    draw.text((110, 870), "Please bring this letter to your next appointment.", fill=30, font=font(28))
    return page


def save(name, data):
    with open(os.path.join(TO, name), "wb") as f:
        f.write(data)
    print(f"{name}: {len(data):,} bytes")


def bytes_of(picture, kind, **how):
    out = io.BytesIO()
    picture.save(out, kind, **how)
    return out.getvalue()


def pdf_with(jpeg2000, width, height):
    """A page that's one picture of a single grey, which says its own size and colours."""
    writer = PdfWriter()
    sheet = writer.add_blank_page(595, 842)
    picture = DecodedStreamObject()
    picture.set_data(jpeg2000)
    picture.update({NameObject("/Type"): NameObject("/XObject"), NameObject("/Subtype"): NameObject("/Image"),
                    NameObject("/Width"): NumberObject(width), NameObject("/Height"): NumberObject(height),
                    NameObject("/Filter"): NameObject("/JPXDecode")})
    draws = DecodedStreamObject()
    draws.set_data(b"q 595 0 0 842 0 0 cm /Scan Do Q")
    sheet[NameObject("/Resources")] = DictionaryObject({NameObject("/XObject"): DictionaryObject({
        NameObject("/Scan"): writer._add_object(picture)})})
    sheet[NameObject("/Contents")] = writer._add_object(draws)
    out = io.BytesIO()
    writer.write(out)
    return out.getvalue()


def typed(writer, words, box, turn=0):
    """A page with words of its own, of which `box` is to be seen. One that's turned by 180 has them upside down, so that they're
    upright as it's shown."""
    page = writer.add_blank_page(width=box[2] + 100, height=box[3] + 100)
    font = DictionaryObject({NameObject("/Type"): NameObject("/Font"), NameObject("/Subtype"): NameObject("/Type1"),
                             NameObject("/BaseFont"): NameObject("/Helvetica")})
    page[NameObject("/Resources")] = DictionaryObject({NameObject("/Font"): DictionaryObject({NameObject("/F1"): font})})
    drawn = DecodedStreamObject()
    at = f"-1 0 0 -1 {box[2] - 60}" if turn else f"1 0 0 1 {box[0] + 60}"
    drawn.set_data(f"BT /F1 28 Tf {at} {box[1] + 300} Tm ({words}) Tj ET".encode())
    page[NameObject("/Contents")] = writer._add_object(drawn)
    page.cropbox = RectangleObject(box)
    if turn:
        page.rotate(turn)


def main():
    os.makedirs(TO, exist_ok=True)
    page = sheet()
    save("page.grey", zlib.compress(page.quantize(8).convert("L").tobytes(), 9))   # its pixels, 1240 x 1754
    save("page.jpg", bytes_of(page, "JPEG", quality=60))
    save("page.png", bytes_of(page.quantize(8), "PNG", optimize=True))
    # Lying on its side: turned clockwise by 90 it stands upright
    lying = page.transpose(Image.Transpose.ROTATE_90)
    save("lying.jpg", bytes_of(lying, "JPEG", quality=60))
    # The same from a camera that noted how it was held (6: to be turned clockwise by 90)
    held = Image.Exif()
    held[0x0112] = 6
    save("held.jpg", bytes_of(lying, "JPEG", quality=60, exif=held))

    # As many phones save a photo: another picture after the first, and a list of both in it (MPF)
    save("two.jpg", bytes_of(page, "MPO", quality=60, save_all=True, append_images=[Image.new("L", (310, 438), 128)]))
    # The other kinds the engine takes
    small = page.crop((100, 100, 700, 500)).resize((120, 80))
    for ending, kind in (("gif", "GIF"), ("tif", "TIFF"), ("webp", "WEBP"), ("bmp", "BMP")):
        save(f"small.{ending}", bytes_of(small, kind))

    # small.heic isn't made here, as Pillow can't: it's small.tif, saved with pillow-heif 1.9.0

    # A scan in a PDF, in the kind of JPEG that ImageIO has another decoder for
    scan = page.resize((827, 1170))
    save("scan2000.pdf", pdf_with(bytes_of(scan, "JPEG2000", quality_mode="rates", quality_layers=[20]), *scan.size))

    # 60 million pixels, the most that's read, in the kind of JPEG that has to be held whole: the page in a corner of a white sheet
    big = Image.new("RGB", (7000, 8571), "white")
    big.paste(page.resize((2480, 3508)).convert("RGB"), (200, 200))
    save("big.jpg", bytes_of(big, "JPEG", quality=30, progressive=True, subsampling="4:2:0"))

    writer = PdfWriter()
    writer.append(PdfReader(io.BytesIO(bytes_of(page, "PDF", resolution=150, quality=60))))
    typed(writer, "The second page", (0, 0, 595, 842))
    # Only a part of it, off the corner, is to be seen
    typed(writer, "The third page is turned", (50, 70, 550, 770), turn=180)
    out = io.BytesIO()
    writer.write(out)
    save("papers.pdf", out.getvalue())
    writer.encrypt("a password", algorithm="AES-128")
    out = io.BytesIO()
    writer.write(out)
    save("locked.pdf", out.getvalue())


main()
