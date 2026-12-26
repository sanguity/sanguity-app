#!/usr/bin/env python3
"""Makes testdata/overview.json, the engine's own answers about the Overview that the widget tests go by, and
integration_test/overview_backup.dart, a backup the engine made that the test on simulated phones brings back. Nothing in
either is written by hand: the made-up records go through the engine's tests' own ways in, and what's kept is what the engine
answered. Fictional data only.

  python3 -I scripts/make_overview_answers.py <a git repository that has sanguity/sanguity's commit in engine.txt>

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests. --next <commit> is
for one that engine.txt is to name next. The backup is another one each time, as its keys are new, so it's only made with
--backup.
"""
import atexit, base64, io, json, os, shutil, subprocess, sys, tarfile, tempfile, textwrap, time

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    commit = sys.argv[sys.argv.index("--next") + 1] if "--next" in sys.argv else f.read().strip()
files = subprocess.run(["git", "-C", sys.argv[1], "archive", commit], capture_output=True, check=True).stdout
ENGINE = tempfile.mkdtemp()
atexit.register(shutil.rmtree, ENGINE, True)
tarfile.open(fileobj=io.BytesIO(files)).extractall(ENGINE, filter="data")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_overview as made   # noqa: E402  (first: it sets phone mode's environment)
import test_phone_meds as meds   # noqa: E402
from server import phone_backup, phone_more   # noqa: E402

lab, one_tablet = made.lab, {"amount": 1, "unit": "tablet"}
NOON = "2026-12-11T17:00:00+00:00"   # a Friday, in New York
CBC, METABOLIC = "CBC W/O DIFF", "BASIC METABOLIC PANEL"
LONG = "Bartholomewin-Featherstonehaugh antibodies, immunoglobulin G, quantitative, by chemiluminescent immunoassay"
LONG_MED = "Bartholomewazine-Featherstonehaughide hydrochloride extended-release 12.5 mg/100 mg film-coated tablet"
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

    def overview(self, what="overview"):
        return self.ask(what, "GET", "phone/overview")

    def both(self, what=""):
        """The Overview, and Medications at the same moment."""
        got = self.overview("overview" + what)
        self.ask("meds" + what, "GET", "phone/medications")
        return got

    def tap(self, what, row, state="taken", **more):
        return self.ask(what, "POST", "phone/doses", {"dose": row["id"], "state": state, "seen": row["seen"], **more})

    def undo(self, what, did):
        return self.ask(what, "DELETE", f"phone/doses/{did}")


def points(low, high, *rows):
    return [[day + "T08:30:00", float(said), low, high, "", said] for day, said in rows]


def draw(day, *labs, first=1, **more):
    """A lab draw of these."""
    return {"events": [{"id": first, "t": day + "T08:30:00", "k": "lab", "title": "Labs"}], "details": {str(first): {"type": "labday", "ids": []}}, "labs": list(labs), **more}


def together(*parts):
    """Events and their details in one file, each part's ids moved on."""
    events, details = [], {}
    for part in parts:
        n = len(events)
        events += [{**e, "id": e["id"] + n} for e in part["events"]]
        details.update({str(int(i) + n): d for i, d in part["details"].items()})
    return {"events": events, "details": details, "labs": [s for part in parts for s in part["labs"]]}


VISIT = {"events": [{"id": 1, "t": "2026-12-09T10:00:00", "k": "visit", "title": "Office visit"}], "details": {}, "labs": []}
NEXT = [{"t": "2026-12-18T09:30:00", "title": "Annual physical", "who": "Dr. Avery Lin"}]


def ben(schedules=True):
    """As in the design's pictures: three labs outside their range, doses, a file not looked at yet and an appointment."""
    pid = made.profile("Ben", draw("2026-08-04",
        lab("Hemoglobin", "g/dL", points(11.7, 15.5, ("2025-12-02", "12.0"), ("2026-03-03", "11.9"), ("2026-08-04", "11.5")), CBC),
        lab("White Blood Cells", "10*3/uL", points(4.0, 11.0, ("2026-08-04", "6.4")), CBC),
        lab("Creatinine", "mg/dL", points(.7, 1.3, ("2026-08-04", "0.9")), METABOLIC)))
    made.bring(pid, meds.listed(meds.med("Metformin 500 mg", "2024-03-04", "Take 1 tablet twice a day"), meds.med("Lisinopril 10 mg", "2023-06-12", "Take 1 tablet daily"),
                                meds.med("Albuterol inhaler", "2025-02-01", "2 puffs when needed")))
    if schedules:
        meds.line(pid, "metformin", ["08:00", "18:00"], [one_tablet, one_tablet], on=False)
        meds.line(pid, "lisinopril", ["08:00"], [one_tablet])
        meds.line(pid, "albuterol", dose={"amount": 2, "unit": "puffs"}, on=False)
        meds.dose(pid, "lisinopril", "2026-12-11T08:06", slot="08:00", amount=one_tablet)
        meds.dose(pid, "metformin", "2026-12-10T08:02", slot="08:00", amount=one_tablet)
    file = together(draw("2026-12-02",
        lab("Hemoglobin", "g/dL", points(11.7, 15.5, ("2026-12-02", "11.4")), CBC),
        lab("White Blood Cells", "10*3/uL", points(4.0, 11.0, ("2026-12-02", "6.1")), CBC),
        lab("Platelet Count", "10*3/uL", points(150, 400, ("2026-12-02", "240")), CBC),
        lab("Glucose", "mg/dL", points(70, 99, ("2026-12-02", "104")), METABOLIC),
        lab("Hemoglobin A1c", "%", points(4.0, 5.6, ("2026-12-02", "6.1")), METABOLIC)), VISIT)
    looked = Book("", pid)
    looked.ask(None, "PUT", "news/seen", {"import": newest(pid)})
    made.bring(pid, {**file, "upcoming": NEXT}, "fhir")
    return pid


def newest(pid):
    return made.made.DB.execute("SELECT MAX(id) FROM imports WHERE profile_id=?", (pid,)).fetchone()[0]


def usual():
    b = Book("bens", ben())
    first = b.both()
    morning = next(r for r in first["doses"]["today"] if r["name"].startswith("Metformin"))
    out = b.tap("taken", morning)
    b.both(".taken")
    b.tap("again", morning)                      # another tap that knows nothing of the first
    b.undo("undone", out["logged_id"])
    b.undo("undone.again", out["logged_id"])
    b.tap("future", morning, at="23:00")
    spare = first["doses"]["any_time"][0]
    out = b.tap("needed", spare)
    b.undo("needed.undone", out["logged_id"])
    evening = next(r for r in first["doses"]["today"] if r["at"] == "18:00")
    b.tap("evening.early", evening)
    out = b.tap("evening", evening, early=True)
    b.tap("morning.unseen", morning)             # the evening's came in between
    b.both(".evening")
    b.undo(None, out["logged_id"])
    b.ask("seen", "PUT", "news/seen", {"import": first["new"]["import"]})
    b.overview("overview.seen")
    with made.at("2026-12-12T05:05:00+00:00"):   # five past midnight in New York
        b.tap("newday", morning)
        b.both(".newday")
    with made.at("2026-12-11T17:00:00+00:00"):   # and at that moment it's tomorrow in Tokyo
        meds.settle("Asia/Tokyo")
        b.both(".tokyo")
        meds.settle()


def others():
    t = "2026-11-19"
    ada = Book("ada", made.profile("Ada", draw(t, lab("Ada's own marker", "mg/L", points(1, 9, (t, "12.2"))))))
    ada.both()
    # all inside their range
    Book("fine", made.profile("Fine", draw(t, lab("Zinc", "ug/dL", points(60, 120, (t, "80"))), lab("Copper", "ug/dL", points(60, 120, (t, "90")))))).both()
    # nothing to judge them by, and words their report expects otherwise
    Book("unranged", made.profile("No range", draw(t, lab("Zinc", "ug/dL", points(None, None, (t, "80"))), lab("Copper", "ug/dL", points(None, None, (t, "90")))))).both()
    unsure = draw(t, lab("HIV 1/2 Antibody", "", [], txt=[[t + "T08:30:00", "Non-reactive"]]))
    unsure["events"].append({"id": 2, "t": t + "T08:30:00", "k": "labitem", "title": "HIV"})
    unsure["details"] = {"1": {"type": "labday", "ids": [2]}, "2": {"type": "result", "rows": [["HIV 1/2 Antibody", "Non-reactive", "", "Reactive", ""]]}}
    Book("unsure", made.profile("Unsure", unsure)).both()
    # no labs: medications alone; other records alone; none at all
    pid = made.profile("Medications")
    made.bring(pid, meds.listed(meds.med("Lisinopril 10 mg", "2023-06-12", "Take 1 tablet daily")))
    meds.line(pid, "lisinopril", ["08:00"], [one_tablet])
    Book("nolabs", pid).both()
    pid = made.profile("Later")
    made.bring(pid, meds.listed(meds.med("Lisinopril 10 mg", "2027-01-04", "Take 1 tablet daily")))
    Book("notyet", pid).both()
    Book("held", made.profile("Visits", VISIT)).both()
    Book("none", made.profile("New")).both()


def many():
    """More doses a day than an answer has room for: only the open ones are in it, as many as fit. The room is made small here."""
    pid = made.profile("Many")
    names = [f"{x} 5 mg" for x in ("Corvadine", "Dorvadine", "Fenvadine", "Gorvadine", "Halvadine", "Jorvadine")]
    made.bring(pid, meds.listed(*(meds.med(name, "2026-01-01", "One a day") for name in names)))
    for m in served(pid):
        meds.line(pid, m["key"], ["08:00", "20:00"], [one_tablet, one_tablet])
    b = Book("many", pid)
    with made.mock.patch.object(made.phone_overview, "ROOM", 2300):
        first = b.both()
        assert first["doses"]["today"] and first["doses"]["more"], "all of them fit, or none"
        b.tap("taken", first["doses"]["today"][0])
        b.both(".taken")


def damaged():
    """Lines of a schedule that can't be read: one medication's only one, beside one that can; and all there is."""
    def spoil(line, pid):
        with meds.database() as db, meds.dbm.transaction(db):
            db.execute("UPDATE med_reminders SET body='enc:made up', profile_id=? WHERE id=?", (pid, line))
            made.records._bump(db, pid)
    pid = made.profile("Damaged")
    made.bring(pid, meds.listed(meds.med("Lisinopril 10 mg", "2023-06-12", "Take 1 tablet daily"), meds.med("Metformin 500 mg", "2024-03-04", "Take 1 tablet twice a day")))
    meds.line(pid, "lisinopril", ["08:00"], [one_tablet])
    spoil(meds.line(pid, "metformin", ["08:00"], [one_tablet]), pid)
    Book("damaged", pid).both()
    alone = made.profile("Damaged alone")
    spoil(meds.line(pid, "metformin", ["08:00"], [one_tablet]), alone)   # of a medication that isn't theirs
    Book("unreadable", alone).both()


def flown():
    """The phone back from Tokyo, where a dose was logged: what's said of the other time zone, and the row of the dose before."""
    def opened(zone, at):
        os.environ["TZ"] = zone
        time.tzset()
        phone_more.begins()
        meds.settle(zone)
        made.clock.start(at)
    b, was = Book("flight", ben()), os.environ.get("TZ")
    try:
        opened("Asia/Tokyo", "2026-12-11T23:00:00+00:00")   # 8:00 there, on the 12th
        b.tap(None, next(r for r in b.ask(None, "GET", "phone/medications")["today"] if r["name"].startswith("Metformin")))
        b.overview(None)
        opened("America/New_York", "2026-12-12T00:00:00+00:00")   # 19:00 on the 11th
        first = b.both()
        if [n.get("doses_said") is None for n in first["notices"]] != [False]:
            raise ValueError("it doesn't say what comes of the doses")
    finally:
        os.environ.pop("TZ") if was is None else os.environ.__setitem__("TZ", was)
        time.tzset()
        made.clock.start(NOON)


def allergic():
    """What the Overview says of allergies: one, and more than it has room for."""
    said = lambda *names: {**VISIT, "problems": [{"type": "Allergy", "name": n, "substance": n, "status": "Active"} for n in names]}   # noqa: E731
    Book("allergic", made.profile("Ben", said("Penicillin G"))).overview()
    Book("manyallergies", made.profile("Ben", said("Peanut", "Zinc", "Bee venom", "Latex", "Penicillin G"))).overview()
    also = said("Latex")
    also["problems"].append({"type": "Problem", "name": "Allergy to penicillin", "status": "Active"})
    Book("problemallergy", made.profile("Ben", also)).overview()


def saved():
    """A backup was saved today."""
    b = Book("saved", made.profile("Saved"))
    name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
    made.inside("POST", "/api/phone/backup/done", {"name": name, "saved": True})
    b.overview()


def served(pid):
    with meds.database() as db:
        return json.loads(made.records.served(db, pid))["medications"]


def everything():
    """All of it at once, with the longest names."""
    t = "2026-12-02"
    old = [lab(f"Marker {chr(65 + n)} (fictional)", "mg/L", points(1, 9, ("2026-01-10", "12.2"), (t, "12.4"))) for n in range(16)]
    pid = made.profile("Everything", draw(t,
        lab(LONG, "nanomol/min/mg protein", [["2025-12-01T08:30:00", 1234560.12, .5, 1000000, "", "1234560.12"], [t + "T08:30:00", 1234567.89, .5, 1000000, "", "1234567.89"]]),
        lab("Pseudopseudohypoparathyroidism marker", "mg/L", points(1, 9, (t, "0.25"))),
        lab("Marked by its report (fictional)", "mg/dL", [[t + "T08:30:00", 5, None, None, "A", "5"]]), *old))
    made.bring(pid, meds.listed(meds.med(LONG_MED, "2024-03-04", "Take 2 tablets by mouth every morning"), meds.med("Lisinopril 10 mg", "2023-06-12")))
    key = next(m["key"] for m in served(pid) if m["name"] == LONG_MED)
    meds.line(pid, key, ["08:00", "20:00"], [{"amount": 2.25, "unit": "level teaspoons after the evening meal"}, one_tablet])
    meds.line(pid, "lisinopril", dose=one_tablet, on=False)
    Book("", pid).ask(None, "PUT", "news/seen", {"import": newest(pid)})
    made.bring(pid, {**VISIT, "upcoming": [{"t": "2026-12-18T09:30:00", "title": f"{LONG} follow-up", "who": "Dr. Wilhelmina Featherstonehaugh-Cholmondeley"}]}, "fhir")
    Book("all", pid).both()


def main():
    made.setUpModule()
    try:
        made.clock.start(NOON)
        made.seen_as()
        for book in (usual, others, many, everything, damaged, allergic, saved, flown):
            book()
        with open(os.path.join(HERE, "testdata", "overview.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


def backup():
    """One profile, Ben, as above. His schedules are every day's."""
    made.setUpModule()
    try:
        made.clock.start(NOON)
        made.seen_as()
        ben()
        name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
        with open(os.path.join(os.environ.get("TMPDIR") or "/tmp", phone_backup._folder(), name), "rb") as f:
            file = f.read()
        print(f"{len(file)} bytes")
        with open(os.path.join(HERE, "integration_test", "overview_backup.dart"), "w", encoding="ascii") as f:
            f.write("/// Made by scripts/make_overview_answers.py: a backup the engine made of a made-up Ben, with labs outside their range and\n"
                    "/// doses for every day. It has no password.\nlibrary;\n\nconst overviewBackup =\n")
            f.write("\n".join(f"    '{part}'" for part in textwrap.wrap(base64.b64encode(file).decode(), 112)) + ";\n")
    finally:
        made.tearDownModule()


backup() if "--backup" in sys.argv else main()
