#!/usr/bin/env python3
"""Makes testdata/more.json, the engine's own answers about More that the widget tests go by. Nothing in it is written by
hand: the made-up records go through the engine's tests' own ways in, and what's kept is what the engine answered.
Fictional data only.

  python3 -I scripts/make_more_answers.py <a git repository that has sanguity/sanguity's commit in engine.txt>

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests. --next <commit> is
for one that engine.txt is to name next.
"""
import atexit, io, json, os, shutil, subprocess, sys, tarfile, tempfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    commit = sys.argv[sys.argv.index("--next") + 1] if "--next" in sys.argv else f.read().strip()
files = subprocess.run(["git", "-C", sys.argv[1], "archive", commit], capture_output=True, check=True).stdout
ENGINE = tempfile.mkdtemp()
atexit.register(shutil.rmtree, ENGINE, True)
tarfile.open(fileobj=io.BytesIO(files)).extractall(ENGINE, filter="data")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_more as made   # noqa: E402  (first: it sets phone mode's environment)
import test_phone_timeline as tl   # noqa: E402
from server import db as dbm, edits, phone, phone_damage, phone_export, phone_meds   # noqa: E402
from unittest import mock   # noqa: E402

NOON = "2026-12-11T17:00:00+00:00"
LONG = "Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger"
LONG_LAB = "Bartholomewin-Featherstonehaugh antibodies, immunoglobulin G, quantitative, by immunoassay"
kept = {}


class Book:
    """One profile; each answer kept is named "book.what"."""
    def __init__(self, name, pid):
        self.name, self.pid = name, pid

    def ask(self, what, method, path="", body=None):
        r = made.inside(method, f"/api/profiles/{self.pid}{path}", body)
        if what:
            if f"{self.name}.{what}" in kept:
                raise ValueError(what)
            kept[f"{self.name}.{what}"] = {"asked": f"{method} {path.lstrip('/')}", **({"body": body} if body is not None else {}),
                                          "status": r.status_code, "answer": r.json()}
        return r.json()

    def all(self, what=""):
        for page in ("profile", "also", "changes"):
            self.ask(page + what, "GET", f"/phone/{page}")

    def set(self, what, key, value):
        return self.ask(what, "PUT", "/phone/profile", {"key": key, "value": value})

    def edit(self, action, event, **more):
        with dbm.transaction(made.DB):
            edits.add(made.DB, self.pid, made.UID, action, event, **more)

    def named(self):
        page = json.loads(made.records.page(made.DB, self.pid)[0])
        return {(e["k"], e["title"]): e["id"] for e in page["events"]}


def row(**more):
    return {"lab": "Magnesium", "unit": "mg/dL", "sex": "any", "ageFrom": None, "ageTo": None, "low": 1.6, "high": 2.4, **more}


def ben():
    b = Book("ben", made.rich("Ben", "Riverbend"))
    b.set(None, "sex", "")
    b.all()
    b.set("name.set", "name", "Benedict")
    b.set("name.refused", "name", " ")
    b.set(None, "name", "Ben")
    b.set("birth.set", "birthDate", "1980-04-30")
    b.set("birth.refused", "birthDate", "2999-01-01")
    b.set("sex.set", "sex", "female")
    b.set("units.set", "units.lab", "si")
    b.set(None, "units.lab", "reported")
    b.set("range.set", "ranges", [row()])
    b.set("range.refused", "ranges", [row(), row(low=1)])
    b.set("range.number", "ranges", [row(low="1.6x")])
    b.set("range.more", "ranges", [row(sex="female", ageFrom=18, ageTo=50, high=None), row(sex="male", ageFrom=18, low=None)])
    b.set("range.none", "ranges", [])
    b.set("unknown", "theme", "dark")
    first = b.ask(None, "GET", "/phone/changes")["rows"][0]
    kinds = {"edit": "edits", "same": "same"}
    b.ask("undone", "DELETE", f"/{kinds[first['undo']['kind']]}/{first['undo']['id']}")
    b.ask("undone.again", "DELETE", f"/{kinds[first['undo']['kind']]}/{first['undo']['id']}")
    b.ask("changes.undone", "GET", "/phone/changes")
    b.ask("remove.refused", "DELETE", "", {"confirm_name": "Bern"})
    export(b)
    damaged(b)


def export(b):
    b.ask("export", "POST", "/phone/export")
    b.ask("export.done", "DELETE", "/phone/export")
    with mock.patch.object(phone_export, "_written", side_effect=phone_damage.Stopped):
        b.ask("export.stopped", "POST", "/phone/export")
    with mock.patch.object(phone_export.phone_backup, "_free", return_value=1 << 20):
        b.ask("export.room", "POST", "/phone/export")
    with mock.patch.object(phone_export, "_written", side_effect=OSError):
        b.ask("export.failed", "POST", "/phone/export")


def damaged(b):
    """One of the person's journal entries, and then one of their records, doesn't open."""
    spoiled = made.WaysOut()
    for table, col in (("journal", "body"), ("edits", "value")):
        mend = spoiled.spoil(table, col, b.pid)
        if table == "journal":
            b.ask("also.unread", "GET", "/phone/also")
            b.ask("export.unread", "POST", "/phone/export")
            b.ask(None, "DELETE", "/phone/export")
        else:
            b.ask("changes.unread", "GET", "/phone/changes")
        mend()
    b.set(None, "sex", "female")
    mend = spoiled.spoil("settings", "sealed", b.pid)
    b.ask("profile.unread", "GET", "/phone/profile")
    mend()
    mend = spoiled.spoil("events", "body", b.pid)
    b.ask("damaged", "GET", "/phone/timeline")
    with mock.patch.object(made.prof, "delete_profile", side_effect=made.sqlite3.DatabaseError("database disk image is malformed")):
        b.ask("remove.damaged", "DELETE", "", {"confirm_name": "Ben"})
    mend()


def allergies():
    """What's known of allergies and conditions: which reaction and how bad, and what day; those of the past; and none known."""
    def held(kind, name, date=None, **more):
        return {"type": kind, "name": name, **({"date": date} if date else {}), "status": "Active", "src": "Riverbend Clinic", **more}
    b = Book("named", made.profile("Ben", {"events": [], "problems": [
        made.common.allergy("Penicillin G", reactions=["Hives"], severity="Moderate", date="2010-07-01", written="2010"), held("Allergy", "Latex"),
        held("Allergy", "Sulfa", status="Resolved"), held("Problem", "Asthma", "2019-05-04"), held("Problem", "Pneumonia", "2011-01-02", status="Resolved")]}))
    b.ask("also", "GET", "/phone/also")
    b = Book("noallergies", made.profile("Ben", {"events": [], "problems": [held("Allergy", "No Known Allergies")]}))
    b.ask("also", "GET", "/phone/also")


def twice():
    """A second person of a name that's on the phone."""
    with mock.patch.object(made.phone_more, "own_name", made.own_name):
        made.inside("POST", "/api/profiles", {"name": "Theo"})
        r = made.inside("POST", "/api/profiles", {"name": "ben"})
        kept["same.new"] = {"asked": "POST profiles", "body": {"name": "ben"}, "status": r.status_code, "answer": r.json()}
        Book("same", made.profile("Ada")).set("renamed", "name", "Theo")


def many():
    """More changes than one answer has, of every kind."""
    b = Book("many", made.profile("Ada", made.CLINIC, made.OUTSIDE, made.of(*(
        made.ev(n, "visit", f"2025-{1 + n % 12:02d}-{1 + n % 28:02d}T09:00:00", f"Visit {n}") for n in range(1, 61)))))
    by = b.named()
    for n in range(1, 61):
        b.edit("hide", by["visit", f"Visit {n}"])
    b.edit("rename", by["immunization", "Influenza vaccine"], title="Flu shot")
    b.edit("date", by["med", "Iron 65 mg"], t="2026-03-07")
    b.edit("kind", by["letter", "After-visit letter"], k="document")
    b.edit("merge", by["visit", "Office visit"], other_id=by["visit", "Visit"])
    after = b.ask("changes", "GET", "/phone/changes")["next"]
    b.ask("changes.2", "GET", f"/phone/changes?after={after}")


def stopped():
    """A medication that a file brought, marked as stopped: its row, its Undo, and the same Undo once more."""
    b = Book("stopped", made.profile("Ben", made.of(
        tl.ev(1, "med", "2026-01-01", "Fictionamide 5 mg"), details={"1": {"type": "med", "instructions": "One a day", "status": "Active"}})))
    with made.database() as db:
        key = json.loads(made.records.served(db, b.pid))["medications"][0]["key"]
    page = f"/phone/medications/{phone_meds.ref(key)}"
    was = b.ask(None, "GET", page)["taking"]
    b.ask(None, "POST", f"{page}/taking", {"can": "stop", "day": was["day"]["value"], "why": "Upset stomach", "was": was["was"]})
    its = b.ask("changes", "GET", "/phone/changes")["rows"][0]["undo"]["id"]
    b.ask("undone", "DELETE", f"/phone/medications/taking/{its}")
    b.ask("undone.again", "DELETE", f"/phone/medications/taking/{its}")
    b.ask("changes.undone", "GET", "/phone/changes")


def long():
    b = Book("long", made.profile(LONG, made.CLINIC, made.of(*(made.ev(1, "visit", "2026-03-01T09:00:00", f"{LONG_LAB} " * 2),),
        labs=[tl.lab(LONG_LAB, "nanomol/min/mg protein", [["2026-03-02T08:30:00", 2.6, None, None, "", "2.6"]], "Outside panel")])))
    b.edit("hide", next(i for (k, title), i in b.named().items() if title.startswith("Barth")))
    b.set(None, "ranges", [row(lab=LONG_LAB, unit="nanomol/min/mg protein", sex="female", ageFrom=18, ageTo=50)])
    b.all()


def none():
    b = Book("none", made.profile("New"))
    b.all()
    b.ask("removed", "DELETE", "", {"confirm_name": "New"})
    b = Book("copy", made.profile("New"))
    with mock.patch.object(phone, "may_clear", return_value=False):
        b.ask("removed", "DELETE", "", {"confirm_name": "New"})


def main():
    made.setUpModule()
    try:
        made.clock.start(NOON)
        for book in (none, ben, allergies, twice, many, long, stopped):
            book()
        with open(os.path.join(HERE, "testdata", "more.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


main()
