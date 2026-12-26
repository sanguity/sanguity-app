#!/usr/bin/env python3
"""Makes testdata/timeline.json, the engine's own answers about the Timeline, single records and corrections that the widget
tests go by, and integration_test/timeline_backup.dart, a backup the engine made that the test on simulated phones brings
back. Nothing in either is written by hand: the made-up records are the engine's tests' own or go in the same way, and
what's kept is what the engine answered. Fictional data only.

  python3 -I scripts/make_timeline_answers.py <a checkout of sanguity/sanguity at the commit in engine.txt>   (or an export of it with commit.txt)

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests. The backup is
another one each time, as its keys are new, so it's only made with --backup.
"""
import base64, json, os, subprocess, sys, textwrap

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGINE = os.path.abspath(sys.argv[1])
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    wanted = f.read().strip()
if os.path.exists(os.path.join(ENGINE, "commit.txt")):   # an export: git archive <commit> | tar -x, and its commit written there
    with open(os.path.join(ENGINE, "commit.txt"), encoding="ascii") as f:
        found = f.read().strip()
else:
    found = subprocess.run(["git", "-C", ENGINE, "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
if found != wanted:
    sys.exit(f"The checkout is at {found}, and engine.txt says {wanted}")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_timeline as made   # noqa: E402  (first: it sets phone mode's environment)
from server import db as dbm, edits, phone_backup   # noqa: E402

LONG = "Follow-up consultation with the Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger multidisciplinary clinic"
kept = {}


class Book:
    """One profile; each answer kept is named "book.what"."""
    def __init__(self, name, pid):
        self.name, self.pid = name, pid

    def ask(self, what, method, path, body=None):
        r = made.inside(method, f"/api/profiles/{self.pid}/{path}", body)
        answer = r.json()
        if what:
            if f"{self.name}.{what}" in kept:
                raise ValueError(what)
            kept[f"{self.name}.{what}"] = {"asked": f"{method} {path}", **({"body": body} if body is not None else {}), "status": r.status_code, "answer": answer}
        return answer

    def list(self, what="list", query=""):
        return self.ask(what, "GET", "phone/timeline" + query)

    def record(self, what, event):
        return self.ask(what, "GET", f"phone/records/{event}")

    def edit(self, what, event, action, **more):
        return self.ask(what, "POST", "edits", {"event": event, "action": action, **more}).get("id")

    def undo(self, what, edit):
        return self.ask(what, "DELETE", f"edits/{edit}")

    def id(self, title, kind=None):
        return next(r["id"] for g in self.list(None)["groups"] for r in g["rows"] if r["title"] == title and kind in (None, r["kind"]))


def clinic():
    """The engine's tests' own made-up records, of every kind, and each correction with what comes of it."""
    b = Book("clinic", made.made_up())
    first = b.list()
    for kind in first["counts"]["kinds"]:
        b.list(f"list.{kind['kind']}", f"?kind={kind['kind']}")
    b.list("found.iron", "?q=iron")
    b.list("found.ir", "?q=ir")
    b.list("found.nothing", "?q=nothing+has+this")
    for group in first["groups"]:
        for row in group["rows"]:
            b.record(f"record.{row['id']}", row["id"])
    visit, draw, letter = b.id("Office visit"), b.id("4 lab results"), b.id("After-visit letter")
    one = b.edit("rename", visit, "rename", title="Yearly check-up")
    b.record("renamed", visit)
    b.list("list.renamed")
    b.edit("rename.empty", visit, "rename", title=" ")
    two = b.edit("rename.again", visit, "rename", title="Check-up with Dr. Pérez")
    b.record("renamed.again", visit)
    b.list("list.renamed.again")
    b.undo("undo.replaced", one)
    b.undo("undo.rename", two)
    day = b.edit("date", visit, "date", t="2026-06-05")
    b.record("moved", visit)
    b.list("list.moved")
    b.undo(None, day)
    day = b.edit("date.time", visit, "date", t="2026-06-05T07:45")
    b.record("moved.time", visit)
    b.undo(None, day)
    day = b.edit("date.day", letter, "date", t="2026-04-20")
    b.record("letter.moved", letter)
    b.undo(None, day)
    hidden = b.edit("hide", visit, "hide")
    b.list("list.hidden")
    b.record("record.hidden", visit)
    b.undo("undo.hide", hidden)
    match = b.record(None, draw)["possible"][0]
    for what, same in (("same", True), ("not.same", False)):
        did = b.ask(what, "POST", "same", {"ref": match["ref"], "same": same})["id"]
        b.record(f"{what}.after", draw)
        b.ask(f"{what}.again", "POST", "same", {"ref": match["ref"], "same": same})
        b.ask(f"{what}.undo", "DELETE", f"same/{did}")
        b.ask(f"{what}.undo.again", "DELETE", f"same/{did}")
    b.edit("rename.gone", 999999, "rename", title="X")


def meds():
    """A medication with a schedule, whose record is renamed, hidden and shown again: what becomes of what was set for it is told."""
    pid = made.profile("Meds", made.of(*(made.ev(i, "med", f"2026-0{i}-01", name, "Medication", {"type": "medication", "name": name, "status": "Active", "instructions": "One a day"})
                                         for i, name in ((1, "Fictionamide 5 mg"), (2, "Fictinol 5 mg")))))
    b = Book("meds", pid)
    key = next(m["key"] for m in b.ask(None, "GET", "phone/medications")["now"] if m["name"] == "Fictionamide 5 mg")
    b.ask(None, "POST", f"phone/medications/{key}/schedule", {"times": [{"at": "08:00", "amount": 1, "unit": "tablet"}],
          "days": ["mo", "tu", "we", "th", "fr", "sa", "su"], "from": "2026-11-20", "on": True})
    b.list()
    one = b.id("Fictionamide 5 mg")
    b.record("record", one)
    hidden = b.edit("hide", one, "hide")
    b.list("list.hidden")
    b.undo("undo.hide", hidden)
    renamed = b.edit("rename", one, "rename", title="Fictinol 5 mg")
    b.record("renamed", one)
    b.list("list.renamed")
    b.undo("undo.rename", renamed)
    b.record("undone", one)


def batch():
    """Three renamed at once on a server, as a file from there brings them: undone together."""
    pid = made.profile("Batch", made.of(*(made.ev(i, "visit", f"2026-03-0{i}", "Office visit") for i in range(1, 4))))
    b = Book("batch", pid)
    ids = [r["id"] for g in b.list(None)["groups"] for r in g["rows"]]
    with dbm.transaction(made.DB):
        edits.add_batch(made.DB, pid, made.UID, "rename", ids[0], also=ids[1:], title="Check-up")
    b.list()
    did = b.record("record", ids[0])["edits"][0]["id"]
    b.undo("undo", did)
    b.record("undone", ids[0])


def many():
    """Three pages, with a month that goes on on the next one."""
    b = Book("many", made.profile("Many", made.of(*(
        made.ev(i, "visit", f"{2026 - i // 72}-{12 - i // 6 % 12:02d}-{28 - i % 6 * 4:02d}", f"Visit {i}", "Dr. Avery Lin") for i in range(1, 241)))))
    got, n = b.list(), 1
    while got["next"]:
        n += 1
        got = b.list(f"list.{n}", f"?after={got['next']}")


def long():
    """Long names everywhere, and one record as long as they get."""
    rows = [["Bartholomewin-Featherstonehaugh antibodies, immunoglobulin G, quantitative, by immunoassay", "1234567.89", "nanomol/min/mg protein", "0.5 - 1000000", "H"],
            ["Culture", "No growth after five days of incubation under aerobic and anaerobic conditions", "", "", ""]]
    text = "\n".join(f"{n}. We talked about the results and what comes next. The plan stays as it is, with the same tablets each morning." for n in range(1, 1400))
    b = Book("long", made.profile("Long", made.of(
        made.ev(1, "visit", "2026-12-03T09:15:00", LONG, "Dr. Wilhelmina Featherstonehaugh-Cholmondeley · Riverbend Community Hospital and Clinics",
                {"type": "visit", "who": "Dr. Wilhelmina Featherstonehaugh-Cholmondeley", "where": "Riverbend Community Hospital and Clinics", "note": "A long talk."}),
        made.ev(2, "visit", "2026-12-02", " ".join([LONG] * 4)),
        made.report(3, "2026-12-01T08:30:00", "BARTHOLOMEW-FEATHERSTONEHAUGH COMPREHENSIVE AUTOIMMUNE EVALUATION PANEL", rows),
        made.ev(4, "lab", "2026-12-01T08:30:00", "2 lab results", "BARTHOLOMEW-FEATHERSTONEHAUGH COMPREHENSIVE AUTOIMMUNE EVALUATION PANEL", {"type": "labday", "ids": [3]}, abn=1),
        made.ev(5, "letter", "2026-11-30", "A very long letter", "", {"type": "letter", "html": text.replace("\n", "<br>")}),
        labs=[made.lab(rows[0][0], rows[0][2], [["2026-12-01T08:30:00", 1234567.89, 0.5, 1000000, "H", "1234567.89"]], "AUTOIMMUNE")])))
    b.edit(None, b.id(LONG), "rename", title=LONG + " and back")
    for n, group in enumerate(b.list()["groups"]):
        for m, row in enumerate(group["rows"]):
            b.record(f"record.{n}.{m}", row["id"])


def ben():
    """As in the design's pictures."""
    return made.profile("Ben", made.of(
        made.ev(1, "visit", "2026-12-09T10:00:00", "Office visit", "Dr. Avery Lin · Internal medicine",
                {"type": "visit", "who": "Dr. Avery Lin", "where": "Riverbend Clinic", "dx": "Anemia", "note": "Iron daily, and another blood test in spring."}),
        made.report(2, "2026-12-02T08:30:00", "CBC W/O DIFF", [["Hemoglobin", "11.4", "g/dL", "11.7 - 15.5", "L"], ["Platelet Count", "250", "10*3/uL", "150-400", ""],
                                                               ["White Blood Cells", "6.1", "10*3/uL", "4.0-11.0", ""]]),
        made.report(3, "2026-12-02T08:30:00", "LIPID PANEL", [["LDL Cholesterol", "142", "mg/dL", "0-99", "H"], ["HDL Cholesterol", "58", "mg/dL", "40-90", ""]]),
        made.ev(4, "lab", "2026-12-02T08:30:00", "5 lab results", "CBC W/O DIFF, LIPID PANEL", {"type": "labday", "ids": [2, 3]}, abn=2),
        made.ev(5, "message", "2026-12-01T19:05:00Z", "Message about your refill", "Dr. Avery Lin", {"type": "conversation", "messages": [
            {"from": "You", "t": "2026-12-01T19:05:00Z", "body": "Is it time for a refill?", "att": []},
            {"from": "Dr. Avery Lin", "t": "2026-12-01T21:40:00Z", "body": "Yes, it's on its way to your pharmacy.", "att": []}]}),
        made.ev(6, "imaging", "2026-10-21", "Chest X-ray", "Riverside Imaging", {"type": "result", "order": "Chest X-ray", "status": "Final", "report": [["impression", "Clear lungs."]]}),
        made.ev(7, "document", "2026-10-14", "Referral letter.pdf", "Riverbend Clinic", {"type": "file"}),
        made.ev(8, "visit", "2026-10-06T14:20:00", "Phone visit", "Dr. Avery Lin", {"type": "visit", "who": "Dr. Avery Lin"}),
        labs=[made.lab("Hemoglobin", "g/dL", [["2026-12-02T08:30:00", 11.4, 11.7, 15.5, "L", "11.4"]], "CBC W/O DIFF"),
              made.lab("Platelet Count", "10*3/uL", [["2026-12-02T08:30:00", 250, 150, 400, "", "250"]], "CBC W/O DIFF"),
              made.lab("White Blood Cells", "10*3/uL", [["2026-12-02T08:30:00", 6.1, 4.0, 11.0, "", "6.1"]], "CBC W/O DIFF"),
              made.lab("LDL Cholesterol", "mg/dL", [["2026-12-02T08:30:00", 142, 0, 99, "H", "142"]], "LIPID PANEL"),
              made.lab("HDL Cholesterol", "mg/dL", [["2026-12-02T08:30:00", 58, 40, 90, "", "58"]], "LIPID PANEL")]))


def pictured():
    b = Book("ben", ben())
    for group in b.list()["groups"]:
        for row in group["rows"]:
            b.record(f"record.{row['title']}", row["id"])
    b.list("found", "?q=avery")


def found():
    """What a search finds besides records: tests, and what isn't on the Timeline; and one import's part of the Timeline."""
    pid = made.profile("Found")
    b = Book("found", pid)
    first = made.bring(pid, {**made.of(made.ev(1, "visit", "2026-02-12", "Office visit", "Dr. Avery Lin"), made.ev(2, "letter", "2026-02-14", "Letter about your sugar")),
                             "labs": [made.lab("Glucose", "mg/dL", [["2026-02-12T08:30:00", 99, 70, 99, "", "99"]]), made.lab("Glucose", "mg/dL", [["2026-02-12T08:30:00", 104, 70, 99, "H", "104"]], "URINE")]})
    new = made.bring(pid, made.of(made.ev(3, "visit", "2026-12-01T09:30:00", "Phone visit", "Dr. Avery Lin"), made.ev(4, "imaging", "2026-12-02", "Chest X-ray")))
    said = made.bring(pid, {"problems": [{"type": "Allergy", "name": "Penicillin G", "substance": "Penicillin G", "status": "Active"}, {"type": "Problem", "name": "Asthma", "status": "Active"}]})
    b.list()
    b.list("sugar", "?q=sugar")
    b.list("glucose", "?q=glucose")
    b.list("glucose.visits", "?q=glucose&kind=visit")
    b.list("allergy", "?q=penicillin")
    b.list("condition", "?q=asthma")
    b.list("few", "?q=pe")
    b.list("nothing", "?q=walrus")
    b.list("added", f"?added={new}")
    b.list("added.visits", f"?added={new}&kind=visit")
    b.list("added.words", f"?added={new}&q=walrus")
    b.list("added.none", f"?added={said}")
    b.ask(None, "POST", f"imports/{first}/undo", {})
    b.list("added.gone", f"?added={first}")


def few():
    Book("none", made.profile("New")).list()
    Book("later", made.profile("Claims", made.of(made.ev(1, "claim", "2026-03-02", "Office visit", "Example Health Plan", {"type": "claim"})))).list()
    Book("ada", made.profile("Ada", made.of(made.ev(1, "visit", "2026-12-08", "Ada's own visit")))).list()


def main():
    made.setUpModule()
    try:
        made.seen_as()
        for book in (clinic, meds, batch, many, long, pictured, found, few):
            book()
        with open(os.path.join(HERE, "testdata", "timeline.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


def backup():
    """One profile, Ben, as in the pictures."""
    made.setUpModule()
    try:
        made.seen_as()
        ben()
        name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
        with open(os.path.join(os.environ.get("TMPDIR") or "/tmp", phone_backup._folder(), name), "rb") as f:
            file = f.read()
        print(f"{len(file)} bytes")
        with open(os.path.join(HERE, "integration_test", "timeline_backup.dart"), "w", encoding="ascii") as f:
            f.write("/// Made by scripts/make_timeline_answers.py: a backup the engine made of a made-up Ben's records. It has no password.\n"
                    "library;\n\nconst timelineBackup =\n")
            f.write("\n".join(f"    '{part}'" for part in textwrap.wrap(base64.b64encode(file).decode(), 112)) + ";\n")
    finally:
        made.tearDownModule()


backup() if "--backup" in sys.argv else main()
