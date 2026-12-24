#!/usr/bin/env python3
"""Makes integration_test/reminders_backup.dart: a backup the engine made of two made-up people, Ada with nothing and Ben, who takes
Fictionamide at 8:00, 10:00 and 12:00 every day with "Remind me" on. No password. scripts/test_android_reminders.sh brings
it back on a simulated phone, and integration_test/reminders_test.dart. Its key is new each time, so it's made again only when
the engine no longer takes the old one.

  python3 -I scripts/make_reminders_backup.py <a checkout of sanguity/sanguity at the commit in engine.txt>

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests.
"""
import base64, os, sys, textwrap

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.abspath(sys.argv[1]), "tests"))

import test_phone_meds as made   # noqa: E402  (first: it sets phone mode's environment)
from server import phone_backup   # noqa: E402

made.setUpModule()
try:
    made.profile("Ada")
    ben = made.profile("Ben")
    made.bring(ben, made.listed(made.med("Fictionamide 10 mg", "2024-03-04", "Take 1 tablet three times a day")))
    made.line(ben, "fictionamide", ["08:00", "10:00", "12:00"])
    name = made.inside("POST", "/api/phone/backup", {}).json()["name"]
    with open(os.path.join(os.environ.get("TMPDIR") or "/tmp", phone_backup._folder(), name), "rb") as f:
        lines = textwrap.wrap(base64.b64encode(f.read()).decode(), 112)
    with open(os.path.join(HERE, "integration_test", "reminders_backup.dart"), "w", encoding="ascii") as f:
        f.write("/// Made by scripts/make_reminders_backup.py: a backup of a made-up Ada, and of a made-up Ben with three reminders a day.\n"
                "library;\n\nconst remindersBackup =\n" + "\n".join(f"    '{part}'" for part in lines) + ";\n")
finally:
    made.tearDownModule()
