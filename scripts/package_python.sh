#!/usr/bin/env bash
# Gathers python/ and the packages it needs for one kind of phone, for `flutter build` to put in the app.
# Usage: bash scripts/package_python.sh Android|iOS
set -euo pipefail
case "${1:-}" in Android|iOS) ;; *) echo "Usage: $0 Android|iOS" >&2; exit 2 ;; esac
cd "$(dirname "$0")/.."
cmp -s python/engine/commit.txt engine.txt || {
  echo "python/engine/ isn't the engine engine.txt names: run bash scripts/fetch_engine.sh first" >&2; exit 1; }
source scripts/env.sh
# -r three times: the packager hands pip "-r python/requirements.txt" word by word.
# Compiled, and without the .py files: a phone would compile them at every start, since it's told to write no .pyc.
# The packages go without what no phone needs: their commands, what's written for a compiler, one package's test cases.
dart run serious_python:main package python -p "$1" -r -r -r python/requirements.txt --exclude tests \
  --compile-app --compile-packages --cleanup-packages --cleanup-package-files annotated_types/test_cases.pyc
python3 scripts/check_packages.py build/python-parts/*/
