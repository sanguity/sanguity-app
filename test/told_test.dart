import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/meds.dart' show Med;
import 'package:sanguity_app/told.dart';
import 'package:sanguity_app/typing.dart' show savedMedSaid, savedSaid;

import 'fake_meds.dart';

// How long what's said above the lists of Medications stays.

void main() {
  const one = (key: '1', name: 'Fictionamide'), other = (key: '2', name: 'Weeklol');
  const today = '2026-12-11', tomorrow = '2026-12-12';
  late ToldList told;
  setUp(() => told = ToldList()..day = today);
  List<String> all() => [for (final it in told.all) it.said];

  void added() => told.add(savedMedSaid, one, day: null, did: Did.itself, till: Till.schedule);
  void logged([int? id]) => told.add('Logged.', other, day: told.day, did: Did.dose, till: Till.next, undo: id);
  void changed(String said, {int line = 1, bool isOff = false, Till till = Till.closed}) =>
      told.add(said, one, day: told.day, did: Did.schedule, till: till, line: line, isOff: isOff);

  test("the engine's word for a schedule saved is the one that's known here", () {
    for (final name in ['plan.added', 'comma.saved', 'nostart.saved']) {
      expect(answered(name)['done_said'], scheduleSavedSaid);
    }
  });

  test('that a schedule is to be added goes once it is, or the medication is another; not with a dose', () {
    added();
    logged();
    expect(all(), [savedMedSaid, 'Logged.']);
    told.add(scheduleSavedSaid, other, day: today, did: Did.schedule, till: Till.next);
    expect(all(), [savedMedSaid, scheduleSavedSaid]);
    told.add(scheduleSavedSaid, one, day: today, did: Did.schedule, till: Till.next);
    expect(all(), [scheduleSavedSaid]);
    added();
    told.add(savedSaid, one, day: null, did: Did.itself, till: Till.next);
    expect(all(), [savedSaid]);
  });

  test('what only says what was done goes with the next thing, also a dose ticked in the list', () {
    logged();
    changed('Remind me on.', till: Till.next);
    changed('Remind me off.', till: Till.next);
    expect(all(), ['Remind me off.']);
    told.done();
    expect(all(), isEmpty);
  });

  test('and as another day comes, by the day it was first news on', () {
    changed('Schedule saved. Mark that one Skipped.');
    told
      ..failed('Not logged.', one)
      ..unsure('It may be saved.', one);
    added();
    logged();
    told.day = today;
    expect(all(), hasLength(5));
    told.day = tomorrow;
    expect(all(), ['Schedule saved. Mark that one Skipped.', 'Not logged.', 'It may be saved.']);
    // The day that's known is over, and the next answer says so: it was said on the new one
    added();
    told.day = '2026-12-13';
    expect(all(), contains(savedMedSaid));
    told.day = '2026-12-14';
    expect(all(), isNot(contains(savedMedSaid)));
  });

  test('what can ask for something stays until its line gives no doses any more', () {
    changed('Schedule saved. Mark that one Skipped.');
    changed('Schedule saved. Another one.', line: 2);
    told.failed('Not saved.', one);
    logged();
    changed('Remind me on.', till: Till.next);
    expect(all(), hasLength(4));
    changed('Paused.', till: Till.next, isOff: true);
    expect(all(), ['Schedule saved. Another one.', 'Not saved.', 'Paused.']);
  });

  test('and all of it goes once the medication is over', () {
    changed('Schedule saved. Mark that one Skipped.');
    changed('Schedule saved. Another one.', line: 2);
    told
      ..add('Schedule saved. More to say.', one, day: today, did: Did.schedule)
      ..add('Of another.', other, day: today, did: Did.schedule)
      ..failed('Not saved.', one)
      ..add(savedSaid, one, day: today, did: Did.itself, isOff: true);
    expect(all(), ['Of another.', 'Not saved.', savedSaid]);
  });

  test(
    "that one was marked as stopped goes once that's undone; another's, a dose's, a removal's and what failed stay",
    () {
      void marked(Med med, {Till till = Till.closed}) =>
          told.add('Marked.', med, day: today, did: Did.itself, till: till, isTaking: true);
      told.removed('Removed.', (key: '3', name: 'Pausol'));
      logged();
      changed('Schedule saved. Mark that one Skipped.');
      told.failed('Not saved.', one);
      marked(one);
      marked(other);
      expect(told.takings, {'1', '2'});
      var heard = 0;
      told
        ..addListener(() => heard++)
        ..takingUndone({'1'});
      expect(
        [
          for (final it in told.all)
            if (it.isTaking) it.med,
        ],
        [other],
      );
      expect(
        [heard, all()],
        [
          1,
          containsAll(['Schedule saved. Mark that one Skipped.', 'Not saved.']),
        ],
      );
      told.removed('Removed.', (key: '3', name: 'Pausol'));
      told.takingUndone({'1', '2', '3'});
      expect([all().contains('Marked.'), all().contains('Removed.')], [false, true]);
      logged();
      told.takingUndone({'1', '2', '3'});
      expect(all(), contains('Logged.'));
    },
  );

  test('that a schedule stopped is said until the medication is changed so that there is more to say', () {
    void its(String said, Till till) => told.add(said, one, day: today, did: Did.itself, till: till);
    its('Saved. Its schedule has stopped.', Till.closed);
    its(savedSaid, Till.next);
    expect(all(), hasLength(2));
    its('Saved. Its schedule goes on.', Till.closed);
    expect(all(), ['Saved. Its schedule goes on.']);
  });
}
