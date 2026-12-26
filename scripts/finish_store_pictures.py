"""The pictures scripts/store_pictures.sh took, made what the stores take: PNG without alpha, in the size they ask for, and all of
them there. Needs Pillow:
    python scripts/finish_store_pictures.py <the folder that has iphone-large, iphone-medium and android> <where they go> [both|android|iphone]"""
import os, sys

from PIL import Image

PAGES = ["overview", "timeline", "lab", "medications", "documents", "adding"]
# As the stores' help pages had it on 26 December 2026: Apple asks for one of its medium iPhones (6.3 inches), and shows a large one's (6.9)
# where there are any; Google wants 9:16, at least 1080 wide
SIZES = {"iphone-large": (1320, 2868), "iphone-medium": (1206, 2622), "android": (1080, 1920)}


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
    which = sys.argv[3] if len(sys.argv) == 4 else "both"
    if len(sys.argv) not in (3, 4) or which not in ("both", "android", "iphone"):
        sys.exit(__doc__)
    wrong = []
    for phone in (it for it in SIZES if which == "both" or it.startswith(which)):
        os.makedirs(os.path.join(sys.argv[2], phone), exist_ok=True)
        for look in ("light", "dark"):
            for number, page in enumerate(PAGES, 1):
                try:
                    picture, profile = finished(os.path.join(sys.argv[1], phone, f"{page}-{look}.png"), SIZES[phone])
                except (OSError, ValueError) as e:
                    wrong.append(f"{phone}, {page}, {look}: {e}")
                    continue
                picture.save(os.path.join(sys.argv[2], phone, f"{look}-{number}-{page}.png"), optimize=True, icc_profile=profile)
    sys.exit("\n".join(wrong) or None)
