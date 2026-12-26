"""The pictures scripts/store_pictures.sh took, made what the stores take: PNG without alpha, in the size they ask for, and all of
them there. Needs Pillow:
    python scripts/finish_store_pictures.py <iphone's folder> <android's folder> <where they go>"""
import os, sys

from PIL import Image

PAGES = ["overview", "timeline", "lab", "medications", "documents", "adding"]
# Apple's largest iPhone, 6.9 inches; Google's 9:16, at least 1080 wide. Both as their help pages had it on 26 December 2026
SIZES = {"iphone": (1320, 2868), "android": (1080, 1920)}


def finished(path, size):
    """The picture, or a ValueError that says what's wrong with it."""
    with Image.open(path) as it:
        profile, whole = it.info.get("icc_profile"), it.convert("RGBA")
    if whole.size != size:
        raise ValueError(f"{whole.size[0]} x {whole.size[1]}, not {size[0]} x {size[1]}")
    if whole.getchannel("A").getextrema() != (255, 255):
        raise ValueError("a part of it can be seen through")
    if len(whole.resize((99, 216)).getcolors(99 * 216)) < 20:
        raise ValueError("there's nothing on it")
    return whole.convert("RGB"), profile


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    wrong = []
    for phone, folder in zip(SIZES, sys.argv[1:3]):
        os.makedirs(os.path.join(sys.argv[3], phone), exist_ok=True)
        for look in ("light", "dark"):
            for number, page in enumerate(PAGES, 1):
                try:
                    picture, profile = finished(os.path.join(folder, f"{page}-{look}.png"), SIZES[phone])
                except (OSError, ValueError) as e:
                    wrong.append(f"{phone}, {page}, {look}: {e}")
                    continue
                picture.save(os.path.join(sys.argv[3], phone, f"{look}-{number}-{page}.png"), optimize=True, icc_profile=profile)
    sys.exit("\n".join(wrong) or None)
