#!/usr/bin/env python3
"""Makes testdata/documents.json, the engine's own answers about documents that the widget tests go by, and
integration_test/documents_backup.dart, a backup the engine made that the test on simulated phones brings back. Nothing in
either is written by hand: the made-up documents are the engine's tests' own or go in the same way, and what's kept is what
the engine answered. A page itself isn't kept: the tests make a PNG of their own. Fictional data only.

  python3 -I scripts/make_document_answers.py <a git repository that has sanguity/sanguity's commit in engine.txt>

with a Python that has the packages in python/requirements.txt and httpx. The documents get other ids each time, and the
backup other keys, so that is only made with --backup.
"""
import atexit, base64, io, json, os, shutil, subprocess, sys, tarfile, tempfile, textwrap, urllib.parse
from unittest import mock

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(HERE, "engine.txt"), encoding="ascii") as f:
    files = subprocess.run(["git", "-C", sys.argv[1], "archive", f.read().strip()], capture_output=True, check=True).stdout
ENGINE = tempfile.mkdtemp()
atexit.register(shutil.rmtree, ENGINE, True)
tarfile.open(fileobj=io.BytesIO(files)).extractall(ENGINE, filter="data")
sys.path.insert(0, os.path.join(ENGINE, "tests"))

import test_phone_documents as made   # noqa: E402  (first: it sets phone mode's environment)
from server import db as dbm, doccat, phone_backup, records, sandbox   # noqa: E402

file_of, ev, pd = made.file_of, made.ev, made.pd
LONG = "Follow-up consultation with the Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger multidisciplinary clinic"
kept = {}


class Book:
    """One profile; each answer kept is named "book.what"."""
    def __init__(self, name, pid):
        self.name, self.pid = name, pid

    def ask(self, what, path, method="GET"):
        r = made.inside(method, f"/api/profiles/{self.pid}/phone/{path}", *([{}] if method == "POST" else []))
        answer = r.json()
        if f"{self.name}.{what}" in kept:
            raise ValueError(what)
        kept[f"{self.name}.{what}"] = {"asked": f"{method} {urllib.parse.unquote_plus(path)}", "status": r.status_code, "answer": answer}
        return answer

    def list(self, what="list", **query):
        return self.ask(what, "documents" + (f"?{urllib.parse.urlencode(query)}" if query else ""))

    def id(self, title):
        return made.id_of(self.pid, title)

    def one(self, title, what=None):
        return self.ask(what or title, f"documents/{self.id(title)}")


def catalogued(pid, title, **said):
    with dbm.transaction(made.tl.DB):
        key = records.document_key(made.tl.DB, pid, made.id_of(pid, title))
        doccat.change(made.tl.DB, pid, key, lambda was: {**was, **said}, made.tl.UID)


def usual():
    """The engine's tests' own made-up documents: each way one is shown, what a search and a kind find, and each refusal."""
    b = Book("clinic", made.made_up())
    titles = [row["title"] for row in b.list()["rows"]]
    for kind in b.list("list.letter", kind="letter")["counts"]:
        if kind["kind"] != "letter":
            b.list(f"list.{kind['kind']}", kind=kind["kind"])
    b.list("found.form", q="form")
    b.list("found.form.letter", q="form", kind="letter")
    b.list("found.nothing", q="gravel")
    with made.drawing(lambda file, n, width: made.png(width)):
        for title in titles:
            b.one(title)
        letter, scan = f"documents/{b.id('Letter from Dr. Ana Pérez')}", f"documents/{b.id('Consent form')}"
        b.ask("no.page", f"{scan}/pages/9")
        for what, error in (("reading", sandbox.Busy("A file is being read. Try again when it's done.")), ("late", sandbox.Late("late"))):
            with mock.patch.object(sandbox, "run", side_effect=error):   # only that the reader is busy, or too slow
                b.ask(f"page.{what}", f"{letter}/pages/1")
                if what == "reading":
                    b.ask("count.busy", f"{letter}/pages")
        b.ask("count", f"{letter}/pages")
        b.one("Letter from Dr. Ana Pérez", "counted")
        b.ask("copy", f"{scan}/copy", "POST")
        b.ask("copy.done", f"{scan}/copy/done", "POST")
    with made.drawing(lambda *_: b"no picture"):
        b.ask("page.refused", f"{letter}/pages/3")
        with mock.patch.object(sandbox, "run", return_value="encrypted"):   # what a reader says of one with a password
            b.ask("count.password", f"{letter}/pages")
    b.ask("count.none", f"{letter}/pages")   # with no reader
    with open(made.path_of(b.id("Document")), "r+b") as f:
        f.seek(-3, os.SEEK_END)
        f.write(b"xyz")
    b.one("Document", "damaged")
    b.ask("copy.damaged", f"documents/{b.id('Document')}/copy", "POST")
    b.ask("gone", "documents/nosuchdocument")


def many():
    """Three pages of rows, and one with 400 pages."""
    pid = made.tl.profile("Many")
    made.bring(pid, {f"{n}.txt": b"x" for n in range(230)},
               *(file_of(n + 1, f"{2026 - n // 60}-{12 - n // 5 % 12:02d}-{28 - n % 5 * 5:02d}", f"Note {n}", f"{n}.txt") for n in range(230)))
    b = Book("many", pid)
    got, n = b.list(), 1
    while got["next"]:
        n += 1
        got = b.list(f"list.{n}", after=got["next"])


def ben(pages=400, page="<p>Hello</p>"):
    """In the spirit of the design's pictures, with one of so many pages."""
    pid = made.tl.profile("Ben")
    made.TMP = os.path.join(os.environ["SANGUITY_DATA"], "profiles", str(pid), "imported", "1")   # a backup takes no file from elsewhere
    os.makedirs(made.TMP)
    notes = "Quorvane clinic, visit notes\n\nIron tablets each morning, with water.\nAnother blood test in spring.\n\nBring this page to the next visit.\n"
    made.bring(pid, {"notes.txt": notes.encode(), "scan.png": made.png(600, 850), "book.pdf": made.pdf(pages), "letter.pdf": made.pdf(2), "page.html": page.encode()},
               file_of(1, "2026-12-09T10:00:00", "Quorvane visit notes", "notes.txt", "visit"),
               file_of(2, "2026-12-02", "After-visit letter", "letter.pdf", "letter"),
               file_of(3, "2026-10-21", "Chest X-ray report", "scan.png", "imaging"),
               file_of(4, "2026-10-14", "Hospital record, all of it", "book.pdf", "stay"),
               file_of(5, "2026-04-01", "Clinic's web page", "page.html"), ev(6, "visit", "2026-01-01", "With no file"))
    catalogued(pid, "After-visit letter", kind="letter", **{"from": "Riverbend Clinic", "note": "Ask about the iron tablets", "filed": True})
    return pid


def pictured():
    b = Book("ben", ben())
    b.list()
    b.list("found", q="quorvane")
    with made.drawing(lambda file, n, width: made.png(width)):
        for title in ("After-visit letter", "Chest X-ray report", "Hospital record, all of it"):
            b.ask(f"count.{title}", f"documents/{b.id(title)}/pages")
        for row in kept["ben.list"]["answer"]["rows"]:
            b.one(row["title"])
        event = kept["ben.Quorvane visit notes"]["answer"]["records"][0]["event"]
        b.ask("record", f"records/{event}")
        b.ask("copy", f"documents/{b.id('Quorvane visit notes')}/copy", "POST")
        b.ask("copy.letter", f"documents/{b.id('After-visit letter')}/copy", "POST")
        b.ask("copy.done", f"documents/{b.id('After-visit letter')}/copy/done", "POST")
    pd.clear()


def long():
    """Long names and notes, and a text of more than an answer holds."""
    pid = made.tl.profile("Long")
    text = "\n".join(f"{n}. We talked about the results and what comes next. The plan stays as it is, with the same tablets each morning." for n in range(1, 3000))
    made.bring(pid, {"long.txt": text.encode(), "scan.pdf": made.pdf()}, file_of(1, "2026-12-03", LONG, "long.txt", "letter"),
               file_of(2, "2026-12-02", " ".join([LONG] * 3), "scan.pdf", "visit"), file_of(3, "2026-12-01", LONG + " again", "long.txt#2", "visit"))
    catalogued(pid, LONG, kind="letter", **{"from": "Riverbend Community Hospital and Clinics, Department of Gastroenterology", "note": f"{LONG}. " * 4, "filed": False})
    b = Book("long", pid)
    for n, row in enumerate(b.list()["rows"]):
        b.ask(f"one.{n}", f"documents/{row['id']}")


def few():
    Book("none", made.tl.profile("New")).list()
    pid = made.tl.profile("Ada")
    made.bring(pid, {"a.txt": b"Ada's own words"}, file_of(1, "2026-12-08", "Ada's own letter", "a.txt", "letter"))
    b = Book("ada", pid)
    b.list()
    b.one("Ada's own letter")


def main():
    made.setUpModule()
    try:
        for book in (usual, many, pictured, long, few):
            book()
        with open(os.path.join(HERE, "testdata", "documents.json"), "w", encoding="utf-8") as f:
            f.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in kept.items()) + "\n}\n")
        print(f"{len(kept)} answers")
    finally:
        made.tearDownModule()


def backup():
    """One profile, Ben, as in the pictures. His note has signs that the app's own letters lack, so that a picture of a phone shows
    what it has for them."""
    made.setUpModule()
    try:
        ben(3, "<p>Hello</p><p>Signs: \u2265 \u2264 \u03bc \u2192</p>")
        name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
        with open(os.path.join(tempfile.gettempdir(), phone_backup._folder(), name), "rb") as f:
            file = f.read()
        print(f"{len(file)} bytes")
        with open(os.path.join(HERE, "integration_test", "documents_backup.dart"), "w", encoding="ascii") as f:
            f.write("/// Made by scripts/make_document_answers.py: a backup the engine made of a made-up Ben's documents. It has no password.\n"
                    "library;\n\nconst documentsBackup =\n")
            f.write("\n".join(f"    '{part}'" for part in textwrap.wrap(base64.b64encode(file).decode(), 112)) + ";\n")
    finally:
        made.tearDownModule()


backup() if "--backup" in sys.argv else main()
