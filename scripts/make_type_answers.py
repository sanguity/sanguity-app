#!/usr/bin/env python3
"""Makes testdata/typing.json, the engine's own answers to what's typed in that the widget tests go by. Nothing in it is
written by hand: the made-up records go through the engine's tests' own ways in, what's typed is sent as the app sends it, and
what's kept is what the engine answered to that very body. Fictional data only.

  python3 -I scripts/make_type_answers.py <a git repository that has sanguity/sanguity's commit in engine.txt>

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

import test_phone_type as made   # noqa: E402  (first: it sets phone mode's environment)

LONG = "Bartholomewin-Featherstonehaugh antibodies, immunoglobulin G, quantitative"
DAY = "2026-11-18"   # Two days before the engine's tests' today
kept = {}


def row(test="", value="", unit="", low="", high=""):
    return {"test": test, "value": value, "unit": unit, "low": low, "high": high}


HB = row("Hemoglobin", "11.4", "g/dL", "11.7", "15.5")
ZINC = row("Zinc", "80", "µg/dL", "60", "120")
NEW = row("Quorvelin antibody", "Negative")


class Book:
    """One profile; each answer kept is named "book.what". Those about medications are named as make_med_answers.py does."""
    def __init__(self, name, *labs):
        self.name, self.pid = name, made.profile(name, *([list(labs)] if labs else []))

    def ask(self, what, method, path, body=None):
        r = made.inside(method, f"/api/profiles/{self.pid}{path}", body)
        if what:
            if f"{self.name}.{what}" in kept:
                raise ValueError(what)
            kept[f"{self.name}.{what}"] = {"asked": f"{method} {path.lstrip('/').replace('phone/medications', 'medications')}", **({"body": body} if body is not None else {}),
                                          "status": r.status_code, "answer": r.json()}
        return r.json()

    def form(self):
        self.ask("form", "GET", "/phone/type")
        self.labs("empty", row(), day="")
        self.visit("empty.visit", day="")

    def labs(self, what, *rows, day=DAY, time="", lab="", answers=None, **more):
        """As the app sends it. With save, the mark is the one of the same form looked at just before, if none is given."""
        body = {"kind": "labs", "day": day, "time": time, "lab": lab, "rows": list(rows), "answers": answers or {}}
        return self.typed(what, body, more)

    def visit(self, what, day=DAY, time="", title="", who="", where="", dx="", note="", **more):
        return self.typed(what, {"kind": "visit", "day": day, "time": time, "title": title, "who": who, "where": where, "dx": dx,
                                 "note": note, "answers": {}}, more)

    def typed(self, what, body, more):
        if more.get("save") and "mark" not in more:
            more["mark"] = self.ask(None, "POST", "/phone/type", body)["mark"]
        return self.ask(what, "POST", "/phone/type", {**body, **more})

    def saved(self, what, how, *rows, **more):
        """Looked at, saved, and undone again."""
        how(what, *rows, **more)
        got = how(f"{what}.saved", *rows, **more, save=True)["import"]
        self.ask(f"{what}.undone", "POST", f"/imports/{got}/undo", {})


def ben():
    """One paper with three results, a slip in each way there is, and what has to be asked."""
    b = Book("ben", made.hb(11.2, 12.4), made.hb(71, 80, unit="ug/dL", name="Zinc", low=60, high=120), made.hb(1.1, 1.2, unit="", name="INR", low=.8, high=1.2))
    b.form()
    head = {"time": "08:30", "lab": "Quest"}
    b.labs("noday", HB, day="")
    b.labs("one", HB)
    b.labs("comma", {**HB, "value": "11,4"})
    b.labs("slip", {**HB, "value": "1,250"})
    b.labs("slip.refused", {**HB, "value": "1,250"}, save=True)
    b.labs("tenfold", {**HB, "value": "114"})
    b.labs("novalue", {**HB, "value": ""})
    b.labs("nothing.refused", row(), day=DAY, save=True)
    b.labs("slip.2", HB, {**ZINC, "value": "8O"}, NEW)
    b.labs("slip.2.refused", HB, {**ZINC, "value": "8O"}, NEW, save=True)
    b.saved("three", b.labs, HB, ZINC, NEW, **head)
    furlongs = row("Zinc", "12", "furlongs")
    q = b.labs("unit", furlongs)["asks"][0]
    b.labs("unit.refused", furlongs, save=True)
    for n, option in enumerate(q["options"]):
        b.labs(f"unit.{n}", furlongs, answers={q["id"]: option["value"]})
    b.labs("one.saved", HB, save=True)
    q = b.labs("here", HB)["asks"][0]
    b.labs("here.refused", HB, save=True)
    b.labs("here.again", HB, answers={q["id"]: "again"})
    b.labs("here.again.saved", HB, answers={q["id"]: "again"}, save=True)
    b.saved("visit", b.visit, title="Checkup", who="Dr. Ada Quorvane", where="Riverbend Clinic", dx="Low iron", note="Come back in May.\nBring the iron tablets.")
    b.visit("visit.none")
    b.visit("visit.refused", save=True)


def without_unit():
    """A number typed without its unit: of a test that had one unit so far, and of one that had two."""
    a1c = row("a1c", "6,5")
    b = Book("unitless", made.hb(5.4, 5.6, unit="%", name="Hemoglobin A1c", low=4, high=5.6))
    b.form()
    q = b.labs("one", a1c)["asks"][0]
    b.labs("one.refused", a1c, save=True)
    for option in q["options"]:
        b.labs(f"one.{option['value']}", a1c, answers={q["id"]: option["value"]})
    b.labs("two", a1c, {**a1c, "value": "6,6"})
    for value in ("yes", "no"):
        b.saved(value, b.labs, a1c, answers={q["id"]: value})
    wrong = {**a1c, "value": "6,56,5"}
    b.labs("wrong", wrong)
    b.labs("wrong.noday", wrong, day="")
    b.labs("wrong.noday.refused", wrong, day="", save=True)
    b.labs("noday", a1c, day="")
    b.labs("noday.refused", a1c, day="", save=True)
    b.visit("visit.noday", day="", note="Checkup")
    b = Book("units", made.hb(55, unit="%", name="Neutrophils", days=("2024-03-01",), low=40, high=70), made.hb(3.2, unit="K/uL", name="Neutrophils", days=("2026-03-01",), low=1.8, high=7.7))
    b.form()
    count = row("Neutrophils", "3.4")
    q = b.labs("one", count)["asks"][0]
    for n, option in enumerate(q["options"]):
        b.labs(f"one.{n}", count, answers={q["id"]: option["value"]})
    b.labs("one.saved", count, answers={q["id"]: q["options"][0]["value"]}, save=True)


def two_of_a_name():
    """Two tests of one name, told apart by the chart that's picked; and two results alike, of which one may be the other's."""
    def one(name, value, unit, day, **code):
        return made.lab(name, unit, [[f"{day}T08:00:00", float(value), None, None, "", value]], **code)
    b = Book("which", one("Creatinine", "1.0", "mg/dL", "2026-02-01"), one("Creatinine (LOINC 2161-8)", "1.4", "g/L", "2026-03-02", loinc="2161-8", key="loinc:2161-8"))
    b.form()
    typed = row("Creatinine", "1.1", "g/L")
    q = b.labs("one", typed)["asks"][0]
    for n, option in enumerate(q["options"]):
        b.labs(f"one.{n}", typed, answers={q["id"]: option["value"]})
    c = Book("coded", one("Creatinine", "1.0", "mg/dL", "2026-02-01", loinc="2160-0", key="loinc:2160-0|mg/dL"),
             one("Creatinine", "1.4", "g/L", "2026-03-02", loinc="2161-8", key="loinc:2161-8|g/L"))
    c.form()
    q2 = c.labs("one", typed)["asks"][0]
    for n, option in enumerate(q2["options"]):   # the first is in another unit than was typed
        c.labs(f"one.{n}", typed, answers={q2["id"]: option["value"]})
    c.labs("one.refused", typed, answers={q2["id"]: q2["options"][0]["value"]}, save=True)
    b.labs("alike", typed, typed)
    b.labs("alike.picked", typed, typed, answers={q["id"]: q["options"][1]["value"]})


def one_test_twice():
    """Two charts of one test in one unit, one with the test's code and one without; and a unit that's new to it."""
    name, t = "Lipoprotein (a)", "2026-02-01T08:00:00"
    of = lambda unit, **code: made.lab(name, unit, [[t, 9, None, None, "", "9"]], **code)   # noqa: E731
    b = Book("twocharts", of("mg/dL", loinc="30522-7", key="loinc:30522-7|mg/dL"), of("nmol/L", loinc="30522-7", key="loinc:30522-7|nmol/L"), of("nmol/L", key="csv:beside"))
    b.form()
    q = b.labs("one", row(name, "52", "nmol/L"))["asks"][0]
    for n, option in enumerate(q["options"]):
        b.labs(f"one.{n}", row(name, "52", "nmol/L"), answers={q["id"]: option["value"]})


def turned():
    """Another file brings a result of the same day between the look and the save."""
    b = Book("turned", made.hb(11.2, 12.4))
    b.form()
    mark = b.labs("one", HB)["mark"]
    made.bring(b.pid, [made.hb(12.1, days=(DAY,))])
    b.labs("one.changed", HB, save=True, mark=mark)
    b.labs("one.saved", HB, save=True)


def new():
    b = Book("new")
    b.form()


def long():
    name = "Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger Medical Laboratories"
    b = Book("long", made.hb(2.4, 2.6, unit="nanomol/min/mg protein", name=LONG, low=1.5, high=3.5))
    b.form()
    rows = (row(LONG, "2.9", "nanomol/min/mg protein", "1.5", "3.5"), row("Wolfeschlegelsteinhausenberger antibodies, by immunoassay", "Weakly positive"))
    b.labs("one", *rows, lab=name)
    b.labs("one.saved", *rows, lab=name, save=True)


def meds():
    """A medication of their own, added to none; another of the same name; one changed, and removed; and what's refused."""
    b = Book("meds")
    fields = {"name": "Fictionamide", "strength": "10 mg", "dose": "1 tablet in the morning", "route": "", "prescriber": "Dr. Ada Quorvane",
              "note": "", "reason": "", "start": "2026-11-02", "stop": ""}
    b.ask("list", "GET", "/phone/medications")
    own = "/medications/own"
    b.ask("nostart", "POST", own, {**fields, "start": ""})
    b.ask("noname", "POST", own, {**fields, "name": ""})
    one = f"{own}/{b.ask('added', 'POST', own, fields)['id']}"
    now = b.ask("list.1", "GET", "/phone/medications")["now"]
    key = now[0]["key"]
    first, was = key, b.ask("page.1", "GET", f"/phone/medications/{key}")["own"]["was"]
    b.ask("schedule.1", "GET", f"/phone/medications/{key}/schedule")
    b.ask("added.2", "POST", own, {**fields, "start": "2026-11-20", "stop": "2026-11-20", "reason": "It made me dizzy"})
    after = b.ask("list.2", "GET", "/phone/medications")
    key = next(m["key"] for m in after["now"] + after["ended"] if m["key"] != key)
    b.ask("page.2", "GET", f"/phone/medications/{key}")
    b.ask("schedule.2", "GET", f"/phone/medications/{key}/schedule")

    def look(n, key):
        b.ask(f"list.{n}", "GET", "/phone/medications")
        b.ask(f"schedule.{n}", "GET", f"/phone/medications/{key}/schedule")
        return b.ask(f"page.{n}", "GET", f"/phone/medications/{key}")

    changed = {**fields, "name": "Fictionamide XR", "strength": "5 mg"}
    b.ask("change.badstop", "PUT", one, {**fields, "stop": "2026-10-01", "was": was})
    b.ask("changed", "PUT", one, {**changed, "was": was})
    b.ask("changed.again", "PUT", one, {**changed, "strength": "20 mg", "was": was})
    look(3, first)
    b.ask("line", "POST", f"/phone/medications/{first}/schedule", {"times": [{"at": "20:00", "amount": 1, "unit": "tablets"}],
          "days": ["mo", "tu", "we", "th", "fr", "sa", "su"], "from": "2026-11-20", "on": True})
    look(4, first)   # what removing it asks has the schedule in it now
    was = b.ask(None, "GET", f"/phone/medications/{first}")["own"]["was"]
    b.ask("stopped", "PUT", one, {**changed, "stop": "2026-11-18", "was": was})   # its schedule and its reminders stop too
    b.ask("list.stopped", "GET", "/phone/medications")
    b.ask("page.stopped", "GET", f"/phone/medications/{first}")
    b.ask("schedule.stopped", "GET", f"/phone/medications/{first}/schedule")
    b.ask("removed", "DELETE", one)
    b.ask("removed.again", "DELETE", one)
    look(5, first)
    added = b.ask("added.3", "POST", own, {**fields, "name": "Otheramide"})
    dose = look(6, added["page"])["log"]["dose"]
    b.ask("dose", "POST", "/phone/doses", {"dose": dose["id"], "state": "taken", "seen": dose["seen"]})
    look(7, added["page"])
    b.ask("remove.refused", "DELETE", f"{own}/{added['id']}")


def main():
    made.setUpModule()
    try:
        for book in (ben, without_unit, two_of_a_name, one_test_twice, turned, new, long, meds):
            book()
        with open(os.path.join(HERE, "testdata", "typing.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


main()
