#!/usr/bin/env bash
# Puts the engine (server/ and the files it reads) in python/engine/, from sanguity/sanguity at the commit in engine.txt.
# The old one goes first and commit.txt is written last, so a fetch that fails never leaves an engine that looks right.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf python/engine
commit=$(cat engine.txt)
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "engine.txt must hold one full commit (40 characters)" >&2; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git init -q "$tmp"
git -C "$tmp" remote add origin "${ENGINE_REPO:-https://github.com/sanguity/sanguity.git}"
git -C "$tmp" fetch -q --depth 1 origin "$commit"
git -C "$tmp" checkout -q FETCH_HEAD -- server www/js lab-aliases.json lab-test-pages.json explanations.json condition-presets.json
mkdir -p python/engine/www/js
cp -r "$tmp/server" "$tmp"/*.json python/engine/
cp "$tmp"/www/js/*.json python/engine/www/js/
# Two files stay out, as their licences don't go with an app store's rules, and nothing in the app uses them: the growth
# charts' tables (partly GPL-3.0), and the words of the recovery phrase for copies sent elsewhere (CC BY 3.0)
rm python/engine/www/js/growth-lms.json python/engine/server/wordlist/eff-large.txt
files=$(find python/engine -type f | wc -l | tr -d ' ')
echo "$commit" > python/engine/commit.txt
echo "Engine $commit: $files files"
