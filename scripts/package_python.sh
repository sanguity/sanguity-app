#!/usr/bin/env bash
# Gathers python/ and the packages it needs for one kind of phone, for `flutter build` to put in the app.
# Usage: bash scripts/package_python.sh Android|iOS
set -euo pipefail
case "${1:-}" in Android|iOS) ;; *) echo "Usage: $0 Android|iOS" >&2; exit 2 ;; esac
cd "$(dirname "$0")/.."
[ -d python/engine/server ] || { echo "No engine yet: run scripts/fetch_engine.sh first" >&2; exit 1; }
source scripts/env.sh
# -r three times: the packager hands pip "-r python/requirements.txt" word by word.
dart run serious_python:main package python -p "$1" -r -r -r python/requirements.txt --exclude tests
