"""Fails if Python was kept from the network (no_network in python/main.py) while a phone's script ran: something in the app then
asked for it, and went without. Not counted is what integration_test/first_opening_test.dart tries on purpose, between two lines
of its own. The scripts for the simulated phones run it on what a run logged:
    python3 -I scripts/network_log.py [--tried] <log>...
--tried: that test ran, so the first log has to have what it tried. Else nothing would be found in it whatever happened"""
import re, sys

KEPT = b"Python was kept from the network: "
WHAT = re.compile(rb"ctypes\.dlsym\S* \w+|\S+")   # what it was, and the name C was asked for, which main.py's OURS may be missing
BEGINS, ENDS = b"The network is tried on purpose", b"The network was tried on purpose"


def look(path):
    """(which kinds were asked for, how many were tried on purpose, whether each such part ended)"""
    kinds, tried, on_purpose = [], 0, False
    with open(path, "rb") as f:
        for line in f:
            if BEGINS in line or ENDS in line:
                if on_purpose != (ENDS in line):
                    return kinds, tried, False
                on_purpose = not on_purpose
            elif KEPT in line:
                if on_purpose:
                    tried += 1
                else:
                    kinds.append(WHAT.match(line.split(KEPT)[1])[0].decode("ascii", "replace"))
    return kinds, tried, not on_purpose


def wrong(paths, tried=False):
    for n, path in enumerate(paths):
        kinds, on_purpose, whole = look(path)
        if kinds:
            yield f"{path}: something in the app asked for the network, and was refused: {', '.join(sorted(set(kinds)))}"
        if not whole:
            yield f"{path}: the lines around what's tried on purpose don't fit, so nobody knows what was asked for besides"
        if tried and not n and not on_purpose:
            yield f"{path}: what the test of the network tried isn't in it, so looking in it shows nothing"


if __name__ == "__main__":
    paths = sys.argv[1:]
    said = list(wrong([p for p in paths if p != "--tried"], "--tried" in paths))
    for line in said:
        print(f"FAIL: {line}", file=sys.stderr)
    sys.exit(bool(said))
