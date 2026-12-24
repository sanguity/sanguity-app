import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart' show LockState;
import 'package:sanguity_app/reminders.dart';
import 'package:sanguity_app/screens/reminders.dart';

import 'fake_asker.dart';
import 'fake_meds.dart';
import 'fake_records.dart' show clinic;
import 'fake_reminder_phone.dart';
import 'meds_app.dart';
import 'timeline_app.dart' as timeline show openTimeline;

// What Medications have to do with the phone's reminders: the whole app, with the engine's answers and a phone played here.

const reads = 'Not every reminder for Ben could be worked out. Open Medications to check the schedule.';

FakeMeds planned() => FakeMeds({'GET medications': 'plan.list'})..has(page: 'plan.page', lines: 'plan.lines');

void main() {
  /// How often the reminders were asked for while this was done.
  Future<int> asks(Future<void> Function() what) async {
    final before = world.remindersAsked;
    await what();
    return world.remindersAsked - before;
  }

  testWidgets('a dose logged on the tab and taken back, and one whose answer got lost: they are set again', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const morning = 'Metformin 500 mg, 1 tablet at 8:00 AM', evening = 'Metformin 500 mg, 1 tablet at 6:00 PM';
    final meds = bensMeds()..next.addAll(['ben.taken', 'ben.undone', FakeMeds.lost]);
    await openMeds(tester, meds);
    meds.shows['GET medications'] = 'ben.list.taken';
    expect(await asks(() => tester.tapOn(called('Mark taken: $morning'))), 1);
    await tester.later();
    meds.shows['GET medications'] = 'ben.list';
    expect(await asks(() => tester.tapOn(called('Undo: $morning'))), 1);
    await tester.later();
    expect(await asks(() => tester.tapOn(called('Mark taken: $evening'))), 1);
    expect(meds.next, isEmpty);
    semantics.dispose();
  });

  testWidgets("one logged with its form, taken back at its note, and one taken out of a page's list", (tester) async {
    final semantics = tester.ensureSemantics();
    final meds = bensMeds()..next.addAll(['ben.page.today', 'ben.undone', 'ben.undone']);
    await openMeds(tester, meds);
    await tester.tapOn(find.text('Metformin 500 mg').last);
    await tester.tapOn(find.text('Log a dose'));
    expect(await asks(() => tester.tapOn(find.text('Save'))), 1);
    expect(await asks(() => tester.tapOn(find.widgetWithText(TextButton, 'Undo').first)), 1);
    await tester.tapOn(called('Undo: Taken'));
    expect(await asks(() => tester.tapOn(find.text('Take it out'))), 1);
    expect(meds.next, isEmpty);
    semantics.dispose();
  });

  testWidgets('a record that was put right: they are set again, as it can end a medication', (tester) async {
    await timeline.openTimeline(tester, clinic()..then('clinic.hide', {'timeline': 'clinic.list.hidden'}));
    await tester.open('Office visit');
    expect(await asks(() => tester.correct('Hide')), 1);
  });

  testWidgets(
    '"Remind me" turned on, at the line or in its form: the first time the phone asks, and the choice stays',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final phone = FakeReminderPhone()
        ..answer = Allowed.notAsked
        ..says = Allowed.no;
      final question = find.textContaining('remind you when a dose is due');
      final meds = planned()..next.addAll(['plan.resumed', 'plan.on', 'plan.changed', 'plan.changed']);
      await openMeds(tester, meds, reminders: phone);
      await tester.tapOn(find.text('Metformin 500 mg').last);
      await tester.tapOn(called('Pause '));
      await tester.later();
      expect(question, findsNothing);
      await tester.tapOn(find.byType(Switch));
      expect([question.evaluate().length, phone.asked], [1, 0]);
      await tester.tapAt(const Offset(5, 5)); // beside it, so the phone asks nothing yet
      await tester.later();
      await tester.tapOn(called('Change Metformin'));
      await tester.tapOn(find.text('Save')); // with it off
      expect(question, findsNothing);
      await tester.tapOn(called('Change Metformin'));
      await tester.tapOn(find.text('Remind me').last);
      await tester.tapOn(find.text('Save'));
      expect(question, findsOneWidget);
      await tester.tapOn(find.text('Continue'));
      expect([phone.asked, question.evaluate(), meds.next], [1, isEmpty, isEmpty]);
      semantics.dispose();
    },
  );

  testWidgets("above today's doses: what could not be worked out, and that the phone shows none; until neither is so", (
    tester,
  ) async {
    final phone = FakeReminderPhone()..answer = Allowed.no;
    await openMeds(tester, bensMeds(), reminders: phone);
    expect(find.byType(ReminderNotes), findsNothing); // there are none to show
    world.reminders = (200, answerOf([due('a', '2099-01-01T08:00:00Z')], notices: [reads]));
    phone.clock();
    await tester.pumpAndSettle();
    final said = [
      for (final it in [reads, blockedSaid, 'Today']) tester.getTopLeft(find.text(it)).dy,
    ];
    expect(said, [...said]..sort());
    await tester.tapOn(find.text("Open the phone's settings"));
    expect(phone.settings, 1);
    phone.answer = Allowed.yes;
    world.reminders = (200, answerOf([due('a', '2099-01-01T08:00:00Z')]));
    await appIs(AppLifecycleState.paused);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(lock.state, LockState.open);
    expect(find.byType(ReminderNotes), findsNothing);
  });
}
