# shellcheck shell=bash
# The app ended at bad moments, and the phone full at some: opens integration_test/moments.dart, which is an app of its own, again
# and again, a step each time. Sourced by scripts/test_android_moments.sh and scripts/test_iphone.sh, whose phone each is, with
# their fail and until_so and these of their own:
#   moments_folder      makes moments/next in the app's folder, on a phone where the app was never opened
#   moments_next <file> <step>   writes the step's name in that file there
#   moments_open        opens the app, stopped first if the phone has opened it by itself
#   moments_gone        whether the app that was opened last has ended
#   moments_said        all that the app has said so far
#   moments_room <MB>   leaves the phone so much room and no more; <all> gives it all back
#   moments_reader      watches for the reader: deletes moments/hold as it begins to, and moments/reading, which is there from when
#                       a file was taken in, once the reader is in the middle of it. Prints how it can tell, or why it can't
#   moments_go_on       deletes moments/hold
# One phone at a time can be full, and only here: nothing else on it is asked to work meanwhile.
moment_lines() { moments_said | grep -aoE '(Moment|Fill): .*|Reader *.?$' || true; }
# How often the engine's log had an import end for an error of the disk's or the database's own: only its kind is logged
disk_errors() { LC_ALL=C grep -acE 'ERROR sanguity\.jobs: .*: (OSError|OperationalError)' "$log" || true; }
more_disk_errors_than() { [ "$(disk_errors)" -gt "$1" ]; }
more_lines_than() { [ "$(moment_lines | wc -l)" -gt "$1" ]; }
# moment <step>: the app is opened for it, and ends itself. It can ask for the phone to be filled meanwhile
moment() {
  local step=$1 seen line end=$((SECONDS + 700))
  seen=$(moment_lines | wc -l)
  moments_open
  while [ $SECONDS -lt $end ]; do
    until_so $((end - SECONDS)) "the app to say something of $step" more_lines_than "$seen"
    seen=$((seen + 1))
    line=$(moment_lines | sed -n "${seen}p" | tr -d '\r')
    case $line in
      "Fill: "*) moments_room "${line#Fill: }"; moments_go_on ;;
      Reader*) moments_reader ;;
      "Moment: $step | ok"*)
        echo "$line"
        until_so 60 "the app to have ended itself ($step)" moments_gone
        return ;;
      *) moments_room all; fail "$line" ;;
    esac
  done
  fail "$step took too long"
}
# all_moments: each finds what the one before it left
all_moments() {
  local step errors n=100 began=$SECONDS
  moments_folder
  for step in begin unpacking reading review saving-early saving saving-late saved undone undoing-early undoing scanning words words-again \
      full-unpacking full-reading; do
    n=$((n + 1)); moments_next $n $step; moment $step; moments_room all
  done
  # Opened while the phone is as full as it was: so the names of both are written before
  moments_next 201 full-saving; moments_next 202 full-opening
  errors=$(disk_errors)
  moment full-saving
  until_so 30 "the disk's own error in the phone's log, which ended the save" more_disk_errors_than "$errors"
  moment full-opening; moments_room all
  for step in room-again full-undoing full-scanning last; do
    n=$((n + 1)); moments_next 3$n $step; moment $step; moments_room all
  done
  { echo; echo "Ended at bad moments, and with a full phone, in $((SECONDS - began)) s:"; echo
    moment_lines | grep '^Moment: ' | tr -d '\r' | sed 's/^Moment: /- /'; echo; } | tee -a "$summary"
}
