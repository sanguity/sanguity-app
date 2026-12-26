#!/usr/bin/env python3
"""Makes testdata/medications.json, the engine's own answers about medications that the widget tests go by, and
integration_test/medications_backup.dart, a backup the engine made that the tests on simulated phones bring back. Nothing in
either is written by hand: the made-up medications go through the engine's tests' own ways in, and what's kept is what the
engine answered. Fictional data only.

  python3 -I scripts/make_med_answers.py <a checkout of sanguity/sanguity at the commit in engine.txt>   (or an export of it with commit.txt)

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests. With --next the
commit may be another one, which engine.txt is to name next. The backup is another one each time, as its keys are new, so it's
only made with --backup. In the answers each line's "was" is another one each time too.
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
if "--next" in sys.argv:   # a commit that engine.txt is to name next
    print(f"From {found}, not the one in engine.txt")
elif found != wanted:
    sys.exit(f"The checkout is at {found}, and engine.txt says {wanted}")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_meds as made   # noqa: E402  (first: it sets phone mode's environment)
from server import db as dbm, med_log, med_reminders, medications, phone, phone_backup, phone_meds, watch_store   # noqa: E402

TABLET, TWO = {"amount": 1, "unit": "tablet"}, {"amount": 2, "unit": "tablets"}
LONG = "Bartholomewazine-Featherstonehaughide hydrochloride extended-release 12.5 mg/100 mg film-coated tablet"
kept = {}


class Book:
    """One profile, asked at a moment; each answer kept is named "book.what"."""
    def __init__(self, name, pid):
        self.name, self.pid, self.wall, self.zone = name, pid, made.NOON, made.NY

    def ask(self, what, method, path, body=None):
        with made.now(self.wall, self.zone):
            r = made.inside(method, f"/api/profiles/{self.pid}/phone/{path}", body)
        answer = r.json()
        if what:
            if f"{self.name}.{what}" in kept:
                raise ValueError(what)
            kept[f"{self.name}.{what}"] = {"asked": f"{method} {path}", **({"body": body} if body is not None else {}), "status": r.status_code, "answer": answer}
        return answer

    def list(self, what="list", query=""):
        return self.ask(what, "GET", "medications" + query)

    def page(self, what, key, query=""):
        return self.ask(what, "GET", f"medications/{phone_meds.ref(key)}{query}")

    def lines(self, what, key):
        return self.ask(what, "GET", f"medications/{phone_meds.ref(key)}/schedule")

    def tap(self, what, row, state="taken", **more):
        return self.ask(what, "POST", "doses", {"dose": row["id"], "state": state, "seen": row["seen"], **more})

    def undo(self, what, did):
        return self.ask(what, "DELETE", f"doses/{did}")

    def undo_taking(self, what):
        """Takes back the last stop or start, as Changes lists it."""
        rows = self.ask(None, "GET", "changes")["rows"]
        return self.ask(what, "DELETE", "medications/taking/" + next(r["undo"]["id"] for r in rows if r["undo"]["kind"] == "taking"))

    def line(self, what, method, key, body=None, rid=None):
        return self.ask(what, method, f"medications/{phone_meds.ref(key)}/schedule" + (f"/{rid}" if rid else ""), body)


def times(*rows):
    return [{"at": at, "amount": amount, "unit": unit} for at, amount, unit in rows]


def usual():
    """As in the design's pictures."""
    pid = made.profile("Ben")
    made.bring(pid, made.listed(
        made.med("Metformin 500 mg", "2024-03-04", "Take 1 tablet twice a day"), made.med("Lisinopril 10 mg", "2023-06-12", "Take 1 tablet daily"),
        made.med("Albuterol inhaler", "2025-02-01", "2 puffs when needed"), made.rx("Lisinopril 10 mg", "2026-11-16", daysSupply="30", pharmacy="Corner Pharmacy"),
        made.med("Amoxicillin 500 mg", "2022-01-10", end="2022-01-20"), made.med("Omeprazole 20 mg", "2021-05-01", end="2021-07-01"),
        made.med("Prednisone 10 mg", "2020-03-01", end="2020-03-10"), made.med("Cetirizine 10 mg", "2019-04-01", end="2019-09-01")))
    made.line(pid, "metformin", ["08:00", "18:00"], [TABLET, TABLET], on=False)
    made.line(pid, "lisinopril", ["08:00"], [TABLET])
    made.line(pid, "albuterol", dose={"amount": 2, "unit": "puffs"}, on=False)
    made.dose(pid, "lisinopril", "2026-12-11T08:06", slot="08:00", amount=TABLET)
    made.dose(pid, "metformin", "2026-12-10T08:02", slot="08:00", amount=TABLET)
    return pid


def tapped():
    b = Book("ben", usual())
    first = b.list()
    for what, key in (("metformin", "metformin"), ("lisinopril", "lisinopril"), ("albuterol", "albuterol"), ("ended", "amoxicillin")):
        b.page(what, key)
        b.lines(f"{what}.schedule", key)
    row = next(r for r in first["today"] if r["name"].startswith("Metformin"))
    evening = next(r for r in first["today"] if r["at"] == "18:00")
    spare = first["any_time"][0]
    out = b.tap("taken", row)
    b.list("list.taken")
    b.tap("again", row)                                   # another tap that knows nothing of the first
    b.tap("evening.unseen", evening)                      # the dose above came in between
    evening_now = {**evening, "seen": [*evening["seen"], out["logged_id"]]}
    b.tap("evening.early", evening_now)                   # hours ahead: it asks
    b.tap("evening.taken", evening_now, early=True)
    b.list("list.both")
    b.undo("evening.undone", b.ask(None, "GET", "medications")["today"][-1]["logged_id"])
    b.undo("undone", out["logged_id"])
    b.undo("undone.again", out["logged_id"])
    for what, state, more in (("skipped", "skipped", {}), ("late", "late", {}), ("at", "taken", {"at": "09:15"})):
        b.undo(None, b.tap(what, row, state, **more)["logged_id"])
    b.tap("future", row, at="23:00")
    out = b.tap("needed", spare)
    after = b.list("list.needed")
    b.tap("needed.unseen", spare)
    b.undo("needed.undone", out["logged_id"])
    assert after["any_time"][0]["logged"]
    # the day after, a list of the day before
    b.wall = "2026-12-12T00:05"
    b.tap("newday", row)
    b.list("list.newday")
    b.page("metformin.newday", "metformin")
    b.wall = made.NOON
    # yesterday's, from its page
    log = b.page(None, "metformin")["log"]
    b.ask("page.today", "POST", "doses", {"dose": log["dose"]["id"], "state": "taken", "seen": log["dose"]["seen"]})
    b.ask("page.unseen", "POST", "doses", {"dose": log["dose"]["id"], "state": "taken", "seen": log["dose"]["seen"]})
    b.page("metformin.logged", "metformin")
    opened, plain = log["yesterday"]["open"][0], log["yesterday"]
    b.ask("page.when", "POST", "doses", {"dose": plain["id"], "state": "taken", "seen": plain["seen"]})
    b.ask("page.early", "POST", "doses", {"dose": opened["id"], "state": "late", "seen": opened["seen"], "at": "17:00"})
    b.ask("page.yesterday", "POST", "doses", {"dose": opened["id"], "state": "taken", "seen": opened["seen"]})
    b.page("metformin.both", "metformin")
    # another zone, where it's tomorrow
    b.wall, b.zone = "2026-12-12T02:00", "Asia/Tokyo"
    made.settle("Asia/Tokyo")
    b.list("list.tokyo")
    made.settle()
    b.wall, b.zone = made.NOON, made.NY
    # stopped, after the list was shown
    with made.database() as db:
        medications.mark_stopped(db, b.pid, phone.session(db), "metformin", "2026-12-10", "")
    b.tap("stopped", evening)


def scheduled():
    b = Book("plan", usual())
    first = b.list()
    morning = next(r for r in first["today"] if r["name"].startswith("Metformin"))
    b.page("page", "metformin")
    now = b.lines("lines", "metformin")
    line, new = now["lines"][0], now["new"]
    form = {k: line[k] for k in ("times", "days", "from", "until", "asneeded", "usual", "on", "was")}
    for what, more in (("times", {"times": []}), ("amount", {"times": times(("08:00", "1", "tablet"), ("18:00", "none", "tablet"))}), ("days", {"days": []}),
                       ("from", {"from": None}), ("until", {"until": "2020-01-01"}), ("usual", {"asneeded": True, "usual": {"amount": "0", "unit": "puffs"}})):
        b.line(f"no.{what}", "PUT", "metformin", {**form, **more}, line["id"])
    b.tap(None, morning)
    moved = {**form, "times": times(("09:30", "1", "tablet"), ("18:00", "1", "tablet"))}
    b.line("changed", "PUT", "metformin", moved, line["id"])
    b.line("changed.again", "PUT", "metformin", moved, line["id"])
    b.line("changed.meanwhile", "PUT", "metformin", form, line["id"])
    b.page("page.changed", "metformin")
    b.lines("lines.changed", "metformin")
    b.list("list.changed")
    b.page("lisinopril", "lisinopril")   # another one, meanwhile
    b.lines("lisinopril.lines", "lisinopril")
    b.tap("tap.logged", morning)
    for what, body in (("on", {"on": True}), ("off", {"on": False}), ("paused", {"paused": True}), ("resumed", {"paused": False})):
        b.line(what, "PATCH", "metformin", body, line["id"])
        if what == "paused":
            b.page("page.paused", "metformin")
    b.line("added", "POST", "metformin", {**new, "times": times(("21:00", "2", "tablets")), "days": ["mo", "we"], "until": "2027-01-31"})
    b.page("page.added", "metformin")
    b.lines("lines.added", "metformin")
    b.line("removed", "DELETE", "metformin", rid=line["id"])
    b.line("removed.again", "DELETE", "metformin", rid=line["id"])
    b.lines("lines.removed", "metformin")
    b.page("page.removed", "metformin")
    # one that has none yet, as needed
    b.line("albuterol.gone", "DELETE", "albuterol", rid=b.lines("albuterol", "albuterol")["lines"][0]["id"])
    b.page("albuterol.page", "albuterol")
    b.lines("albuterol.none", "albuterol")


def commas():
    """Amounts that can be read two ways, or one: at the second time, at the only one, and as needed."""
    b = Book("comma", usual())
    line = b.lines("lines", "metformin")["lines"][0]
    form = {k: line[k] for k in ("times", "days", "from", "until", "asneeded", "usual", "on", "was")}
    for what, more in (("first", {"times": times(("08:00", "1,250", "mg"), ("18:00", "1", "tablet"))}), ("second", {"times": times(("08:00", "1", "tablet"), ("18:00", "1,250", "mg"))}),
                       ("point", {"times": times(("08:00", "2,5 ml", ""), ("18:00", "1", "tablet"))}), ("usual", {"asneeded": True, "usual": {"amount": "1,250", "unit": "mg"}}),
                       ("saved", {"times": times(("08:00", "0,250", "mg"), ("18:00", "2,5", "ml"))})):
        b.line(what, "PUT", "metformin", {**form, **more}, line["id"])


def no_start():
    """A line that a file gave a start in the year 1 and an end in 9999, which mean none."""
    b = Book("nostart", usual())
    rid = b.lines(None, "metformin")["lines"][0]["id"]
    with made.database() as db, dbm.transaction(db):
        s = phone.session(db)
        med_reminders.change(db, b.pid, rid, s, {**med_reminders.body(db, b.pid, rid), "from": "0001-01-01", "until": "9999-12-31"})
    b.page("page", "metformin")
    line = b.lines("lines", "metformin")["lines"][0]
    form = {k: line[k] for k in ("times", "days", "from", "until", "asneeded", "usual", "on", "was")}
    b.line("saved", "PUT", "metformin", {**form, "on": True}, rid)


def flown(name="flight", zone="Asia/Tokyo", there="2026-12-12T08:00", at="08:00"):
    """A dose taken in Tokyo in the morning, and New York again, where that was the evening before: the evening's is taken, and the
    morning's, still open, says so. The day after, it's one of yesterday's."""
    b = Book(name, usual())
    b.wall, b.zone = there, zone
    made.settle(zone)
    b.tap("there", next(r for r in b.list("list.there")["today"] if r["name"].startswith("Metformin") and r["at"] == at))
    made.settle()
    b.wall, b.zone = "2026-12-11T19:00", made.NY
    b.list()
    b.page("page", "metformin")
    b.lines("lines", "metformin")
    b.wall = "2026-12-12T09:00"
    b.list("list.next")
    b.page("page.next", "metformin")


def night_flight():
    """All of a day's doses given in New York, and the next morning in Berlin: the evening's is on the first one, as near to the evening before."""
    pid = made.profile("Ben")
    made.bring(pid, made.listed(made.med("Fictionamide 5 mg", "2026-01-01", "Three a day")))
    made.line(pid, "fictionamide", ["08:00", "14:00", "20:00"], [TABLET] * 3)
    b = Book("berlin", pid)
    for at in ("08:00", "14:00", "20:00"):
        b.wall = f"2026-12-10T{at}"
        b.tap(None, next(r for r in b.ask(None, "GET", "medications")["today"] if r["at"] == at))
    b.wall, b.zone = "2026-12-11T08:05", "Europe/Berlin"
    made.settle(b.zone)
    b.list()
    made.settle()


def flown_far():
    """The same from the zone with the longest name."""
    flown("far", "America/Argentina/ComodRivadavia", "2026-12-11T20:00", "18:00")


def said_at_length():
    """The longest a change usually says."""
    b = Book("told", usual())
    morning = next(r for r in b.list()["today"] if r["name"].startswith("Metformin"))
    b.page("page", "metformin")
    line = b.lines("lines", "metformin")["lines"][0]
    b.tap(None, morning)
    b.line("paused", "PATCH", "metformin", {"paused": True}, line["id"])
    now = b.lines("lines.paused", "metformin")["lines"][0]
    b.line("moved", "PUT", "metformin", {k: now[k] for k in ("days", "from", "until", "asneeded", "usual", "on", "was")} | {"times": times(("09:30", 1, "tablet"), ("19:30", 1, "tablet"))}, line["id"])
    b.line("resumed", "PATCH", "metformin", {"paused": False}, line["id"])
    b.list("list.after")


def rules():
    """A medication for each rule there is, as the engine's own tests have them."""
    b = Book("rules", made.once_made("made_up", made.made_up))
    all_ = b.list()
    for n, m in enumerate([*all_["now"], *all_["ended"]]):
        b.ask(f"page.{n}", "GET", f"medications/{m['key']}")
        b.ask(f"lines.{n}", "GET", f"medications/{m['key']}/schedule")


def long():
    pid = made.profile("Long")
    made.bring(pid, made.listed(
        made.med(LONG, "2024-03-04", "Take 2 tablets by mouth every morning and every evening with a full glass of water, not with milk", prescriber="Dr. Wilhelmina Featherstonehaugh-Cholmondeley"),
        made.rx(LONG, "2026-11-10", daysSupply="30", pharmacy="Featherstonehaugh Compounding Pharmacy and Home Delivery"),
        made.med("Longoldine " + LONG, "2020-01-01", end="2020-03-01")))
    key = next(m["key"] for m in served(pid) if m["name"] == LONG)
    made.line(pid, key, ["08:00", "08:00", "20:00"], [TWO, {"amount": 2.25, "unit": "level teaspoons after the evening meal"}, TWO])
    made.line(pid, key, dose=TWO, on=False)
    made.dose(pid, key, "2026-12-11T08:05", slot="08:00", amount=TWO)
    made.dose(pid, key, "2026-12-10T20:10", "late", slot="20:00", amount=TWO, note="After a long evening away from home, with some soup and bread")
    b = Book("long", pid)
    b.list()
    b.page("page", key)
    b.lines("lines", key)


def served(pid):
    with made.database() as db:
        return json.loads(made.records.served(db, pid))["medications"]


def many():
    pid = made.profile("Many")
    word = lambda n: chr(97 + n // 26) + chr(97 + n % 26)   # noqa: E731  (a number in a name is taken for its strength)
    rows = [made.med(f"Currentol{word(n)} 5 mg", "2026-01-01", "One a day") for n in range(130)]
    rows += [made.med(f"Pastine{word(n)} 5 mg", "2020-01-01", end="2020-03-01") for n in range(120)]
    rows += [made.rx("Currentolaa 5 mg", f"{2021 + n // 12}-{n % 12 + 1:02d}-03", daysSupply="30") for n in range(60)]
    rows += [made.med("Changeol 5 mg", f"{2016 + n // 12}-{n % 12 + 1:02d}-01", f"Take {n % 2 + 1} a day") for n in range(60)]
    made.bring(pid, made.listed(*rows))
    for n in range(60):
        made.dose(pid, "currentolaa", f"2026-{n // 28 + 9:02d}-{n % 28 + 1:02d}T08:00")
    b = Book("many", pid)
    got = b.list()
    b.list("list.now", f"?now={got['now_next']}")
    b.list("list.ended", f"?ended={got['ended_next']}")
    page = b.page("page", "currentolaa")
    b.lines("lines", "currentolaa")
    b.page("page.log", "currentolaa", f"?after={page['log']['next']}")
    b.page("page.fills", "currentolaa", f"?fills={page['fills']['next']}")
    other = b.page("changes", "changeol")
    b.lines("changes.lines", "changeol")
    b.page("changes.changes", "changeol", f"?changes={other['changes']['next']}")
    b.page("changes.listings", "changeol", f"?listings={other['listings']['next']}")


def idle():
    """Those whose schedule gives no dose today: no button, also with one logged from its page; what the records don't settle, and
    what's said where a watch's data can't be read."""
    pid = made.profile("Ben")
    here = {"src": "Maple Grove Clinic"}
    made.bring(pid, made.listed(made.med("Pausol 5 mg", "2026-01-01", "One"), made.med("Weeklol 5 mg", "2026-01-01", "One"), made.med("Anytol 5 mg", "2026-01-01", "One"),
                                made.med("Fictinsulin 100 units/mL", "2026-06-01", "10 units every morning", **here),
                                made.med("Fictinsulin 100 units/mL", "2026-06-01", "22 units at bedtime", **here)))
    b = Book("idle", pid)
    before = next(r for r in b.list("list.before")["any_time"] if r["name"].startswith("Weeklol"))
    made.line(pid, "pausol", ["08:00"], [TABLET], paused=True)
    made.line(pid, "weeklol", ["08:00"], [TABLET], ["mo"])
    now = b.list()
    b.tap("tap", before)
    b.tap("tap.again", next(r for r in now["any_time"] if r["name"].startswith("Weeklol")))
    b.page("page", "weeklol")
    unsure = "medications/" + next(m["key"] for m in now["now"] if m["name"].startswith("Fictinsulin"))
    b.ask("unsure", "GET", unsure)
    b.ask("unsure.schedule", "GET", f"{unsure}/schedule")
    dose = b.page(None, "weeklol")["log"]["dose"]
    out = b.ask("logged", "POST", "doses", {"dose": dose["id"], "state": "taken", "seen": dose["seen"]})
    b.list("list.logged")
    b.undo("undone", out["logged_id"])
    db = dbm.connect()
    (brought,), = db.execute("SELECT id FROM imports WHERE profile_id=?", (pid,)).fetchall()
    with dbm.transaction(db):
        watch_store.save_import(db, pid, {"metrics": [{"id": "steps", "name": "Steps", "unit": "steps", "pts": [["2026-12-10", 4000]]}]}, import_id=brought)
    db.close()
    for path in (watch_store.own_path(pid), watch_store.layer_path(pid, brought)):   # both that have it, cut short
        os.truncate(path, os.path.getsize(path) // 2)
    b.list("unheard.list")
    b.ask("unheard", "GET", unsure)


def shown_since():
    """What's on the screen while the same thing is changed elsewhere in the app, or the day ends."""
    b = Book("since", usual())
    row = next(r for r in b.list()["today"] if r["name"].startswith("Metformin"))
    log = b.page("page", "metformin")["log"]
    b.lines("lines", "metformin")

    def now(what):
        b.list(f"list.{what}")
        b.page(f"page.{what}", "metformin")

    # logged on Today with a time, and taken out of the medication's log
    did = b.tap("at", row, at="09:15")["logged_id"]
    now("at")
    b.undo("at.undone", did)
    now("at.undone")
    # logged and undone on Today, then logged from the medication's page, and that undone
    did = b.tap("row", row)["logged_id"]
    b.list("list.row")
    b.undo("row.undone", did)
    # morning refused, evening logged
    evening = next(r for r in b.ask(None, "GET", "medications")["today"] if r["at"] == "18:00")
    b.tap("row.future", row, at="23:00")
    did = b.tap("evening", evening, early=True)["logged_id"]
    b.list("list.evening")
    b.undo(None, did)
    form = {"dose": log["dose"]["id"], "state": "taken", "seen": log["dose"]["seen"]}
    did = b.ask("form", "POST", "doses", form)["logged_id"]
    now("form")
    b.tap("row.unseen", row)
    b.undo("form.undone", did)
    now("form.undone")
    # logged a minute before midnight, and looked for after it
    b.wall = "2026-12-11T23:59"
    did = b.ask("form.last", "POST", "doses", form)["logged_id"]
    b.wall = "2026-12-12T00:10"
    now("newday.logged")
    b.undo(None, did)
    # the form of the day before, sent after midnight, and then the new day's
    now("newday")
    b.ask("form.late", "POST", "doses", form)
    b.ask("form.late.at", "POST", "doses", {**form, "at": "00:05"})
    log = b.page(None, "metformin")["log"]
    b.ask("form.newday", "POST", "doses", {"dose": log["dose"]["id"], "state": "taken", "seen": log["dose"]["seen"], "at": "00:05"})


def six_at_eight():
    """Six for the morning, ticked one after the other."""
    pid, names = made.profile("Ben"), [f"Fictiomide{x} 5 mg" for x in "abcdef"]
    made.bring(pid, made.listed(*(made.med(n, "2026-01-01", "One a day") for n in names)))
    for m in served(pid):
        made.line(pid, m["key"], ["08:00"], [TABLET])
    b = Book("six", pid)
    rows, seen = b.list("list.0")["today"], []
    for n, row in enumerate(rows, 1):
        b.tap(f"done.{n}", row)
        b.list(f"list.{n}")
    b.undo("undone", b.ask(None, "GET", "medications")["today"][-1]["logged_id"])


def two_ahead():
    """Two for the evening, ticked at noon: each is asked about, and then sent as sure."""
    pid = usual()
    made.line(pid, "metformin", ["21:00"], [TABLET], on=False)
    b = Book("two", pid)
    first, last = [r for r in b.list()["today"] if r["at"] in ("18:00", "21:00")]
    b.tap("early", first)
    b.tap("late", last)
    did = b.tap("taken", first, early=True)["logged_id"]
    b.list("list.taken")
    b.tap("both", {**last, "seen": [*last["seen"], did]}, early=True)
    b.list("list.both")


def stopping():
    """One of their own, that stops, with a time that has no amount."""
    b = Book("stops", made.profile("Ben"))
    fields = {"name": "Metformin 500 mg", "strength": "", "dose": "1 tablet twice a day", "route": "", "prescriber": "", "note": "", "reason": "", "start": "2026-12-01", "stop": ""}
    own = f"/api/profiles/{b.pid}/medications/own"
    number = made.inside("POST", own, fields).json()["id"]
    key = served(b.pid)[0]["key"]
    made.line(b.pid, key, ["09:00", "20:00"], [TABLET, {"amount": None, "unit": ""}])
    r = made.inside("PUT", f"{own}/{number}", {**fields, "stop": "2026-12-20", "was": b.page(None, key)["own"]["was"]})
    if r.status_code != 200:
        raise ValueError(r.json())
    b.list()
    b.page("page", key)
    b.lines("lines", key)
    r = made.inside("PUT", f"{own}/{number}", {**fields, "stop": "2026-12-11", "was": b.page(None, key)["own"]["was"]})   # today
    if r.status_code != 200:
        raise ValueError(r.json())
    b.lines("lines.today", key)


def taking():
    """Two that a file brought, which are stopped and started again: one with a schedule that reminds, one with none."""
    b = Book("taking", usual())
    b.list()
    was = b.page("page", "metformin")["taking"]
    b.lines("lines", "metformin")
    b.page("bare", "omeprazole")
    form = {"can": "stop", "day": "2026-12-11", "why": "", "was": was["was"]}

    def sent(what, more, key="metformin"):
        return b.ask(what, "POST", f"medications/{phone_meds.ref(key)}/taking", {**form, **more})
    sent("early", {"day": "2020-01-01"})
    sent("why", {"why": "x" * 501})
    sent("since", {"was": "another"})
    sent("today", {"why": "Upset stomach"})
    b.page("page.today", "metformin")
    b.undo_taking("today.undone")
    form["was"] = b.page(None, "metformin")["taking"]["was"]
    sent("stopped", {"day": "2026-12-10", "why": "Upset stomach"})
    b.list("list.stopped")
    again = b.page("page.stopped", "metformin")["taking"]
    b.lines("lines.stopped", "metformin")
    sent("again.early", {"can": "again", "day": "2026-12-01", "why": None, "was": again["was"]})
    sent("again", {"can": "again", "day": "2026-12-11", "why": None, "was": again["was"]})
    b.page("page.again", "metformin")
    b.lines("lines.again", "metformin")
    b.list("list.again")


def ran_out():
    """A supply that ran out by the count, twenty days ago."""
    pid = made.profile("Ben")
    made.bring(pid, made.listed(made.med("Fictionamide 10 mg tablet", "2026-01-01"), made.rx("Fictionamide 10 mg tablet", "2026-11-05", daysSupply="30")))
    b = Book("ranout", pid)
    b.wall = "2026-12-25T12:00"
    b.list()
    b.page("page", "fictionamide")
    b.lines("lines", "fictionamide")


def small():
    """Amounts with six decimals, which are kept as they're typed, and with seven."""
    pid = made.profile("Ben")
    made.bring(pid, made.listed(made.med("Fictionamide", "2026-01-01", "0.000025 mg a day")))
    b = Book("small", pid)
    new = b.lines("lines", "fictionamide")["new"]
    b.line("refused", "POST", "fictionamide", {**new, "times": times(("08:00", "0.0000025", "mg"))})
    b.line("saved", "POST", "fictionamide", {**new, "times": times(("08:00", "0.000025", "mg"))})
    b.lines("lines.saved", "fictionamide")
    b.tap("taken", b.list()["today"][0])
    b.list("list.taken")


def empty():
    b = Book("none", made.profile("New"))
    b.list()
    pid = made.profile("Before")
    made.bring(pid, made.listed(made.med("Amoxicillin 500 mg", "2022-01-10", end="2022-01-20")))
    Book("onlyended", pid).list()


def main():
    made.setUpModule()
    try:
        made.settle()
        for book in (tapped, scheduled, commas, no_start, flown, night_flight, flown_far, said_at_length, rules, long, many, empty, idle, shown_since, six_at_eight, two_ahead, stopping, taking, ran_out, small):
            book()
        with open(os.path.join(HERE, "testdata", "medications.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


def backup():
    """One profile, Ben, with one medication and no schedule."""
    made.setUpModule()
    try:
        pid = made.profile("Ben")
        made.bring(pid, made.listed(made.med("Fictionamide 10 mg", "2024-03-04", "Take 1 tablet twice a day")))
        name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
        with open(os.path.join(os.environ.get("TMPDIR") or "/tmp", phone_backup._folder(), name), "rb") as f:
            file = f.read()
        print(f"{len(file)} bytes")
        with open(os.path.join(HERE, "integration_test", "medications_backup.dart"), "w", encoding="ascii") as f:
            f.write("/// Made by scripts/make_med_answers.py: a backup the engine made of a made-up Ben, who takes Fictionamide, with no\n"
                    "/// schedule yet. It has no password.\nlibrary;\n\nconst medicationsBackup =\n")
            f.write("\n".join(f"    '{part}'" for part in textwrap.wrap(base64.b64encode(file).decode(), 112)) + ";\n")
    finally:
        made.tearDownModule()


backup() if "--backup" in sys.argv else main()
