#!/usr/bin/env python3
"""Makes testdata/backup.json, the engine's own answers about a backup that lacks something, and what the Overview says of the
last one then. Nothing in it is written by hand: the engine's tests' own made-up profile is backed up, first whole, then with
a file gone, and then with two damaged as well. And whose the last one is, asked before it replaces anything. Fictional data only.

  python3 -I scripts/make_backup_answers.py <a checkout of sanguity/sanguity at the commit in engine.txt>

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests. With --next the
commit may be another one, which engine.txt is to name next.
"""
import json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGINE = os.path.abspath(sys.argv[1])
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    wanted = f.read().strip()
found = subprocess.run(["git", "-C", ENGINE, "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
if "--next" in sys.argv:
    print(f"From {found}, not the one in engine.txt")
elif found != wanted:
    sys.exit(f"The checkout is at {found}, and engine.txt says {wanted}")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_backup as made   # noqa: E402
from server import phone_backup   # noqa: E402

kept = {}


def ask(what, method, path, body=None):
    r = made.inside(method, path, body)
    kept[what] = {"asked": f"{method} {path.removeprefix('/api/')}", **({"body": body} if body is not None else {}), "status": r.status_code, "answer": r.json()}
    return r.json()


def look(pid):
    """What's said of whose a backup is, before it replaces what's on the phone; and of a file that's none. The app's host asks."""
    name = made.inside("POST", made.WAS, {}).json()["name"]
    kept["look"] = {"answer": phone_backup.look(os.path.join(tempfile.gettempdir(), phone_backup._folder(), name))}
    with tempfile.NamedTemporaryFile() as f:
        f.write(b"no backup")
        f.flush()
        try:
            phone_backup.look(f.name)
        except phone_backup.CannotRestore as e:
            kept["look.none"] = {"why": e.why, "said": e.said}


def main():
    made.setUpModule()
    case = made.Lacking()
    try:
        made.clock.start("2026-12-20T17:00:00+00:00")
        case.setUp()
        pid = case.fill()

        def saved(what):
            ask(f"{what}.made", "POST", made.WAS)
            ask(f"{what}.done", "POST", f"{made.WAS}/done", {"name": kept[f"{what}.made"]["answer"]["name"], "saved": True})
            ask(f"{what}.status", "GET", made.WAS)
            kept[f"{what}.overview"] = {"asked": "GET phone/overview", "status": 200,
                                        "answer": made.inside("GET", f"/api/profiles/{pid}/phone/overview").json()["backup"]}
        ask("none.status", "GET", made.WAS)
        saved("whole")
        one, other = case.files(pid)["upload"][:2]
        os.remove(one)
        saved("gone")
        with open(other, "wb") as f:
            f.write(b"\0")
        watch = os.path.join(made.prof.profile_dir(pid), "watch")
        os.makedirs(watch, exist_ok=True)
        with open(os.path.join(watch, "daily.json"), "wb") as f:
            f.write(b"\0")
        saved("both")
        look(pid)
        with open(os.path.join(HERE, "testdata", "backup.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.clock.start(None)
        made.tearDownModule()


main()
