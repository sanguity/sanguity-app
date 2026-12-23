"""Looks for the ten recovery words, and for the profiles' names, in what a run on the simulated iPhone leaves in out/:
the phone's log, and what flutter said during each test, where the app's own prints go meanwhile. A file that has any is
deleted, as out/ goes to GitHub. Says which words by their number, never the words.
Usage: python3 scripts/find_phrase.py <the file with the words> <the phone's log> <its size before there was a phrase>
       <flutter's output of a test...>
"""
import os, re, sys

NAMES = ("Zoë", "Ada Test")
# Flutter's own: how far the tests are, with their names, and the build
FLUTTERS = re.compile(r"\d\d:\d\d \+\d+|Running Xcode build|Xcode build done")
APPS = re.compile(r"\((Flutter|dart_bridge)\)")


def words_in(text):
    return set(re.findall(r"[a-z]+(?:-[a-z]+)*", text.lower()))


def found(text, own, before, words):
    """What of the phrase is in text. In the app's own lines, own, a single word counts, unless it was in them before; in
    any other it can be anyone's, so only two in a row do, or one with its number."""
    said, new = [], words_in(own) - words_in(before)
    for n, word in enumerate(words, 1):
        if word in new:
            said.append(f"word {n}, in the app's lines")
        if re.search(rf"\b{n}\. ?{word}\b", text, re.I):
            said.append(f"word {n}, with its number")
        if n < len(words) and re.search(rf"\b{word}(?:[^a-z]{{1,4}}|%20){words[n]}\b", text, re.I):
            said.append(f"words {n} and {n + 1}")
    return said + ["a profile's name" for name in NAMES if re.search(rf"\b{name}\b", text, re.I)]


def main(words, log, size, *outputs):
    with open(words, encoding="utf-8") as f:
        words = f.read().split()
    if len(words) != 10:
        sys.exit("There aren't ten words to look for")
    files = []
    with open(log, "rb") as f:
        raw = f.read()
    apps = lambda part: "\n".join(line for line in part.decode(errors="replace").splitlines() if APPS.search(line))
    files.append((log, raw.decode(errors="replace"), apps(raw), apps(raw[:int(size)])))
    for path in outputs:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        files.append((path, text, "\n".join(line for line in text.splitlines() if not FLUTTERS.match(line)), ""))
    bad = False
    for path, text, own, before in files:
        if "sanguity: ready" not in own:
            print(f"{path} doesn't have the app's own lines, so looking in it shows nothing")
            bad = True
        if said := found(text, own, before, words):
            print(f"{path} had {', '.join(said)}. It was deleted")
            os.remove(path)
            bad = True
    sys.exit(bad)


if __name__ == "__main__":
    main(*sys.argv[1:])
