#!/usr/bin/env bash
# Fails unless the app has its privacy policy, which its page About then shows: for an app that's to be released.
# Usage: bash scripts/check_privacy_policy.sh
set -euo pipefail
policy=$(dirname "$0")/../assets/privacy-policy.md
grep -q '[^[:space:]]' "$policy" 2>/dev/null || { echo "FAIL: there's no privacy policy: assets/privacy-policy.md" >&2; exit 1; }
echo "The privacy policy is there"
