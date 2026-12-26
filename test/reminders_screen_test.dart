import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/reminders.dart';
import 'package:sanguity_app/screens/page.dart';
import 'package:sanguity_app/screens/reminders.dart';

import 'fake_channel.dart';
import 'fake_reminder_phone.dart';
import 'small_phone.dart';

const notice = 'Not every reminder for Ben could be worked out. Open Medications to check the schedule.';

void main() {
  late FakeReminderPhone phone;
  late FakeChannel channel;
  late Reminders reminders;

  setUp(() => phone = FakeReminderPhone());

  Future<void> says(WidgetTester tester, Object? body) async {
    await tester.pump();
    channel.answer(channel.sent.last.$1['id'], 200, body);
    await tester.pumpAndSettle();
  }

  /// A page as Medications will be, with the switch.
  Future<void> show(WidgetTester tester, {List<Object?> notices = const [], bool doses = true}) async {
    final engine = Engine(channel = FakeChannel())..loaded;
    channel.ready();
    reminders = Reminders(phone)..opened(engine);
    addTearDown(() {
      reminders.dispose();
      engine.close();
    });
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: PageBody(
            children: [
              ListenableBuilder(
                listenable: reminders,
                builder: (_, _) =>
                    reminders.saysSomethingFor(1) ? ReminderNotes(reminders, profile: 1) : const Text('Nothing to say'),
              ),
              Builder(
                builder: (context) =>
                    FilledButton(onPressed: () => askToRemind(context, reminders), child: const Text('Remind me')),
              ),
            ],
          ),
        ),
      ),
    );
    await says(tester, answerOf([if (doses) due('a', '2099-12-12T01:00:00Z')], notices: notices));
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('notices stand there until an answer comes without them', (tester) async {
    await show(tester, notices: [notice]);
    expect(find.text(notice), findsOneWidget);
    expect(find.text(blockedSaid), findsNothing);
    reminders.changed();
    await says(tester, answerOf([due('a', '2099-12-12T01:00:00Z')]));
    expect([find.text(notice).evaluate(), find.text('Nothing to say').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('the first "Remind me": what for, then the phone asks; never again after an answer', (tester) async {
    phone
      ..answer = Allowed.notAsked
      ..says = Allowed.no;
    await show(tester, doses: false);
    expect([phone.asked, find.text(blockedSaid).evaluate()], [0, isEmpty]); // nothing by itself
    await tap(tester, 'Remind me');
    expect(find.textContaining('remind you when a dose is due'), findsOneWidget);
    expect(phone.asked, 0);
    await tap(tester, 'Continue');
    expect(phone.asked, 1);
    await tap(tester, 'Remind me');
    expect([find.text('Continue').evaluate(), phone.asked], [isEmpty, 1]);
    reminders.changed();
    await says(tester, answerOf([due('a', '2099-12-12T01:00:00Z')]));
    expect(find.text(blockedSaid), findsOneWidget);
    await tap(tester, "Open the phone's settings");
    expect([phone.settings, phone.asked], [1, 1]);
  });

  testWidgets('left before the phone asked, it was not asked, and the next time it is', (tester) async {
    phone.answer = Allowed.notAsked;
    await show(tester, doses: false);
    for (final away in [
      () => tester.tapAt(const Offset(5, 5)), // beside it
      () async =>
          Navigator.of(tester.element(find.text('Continue')))
              .removeRoute(ModalRoute.of(tester.element(find.text('Continue')))!), // the app closes it
    ]) {
      await tap(tester, 'Remind me');
      expect(find.text('Continue'), findsOneWidget);
      await away();
      await tester.pumpAndSettle();
      expect([find.text('Continue').evaluate(), phone.asked], [isEmpty, 0]);
    }
    await tap(tester, 'Remind me');
    await tap(tester, 'Continue');
    expect([phone.asked, phone.answer], [1, Allowed.yes]);
  });

  testWidgets('doses to remind of that nobody was asked about, as after a backup: a button asks', (tester) async {
    phone.answer = Allowed.notAsked;
    await show(tester);
    expect([find.text(notAskedSaid).evaluate().length, phone.asked], [1, 0]);
    expect(find.text(blockedSaid), findsNothing); // it was never asked
    final before = channel.sent.length;
    await tap(tester, 'Allow reminders');
    await tap(tester, 'Continue');
    expect(channel.sent.length, before + 1); // set again, as an iPhone without leave takes none
    await says(tester, answerOf([due('a', '2099-12-12T01:00:00Z')]));
    expect([phone.asked, find.text(notAskedSaid).evaluate()], [1, isEmpty]);
  });

  testWidgets('the line goes once it was allowed in the settings', (tester) async {
    phone.answer = Allowed.no;
    await show(tester);
    expect(find.text(blockedSaid), findsOneWidget);
    phone.answer = Allowed.yes;
    unawaited(reminders.canAsk);
    await says(tester, answerOf([due('a', '2099-12-12T01:00:00Z')]));
    expect(find.text(blockedSaid), findsNothing);
  });

  everyoneCanUse(
    'the notes',
    last: "Open the phone's settings",
    show: (tester) {
      phone.answer = Allowed.no;
      return show(tester, notices: [notice, notice]);
    },
  );
  everyoneCanUse(
    'the question',
    last: 'Continue',
    show: (tester) async {
      phone.answer = Allowed.notAsked;
      await show(tester);
      await tap(tester, 'Remind me');
    },
  );
}
