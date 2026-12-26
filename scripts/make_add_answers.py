#!/usr/bin/env python3
"""Makes testdata/adding.json, the engine's own answers about adding files that the widget tests go by: what a file brings, in
words, what came of adding it, the list of what was added, and undoing it. Nothing in it is written by hand: the engine's own
made-up samples go through its routes, as the app sends them. Fictional data only.

  python3 -I scripts/make_add_answers.py <a checkout of sanguity/sanguity at the commit in engine.txt>   (or an export of it with commit.txt)

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests. With --next the
commit may be another one, which engine.txt is to name next. With --files it makes what the test on simulated phones adds
instead (integration_test/files_to_add.dart).
"""
import base64, contextlib, io, json, os, subprocess, sys, textwrap, threading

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

import test_phone_add as add   # noqa: E402  (first: it sets phone mode's environment and a temporary folder)
import test_phone_review as made   # noqa: E402
import pypdf   # noqa: E402
import test_phone_words as words   # noqa: E402  (a letter as a photo)
import test_phone_keep as keep   # noqa: E402  (pictures too large)
import test_phone_left as left   # noqa: E402  (exports that lack an added file)
from server import clock, db as dbm, jobs, phone_backup, reader, sandbox, settings, uploads   # noqa: E402

LONG = "Comprehensive metabolic panel with estimated glomerular filtration rate and a reflex to a direct measurement, "
kept = {}


class Book:
    """One profile; each answer kept is named "book.what"."""
    def __init__(self, name):
        self.name = name
        self.pid = made.inside("POST", "/api/profiles", {"name": "Ben"}).json()["id"]

    def ask(self, what, method, path, body=None):
        r = made.inside(method, f"/api/profiles/{self.pid}/{path}", body)
        answer = r.json()
        if what:
            if f"{self.name}.{what}" in kept:
                raise ValueError(what)
            kept[f"{self.name}.{what}"] = {"asked": f"{method} {path}", **({"body": body} if body is not None else {}), "status": r.status_code, "answer": answer}
        return answer

    def send(self, what, files):
        """files ({name: bytes}) as the app hands them over: the job's number."""
        add.leave([raw if isinstance(raw, bytes) else raw.encode() for raw in files.values()])
        return self.ask(what and f"{what}.sent", "POST", "phone/add", {"names": list(files)})["id"]

    def read(self, what, files):
        """... and once they're read: (its number, its review)."""
        jid = self.send(what, files)
        made.settled(self.pid, jid)
        return jid, self.review(what, jid)

    def review(self, what, jid):
        return self.ask(what, "GET", f"jobs/{jid}/review")

    def answer(self, what, jid, answers):
        return self.ask(what, "POST", f"jobs/{jid}/review", {"answers": answers})

    def add(self, what, jid, review):
        self.ask(what and f"{what}.add", "POST", f"jobs/{jid}/add", {"mark": review["mark"]})
        made.settled(self.pid, jid)
        return self.review(what and f"{what}.saved", jid)

    def keep(self, what, jid, title=None, day=None, one=True):
        """Kept as a document, or as one each: what the engine says of that."""
        return self.ask(what, "POST", f"jobs/{jid}/keep", {"title": title, "day": day, "one": one})

    def undo(self, what, iid, at=None):
        return self.ask(what, "POST", f"imports/{iid}/undo" + (f"?at={at}" if at else ""))


@contextlib.contextmanager
def held():
    """No file is read on until the block ends."""
    gate, its = threading.Event(), sandbox.reader

    def waits(job, files):
        job, files = os.dup(job), os.dup(files)
        gate.wait(5)   # (the engine waits for a reader as it recovers)
        try:
            return its(job, files)
        finally:
            os.close(job)
            os.close(files)
    sandbox.reader = waits
    try:
        yield
    finally:
        gate.set()
        sandbox.reader = its


def mychart():
    b = Book("mychart")
    b.ask("imports.none", "GET", "imports")
    files = {"MyChart.zip": add.MYCHART}
    with held():
        jid = b.send(None, files)
        b.review("reading", jid)
        b.ask("jobs.reading", "GET", f"jobs/{jid}")
    made.settled(b.pid, jid)
    r = b.review("review", jid)
    b.ask("jobs.waiting", "GET", "jobs?state=preview")
    b.ask("old", "POST", f"jobs/{jid}/add", {"mark": "0" * 32})
    b.add("review", jid, r)
    b.ask("twice", "POST", f"jobs/{jid}/add", {"mark": r["mark"]})
    b.ask("jobs.none", "GET", "jobs?state=preview")
    imports = b.ask("imports", "GET", "imports")["imports"]
    b.read("again", files)
    jid, r = b.read("more", {"labs.csv": made.HEAD + "2026-03-09,Ferritin,41,ng/mL,20-200\n2026-03-09,Glucose,91,mg/dL,70-99\n"})
    b.ask("discard", "POST", f"jobs/{jid}/discard")
    b.review("discarded", jid)
    b.ask("discard.again", "POST", f"jobs/{jid}/discard")
    one = imports[0]
    b.undo("undo", one["id"], one["at"])
    b.undo("undo.again", one["id"], one["at"])
    b.ask("imports.undone", "GET", "imports")


def partly():
    """Some of it is here already, and one is dated ahead."""
    b = Book("partly")
    rows = "2026-10-02,Hemoglobin,11.4,g/dL,11.7-15.5\n2026-10-02,White cells,6.1,K/uL,4-11\n"
    b.add(None, *b.read(None, {"first.csv": made.HEAD + rows}))
    b.read("review", {"labs.csv": made.HEAD + rows + "2026-12-02,Hemoglobin,11.9,g/dL,11.7-15.5\n2026-12-02,Glucose,104,mg/dL,70-99\n2027-12-02,Glucose,99,mg/dL,70-99\n"})


def one():
    b = Book("one")
    b.add("review", *b.read("review", {"labs.csv": made.HEAD + "2026-10-02,Hemoglobin,11.4,g/dL,11.7-15.5\n"}))


def fails():
    b = Book("failed")
    b.read("unknown", {"holiday.txt": "nothing of the sort"})
    add.leave([b""])
    b.ask("empty", "POST", "phone/add", {"names": ["labs.csv"]})
    with held():
        jid = b.send(None, {"MyChart.zip": add.MYCHART})
        with made.database() as db:
            jobs.recover(db)   # as at the next start
        b.review("interrupted", jid)
        b.ask("interrupted.job", "GET", f"jobs/{jid}")
    b.ask("gone", "GET", "jobs/999999/review")


def stops():
    b = Book("stopped")
    jid = b.send(None, {"MyChart.zip": add.MYCHART})
    for _ in range(2000):
        if made.inside("POST", "/api/phone/reading/stop", {"job": jid}).json()["stopped"]:
            break
    made.settled(b.pid, jid)
    b.review("review", jid)


def says(review, answers):
    """Answers to it ({question: what the option says}, or a list of those), as the engine takes them: an option is found by its
    words, or the start of them, as its value is the engine's own affair."""
    options = {a["id"]: a["options"] for a in review["asks"]}

    def value(ask, said):
        found = [o["value"] for o in options[ask] if o["said"].startswith(said)]
        if len(found) != 1:
            raise ValueError(f"{len(found)} options of {ask} say {said}: {[o['said'] for o in options[ask]]}")
        return found[0]
    return {ask: [value(ask, x) for x in said] if isinstance(said, list) else value(ask, said) for ask, said in answers.items()}


APART = "Keep them as their own chart"


def asks():
    """What has to be asked: each answered, changed, taken back and refused, and what then comes of the file."""
    b = Book("unit")
    b.add(None, *b.read(None, {"a.csv": made.Asks.TWO}))
    jid, r = b.read("review", {"b.csv": made.Asks.OTHER})
    apart = says(r, {"unit:0": APART})
    b.answer("apart", jid, apart)
    b.answer("back", jid, {"unit:0": None})
    b.answer("refused", jid, {"unit:0": "nothing of the sort"})
    b.ask("open", "POST", f"jobs/{jid}/add", {"mark": b.review(None, jid)["mark"]})
    b.add("apart", jid, b.answer(None, jid, apart))
    b.answer("late", jid, apart)

    b = Book("columns")
    odd = made.Asks.ODD
    jid, r = b.read("review", {"odd.csv": odd})
    b.answer("one", jid, says(r, {"column:0:date": "“When”"}))
    b.answer("twice", jid, says(r, {"column:0:test": "“What”", "column:0:value": "“What”", "column:0:unit": "None of them"}))
    b.add(None, jid, b.answer("answered", jid, says(r, {"column:0:value": "“How much”"})))
    r = b.review("read", jid)
    b.add(None, jid, r)
    jid, r = b.read("next", {"odd.csv": odd.replace("2025", "2026")})   # read with the columns picked for the one before
    r = b.answer("again", jid, says(r, {"columns": "Yes"}))
    b.add("again", jid, r)

    b = Book("payments")
    with open(os.path.join(made.FIXTURES, "payments-choose", "actual-budget.csv"), "rb") as f:
        jid, r = b.read("review", {"actual.csv": f.read()})
    care = {a["id"]: [o["said"] for o in a["options"] if "Medical" in o["said"]] if a["many"] else "No" for a in r["asks"]}
    b.add("answered", jid, b.answer("answered", jid, says(r, care)))
    every = says(r, {"flag:0": "Yes"})
    b.answer("every", jid, every)
    r = b.answer("every.back", jid, {"flag:0": None})
    b.answer("sign", jid, says(r, {"sign:0": "Those without one"}))
    b.answer("both", jid, every)   # each has the file read again: not at once

    b.read("none", {"a.qif": "!Type:Bank\nD13/04/2026\nT20.00\nPSome Shop\n^\n"})   # only money that came in: nothing to choose

    b = Book("name")
    b.add(None, *b.read(None, {"a.csv": made.HEAD + "2025-03-14,Quixotin Level,12,ng/mL,\n"}))
    jid, r = b.read("review", {"b.csv": made.HEAD + "2025-04-14,Quixotin,13,ng/mL,\n"})
    b.answer("own", jid, says(r, {"name:0": "Keep it"}))

    b = Book("many")
    tests = [f"Quix{chr(97 + i // 26)}{chr(97 + i % 26)}" for i in range(50)]
    b.add(None, *b.read(None, {"a.csv": made.HEAD + "".join(f"2025-03-14,{t},12,ng/mL,\n" for t in tests)}))
    jid, r = b.read("review", {"b.csv": made.HEAD + "".join(f"2025-04-14,{t},3,mmol/L,\n" for t in tests)})
    b.answer("one", jid, says(r, {r["asks"][1]["id"]: APART}))


def everything():
    """An export with a bit of all: most groups, and changes to what's here."""
    b = Book("export")
    v, by = made.visit, {"at": 1770000000, "by": "phone"}
    files = lambda n: {"Sanguity-export.zip": add.zipped({k: x.encode() for k, x in n.items()})}   # noqa: E731
    here = made.an_export([v(1, "Fictipril 5 mg", "2026-10-01", k="med"), v(2, "Office visit", "2026-01-05"), v(3, "Eye exam", "2026-01-06")])
    b.add(None, *b.read(None, files(here)))
    kinds = ("rx", "visit", "stay", "immunization", "procedure", "imaging", "study", "letter", "document", "message", "contact", "lab", "claim")
    fix = {"edits": [{"action": "hide", "key": "fict:visit:1", "value": {"was": {"k": "med", "t": "2026-10-01", "title": "x"}}, **by},
                     {"action": "rename", "key": "fict:visit:2", "value": {"title": "Check-up", "was": {"k": "visit", "t": "2020-01-01", "title": "x"}}, **by},
                     {"action": "hide", "key": "fict:visit:3", "value": {"was": {"k": "visit", "t": "2020-01-01", "title": "x"}}, **by}]}
    more = {"doses": [{"med": "fictipril", "t": f"2026-12-{d:02}T08:00", "status": "taken", **by} for d in range(1, 11)],
            "journal": [{"id": 1, "kind": "note", "t": "2026-01-01T10:00", "title": "Kept", "note": "Fictional", **by}],
            "problems": [{"name": "Fictional rhinitis", "type": "Problem", "date": "2020-04-01"}, {"name": "Penicillin", "type": "Allergy", "date": "2010-01-01"}]}
    events = [v(100 + i, f"A fictional {k}", f"2026-0{1 + i % 9}-1{i % 9}", k=k) for i, k in enumerate(kinds)]
    jid, r = b.read("review", files(made.an_export(events, fix, **more)))
    b.add("review", jid, r)
    # changed since: a schedule for a medication the import brought
    b.ask("imports", "GET", "imports")


def stay():
    """What the person changed since stays when the import is undone."""
    b = Book("stays")
    files = made.an_export([made.visit(1, "Fictipril 5 mg", "2026-10-01", k="med"), made.visit(2, "Office visit", "2026-01-05")])
    b.add(None, *b.read(None, {"Sanguity-export.zip": add.zipped({k: x.encode() for k, x in files.items()})}))
    listed = b.ask(None, "GET", "phone/medications")["now"][0]
    new = b.ask(None, "GET", f"phone/medications/{listed['key']}/schedule")["new"]
    b.ask(None, "POST", f"phone/medications/{listed['key']}/schedule", {**new, "times": [{"at": "08:00", "amount": "1", "unit": "tablet"}]})
    imports = b.ask("imports", "GET", "imports")["imports"]
    b.review("review", imports[0]["job"])
    b.undo("undo", imports[0]["id"], imports[0]["at"])


def cant_be_undone():
    """Of two imports of one export, what the later one changed can't be read any more: the engine says so, and that it has no undo."""
    b = Book("unread")
    for title in ("Office visit", "Office visit, amended"):
        files = made.an_export([made.visit(1, title, "2026-01-05"), made.visit(2, "Eye exam", "2026-01-06")])
        b.add(None, *b.read(None, {"Sanguity-export.zip": add.zipped({k: x.encode() for k, x in files.items()})}))
    with made.database() as db, dbm.transaction(db):
        if db.execute("UPDATE sync_changes SET previous='enc:made up' WHERE import_id IN (SELECT id FROM imports WHERE profile_id=?)", (b.pid,)).rowcount != 1:
            raise ValueError("another number of records was changed")
    imports = b.ask("imports", "GET", "imports")["imports"]
    b.review("review", imports[0]["job"])
    b.undo("undo", imports[0]["id"], imports[0]["at"])


def fixture(*path):
    with open(os.path.join(made.FIXTURES, "importers", *path), "rb") as f:
        return f.read()


def keeps():
    """Photos and a PDF nobody can read results out of, kept as documents; and how each kind of thing added is listed and undone."""
    b = Book("keeps")
    letter = {"Letter from the clinic.jpg": words.page(301)}
    jid, _ = b.read("letter", letter)
    b.ask("letter.jobs", "GET", "jobs?state=preview")
    b.keep("letter.kept", jid, "Cardiology letter", "2026-11-30")
    b.review("letter.saved", jid)
    b.keep("letter.twice", jid)
    jid, _ = b.read(None, letter)
    b.keep("letter.here", jid)
    jid, _ = b.read("pages", {"IMG_4021.jpg": words.page(302), "IMG_4022.jpg": words.page(303)})
    b.keep("pages.kept", jid, "Discharge letter")
    jid, _ = b.read("each", {"IMG_4023.jpg": words.page(304), "IMG_4024.jpg": words.page(305), "leaflet.pdf": words.layered("Dear Ben, your appointment went well.")})
    b.keep("each.kept", jid, one=False)
    jid, _ = b.read("locked", {"locked.pdf": with_password(words.layered("Dear Ben"))})
    b.keep("locked.refused", jid)
    jid, _ = b.read(None, {"IMG_4030.jpg": words.page(314)})
    with made.database() as db:
        (up,), = db.execute("SELECT upload_id FROM jobs WHERE id=?", (jid,)).fetchall()
        os.remove(os.path.join(uploads.folder(b.pid, up), uploads.ready_entries(db, b.pid, up)[0]["f"]))
    b.keep("gone.refused", jid)
    # what no Keep is offered for
    cut = words.page(312)[:400]
    b.read("cut", {"IMG_4025.jpg": cut})
    b.read("cut.beside", {"IMG_4026.jpg": words.page(313), "IMG_4025.jpg": cut})
    b.read("wide", {"wide.jpg": keep.high(12000, 9000)})
    b.read("beside", {"notes.txt": "nothing of note", "letter.jpg": words.page(306)})
    # one of each kind that's listed
    words.leave(words.page(307))
    words.scan(b.pid, "Referral, as scanned")
    typed = {"kind": "labs", "day": "2026-11-18", "time": "", "lab": "", "rows": [{"test": "Ferritin", "value": "41", "unit": "ng/mL", "low": "", "high": ""}], "answers": {}}
    b.ask(None, "POST", "phone/type", {**typed, "save": True, "mark": b.ask(None, "POST", "phone/type", typed)["mark"]})
    b.add(None, *b.read(None, {"labs.csv": made.HEAD + "2026-10-02,Hemoglobin,11.4,g/dL,11.7-15.5\n"}))
    words.leave(words.page(308))
    hidden = [words.scan(b.pid, "Hidden scan").json()["import"]]
    jid, _ = b.read(None, {"hidden.jpg": words.page(309)})
    hidden.append(b.keep(None, jid, "Hidden letter")["import"])
    events = [r["id"] for i in hidden for g in b.ask(None, "GET", f"phone/timeline?added={i}")["groups"] for r in g["rows"]]
    for event in events:
        b.ask(None, "POST", "edits", {"action": "hide", "event": event})
    imports = b.ask("imports", "GET", "imports")["imports"]
    one = next(x for x in imports if x["file"] == "Cardiology letter")
    b.undo("undo", one["id"], one["at"])
    b.ask("imports.undone", "GET", "imports")


def with_password(raw):
    w, out = pypdf.PdfWriter(clone_from=io.BytesIO(raw)), io.BytesIO()
    w.encrypt("fictional")
    w.write(out)
    return out.getvalue()


def unread():
    """Files beside the one that was read, and a damaged one: what says that a whole file wasn't read is marked, and first."""
    b = Book("mixed")
    jid, r = b.read("review", {"My labs.csv": made.HEAD + "2026-10-02,Hemoglobin,11.4,g/dL,11.7-15.5\n", "A summary.xml": fixture("ccda", "maple-grove-ccd", "maple-grove-ccd.xml"),
                               "notes.txt": "a note", "letter.jpg": words.page(310)})
    b.add("review", jid, r)
    b = Book("report")   # a lab report picked with a photo
    with open(os.path.join(made.FIXTURES, "importers", "pdf-labs", "quest", "quest-report.pdf"), "rb") as f:
        jid, r = b.read("review", {"quest.pdf": f.read(), "letter.jpg": words.page(311)})
    b.add("review", jid, r)
    b = Book("damaged")
    whole = fixture("fhir", "bundle", "patient-everything.json")
    jid, r = b.read("review", {"a.json": whole, "half.json": whole[:len(whole) // 2]})
    b.add("review", jid, r)


def second():
    """A portal's export with a second file of a kind it's read for one of."""
    b = Book("second")
    files = left.tree("epic-mychart/willowbrook-export")
    raw = dict(files)
    more = [("test-results/z_test_results_raw.json", raw["test-results/willowbrook_test_results_raw.json"]), ("test-results/more.csv", left.CSV)]
    b.read("review", {"export.zip": left.zipped([*files, *more])})


def health():
    """The Health app's export with a high heart rate notification and three stand hours beside steps: neither of those is read."""
    at = 'sourceName="A Watch" startDate="2026-05-01 08:00:00 -0500" endDate="2026-05-01 08:10:00 -0500"'
    unread = "".join(f'<Record type="HKCategoryTypeIdentifier{kind}" {at} value="1"/>' for kind in ["HighHeartRateEvent", *["AppleStandHour"] * 3])
    steps = f'<Record type="HKQuantityTypeIdentifierStepCount" unit="count" value="900" {at}/>'
    Book("health").read("review", {"export.xml": f'<?xml version="1.0"?><!DOCTYPE HealthData><HealthData locale="en_US">{unread}{steps}</HealthData>'})


def lost():
    """An export on a phone that lost whose the added files are: one of them, more, and with something else that can't be read."""
    for name, files in (("one", ("a.csv",)), ("more", ("a.csv", "b.csv"))):
        b, case = Book(f"lost.{name}"), left.Whose()
        case.pid = b.pid
        for n in files:
            case.stays(n, left.CSV.replace(b"Ferritin", n[0].encode() * 5))
        case.damage(("DELETE FROM jobs WHERE profile_id=?", b.pid))
        b.ask("export", "POST", "phone/export")
        b.ask(None, "POST", "phone/export/done")
        if name == "more":
            with made.database() as db, dbm.transaction(db):
                db.execute("INSERT INTO journal(profile_id, body, created_name, created) VALUES(?, 'enc:made up', 'x', 0)", (b.pid,))
            b.ask("both", "POST", "phone/export")
            b.ask(None, "POST", "phone/export/done")
        case.sound()


def backup():
    """A backup picked as a file to add."""
    b = Book("backup")
    name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
    with open(os.path.join(os.environ.get("TMPDIR") or "/tmp", phone_backup._folder(), name), "rb") as f:
        add.leave([f.read()])
    b.ask("refused", "POST", "phone/add", {"names": ["Sanguity backup.sanguity"]})


def born():
    """An export for somebody born on another day than this profile says: whose it is comes first, and the review follows each answer."""
    b = Book("born")
    b.ask(None, "PUT", "phone/profile", {"key": "birthDate", "value": "2015-05-02"})
    about = {"_format": settings.FORMAT, "person": {"birthDate": "1986-03-14", "sex": "male", "heights": [{"date": "2010-05-01", "cm": 181, "unit": "cm"}]},
             "milestones": [{"date": "2024-01-02", "label": "Began (fictional)", "primary": True}]}
    files = {**made.an_export([made.visit(1, "Eye exam", "2026-01-06")]), "settings.json": json.dumps(about)}
    jid, r = b.read("review", {"Sanguity-export.zip": add.zipped({k: x.encode() for k, x in files.items()})})
    for what, option in zip(("here", "theirs", "other"), r["asks"][0]["options"]):
        b.answer(what, jid, {"born": option["value"]})


def long():
    b = Book("long")
    rows = "".join(f"2026-10-{d:02},{LONG}{d},{d},ng/mL,\n".replace(LONG, f'"{LONG}').replace(f",{d},ng", f'",{d},ng', 1) for d in range(1, 6))
    b.read("review", {"L" * 180 + ".csv": made.HEAD + rows})


def main():
    add.setUpModule()
    try:
        clock.start(made.NOW)
        with made.database() as db:
            settings.put(db, "dates.timeZone", "America/Chicago", uid=made.mode.person_id())
        for book in (mychart, partly, one, fails, stops, asks, everything, stay, cant_be_undone, keeps, unread, second, backup, born, long, lost, health):
            book()
        with open(os.path.join(HERE, "testdata", "adding.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        clock.start(None)
        add.tearDownModule()


def files():
    """The MyChart sample, which the test on simulated phones adds."""
    with open(os.path.join(HERE, "integration_test", "files_to_add.dart"), "w", encoding="ascii") as f:
        f.write("/// Made by scripts/make_add_answers.py: the engine's made-up MyChart export, as the zip a portal gives.\n"
                "library;\n\nconst myChart =\n")
        f.write("\n".join(f"    '{part}'" for part in textwrap.wrap(base64.b64encode(add.MYCHART).decode(), 112)) + ";\n")
    print(f"{len(add.MYCHART)} bytes")


files() if "--files" in sys.argv else main()
