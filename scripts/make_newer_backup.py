#!/usr/bin/env python3
"""Makes testdata/newer.sanguity: a backup of made-up records as a much later version of Sanguity would make it, whose database
has a schema that no engine of today knows. It has no password. scripts/test_android_update.sh has an older app refuse it. The
schema's number is far above today's, so the file is made again only when a backup's layout changes.

  python3 -I scripts/make_newer_backup.py <a checkout of sanguity/sanguity at the commit in engine.txt>

with a Python that has the packages in python/requirements.txt and that checkout's requirements for tests.
"""
import os, shutil, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.abspath(sys.argv[1]), "tests"))

import test_phone_restore as made   # noqa: E402  (first: it sets phone mode's environment)

SCHEMA = 9999


def later(folder, manifest):
    manifest["schema"] = SCHEMA
    return made.in_database(f"PRAGMA user_version={SCHEMA}")(folder, manifest)


made.setUpModule()
try:
    shutil.copyfile(made.put_together(later), os.path.join(HERE, "testdata", "newer.sanguity"))
finally:
    made.tearDownModule()
