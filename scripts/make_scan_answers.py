#!/usr/bin/env python3
"""Makes testdata/scans.json, the engine's own answers about scanned pages that the widget tests go by: a scan saved, each way
it isn't, what's still being read, and what a scan's page says of its words. Nothing in it is written by hand: the engine's
tests' own made-up page goes through its routes, as the app sends it. Fictional data only.

  python3 -I scripts/make_scan_answers.py <a checkout of sanguity/sanguity at the commit in engine.txt>   (or an export of it with commit.txt)

with a Python that has that checkout's requirements for tests. With --next the commit may be another one, which engine.txt is
to name next.
"""
import datetime, json, os, subprocess, sys
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGINE = os.path.abspath(sys.argv[1])
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    wanted = f.read().strip()
if os.path.exists(os.path.join(ENGINE, "commit.txt")):   # an export: git archive <commit> | tar -x, and its commit written there
    with open(os.path.join(ENGINE, "commit.txt"), encoding="ascii") as f:
        found = f.read().strip()
else:
    found = subprocess.run(["git", "-C", ENGINE, "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
if "--next" in sys.argv:   # a commit that engine.txt is to name next
    print(f"From {found}, not the one in engine.txt")
elif found != wanted:
    sys.exit(f"The checkout is at {found}, and engine.txt says {wanted}")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_words as made   # noqa: E402  (first: it sets phone mode's environment and a temporary folder)
from server import clock, phone_add   # noqa: E402

kept = {}


def ask(what, method, path, body=None):
    r = made.inside(method, f"/api/{path}", *([body] if body is not None else []))
    if what in kept:
        raise ValueError(what)
    kept[what] = {"asked": f"{method} {path.split('/', 2)[2] if path.startswith('profiles/') else path}",
                  **({"body": body} if body is not None else {}), "status": r.status_code, "answer": r.json()}
    return kept[what]["answer"]


def scan(what, pid, *pages, said=None, **about):
    """Saved, with these pages left for it; said: how many the app says there are."""
    if pages:
        made.leave(*pages)
    return ask(what, "POST", f"profiles/{pid}/phone/scan",
               {"title": about.get("title"), "day": about.get("day"), "pages": len(pages) if said is None else said})


def main():
    made.setUpModule()
    try:
        pid = made.new_profile()
        one = scan("saved", pid, made.page(300), title="Referral letter", day="2026-03-02")
        rows = [row for month in ask("timeline", "GET", f"profiles/{pid}/phone/timeline")["groups"] for row in month["rows"]]
        ask("record", "GET", f"profiles/{pid}/phone/records/{rows[0]['id']}")   # its day alone was said, and no time
        five = scan("saved.five", pid, *(made.page(400 + n) for n in range(5)))
        scan("again", pid, made.page(300))
        made.phone_add.scan_done()
        scan("none", pid, said=1)
        scan("others", pid, made.page(500), made.page(501), said=1)
        made.phone_add.scan_done()
        later = (clock.today() + datetime.timedelta(9)).isoformat()
        scan("ahead", pid, made.page(502), day=later)
        with mock.patch.object(phone_add, "_free", return_value=0):   # only how much room there is
            scan("full", pid, made.page(502))
        scan("broken", pid, b"no picture")
        ask("done", "POST", "phone/scan/done", {})
        document = f"profiles/{pid}/phone/documents/"
        ask("words.none", "GET", f"profiles/{pid}/phone/words")   # with nothing to read with
        ask("unread", "GET", document + one["doc"])
        gate = made.threading.Event()

        def words(picture):
            gate.wait(20)
            return "" if picture.width == 300 else "Quorvelin 5 mg"
        with made.reading(words):
            made.until(lambda: made.said(pid))
            ask("words.two", "GET", f"profiles/{pid}/phone/words")
            gate.set()
            made.until(lambda: made.state(one["doc"]) and made.state(five["doc"]) and made.said(pid) is None)
            ask("words.read", "GET", f"profiles/{pid}/phone/words")
        ask("unreadable", "GET", document + one["doc"])
        ask("read", "GET", document + five["doc"])
        with open(os.path.join(HERE, "testdata", "scans.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


main()
