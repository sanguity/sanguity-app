"""Files to add on the simulated phones (integration_test/add_test.dart), and what this computer makes of each: the engine's own
made-up samples, from its tests at the commit in engine.txt, and ten years of made-up records. After scripts/fetch_engine.sh:
    uv run --no-project --python 3.14 --with-requirements python/requirements.txt python scripts/samples.py
Leaves them in build/samples/, with expected.json: each file's review, as the app's own host gives it here."""
import json, os, re, shutil, subprocess, sys, tempfile, time, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "python"), os.path.join(ROOT, "python", "tests")]
from phone import Phone   # noqa: E402

OUT = os.path.join(ROOT, "build", "samples")
FIXTURES = "tests/fixtures/importers"
ZONE = "America/St_Johns"   # the phones are taken there too: a review's days are the phone's
STAMP = (2026, 1, 1, 0, 0, 0)
SECONDS = 1200


def fetched(to):
    """The engine's repository, at the commit in engine.txt."""
    with open(os.path.join(ROOT, "engine.txt"), encoding="ascii") as f:
        commit = f.read().strip()
    if not re.fullmatch("[0-9a-f]{40}", commit):
        sys.exit("engine.txt must hold one full commit (40 characters)")
    url = os.environ.get("ENGINE_REPO", "https://github.com/sanguity/sanguity.git")
    for args in (["init", "-q"], ["fetch", "-q", "--depth", "1", url, commit], ["checkout", "-q", "FETCH_HEAD"]):
        subprocess.run(["git", "-C", to, *args], check=True, stdin=subprocess.DEVNULL)


def zipped(name, folder, more=None):
    """The files of a folder as a zip, the same each time; more: {path in it: text}."""
    with zipfile.ZipFile(os.path.join(OUT, name), "w", zipfile.ZIP_DEFLATED) as z:
        for rel, text in (more or {}).items():
            z.writestr(zipfile.ZipInfo(rel, STAMP), text)
        for top, folders, files in os.walk(folder):
            folders.sort()
            for f in sorted(files):
                path = os.path.join(top, f)
                with open(path, "rb") as raw:
                    z.writestr(zipfile.ZipInfo(os.path.relpath(path, folder), STAMP), raw.read(), zipfile.ZIP_DEFLATED)


def make(repository, work):
    at = os.path.join(repository, FIXTURES)
    zipped("MyChart.zip", os.path.join(at, "epic-mychart", "willowbrook-export"))
    zipped("Apple Health.zip", os.path.join(at, "apple-health", "ecg"))
    zipped("Health summary.zip", os.path.join(at, "ccda", "maple-grove-ccd"))   # the one with medications
    shutil.copy(os.path.join(at, "pdf-labs", "quest", "quest-report.pdf"), os.path.join(OUT, "Quest.pdf"))
    ten = os.path.join(work, "ten")
    subprocess.run([sys.executable, "-I", os.path.join(repository, "demo", "generate.py"), ten, "--end", "2026-11-15", "--big"],
                   check=True, stdout=subprocess.DEVNULL)
    zipped("Ten years.zip", ten, {"README.txt": "Sanguity export: ten years of made-up records\n"})


def reviewed():
    """{file: its review}, each in a profile of its own."""
    out = {}
    with tempfile.TemporaryDirectory() as home:
        phone = Phone(home, zone=ZONE)
        try:
            assert phone.hear()[1]["event"] == "loaded"
            assert phone.open(os.urandom(32))[0] == 200
            for name in sorted(os.listdir(OUT)):
                with open(os.path.join(OUT, name), "rb") as f:
                    raw = f.read()
                pid, began = phone.ask("POST", "/api/profiles", {"name": "Ada Test"})[1]["id"], time.monotonic()
                out[name] = phone.settled(phone.add(pid, {name: raw}), SECONDS)
                print(f"{name}: {len(raw) / 1e6:.1f} MB, {out[name]['state']} after {time.monotonic() - began:.1f} s: {out[name]['headline']}")
        finally:
            phone.process.kill()
            phone.end()
    return out


if __name__ == "__main__":
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    if not os.path.exists(os.path.join(ROOT, "python", "engine", "server", "reader.py")):   # one from before it had a reader
        with open(os.path.join(OUT, "expected.json"), "w", encoding="utf-8") as f:
            f.write("{}")
        print("The engine reads no files on a phone yet, so there are none to add")
        sys.exit()
    with tempfile.TemporaryDirectory() as work:
        repository = os.path.join(work, "engine")
        os.mkdir(repository)
        fetched(repository)
        make(repository, work)
    expected = reviewed()
    if bad := [name for name, said in expected.items() if said["state"] != "review"]:
        sys.exit(f"Not read here: {', '.join(bad)}")
    with open(os.path.join(OUT, "expected.json"), "w", encoding="utf-8") as f:
        json.dump(expected, f)
