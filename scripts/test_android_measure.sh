#!/usr/bin/env bash
# How long a simulated Android phone takes over the biggest files, and how much memory (integration_test/measure_test.dart). By
# hand only: the Check workflow, started with "how long the biggest files take". In a profile build, whose own part is as fast as
# a release's. Not for a phone of your own, as scripts/test_android.sh.
# Usage: bash scripts/test_android_measure.sh     (after scripts/package_python.sh Android, scripts/samples.py and big_samples.py)
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
# shellcheck source=scripts/env.sh
source scripts/env.sh
at=/data/local/tmp said=$out/measure_test.txt
{ [ -d build/big ] && [ -f build/samples/expected.json ]; } || fail "the files to add aren't there"
begin
adb shell rm -rf $at/samples $at/big
adb push build/samples $at/samples >/dev/null
limit=600 adb push build/big $at/big >/dev/null
adb shell chmod -R a+rX $at/samples $at/big
adb shell df -h /data
# Every half second: the phone's time, and the most memory each of the readers has had
# shellcheck disable=SC2033   # the program adb, not android.sh's: it has a limit of its own here
(exec timeout 9000 adb shell su 0 sh) > $out/reader-memory.txt 2>/dev/null <<'SH' & measuring=$!
while sleep 0.5; do t=$(date +%s); for p in $(pgrep -f com.sanguity.app:reader); do echo "$t $p $(grep VmHWM /proc/$p/status)"; done; done
SH
status=0
timeout 9000 flutter drive --profile --driver test_driver/integration_test.dart --target integration_test/measure_test.dart \
  --dart-define=SAMPLES=$at/samples --dart-define=BIG=$at/big | tee "$said" || status=$?
kill $measuring 2>/dev/null || true
{ echo; echo "The biggest files, Android:"; echo
  LC_ALL=C grep -aoE 'Measured: .*' "$log" | tr -d '\r' | while IFS= read -r line; do
    from=$(sed -E 's/.* from ([0-9]+) to ([0-9]+)$/\1/' <<<"$line") to=$(sed -E 's/.* from ([0-9]+) to ([0-9]+)$/\2/' <<<"$line")
    most=$(awk -v a="$from" -v b="$to" '$1 >= a && $1 <= b && $4 > most {most = $4} END {print int(most / 1024)}' $out/reader-memory.txt)
    echo "- ${line#Measured: } | the reader's memory $most MB at most"
  done
  LC_ALL=C grep -aoE 'Stood still: .*' "$log" | tr -d '\r' | sed 's/^/- /' || true   # the times over 0.3 s, each with why
  echo; } | tee -a "$summary"
[ $status = 0 ] || fail "a file wasn't read or measured: see above"
grep -q 'All tests passed\.' "$said" || fail "the measuring didn't run"
echo OK
