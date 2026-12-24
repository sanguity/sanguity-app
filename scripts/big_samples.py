"""Big files to add on a simulated phone (integration_test/measure_test.dart), all made up, for the run by hand that measures how
long a phone takes over them and how much memory. Never kept: they're made anew each time. After scripts/fetch_engine.sh:
    uv run --no-project --python 3.14 --with-requirements python/requirements.txt python scripts/big_samples.py [name...]
Leaves them in build/big/: those whose names begin with one of the words given, or all but Apple's of 2 GB, which is beyond
what the app takes."""
import datetime, json, os, sys, tempfile, zipfile

import samples   # beside this one: the engine's own made-up exports

OUT = os.path.join(samples.ROOT, "build", "big")
MB = 1 << 20
HEAD = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE HealthData [
<!ELEMENT HealthData (ExportDate,Me,(Record|Correlation|Workout|ActivitySummary)*)>
<!ATTLIST HealthData locale CDATA #REQUIRED>
]>
<HealthData locale="en_US">
 <ExportDate value="2026-11-01 09:00:00 -0400"/>
 <Me HKCharacteristicTypeIdentifierDateOfBirth="" HKCharacteristicTypeIdentifierBiologicalSex="HKBiologicalSexNotSet"/>
"""
WATCH = ('sourceName="Fictional Watch" sourceVersion="11.0" device="&lt;&lt;HKDevice: 0x0&gt;, name:Fictional Watch, '
         'manufacturer:Example, model:Watch, hardware:Watch1,1, software:11.0&gt;"')
KINDS = [("HeartRate", "count/min", lambda i: 55 + i * 7 % 60), ("StepCount", "count", lambda i: 10 + i * 13 % 90),
         ("ActiveEnergyBurned", "Cal", lambda i: round(0.2 + i * 3 % 17 / 10, 2)),
         ("DistanceWalkingRunning", "km", lambda i: round(0.01 + i * 11 % 50 / 1000, 3)),
         ("OxygenSaturation", "%", lambda i: round(0.93 + i * 5 % 7 / 100, 2))]


def apple(name, size):
    """An export of about `size` bytes once it's unpacked: a watch's readings, a minute apart, back from the export's day."""
    first = datetime.datetime(2026, 10, 31, 23, 0) - datetime.timedelta(minutes=size // 480)
    written, i = 0, 0
    with zipfile.ZipFile(os.path.join(OUT, name), "w", zipfile.ZIP_DEFLATED, compresslevel=1) as z:
        with z.open("apple_health_export/export.xml", "w", force_zip64=True) as out:
            out.write(HEAD.encode())
            while written < size:
                lines = []
                for _ in range(5000):
                    kind, unit, value = KINDS[i % len(KINDS)]
                    at = (first + datetime.timedelta(minutes=i)).strftime("%Y-%m-%d %H:%M:%S -0400")
                    lines.append(f' <Record type="HKQuantityTypeIdentifier{kind}" {WATCH} unit="{unit}" creationDate="{at}" '
                                 f'startDate="{at}" endDate="{at}" value="{value(i)}"/>\n')
                    i += 1
                written += out.write("".join(lines).encode())
            out.write(b"</HealthData>\n")


def mychart(repository):
    """The engine's made-up export, with documents until it has 500 files."""
    at = os.path.join(repository, samples.FIXTURES, "epic-mychart", "willowbrook-export")
    there = sum(len(files) for _, _, files in os.walk(at))
    first, more = datetime.date(2024, 1, 1), {}
    for n in range(500 - there):
        day = (first + datetime.timedelta(n)).isoformat()
        more[f"documents/visit{n + 100}/{day}_After_Visit_Summary_{n + 100}.html"] = (
            f"<html><body><h1>Visit {n}</h1>" + f"<p>What was talked about on {day}, about nobody.</p>" * 200 + "</body></html>")
    samples.zipped("MyChart 500 files.zip", at, more, OUT)


def fhir(name, size, wordy):
    """A bundle of about `size` bytes: a blood test's results, day after day. wordy: with what a portal writes around each, some 2 kB
    of it; without, as many results as so many bytes can hold."""
    tests = [("718-7", "Hemoglobin", "g/dL", 12, 16), ("2345-7", "Glucose", "mg/dL", 70, 99), ("2160-0", "Creatinine", "mg/dL", 0.6, 1.2),
             ("2951-2", "Sodium", "mmol/L", 135, 145), ("2823-3", "Potassium", "mmol/L", 3.5, 5.1)]
    entries, written, n = [], 0, 0
    first = datetime.date(1990, 1, 1)
    while written < size:
        code, test, unit, low, high = tests[n % len(tests)]
        day = (first + datetime.timedelta(n // len(tests) % 13000)).isoformat()
        around = {"meta": {"versionId": "1", "lastUpdated": f"{day}T12:00:00Z", "profile": [f"http://example.org/fhir/{k}" for k in ("result", "lab")]},
                  "identifier": [{"use": "official", "system": f"urn:oid:1.2.3.{k}", "value": f"{n}-{k}"} for k in range(4)],
                  "subject": {"reference": "Patient/nobody", "display": "Nobody"}, "encounter": {"reference": f"Encounter/{n}", "display": "Laboratory"},
                  "performer": [{"reference": "Organization/example", "display": "Example Laboratory"}],
                  "note": [{"text": "A made-up result, written by a machine for a test about nobody. " * 12}]} if wordy else {}
        entry = json.dumps({"fullUrl": f"urn:example:{n}", "resource": {**around,
            "resourceType": "Observation", "id": f"made-up-{n}", "status": "final",
            "category": [{"coding": [{"system": "http://terminology.hl7.org/CodeSystem/observation-category", "code": "laboratory"}]}],
            "code": {"coding": [{"system": "http://loinc.org", "code": code, "display": test}], "text": test},
            "effectiveDateTime": f"{day}T{8 + n // 65000:02d}:30:00-04:00", "valueQuantity": {"value": round(low + n % 97 / 97 * (high - low), 2), "unit": unit},
            "referenceRange": [{"low": {"value": low, "unit": unit}, "high": {"value": high, "unit": unit}}]}})
        entries.append(entry)
        written += len(entry) + 1
        n += 1
    with open(os.path.join(OUT, name), "w", encoding="utf-8") as f:
        f.write('{"resourceType": "Bundle", "type": "collection", "entry": [' + ",".join(entries) + "]}")


def pdf(repository):
    """40 pages: the engine's made-up report of two, twenty times."""
    from pypdf import PdfWriter
    writer = PdfWriter()
    for _ in range(20):
        writer.append(os.path.join(repository, samples.FIXTURES, "pdf-labs", "quest", "quest-report.pdf"))
    writer.write(os.path.join(OUT, "PDF 40 pages.pdf"))


def scan():
    """30 pages as the phone's scanner leaves them, no two of them the same."""
    with open(os.path.join(samples.ROOT, "testdata", "page.jpg"), "rb") as f:
        page = f.read()
    os.makedirs(os.path.join(OUT, "Scan 30 pages"))
    table = page.index(b"\xff\xdb") + 4 + 64   # its first table of steps, whose last is the finest
    for n in range(30):   # each a little different: the same page twice is refused, whatever is noted beside it
        with open(os.path.join(OUT, "Scan 30 pages", str(n)), "wb") as f:
            f.write(page[:table] + bytes([1 + (page[table] + n) % 255]) + page[table + 1:])


def main(wanted):
    import shutil
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    with tempfile.TemporaryDirectory() as repository:
        samples.fetched(repository)
        for name, make in {"Apple 100 MB.zip": lambda: apple("Apple 100 MB.zip", 100 * MB),
                           "Apple 480 MB.zip": lambda: apple("Apple 480 MB.zip", 480 * MB),
                           "Apple 1000 MB.zip": lambda: apple("Apple 1000 MB.zip", 1000 * MB),
                           "Apple 2 GB.zip": lambda: apple("Apple 2 GB.zip", 2000 * MB), "MyChart 500 files.zip": lambda: mychart(repository),
                           "FHIR 30 MB.json": lambda: fhir("FHIR 30 MB.json", 30 * MB, True),
                           "FHIR 30 MB, dense.json": lambda: fhir("FHIR 30 MB, dense.json", 30 * MB, False), "PDF 40 pages.pdf": lambda: pdf(repository), "Scan 30 pages": scan}.items():
            if any(name.startswith(w) for w in wanted) if wanted else name != "Apple 2 GB.zip":
                make()
                path = os.path.join(OUT, name)
                print(f"{name}: {os.path.getsize(path) / 1e6:.1f} MB" if os.path.isfile(path) else name)


if __name__ == "__main__":
    main(sys.argv[1:])
