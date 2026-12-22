"""Trial: a job for python/reader.py over the made-up samples, and ten years of a made-up watch and scale, about 17 MB.
Usage: samples.py health <export.xml> [years]  |  samples.py job <samples folder>"""
import json, os, random, sys
from datetime import date, datetime, timedelta


def health(path, years=10, seed=201):
    days = round(years * 365.25)
    rnd, end = random.Random(seed), date(2026, 11, 14)
    with open(path, "w", encoding="utf-8") as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<HealthData locale="en_US">\n <ExportDate value="2026-11-15 09:00:00 -0500"/>\n')

        def rec(kind, unit, value, start, minutes=1, what="Quantity"):
            s, e = (x.strftime("%Y-%m-%d %H:%M:%S -0500") for x in (start, start + timedelta(minutes=minutes)))
            u = f'unit="{unit}" ' if unit else ""
            f.write(f' <Record type="HK{what}TypeIdentifier{kind}" sourceName="Example Watch" {u}creationDate="{e}" startDate="{s}" endDate="{e}" value="{value}"/>\n')
        for n in range(days):
            d = datetime.combine(end - timedelta(days=days - n), datetime.min.time())
            for h in (8, 11, 14, 17, 19, 21):
                rec("StepCount", "count", rnd.randint(300, 2500), d + timedelta(hours=h), 30)
                rec("HeartRate", "count/min", rnd.randint(58, 110), d + timedelta(hours=h, minutes=5))
            rec("RestingHeartRate", "count/min", rnd.randint(54, 64), d + timedelta(hours=7))
            rec("HeartRateVariabilitySDNN", "ms", rnd.randint(30, 60), d + timedelta(hours=3))
            night = d - timedelta(hours=1)
            for stage, mins in (("AsleepCore", 240), ("AsleepDeep", 70), ("AsleepREM", 95)):
                rec("SleepAnalysis", "", f"HKCategoryValueSleepAnalysis{stage}", night, mins, "Category")
                night += timedelta(minutes=mins)
            rec("BloodGlucose", "mg/dL", rnd.randint(80, 140), d + timedelta(hours=7, minutes=20))
            if n % 3 == 0:
                rec("BodyMass", "lb", round(178 + rnd.uniform(-2, 2), 1), d + timedelta(hours=7, minutes=10))
        f.write("</HealthData>\n")


def job(root):
    root = os.path.abspath(root)
    reads = []
    for name in sorted(os.listdir(root), key=["mychart", "quest", "health", "big"].index):
        top = os.path.join(root, name)
        files = {os.path.relpath(os.path.join(d, n), top): os.path.join(d, n) for d, _, ns in os.walk(top) for n in ns}
        reads.append({"name": name, "how": "paths", "files": dict(sorted(files.items()))})
    print(json.dumps({"engine": os.path.join(os.path.dirname(root), "engine"), "reads": reads}))


if sys.argv[1] == "health":
    health(sys.argv[2], *map(int, sys.argv[3:]))
else:
    job(sys.argv[2])
