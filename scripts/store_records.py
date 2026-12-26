"""The made-up records the stores' pictures are taken of (scripts/store_pictures.sh), an ordinary person's. They name no clinic
and no doctor, as any name could be a real one's. Every day in them is counted back from the day they're for, so that the
latest results are always some days old, whenever this runs. Only Python's own library:
    python3 scripts/store_records.py 2026-12-26
Leaves in build/store/ first.zip, and second.zip, which is only looked at before it would be added."""
import datetime, io, json, os, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "build", "store")
PERSON = "Maya"
KINDS = "https://github.com/sanguity/sanguity/blob/main/docs/fhir-export.md#record-kinds"
FAMILY, EYES, TEETH, MOVES, LAB = "Family practice", "Eye clinic", "Dental office", "Physical therapy", "Clinic laboratory"
# name, LOINC, unit, its range, and the results at each of BLOOD's days
BLOOD = [667, 471, 289, 184, 93, 11]
LABS = [
    ("Ferritin", "2276-4", "ng/mL", 15, 150, [31, 22, 9, 24, 41, 58]),
    ("Hemoglobin", "718-7", "g/dL", 12, 15.5, [12.9, 12.4, 11.3, 12.2, 12.8, 13.4]),
    ("Hematocrit", "4544-3", "%", 36, 46, [38.8, 37.5, 34.6, 37.1, 38.4, 40.2]),
    ("LDL cholesterol", "13457-7", "mg/dL", 0, 130, [151, 147, 144, None, 141, 138]),
    ("HDL cholesterol", "2085-9", "mg/dL", 50, 90, [56, 58, 57, None, 61, 63]),
    ("Triglycerides", "2571-8", "mg/dL", 0, 150, [118, 109, 121, None, 98, 94]),
    ("Glucose", "2345-7", "mg/dL", 70, 99, [92, 95, 90, None, 93, 91]),
    ("Creatinine", "2160-0", "mg/dL", 0.5, 1.1, [0.82, 0.8, 0.84, None, 0.81, 0.79]),
    ("Potassium", "2823-3", "mmol/L", 3.5, 5.1, [4.2, 4.4, 4.1, None, 4.3, 4.2]),
    ("TSH", "3016-3", "mIU/L", 0.4, 4.5, [2.1, None, 2.4, None, None, 1.9]),
    ("Vitamin D", "1989-3", "ng/mL", 30, 100, [24, None, 27, None, 33, 36]),
]
PRESSURE = [(289, 136, 86), (184, 128, 82), (93, 124, 79)]   # none by the newest labs: the Overview would count it with them
MEDICATIONS = [("Lisinopril 10 mg", "Take 1 tablet daily", 280), ("Ferrous sulfate 325 mg", "Take 1 tablet daily", 283),
               ("Vitamin D3 1,000 IU", "Take 1 capsule daily", 660), ("Cetirizine 10 mg", "Take 1 tablet when needed", 240)]
VISITS = [(667, "09:20", "Annual checkup", FAMILY), (471, "10:40", "Follow-up visit", FAMILY), (430, "15:00", "Dental cleaning", TEETH),
          (289, "09:10", "Annual checkup", FAMILY), (184, "08:50", "Follow-up visit", FAMILY), (120, "14:30", "Physical therapy, right knee", MOVES),
          (62, "15:20", "Dental cleaning", TEETH), (11, "09:30", "Annual checkup", FAMILY)]
SHOTS = [(410, "140", "Flu vaccine"), (285, "115", "Tdap vaccine"), (74, "140", "Flu vaccine")]
CONDITIONS = [("High blood pressure", 280), ("Iron deficiency", 283), ("Seasonal allergies", 660)]
# days back, title, the clinic, what kind of record it is (the engine's word for it, or LOINC's number for one it has none for), and its words
PAPERS = [
    (11, "Annual checkup: visit summary", FAMILY, "visit", [
        "Reason for the visit", "Annual checkup, and a look at iron and blood pressure.", "",
        "What we talked about", "Your iron stores have recovered: ferritin is now 58 ng/mL.",
        "Hemoglobin is back in its range at 13.4 g/dL.", "Blood pressure was 118/76.",
        "LDL cholesterol is still a little high, at 138 mg/dL.", "",
        "What to do next", "Keep taking lisinopril once a day.", "Keep taking iron until the next visit.",
        "Have your blood drawn again before that visit, in about three months."]),
    (92, "Letter about your results", FAMILY, "letter", [
        "Your latest results are in.", "", "Hemoglobin and ferritin are both going up.",
        "Please go on with the iron, one tablet a day.", "We'll look at them again at your annual checkup."]),
    (120, "Exercises for the right knee", MOVES, "visit", [
        "Do these once a day, on five days of the week.", "", "1. Straight leg raise, 3 times 10.",
        "2. Step up on a low step, 3 times 10.", "3. Calf stretch, 30 seconds for each side.", "",
        "Stop if it hurts, and call us."]),
    (127, "Referral to physical therapy", FAMILY, "57133-1", [
        "For pain in the right knee since the spring.", "", "Please start with exercises to strengthen the leg,",
        "about six visits."]),
    (184, "Follow-up: visit summary", FAMILY, "visit", [
        "Iron and blood pressure", "Both are getting better.", "", "What to do next", "Go on with both tablets.",
        "Have your blood drawn again in three months."]),
    (283, "Right knee X-ray report", "Imaging center", "imaging", [
        "X-ray of the right knee, two views.", "", "Findings", "The bones are intact, and the joint spaces are kept.",
        "No fluid in the joint.", "", "Impression", "A normal right knee."]),
    (365, "Glasses prescription", EYES, "57833-6", [
        "Right eye   -1.25", "Left eye    -1.50", "", "Good for two years from the day of the exam."]),
]


def paper(title, clinic, day, lines):
    """One page as a PDF, in Helvetica, which every reader has."""
    said, y = [], 700
    def put(font, size, text, at):
        text = text.replace("\\", r"\\").replace("(", r"\(").replace(")", r"\)")
        said.append(f"BT /{font} {size} Tf 72 {at} Td ({text}) Tj ET")
    put("F1", 11, clinic, 740)
    put("F1", 11, f"{day:%B} {day.day}, {day.year}   ·   Patient: {PERSON}", 722)
    said.append("0.75 G 72 710 m 540 710 l S")
    put("F2", 20, title, y - 28)
    y -= 66
    for n, line in enumerate(lines):
        head = n + 1 < len(lines) and len(line) < 24 and line[-1:].isalpha() and lines[n + 1] and (not n or not lines[n - 1])
        put("F2" if head else "F1", 13, line, y)
        y -= 22
    page = "\n".join(said).encode("cp1252")
    parts = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
             b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>",
             b"<< /Length %d >>\nstream\n%s\nendstream" % (len(page), page),
             *(b"<< /Type /Font /Subtype /Type1 /BaseFont /%s /Encoding /WinAnsiEncoding >>" % f for f in (b"Helvetica", b"Helvetica-Bold"))]
    out, starts = bytearray(b"%PDF-1.4\n"), []
    for n, part in enumerate(parts, 1):
        starts.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (n, part)
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(parts) + 1) + b"".join(b"%010d 00000 n \n" % s for s in starts)
    return bytes(out + b"trailer << /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(parts) + 1, xref))


class Records:
    """What a clinic hands over: a FHIR Bundle, and its papers beside it."""

    def __init__(self, day):
        self.day, self.all, self.files = day, [], {}
        self.put("Patient", {"name": [{"given": [PERSON]}]})

    def put(self, kind, it):
        self.all.append({"resourceType": kind, "id": f"{kind.lower()}-{len(self.all)}", **it})

    def at(self, back, time="08:05"):
        return f"{self.day - datetime.timedelta(back)}T{time}:00"

    def lab(self, back, name, code, unit, low, high, value):
        self.put("Observation", {
            "status": "final", "category": [{"coding": [{"code": "laboratory"}]}], "effectiveDateTime": self.at(back),
            "code": {"text": name, "coding": [{"system": "http://loinc.org", "code": code}]}, "performer": [{"display": LAB}],
            "valueQuantity": {"value": value, "unit": unit},
            "referenceRange": [{**({"low": {"value": low, "unit": unit}} if low else {}), "high": {"value": high, "unit": unit}}]})

    def pressure(self, back, upper, lower):
        def one(code, name, value, high):
            return {"code": {"text": name, "coding": [{"system": "http://loinc.org", "code": code}]},
                    "valueQuantity": {"value": value, "unit": "mmHg"}, "referenceRange": [{"high": {"value": high, "unit": "mmHg"}}]}
        self.put("Observation", {
            "status": "final", "category": [{"coding": [{"code": "vital-signs"}]}], "effectiveDateTime": self.at(back, "09:35"),
            "code": {"text": "Blood pressure", "coding": [{"system": "http://loinc.org", "code": "85354-9"}]},
            "component": [one("8480-6", "Systolic blood pressure", upper, 130), one("8462-4", "Diastolic blood pressure", lower, 80)]})

    def visit(self, back, time, title, clinic):
        self.put("Encounter", {"status": "finished", "class": {"code": "AMB"}, "type": [{"text": title}],
                               "period": {"start": self.at(back, time)}, "serviceProvider": {"display": clinic}})

    def shot(self, back, code, name):
        self.put("Immunization", {"status": "completed", "occurrenceDateTime": self.at(back, "11:00"),
                                  "vaccineCode": {"text": name, "coding": [{"system": "http://hl7.org/fhir/sid/cvx", "code": code}]}})

    def paper(self, back, title, clinic, kind, lines):
        name = "papers/" + "".join(c if c.isalnum() else "-" for c in title.lower()) + ".pdf"
        self.files[name] = paper(title, clinic, self.day - datetime.timedelta(back), lines)
        self.put("DocumentReference", {
            "status": "current", "date": self.at(back, "12:10"), "description": title, "custodian": {"display": clinic},
            **({"type": {"coding": [{"system": "http://loinc.org", "code": kind}]}} if kind[0].isdigit()
               else {"category": [{"coding": [{"system": KINDS, "code": kind}]}]}),
            "content": [{"attachment": {"contentType": "application/pdf", "url": name}}]})

    def zipped(self):
        out = io.BytesIO()
        bundle = {"resourceType": "Bundle", "type": "collection", "entry": [{"resource": it} for it in self.all]}
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            for name, raw in {"records.json": json.dumps(bundle), **self.files}.items():
                z.writestr(zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0)), raw, zipfile.ZIP_DEFLATED)
        return out.getvalue()


def first(day):
    r = Records(day)
    for name, code, unit, low, high, values in LABS:
        for back, value in zip(BLOOD, values):
            if value is not None:
                r.lab(back, name, code, unit, low, high, value)
    for it in PRESSURE:
        r.pressure(*it)
    for name, how, back in MEDICATIONS:
        r.put("MedicationRequest", {"status": "active", "intent": "order", "authoredOn": day_of(day, back),
                                    "medicationCodeableConcept": {"text": name}, "dosageInstruction": [{"text": how}]})
    for it in VISITS:
        r.visit(*it)
    for it in SHOTS:
        r.shot(*it)
    for name, back in CONDITIONS:
        r.put("Condition", {"code": {"text": name}, "onsetDateTime": day_of(day, back), "clinicalStatus": {"coding": [{"code": "active"}]}})
    for it in PAPERS:
        r.paper(*it)
    return r.zipped()


def day_of(day, back):
    return str(day - datetime.timedelta(back))


def second(day):
    """From another clinic, two days ago."""
    r = Records(day)
    r.visit(2, "10:15", "Allergy clinic visit", "Allergy clinic")
    for it in [("Immunoglobulin E", "19113-0", "IU/mL", 0, 100, 164), ("Eosinophils", "713-8", "%", 0, 6, 5.1),
               ("White blood cells", "6690-2", "10*3/uL", 4, 11, 6.4)]:
        r.lab(2, *it)
    r.put("MedicationRequest", {"status": "active", "intent": "order", "authoredOn": day_of(day, 2),
                                "medicationCodeableConcept": {"text": "Fluticasone nasal spray 50 mcg"},
                                "dosageInstruction": [{"text": "1 spray in each side of the nose daily"}]})
    r.paper(2, "Letter from the allergy clinic", "Allergy clinic", "letter", [
        "Skin test", "Birch pollen: positive. Grass, dust and cats: negative.", "",
        "What to do next", "Use the nasal spray once a day from March to June."])
    return r.zipped()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    today = datetime.date.fromisoformat(sys.argv[1])
    made = {"first.zip": first(today), "second.zip": second(today)}
    os.makedirs(OUT, exist_ok=True)
    for name, raw in made.items():
        with open(os.path.join(OUT, name), "wb") as f:
            f.write(raw)
    print({name: len(raw) for name, raw in made.items()})
