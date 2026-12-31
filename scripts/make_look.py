#!/usr/bin/env python3
# /// script
# requires-python = ">=3.12"
# dependencies = ["fonttools[woff]==4.62.1", "skia-pathops==0.9.2", "resvg-py==0.3.3", "pillow==12.3.0"]
# ///
"""Makes what the app's look is built from, all of it committed: run it again only when one of these changes.
  assets/icons/lucide.svg   -> lib/lucide.dart
  assets/icons/drop.svg     -> the launcher icons: Android's vector drawings, with the notifications' small one, and the iPhone's one picture
  Inter, if its folder is given (www/fonts of sanguity/sanguity) -> assets/fonts/, as phones read no .woff2
  Source Serif 4, if its release is given (source-serif-4.005_Desktop.zip of adobe-fonts/source-serif) -> assets/fonts/, cut to
  the letters and the size of the app's large headings, and lib/serif.dart, which letters those are

  uv run scripts/make_look.py [folder with Inter] [Source Serif's zip]
"""

import hashlib
import io
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import ZipFile

import pathops
import resvg_py
from fontTools import subset
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib import SVGPath
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ICONS = ROOT / "assets/icons"
RES = ROOT / "android/app/src/main/res"
WINE, CREAM = "#8a2438", "#fbf4f1"
SVG = "{http://www.w3.org/2000/svg}"


def number(n):
    return f"{n:.3f}".rstrip("0").rstrip(".")


def lucide():
    """Each icon as moves, lines, curves and closings, in absolute places: all lib/icon.dart has to read."""
    lines = []
    for symbol in ET.parse(ICONS / "lucide.svg").getroot().iter(f"{SVG}symbol"):
        pen = RecordingPen()
        SVGPath.fromstring(ET.tostring(symbol)).draw(pen)
        steps = []
        for what, points in pen.value:
            letter = {"moveTo": "M", "lineTo": "L", "curveTo": "C", "closePath": "Z", "endPath": ""}[what]
            steps += [letter, *(number(n) for point in points for n in point)] if letter else []
        first, *rest = symbol.get("id").split("-")
        lines.append(f"  {first}{''.join(map(str.capitalize, rest))}('{' '.join(steps)}')")
    (ROOT / "lib/lucide.dart").write_text(
        "// Made by scripts/make_look.py from assets/icons/lucide.svg: change it there.\n\n"
        "/// Lucide's icons, each as its lines on a square of 24.\nenum Lucide {\n" + ",\n".join(lines) + ";\n\n"
        "  const Lucide(this.lines);\n  final String lines;\n}\n"
    )


def path_of(d, transform=(1, 0, 0, 1, 0, 0)):
    path = pathops.Path()
    SVGPath.fromstring(f'<svg xmlns="http://www.w3.org/2000/svg"><path d="{d}"/></svg>'.encode()).draw(
        TransformPen(path.getPen(), transform)
    )
    return path


def said(path):
    pen = SVGPathPen(None, number)
    path.draw(pen)
    return pen.getCommands()


def launcher():
    drop, beat = (path.get("d") for path in ET.parse(ICONS / "drop.svg").getroot().iter(f"{SVG}path"))
    dot = "M40.6 40a3.4 3.4 0 1 0 6.8 0a3.4 3.4 0 1 0 -6.8 0Z"  # its circle, which Android's drawings don't have
    line = path_of(beat)
    line.stroke(3.6, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
    line.convertConicsToQuads(0.005)
    beat = pathops.op(line, path_of(dot), pathops.PathOp.UNION)
    cut_out = pathops.op(path_of(drop), beat, pathops.PathOp.DIFFERENCE)

    def drawing(name, *parts, side=108, scale=1.05, left=20.4, top=19.09):
        """On Android's square of 108, of which a launcher may show only a circle of 66 in the middle, or on a smaller one."""
        paths = "".join(
            f'        <path android:fillColor="{colour}" android:pathData="{said(path)}"/>\n' for colour, path in parts
        )
        (RES / "drawable" / f"{name}.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n<!-- Made by scripts/make_look.py -->\n'
            '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
            f'    android:width="{side}dp" android:height="{side}dp" android:viewportWidth="{side}" android:viewportHeight="{side}">\n'
            f'    <group android:scaleX="{scale}" android:scaleY="{scale}" android:translateX="{left}" android:translateY="{top}">\n'
            f"{paths}    </group>\n</vector>\n"
        )

    drawing("launcher_drop", (CREAM, path_of(drop)), (WINE, beat))
    drawing("launcher_one_colour", ("#ffffff", cut_out))
    drawing("reminder", ("#ffffff", cut_out), side=24, scale=0.4, left=-0.8, top=-1.3)  # beside a notification

    picture = resvg_py.svg_to_bytes(
        svg_string='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'
        f'<rect width="1024" height="1024" fill="{WINE}"/><g transform="translate(512 512) scale(12.4) translate(-32 -33.25)">'
        f'<path d="{drop}" fill="{CREAM}"/><path d="{said(beat)}" fill="{WINE}"/></g></svg>',
        width=1024,
        height=1024,
    )
    # Apple takes none that could be seen through
    Image.open(io.BytesIO(bytes(picture))).convert("RGB").save(
        ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-1024.png", optimize=True
    )


def inter(folder):
    for name, there in (("Inter", "latin"), ("InterExt", "latin-ext")):
        font = TTFont(next(folder.glob(f"inter-v*-{there}.woff2")))
        font.flavor = None
        font.save(ROOT / f"assets/fonts/{name}.ttf")


# Latin with Vietnamese, the accents that are written after their letter, and the signs of a sentence
SERIF_HAS = [(0x20, 0x24F), (0x2B0, 0x36F), (0x1E00, 0x1EFF), (0x2000, 0x206F), (0x20A0, 0x20BF), (0x2122, 0x2122), (0x2212, 0x2212)]
SERIF_ZIP = "549fdb8f9a682bd06944298621404969f6de77c2e422ff3b8244a1dcd6a0c425"


def serif(release):
    if hashlib.sha256(release.read_bytes()).hexdigest() != SERIF_ZIP:
        sys.exit(f"{release} isn't the release 4.005 of Source Serif 4")
    with ZipFile(release) as files:
        folder = "source-serif-4.005_Desktop"
        font = io.BytesIO(files.read(f"{folder}/VAR/SourceSerif4Variable-Roman.ttf"))
        font = TTFont(font, recalcTimestamp=False)  # the same file each time
        licence = files.read(f"{folder}/LICENSE.md").decode()
    # Drawn for the size of a large heading, and as bold as one can be
    font = instancer.instantiateVariableFont(font, {"opsz": 34, "wght": (400, 700)})
    again = io.BytesIO()
    font.save(again)  # (what was pinned has left holes, which only a font that's read anew doesn't trip over)
    font = TTFont(again, recalcTimestamp=False)
    options = subset.Options(layout_features=["ccmp", "kern", "liga", "locl", "mark", "mkmk"], hinting=False)
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14, 16, 17]
    options.notdef_outline = True
    cut = subset.Subsetter(options)
    cut.populate(unicodes=[one for first, last in SERIF_HAS for one in range(first, last + 1)])
    cut.subset(font)
    # "Source" is a name its licence keeps for the font as Adobe made it
    names = {1: "Sanguity Serif", 3: "Sanguity Serif, cut from Source Serif 4.005", 4: "Sanguity Serif", 6: "SanguitySerif", 16: "Sanguity Serif"}
    for record in font["name"].names:
        record.string = names.get(record.nameID, record.toUnicode())
    font.save(ROOT / "assets/fonts/SourceSerif4.ttf")
    (ROOT / "assets/fonts/SourceSerif4-OFL.txt").write_text(licence.replace("\r\n", "\n"))

    runs = []
    for one in sorted(font.getBestCmap()):
        if runs and runs[-1][1] == one - 1:
            runs[-1][1] = one
        else:
            runs.append([one, one])
    said = [f"\\u{first:04x}" + (f"-\\u{last:04x}" if last > first else "") for first, last in runs]
    lines = [""]
    for one in said:
        if len(lines[-1]) + len(one) > 110:
            lines.append("")
        lines[-1] += one
    (ROOT / "lib/serif.dart").write_text(
        "// Made by scripts/make_look.py from Source Serif 4: change it there.\n\n"
        "/// The letters that assets/fonts/SourceSerif4.ttf has, as a RegExp has them between [ and ].\nconst serifLetters =\n"
        + "\n".join(f"    r'{line}'" for line in lines) + ";\n"
    )


lucide()
launcher()
for given in map(Path, sys.argv[1:]):
    serif(given) if given.suffix == ".zip" else inter(given)
