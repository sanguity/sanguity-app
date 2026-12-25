#!/usr/bin/env python3
"""Makes testdata/labs.json, the engine's own answers about labs that the widget tests go by, and
integration_test/labs_backup.dart, a backup the engine made that the test on simulated phones brings back. Nothing in either
is written by hand: the made-up results go through the engine's tests' own ways in, and what's kept is what the engine
answered. Fictional data only.

  python3 -I scripts/make_lab_answers.py <a git repository that has sanguity/sanguity's commit in engine.txt>

with a Python that has the packages in python/requirements.txt and httpx. The backup is another one each time, as its keys
are new, so it's only made with --backup.
"""
import atexit, base64, io, json, os, shutil, subprocess, sys, tarfile, tempfile, textwrap

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    files = subprocess.run(["git", "-C", sys.argv[1], "archive", f.read().strip()], capture_output=True, check=True).stdout
ENGINE = tempfile.mkdtemp()
atexit.register(shutil.rmtree, ENGINE, True)
tarfile.open(fileobj=io.BytesIO(files)).extractall(ENGINE, filter="data")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_labs as made   # noqa: E402  (first: it sets phone mode's environment)
from server import phone_backup   # noqa: E402

lab = made.lab
CBC, METABOLIC, LIPIDS = "CBC W/O DIFF", "BASIC METABOLIC PANEL", "LIPID PANEL"
LONG = "Bartholomewin-Featherstonehaugh antibodies, immunoglobulin G, quantitative, by chemiluminescent immunoassay"
kept = {}


class Book:
    """One profile; each answer kept is named "book.what"."""
    def __init__(self, name, pid):
        self.name, self.pid = name, pid

    def ask(self, what, path, method="GET", body=None):
        r = made.inside(method, f"/api/profiles/{self.pid}/{path}", body)
        answer = r.json()
        if what:
            if f"{self.name}.{what}" in kept:
                raise ValueError(what)
            kept[f"{self.name}.{what}"] = {"asked": f"{method} {path}", "status": r.status_code, "answer": answer}
        return answer

    def lists(self, after=""):
        """All three; the first is returned."""
        return [self.ask(f"{show}{after}", f"phone/labs?show={show}") for show in ("all", "outside", "since")][0]

    def page(self, what, name, query=""):
        got = made.whole(self.pid)
        key = next(r["key"] for g in got["groups"] for r in g["labs"] if r["name"] == name)
        return self.ask(what, f"phone/labs/{key}{query}")

    def pages(self):
        """Every lab's, by its name."""
        for name in dict.fromkeys(r["name"] for g in made.whole(self.pid)["groups"] for r in g["labs"]):
            self.page(name, name)

    def leave(self, newest):
        self.ask(None, "latest/seen", "PUT", {"import": newest})


def points(low, high, *rows, at="T08:30:00"):
    """[[day, value]] with one range, each flagged by the engine itself."""
    return [[day + at, float(said), low, high, "", said] for day, said in rows]


HEMOGLOBIN = [("2024-12-03", "13.1"), ("2025-03-04", "12.9"), ("2025-06-10", "12.4"), ("2025-09-09", "12.6"), ("2025-12-02", "12.0"), ("2026-03-03", "11.9"),
              ("2026-08-04", "11.5")]


def ben():
    """As in the design's pictures: an earlier visit, looked at, and one since."""
    pid = made.profile("Ben", [
        lab("Hemoglobin", "g/dL", points(11.7, 15.5, *HEMOGLOBIN), CBC),
        lab("White Blood Cells", "10*3/uL", points(4.0, 11.0, ("2025-12-02", "5.8"), ("2026-08-04", "6.4")), CBC),
        lab("Platelet Count", "10*3/uL", points(150, 400, ("2025-12-02", "251"), ("2026-08-04", "248")), CBC),
        lab("Creatinine", "mg/dL", points(.7, 1.3, ("2025-12-02", "0.9"), ("2026-08-04", "0.9")), METABOLIC),
        lab("Ferritin", "ng/mL", points(20, 200, ("2023-05-09", "64")))])
    book = Book("ben", pid)
    book.leave(book.ask(None, "phone/labs")["newest"])
    made.bring(pid, [
        lab("Hemoglobin", "g/dL", points(11.7, 15.5, ("2026-11-12", "11.4")), CBC),
        lab("White Blood Cells", "10*3/uL", points(4.0, 11.0, ("2026-11-12", "6.1")), CBC),
        lab("Platelet Count", "10*3/uL", points(150, 400, ("2026-11-12", "240")), CBC),
        lab("Glucose", "mg/dL", points(70, 99, ("2026-11-12", "104")), METABOLIC),
        lab("Hemoglobin A1c", "%", points(4.0, 5.6, ("2026-11-12", "6.1")), METABOLIC)])
    made.put(pid, milestones=[{"date": "2026-01-20", "label": "Iron tablets started"}])
    return book


def usual():
    b = ben()
    newest = b.lists()["newest"]
    b.pages()
    for span in ("1y", "2y", "all"):
        b.page(f"Hemoglobin.{span}", "Hemoglobin", f"?span={span}")
    b.page("Ferritin.1y", "Ferritin", "?span=1y")
    b.ask("gone", "phone/labs/0000")
    b.leave(newest)
    b.lists(".seen")


def others():
    ada = Book("ada", made.profile("Ada", [lab("Ada's own marker", "mg/L", points(1, 9, ("2026-05-05", "2.2")))]))
    ada.lists()
    ada.pages()
    Book("none", made.profile("New")).lists()
    # all in range, and none new
    fine = Book("fine", made.profile("Fine", [lab("Zinc", "ug/dL", points(60, 120, ("2026-05-05", "80"))), lab("Copper", "ug/dL", points(60, 120, ("2026-05-05", "90")))]))
    fine.leave(fine.ask(None, "phone/labs")["newest"])
    fine.lists()


def odd():
    """Words, no range, ties, dated ahead, and two results of one day beside each other."""
    one_day = {"Flagged words, number (fictional)": "high 08, flagged", "Number, words (fictional)": "in 18, flagged 08", "Two numbers (fictional)": "high 08, in 10",
               "Two later (fictional)": "low 10, high 08, unjudged 18", "Later words (fictional)": "in -1, unjudged 12",
               "At one time (fictional)": "high 08, flagged 08"}
    pid = made.days("Odd", one_day)
    made.bring(pid, [
        lab("Virus antibody (fictional)", "", [], txt=[["2026-01-10T08:00:00", "Non-reactive"], ["2025-02-10T08:00:00", "Not detected"]]),
        lab("No range (fictional)", "mg/L", [["2026-05-01T08:00:00", 5, None, None, "", "5"], ["2026-06-01T08:00:00", 6, None, None, "", "<6"]]),
        lab("Tie (fictional)", "ng/mL", [["2026-05-01T08:00:00", 30.25, 20, 200, "", "30.25"], ["2026-05-01T08:00:00", 12, 20, 200, "", "12"]]),
        lab("Ahead (fictional)", "ug/dL", [["2027-03-01T08:00:00", 130, 60, 120, "", "130"]]),
        lab("Some ahead (fictional)", "ug/dL", [["2026-10-10T08:00:00", 80, 60, 120, "", "80"], ["2027-03-01T08:00:00", 130, 60, 120, "", "130"]]),
        lab("At least (fictional)", "mL/min", [["2026-02-10T08:00:00", 75, 60, None, "", "75"]]),
        lab("Marked (fictional)", "mg/dL", [["2026-02-10T08:00:00", 5, None, None, "A", "5"]])])
    b = Book("odd", pid)
    b.lists()
    b.pages()


def charts():
    day = lambda n: f"{2024 + n // 336}-{n // 28 % 12 + 1:02d}-{n % 28 + 1:02d}"   # noqa: E731
    many = [[day(n) + "T08:00:00", 90 + n * 37 % 23, 70, 105, "", str(90 + n * 37 % 23)] for n in range(700)]
    ranges = [["2025-02-01T08:00:00", 5.0, 3, 6, "", "5.0"], ["2025-06-01T08:00:00", 6.5, 3, 6, "", "6.5"], ["2025-11-01T08:00:00", 5.4, None, None, "", "5.4"],
              ["2026-04-01T08:00:00", 6.4, 4, 7, "", "6.4"], ["2026-09-01T08:00:00", 3.5, 4, 7, "", "3.5"]]
    b = Book("chart", made.profile("Charts", [
        lab("One", "mg/L", points(1, 9, ("2026-05-05", "2.2"))),
        lab("One day", "mg/L", [["2026-05-05T08:00:00", 2.2, 1, 9, "", "2.2"], ["2026-05-05T12:30:00", 9.6, 1, 9, "", "9.6"], ["2026-05-05T19:00:00", 4, 1, 9, "", "4.0"]]),
        lab("Flat", "mg/L", points(None, None, ("2025-05-05", "4"), ("2025-11-05", "4"), ("2026-05-05", "4"))),
        lab("Many", "mg/dL", many), lab("Two ranges", "mg/L", ranges),
        lab("Three flags", "mg/L", [["2026-01-01T08:00:00", 1, 3, 6, "", "1"], ["2026-03-01T08:00:00", 9, 3, 6, "", "9"], ["2026-05-01T08:00:00", 5, 3, 6, "A", "5"], ["2026-07-01T08:00:00", 4, 3, 6, "", "4"]])]))
    b.lists()
    b.pages()
    b.page("Many.all", "Many", "?span=all")
    next_ = kept["chart.Many"]["answer"]["next"]
    b.page("Many.2", "Many", f"?after={next_}")


def mixed():
    """Numbers and words of one lab over the years, more than one page of each."""
    numbers = [[f"{2010 + n // 12}-{n % 12 + 1:02d}-03T08:00:00", 5, 3, 10, "", "5"] for n in range(70)]
    words = [[f"{2010 + n // 12}-{n % 12 + 1:02d}-17T08:00:00", "Hemolyzed"] for n in range(60)]
    b = Book("mixed", made.profile("Mixed", [lab("Mixed (fictional)", "mg/L", numbers, txt=words)]))
    b.lists()
    got = b.page("page", "Mixed (fictional)")
    b.page("page.2", "Mixed (fictional)", f"?after={got['next']}&texts_after={got['texts_next']}")
    b.page("page.after", "Mixed (fictional)", f"?after={got['next']}")
    b.page("page.texts", "Mixed (fictional)", f"?texts_after={got['texts_next']}")


def long():
    words = "No growth of the usual kinds after five days of incubation under aerobic and anaerobic conditions, so the culture was kept for another week. "
    b = Book("long", made.profile("Long", [
        lab(LONG, "nanomol/min/mg protein", [["2025-12-01T08:30:00", 1234560.12, .5, 1000000, "", "1234560.12"], ["2026-11-10T08:30:00", 1234567.89, .5, 1000000, "", "1234567.89"]],
            "BARTHOLOMEW-FEATHERSTONEHAUGH COMPREHENSIVE AUTOIMMUNE EVALUATION PANEL"),
        lab("Glomerular filtration rate", "mL/min/1.73m2", points(60, 120, ("2026-11-10", "88"))),
        lab("Pseudopseudohypoparathyroidism marker", "mg/L", points(1, 9, ("2026-11-10", "10.25"))),
        lab("Culture (fictional)", "", [], txt=[["2026-11-10T08:00:00", words * 4]])]))
    b.lists()
    b.pages()


def pages():
    """Two of them, in one panel that goes on and another after it."""
    name = lambda n: f"Marker {chr(97 + n // 26)}{chr(97 + n % 26)} (fictional)"   # noqa: E731
    b = Book("many", made.profile("Many", [lab(name(n), "mg/L", points(1, 9, ("2026-05-05", "2.2")), CBC if n < 215 else LIPIDS) for n in range(230)]))
    got = b.lists()
    b.ask("all.2", f"phone/labs?show=all&after={got['next']}")


def ten_years():
    b = Book("ten", made.made.ten_years())
    b.lists()
    b.page("Hemoglobin", "Hemoglobin")
    b.page("Hemoglobin.all", "Hemoglobin", "?span=all")


def main():
    made.setUpModule()
    try:
        made.seen_as()
        made.put(dates__format="mdy")   # as a phone has it: seen_as writes days as the engine's own runs of the web page do
        for book in (usual, others, odd, charts, mixed, long, pages, ten_years):
            book()
        with open(os.path.join(HERE, "testdata", "labs.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


def backup():
    """One profile, Ben, as in the pictures, whose last visit is new."""
    made.setUpModule()
    try:
        made.seen_as()
        ben()
        name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
        with open(os.path.join(os.environ.get("TMPDIR") or "/tmp", phone_backup._folder(), name), "rb") as f:
            file = f.read()
        print(f"{len(file)} bytes")
        with open(os.path.join(HERE, "integration_test", "labs_backup.dart"), "w", encoding="ascii") as f:
            f.write("/// Made by scripts/make_lab_answers.py: a backup the engine made of a made-up Ben's labs, some of them new since he last\n"
                    "/// looked. It has no password.\nlibrary;\n\nconst labsBackup =\n")
            f.write("\n".join(f"    '{part}'" for part in textwrap.wrap(base64.b64encode(file).decode(), 112)) + ";\n")
    finally:
        made.tearDownModule()


backup() if "--backup" in sys.argv else main()
