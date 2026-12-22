#!/usr/bin/env bash
# Puts the engine (server/ and the files it reads) in python/engine/, from sanguity/sanguity at the commit in engine.txt.
# The old one goes first and commit.txt is written last, so a fetch that fails never leaves an engine that looks right.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf python/engine python/samples
commit=$(cat engine.txt)
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "engine.txt must hold one full commit (40 characters)" >&2; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git init -q "$tmp"
git -C "$tmp" remote add origin "${ENGINE_REPO:-https://github.com/sanguity/sanguity.git}"
git -C "$tmp" fetch -q --depth 1 origin "$commit"
git -C "$tmp" checkout -q FETCH_HEAD -- server www/js lab-aliases.json lab-test-pages.json explanations.json condition-presets.json \
  tests/fixtures/importers/epic-mychart/willowbrook-export tests/fixtures/importers/pdf-labs/quest
mkdir -p python/engine/www/js
cp -r "$tmp/server" "$tmp"/*.json python/engine/
cp "$tmp"/www/js/*.json python/engine/www/js/
# The trial's made-up samples
mkdir -p python/samples/health
cp -r "$tmp/tests/fixtures/importers/epic-mychart/willowbrook-export" python/samples/mychart
cp -r "$tmp/tests/fixtures/importers/pdf-labs/quest" python/samples/quest
python3 scripts/samples.py health python/samples/health/export.xml
files=$(find python/engine -type f | wc -l | tr -d ' ')
echo "$commit" > python/engine/commit.txt
echo "Engine $commit: $files files"
