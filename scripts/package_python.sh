#!/usr/bin/env bash
# Gathers python/ and the packages it needs for one kind of phone, for `flutter build` to put in the app.
# Usage: bash scripts/package_python.sh Android|iOS
set -euo pipefail
case "${1:-}" in Android|iOS) ;; *) echo "Usage: $0 Android|iOS" >&2; exit 2 ;; esac
cd "$(dirname "$0")/.."
# First of all: no app can be built without its list, so an older one can't hide that this packaging stopped
rm -f assets/licences.json build/licences-looked.txt
cmp -s python/engine/commit.txt engine.txt || {
  echo "python/engine/ isn't the engine engine.txt names: run bash scripts/fetch_engine.sh first" >&2; exit 1; }
source scripts/env.sh

# -r three times: the packager hands pip "-r python/requirements.txt" word by word.
# The packages go without what no phone needs: their commands, what's written for a compiler, one package's test cases.
package=(dart run serious_python:main package python -p "$1" -r -r -r python/requirements.txt --exclude tests
  --cleanup-packages --cleanup-package-files annotated_types/test_cases.pyc)
# Twice: first with the sources, to look in them for others' rights, which the compiled files don't have any more. The second
# starts afresh. The iPhone's libraries are only put in place then (SERIOUS_PYTHON_DARWIN_SPM)
SERIOUS_PYTHON_DARWIN_SPM=0 "${package[@]}"
python3 scripts/licences.py --sources
# Compiled, and without the .py files: a phone would compile them at every start, since it's told to write no .pyc.
"${package[@]}" --compile-app --compile-packages
# Stops the build at a part whose licence isn't known to go with the app's
python3 scripts/licences.py "$1"
python3 scripts/check_packages.py build/python-parts/*/
