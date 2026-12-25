#!/usr/bin/env python3
"""Fails if a module of the installed Python packages isn't in the folder the app gets. On a phone such a module would only be
missed once something asks for it.

  python3 scripts/check_packages.py <folder of packages> [...]     (scripts/package_python.sh runs this)
"""

import csv
import glob
import os
import re
import sys

REQUIREMENTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "python", "requirements.txt")
# Left out on purpose by package_python.sh, as nothing imports them
LEFT_OUT = {"annotated_types/test_cases.py"}


def missing(folder, requirements=REQUIREMENTS):
    """A line for each package of requirements.txt, and each module a package came with, that isn't there. What a package came
    with is in the list pip keeps of what it installed."""
    wrong = []
    with open(requirements, encoding="utf-8") as f:
        # Not the comments, nor the sums below a package
        wanted = [line.split()[0].split("==") for line in f if not line.startswith((" ", "#", "\n"))]
    for name, version in wanted:
        kept = os.path.join(folder, f"{re.sub('[-_.]+', '_', name)}-{version}.dist-info", "RECORD")
        if not os.path.isfile(kept):
            wrong.append(f"{name} {version}: the package isn't there, or not the list of its files")
    for kept in sorted(glob.glob(os.path.join(glob.escape(folder), "*.dist-info", "RECORD"))):
        with open(kept, encoding="utf-8", newline="") as f:
            names = [row[0] for row in csv.reader(f) if row]
        for name in names:
            module, kind = os.path.splitext(name)
            if kind == ".py":
                there = [module + ".pyc"]
            elif kind == ".so":   # on the iPhone each is in a framework, and a .fwork says where
                there = [name, os.path.join(os.path.dirname(name), os.path.basename(name).split(".")[0] + ".fwork")]
            else:
                continue
            if name not in LEFT_OUT and not any(os.path.isfile(os.path.join(folder, t)) for t in there):
                wrong.append(f"{name}: it was installed, and isn't there")
    return wrong


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    bad = False
    for folder in sys.argv[1:]:
        wrong = missing(folder)
        for line in wrong:
            print(f"  FAIL: {line}")
        print(f"{folder}: " + (f"{len(wrong)} missing" if wrong else "every module of the packages is there"))
        bad = bad or bool(wrong)
    sys.exit(bad)


if __name__ == "__main__":
    main()
