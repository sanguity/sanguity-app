import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/lock/lock.dart' show Asked;
import 'package:sanguity_app/corrections.dart' show Sent;
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/meds.dart';
import 'package:sanguity_app/reminders.dart';
import 'package:sanguity_app/screens/choose.dart' show nextHour;
import 'package:sanguity_app/screens/meds/dose_rows.dart' show savingSaid;
import 'package:sanguity_app/screens/meds/med_page.dart';
import 'package:sanguity_app/screens/meds/meds_screen.dart' show Warned;
import 'package:sanguity_app/screens/meds/schedule_form.dart';
import 'package:sanguity_app/screens/meds/told.dart';
import 'package:sanguity_app/screens/page.dart' show pageBrokeSaid;
import 'package:sanguity_app/screens/records_around.dart';
import 'package:sanguity_app/screens/reminders.dart'
    show BlockedNote, ReminderNotes, blockedSaid, notAskedSaid, zoneSaid;
import 'package:sanguity_app/screens/shape.dart';
import 'package:sanguity_app/told.dart';

import 'fake_asker.dart';
import 'fake_meds.dart';
import 'fake_reminder_phone.dart';
import 'may_be_saved.dart';
import 'meds_app.dart';
import 'small_phone.dart';
import 'zone.dart';
import 'ways.dart';

String done(String name) => answered(name)['done_said'] as String;
String refused(String name) => answered(name)['detail'] as String;
Map<String, Object?> line(String name, [int index = 0]) =>
    ((answered(name)['lines'] as List)[index] as Map).cast<String, Object?>();
final planSaid = line('plan.lines')['said'] as String, changedSaid = line('plan.lines.changed')['said'] as String;

/// The page of a medication with one line of a schedule.
FakeMeds planned() => FakeMeds({'GET medications': 'plan.list'})..has(page: 'plan.page', lines: 'plan.lines');

Future<void> openPage(
  WidgetTester tester,
  FakeMeds meds,
  String name, {
  List<String> names = const ['Ben'],
  DateTime Function()? now,
  List<String> unfolds = const [],
}) async {
  await openMeds(tester, meds, names: names, now: now);
  await openIts(tester, name);
  for (final fold in unfolds) {
    await tester.unfold(fold);
  }
}

/// From the tab.
Future<void> openIts(WidgetTester tester, String name) async {
  final row = find.ancestor(of: find.medRow(name), matching: find.byType(ListTile));
  await tester.ensureVisible(row.first);
  await tester.pumpAndSettle();
  await tester.tapAt(
    tester.getTopLeft(row.first) + const Offset(40, 30),
  ); // with a long name its middle is off the screen
  await tester.pumpAndSettle();
}

extension on CommonFinders {
  /// Its row under "Taking now" or "Ended", not one of today's doses.
  Finder medRow(String name) => find.descendant(of: find.byType(ListTile), matching: find.text(name));
}

/// The page of one's own medication that stops, with nothing of a pharmacy.
FakeMeds stopping() => FakeMeds({'GET medications': 'stops.list'})..has(page: 'stops.page', lines: 'stops.lines');

const saysAll =
    '1 tablet at 9:00\u00a0AM, and 8:00\u00a0PM without an amount, every day, from Dec 1, 2026 until Dec 20, 2026, '
    'when the medicine stops';

void main() {
  group('its page', () {
    testWidgets('a time without an amount and the day the medicine stops are said; without a supply it says none', (
      tester,
    ) async {
      await openPage(tester, stopping(), 'Metformin 500 mg');
      expect(find.text(saysAll), findsOneWidget);
      expect([find.text('Supply').evaluate(), find.textContaining('pharmacy').evaluate()], [isEmpty, isEmpty]);
      expect(find.textContaining('no end date'), findsNothing);
    });

    everyoneCanUse(
      'a schedule with all of that',
      last: saysAll,
      show: (tester) async {
        await openPage(tester, stopping(), 'Metformin 500 mg');
        expect(find.text(saysAll), findsOneWidget);
      },
    );

    testWidgets('on the day it stops, its schedule says that it ends today', (tester) async {
      final meds = FakeMeds({'GET medications': 'stops.list'})..has(page: 'stops.page', lines: 'stops.lines.today');
      await openPage(tester, meds, 'Metformin 500 mg');
      expect(find.text('Ends today: this medication stops today'), findsOneWidget);
    });

    testWidgets("the engine's words of all there is about it", (tester) async {
      final meds = bensMeds();
      await openPage(tester, meds, 'Metformin 500 mg', unfolds: ['Doses logged', 'In the records', aboutSaid]);
      for (final said in [
        'Listed since Mar 4, 2024 with no end in the records; no pharmacy fill in the records.',
        '1 tablet at 8:00 AM and 1 tablet at 6:00 PM every day, from Dec 1, 2026, no end date',
        'Off',
        'Taken · Dec 10, 2026, 8:02 AM · 1 tablet',
        'Scheduled at 8:00 AM',
        'This week: 1 of 9 scheduled doses taken',
        'Mar 4, 2024 – no end in the records',
      ]) {
        expect(saying(said), findsOneWidget, reason: said);
      }
      expect(find.text('Pharmacy fills'), findsNothing); // none, so no empty card
    });

    testWidgets('what was put right in a record is said on it and on its forms, and has it ask again', (tester) async {
      final meds = bensMeds();
      await openPage(tester, meds, 'Metformin 500 mg');
      final around = RecordsAround.of(tester.element(find.byType(MedPageBody)));
      around.corrections.tell(const Sent.not('Why not.'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved'), findsOneWidget);
      await tester.tapOn(find.text('Log a dose'));
      expect(find.text('Not saved'), findsOneWidget);
      final before = meds.asked.length;
      around.widget.changes.told();
      await tester.pumpAndSettle();
      expect(meds.asked.skip(before).map((ask) => ask.what), contains('GET medications'));
      expect(meds.asked.skip(before).map((ask) => ask.what), contains('GET medications/c18f8cceb7aa87da'));
    });

    testWidgets('what the records have of it is left out where the engine says nothing new of it', (tester) async {
      recorded['unfound'] = {
        'status': 200,
        'answer': {...answered('ben.metformin'), 'since_said': 'Since Mar 4, 2024', 'found': null},
      };
      final meds = bensMeds()..shows['GET medications/c18f8cceb7aa87da'] = 'unfound';
      await openPage(tester, meds, 'Metformin 500 mg');
      expect(saying('Since Mar 4, 2024'), findsOneWidget);
      expect(find.textContaining('Listed since'), findsNothing);
    });

    testWidgets("one that ended: nothing to log or to schedule", (tester) async {
      await openMeds(tester, bensMeds());
      await tester.tapOn(find.text('Ended'));
      await tester.tapOn(find.text('Amoxicillin 500 mg'));
      expect(find.text('In the records'), findsOneWidget);
      for (final button in ['Log a dose', 'Add a schedule', 'Add another schedule']) {
        expect(find.text(button), findsNothing);
      }
    });

    testWidgets('while it waits, and when it fails', (tester) async {
      final meds = bensMeds();
      await openMeds(tester, meds);
      final hold = meds.holds = Completer<void>();
      meds.shows.remove('GET medications/c18f8cceb7aa87da/schedule');
      await tester.tapOn(find.medRow('Metformin 500 mg'), settles: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(GreyShape), findsOneWidget);
      expect(find.text('Add a schedule'), findsNothing);
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect([find.text(pageBrokeSaid).evaluate().length, find.text('Add a schedule').evaluate()], [1, isEmpty]);
      meds.has(page: 'ben.metformin', lines: 'ben.metformin.schedule');
      await tester.tapOn(find.text('Try again'));
      expect(find.text('Schedule'), findsOneWidget);
    });

    testWidgets('each list a page at a time, and what failed can be asked for again', (tester) async {
      final meds = shownMany();
      await openPage(tester, meds, 'Currentolaa 5 mg', unfolds: ['Doses logged', 'Pharmacy fills']);
      final first = saying('Taken · Sep 11, 2026, 8:00 AM'), last = saying('Taken · Sep 1, 2026, 8:00 AM');
      expect([first.evaluate().length, last.evaluate()], [1, isEmpty]);
      final more = called('Show more: Doses logged');
      const asked = 'GET medications/f2145ab5491d5c47?after=2026-09-11T08:00';
      await tester.tapOn(more);
      expect(find.text(brokeSaid), findsOneWidget);
      meds.shows[asked] = 'many.page.log';
      await tester.tapOn(more);
      expect([find.text(brokeSaid).evaluate(), last.evaluate().length, more.evaluate()], [isEmpty, 1, isEmpty]);
      meds.shows['GET medications/f2145ab5491d5c47?fills=50'] = 'many.page.fills';
      await tester.tapOn(called('Show more: Pharmacy fills'));
      expect(find.text('Dec 3, 2025'), findsOneWidget);
      // Asked for anew, it's as long as it was
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect([last.evaluate().length, find.text('Dec 3, 2025').evaluate().length], [1, 1]);
    });

    testWidgets("a pharmacy's fills are all there once they're opened, also as the page is read again", (tester) async {
      final semantics = tester.ensureSemantics(), meds = shownMany();
      await openPage(tester, meds, 'Currentolaa 5 mg');
      final days = [
        for (final row in (answered('many.page')['fills'] as Map)['rows'] as List) (row as Map)['when'] as String,
      ];
      void isOpen(bool open) {
        expect(find.text(days.first), open ? findsOneWidget : findsNothing);
        expect(find.text(days.last), open ? findsOneWidget : findsNothing);
        expect(called('Show more: Pharmacy fills'), open ? findsOneWidget : findsNothing);
        expect(isUnfolded(tester, 'Pharmacy fills'), open);
      }

      isOpen(false);
      await tester.unfold('Pharmacy fills');
      isOpen(true);
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      isOpen(true);
      await tester.unfold('Pharmacy fills');
      isOpen(false);
      semantics.dispose();
    });

    testWidgets("what to take comes first, then the schedule and the supply; the rest is folded, each by itself", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics(), meds = bensMeds();
      await openPage(tester, meds, 'Lisinopril 10 mg');
      final its = answered('ben.lisinopril'), week = (its['log'] as Map)['week_said'] as String;
      const folds = ['Doses logged', 'Pharmacy fills', 'In the records', aboutSaid];
      final tops = [
        for (final said in [
          'Lisinopril 10 mg',
          its['dose_said'] as String,
          its['found'] as String,
          'Log a dose',
          'Schedule',
          iStoppedSaid,
          'Supply',
          'Running low',
          'Doses logged',
          week,
          ...folds.skip(1),
        ])
          tester.getTopLeft(find.text(said)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect([for (final fold in folds) isUnfolded(tester, fold)], everyElement(isFalse));
      expect(find.text(its['kind_said'] as String), findsNothing);
      await tester.unfold(aboutSaid);
      expect(find.text(its['kind_said'] as String), findsOneWidget);
      semantics.dispose();
    });

    testWidgets("a fold stays as it was left as another list comes above it", (tester) async {
      final semantics = tester.ensureSemantics(), was = answered('since.page');
      recorded['nolog'] = {
        'status': 200,
        'answer': {
          ...was,
          'log': {...was['log'] as Map, 'rows': const <Object>[], 'next': null},
        },
      };
      addTearDown(() => recorded.remove('nolog'));
      final meds = since()..shows['GET medications/c18f8cceb7aa87da'] = 'nolog';
      await openPage(tester, meds, 'Metformin 500 mg', unfolds: ['In the records']);
      expect(find.text('Doses logged'), findsNothing);
      isAsAfter(meds, 'form');
      engine.onZone!();
      await tester.pumpAndSettle();
      expect([isUnfolded(tester, 'Doses logged'), isUnfolded(tester, 'In the records')], [false, true]);
      semantics.dispose();
    });

    testWidgets("a fold that was opened is open still after the page couldn't be read", (tester) async {
      final semantics = tester.ensureSemantics(), meds = bensMeds(), page = 'GET medications/c18f8cceb7aa87da';
      await openPage(tester, meds, 'Metformin 500 mg', unfolds: ['Doses logged', aboutSaid]);
      final was = meds.shows[page]!;
      meds.shows[page] = FakeMeds.lost;
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.text(aboutSaid), findsNothing);
      meds.shows[page] = was;
      await tester.tapOn(find.text('Try again'));
      expect(
        [
          for (final it in ['Doses logged', 'In the records', aboutSaid]) isUnfolded(tester, it),
        ],
        [true, false, true],
      );
      semantics.dispose();
    });

    testWidgets("since when it's taken, and until when, is small at the top whatever its words, and never in a fold", (
      tester,
    ) async {
      recorded['odd.words'] = {
        ...recorded['rules.page.3']!,
        'answer': {...answered('rules.page.3'), 'since_said': 'Taken from the first of February on'},
      };
      addTearDown(() => recorded.remove('odd.words'));
      for (final (page, list) in [
        ('ben.lisinopril', 'ben.list'),
        ('stops.page', 'stops.list'),
        ('taking.page.stopped', 'taking.list'),
        ('rules.page.3', 'rules.list'),
        ('odd.words', 'rules.list'),
        ('rules.page.5', 'rules.list'),
      ]) {
        final its = answered(page), said = [?its['since_said'] as String?, ?its['found'] as String?];
        expect(said, isNotEmpty);
        await tester.pumpWidget(const SizedBox());
        final meds = FakeMeds({'GET medications': list})..has(page: page, lines: 'plan.lines');
        await openPage(tester, meds, its['name'] as String);
        double top(String it) => tester.getTopLeft(find.text(it)).dy;
        final tops = [
          for (final it in [its['dose_said'] as String, ...said, 'Schedule']) top(it),
        ];
        expect(tops, [...tops]..sort(), reason: page);
        final small = Theme.of(tester.element(find.byType(MedPageBody))).textTheme.bodySmall!.fontSize;
        for (final it in said) {
          expect(tester.widget<Text>(find.text(it)).style?.fontSize, small, reason: it);
        }
        await tester.unfold(aboutSaid);
        for (final it in said) {
          expect(find.text(it), findsOneWidget);
        }
      }
    });

    testWidgets("the person's own note is at the top, once; what else is known of it is folded", (tester) async {
      final was = answered('rules.page.6'), own = was['own'] as Map;
      recorded['noted'] = {
        ...recorded['rules.page.6']!,
        'answer': {
          ...was,
          'own': {
            ...own,
            'fields': {...own['fields'] as Map, 'note': 'From  the pharmacy\u200e '}, // as it was typed
          },
        },
      };
      addTearDown(() => recorded.remove('noted'));
      for (final page in ['rules.page.6', 'noted']) {
        await tester.pumpWidget(const SizedBox());
        final meds = FakeMeds({'GET medications': 'rules.list'})..has(page: page, lines: 'plan.lines');
        await openPage(tester, meds, 'Magnesium 200 mg');
        final note = find.text('From the pharmacy');
        expect(tester.getTopLeft(note).dy, lessThan(tester.getTopLeft(find.text('Log a dose')).dy));
        expect(find.text('Oral'), findsNothing);
        await tester.unfold(aboutSaid);
        expect([note.evaluate().length, find.text('Note').evaluate().length], [1, 1]);
        expect(find.text('Oral'), findsOneWidget);
      }
    });

    testWidgets("the person's note on one the records brought is at the top too, with the records' own", (
      tester,
    ) async {
      addTearDown(() => recorded.remove('noted'));
      for (final listed in ['None', 'Take with food']) {
        recorded['noted'] = {
          ...recorded['ben.metformin']!,
          'answer': {
            ...answered('ben.metformin'),
            'change': [
              {'label': 'Route', 'said': 'Oral', 'listed': 'None'},
              {'label': 'Note', 'said': 'Makes me dizzy', 'listed': listed},
            ],
          },
        };
        await tester.pumpWidget(const SizedBox());
        await openPage(tester, bensMeds()..shows['GET medications/c18f8cceb7aa87da'] = 'noted', 'Metformin 500 mg');
        final note = find.text('Makes me dizzy'), records = find.text('In the records: Take with food');
        double top(Finder it) => tester.getTopLeft(it).dy;
        expect(top(note), lessThan(top(find.text('Log a dose'))));
        expect(records, listed == 'None' ? findsNothing : findsOneWidget);
        if (listed != 'None') expect(top(records), greaterThan(top(note)));
        expect([find.text('Oral').evaluate(), find.text('In the records: None').evaluate()], [isEmpty, isEmpty]);
        await tester.unfold(aboutSaid);
        expect([note.evaluate().length, find.text('Note').evaluate().length], [1, 1]);
        expect([find.text('Oral').evaluate().length, find.text('In the records: None').evaluate().length], [1, 1]);
      }
    });

    testWidgets('a logged dose is taken out of the log only once it is meant', (tester) async {
      final meds = bensMeds()..next.add('ben.undone');
      await openPage(tester, meds, 'Metformin 500 mg', unfolds: ['Doses logged']);
      await tester.tapOn(called('Undo: Taken'));
      await tester.tapOn(find.text('Cancel'));
      expect(meds.changes, isEmpty);
      await tester.tapOn(called('Undo: Taken'));
      await tester.tapOn(find.text('Take it out'));
      expect(meds.changes.single.what, 'DELETE doses/2');
      expect(find.text('Undone: the dose is gone from the log.'), findsOneWidget);
    });
  });

  testWidgets("a dose's undo that may be done: the engine's words, and its page is read again", (tester) async {
    final meds = bensMeds()..next.add(FakeMeds.maybe);
    await openPage(tester, meds, 'Metformin 500 mg', unfolds: ['Doses logged']);
    await tester.tapOn(called('Undo: Taken'));
    final asked = meds.times('GET medications/c18f8cceb7aa87da');
    await tester.tapOn(find.text('Take it out'));
    expect(find.text(maybeSaid), findsWidgets); // over the page, and on it once that's closed
    expect(meds.times('GET medications/c18f8cceb7aa87da'), greaterThan(asked));
    expect(meds.changes, hasLength(1));
  });

  group('its schedule', () {
    testWidgets('Remind me, paused, resumed: shown once saved, and what they made of it', (tester) async {
      final semantics = tester.ensureSemantics();
      final meds = planned()..next.add('plan.on');
      await openPage(tester, meds, 'Metformin 500 mg');
      bool on() => tester.widget<Switch>(find.byType(Switch).first).value;
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(find.byType(Switch).first, settles: false);
      expect([on(), find.text(savingSaid).evaluate().length], [false, 1]);
      await tester.tap(find.byType(Switch).first, warnIfMissed: false);
      recorded['on'] = {'status': 200, 'answer': answered('plan.on')};
      meds.has(page: 'plan.page.changed', lines: 'plan.lines.changed');
      meds.shows['GET medications/c18f8cceb7aa87da/schedule'] = 'on';
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(on(), isTrue);
      expect(
        [meds.changes.single.what, meds.changes.single.body],
        [
          'PATCH medications/c18f8cceb7aa87da/schedule/4',
          {'on': true},
        ],
      );
      expect(find.text(done('plan.on')).hitTestable(), findsOneWidget); // scrolled to
      expect(find.textContaining(RegExp('notif', caseSensitive: false)), findsNothing);

      await tester.later();
      meds.next.add('plan.paused');
      recorded['paused'] = {'status': 200, 'answer': answered('plan.paused')};
      meds.shows['GET medications/c18f8cceb7aa87da/schedule'] = 'paused';
      await tester.tapOn(called('Pause Metformin 500 mg: $changedSaid'));
      expect(meds.changes.last.body, {'paused': true});
      expect(called('Resume Metformin 500 mg: '), findsOneWidget);
      await tester.later();
      meds.next.add('plan.resumed');
      await tester.tapOn(called('Resume Metformin 500 mg: '));
      await tester.pump(const Duration(minutes: 10));
      expect(find.text(done('plan.resumed')), findsOneWidget); // no toast
      // Back on the tab it's there still, as it can be about today's doses, until it's closed
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.text(done('plan.resumed')).hitTestable(), findsOneWidget);
      expect(find.text(done('plan.on')), findsNothing); // that was over with the next change
      await tester.tapOn(find.text('OK'));
      expect(find.byType(ToldNotes), findsNothing);
      semantics.dispose();
    });

    testWidgets('paused: said with the sign, and Remove is away from the others', (tester) async {
      final meds = FakeMeds({'GET medications': 'told.list'})..has(page: 'told.page', lines: 'told.lines.paused');
      await openPage(tester, meds, 'Metformin 500 mg');
      final said = find.widgetWithText(Warned, line('told.lines.paused')['state_said'] as String);
      expect(find.descendant(of: said, matching: find.byType(LucideIcon)), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      final resume = tester.getRect(find.widgetWithText(TextButton, 'Resume'));
      final remove = tester.getRect(find.widgetWithText(TextButton, 'Remove'));
      expect([remove.left - resume.right > 48, remove.top], [true, resume.top]);
    });

    for (final (lines, does) in [('told.lines.paused', 'Resume'), ('plan.lines', 'Pause')]) {
      testWidgets('with large letters Remove is on the right still, and not under Change or $does', (tester) async {
        smallPhone(tester, text: 2);
        final meds = FakeMeds({'GET medications': 'told.list'})..has(page: 'told.page', lines: lines);
        await openPage(tester, meds, 'Metformin 500 mg');
        Rect of(String said) => tester.getRect(find.widgetWithText(TextButton, said).first);
        await tester.ensureVisible(find.text(does).first);
        await tester.pumpAndSettle();
        final change = of('Change'), other = of(does), remove = of('Remove');
        expect(change.left, lessThan(60), reason: does);
        expect(remove.right, greaterThan(300), reason: does);
        for (final it in [change, other]) {
          expect(remove.left, greaterThanOrEqualTo(it.right), reason: does);
        }
      });
    }

    testWidgets('with letters larger still Remove has a line of its own, and no word is torn', (tester) async {
      for (final text in [2.3, 3.1]) {
        await tester.pumpWidget(const SizedBox());
        smallPhone(tester, text: text);
        final meds = FakeMeds({'GET medications': 'told.list'})..has(page: 'told.page', lines: 'told.lines.paused');
        await openPage(tester, meds, 'Metformin 500 mg');
        Rect of(String said) => tester.getRect(find.widgetWithText(TextButton, said));
        expect(of('Remove').top, greaterThanOrEqualTo(of('Resume').bottom + 12), reason: '$text');
        expect(of('Remove').right, greaterThan(300), reason: '$text');
        for (final said in ['Change', 'Resume', 'Remove']) {
          final words = tester.renderObject<RenderParagraph>(
            find.descendant(of: find.widgetWithText(TextButton, said), matching: find.byType(RichText)),
          );
          expect(
            words.size.width,
            greaterThanOrEqualTo(words.getMaxIntrinsicWidth(double.infinity) - .5),
            reason: said,
          );
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('"On" while the phone shows none: that is said there too, with the way to change it', (tester) async {
      final phone = FakeReminderPhone()..answer = Allowed.no;
      await openMeds(tester, bensMeds(), reminders: phone);
      world.reminders = (200, answerOf([due('a', '2099-01-01T08:00:00Z')]));
      phone.clock();
      await tester.pumpAndSettle();
      await openIts(tester, 'Metformin 500 mg'); // its own is off
      expect([find.text('Off').evaluate().length, find.byType(BlockedNote).evaluate()], [1, isEmpty]);
      await tester.tapOn(find.byTooltip('Back'));
      await openIts(tester, 'Lisinopril 10 mg');
      expect(find.text('On'), findsOneWidget);
      expect(find.descendant(of: find.byType(BlockedNote), matching: find.text(blockedSaid)), findsOneWidget);
      phone.answer = Allowed.yes;
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(BlockedNote), findsNothing);
    });

    for (final iphone in [true, false]) {
      testWidgets(
        'that reminders wait for the app in another time zone is said on ${iphone ? 'an iPhone' : 'no other phone'}',
        (tester) async {
          final phone = FakeReminderPhone();
          await openMeds(tester, bensMeds(), reminders: phone);
          await openIts(tester, 'Metformin 500 mg'); // its own is off
          expect(find.text(zoneSaid), findsNothing);
          await tester.tapOn(find.byTooltip('Back'));
          await openIts(tester, 'Lisinopril 10 mg');
          expect(find.text(zoneSaid), iphone ? findsOneWidget : findsNothing);
          phone.answer = Allowed.no; // then none come at all
          await appIs(AppLifecycleState.paused);
          await appIs(AppLifecycleState.resumed);
          await tester.pumpAndSettle();
          expect(find.text(zoneSaid), findsNothing);
        },
        variant: TargetPlatformVariant.only(iphone ? TargetPlatform.iOS : TargetPlatform.android),
      );
    }

    testWidgets('and also where none of its reminders is among those last set, which are only so many', (tester) async {
      await openMeds(tester, bensMeds(), reminders: FakeReminderPhone()..answer = Allowed.notAsked);
      expect(find.byType(ReminderNotes), findsNothing);
      await openIts(tester, 'Metformin 500 mg'); // its own is off
      expect(find.byType(BlockedNote), findsNothing);
      await tester.tapOn(find.byTooltip('Back'));
      await openIts(tester, 'Lisinopril 10 mg');
      expect(find.descendant(of: find.byType(BlockedNote), matching: find.text(notAskedSaid)), findsOneWidget);
    });

    testWidgets("it isn't saved: said at the line, which is as it was", (tester) async {
      final meds = planned()..next.add(FakeMeds.lost);
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(find.byType(Switch));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text(brokeSaid), findsOneWidget);
      expect(find.byType(ToldNotes), findsNothing);
    });

    testWidgets('removed only once it is meant; gone already, it says so', (tester) async {
      final meds = planned()..next.add('plan.removed.again');
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(called('Remove Metformin 500 mg: '));
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(planSaid)), findsOneWidget);
      await tester.tapOn(find.text('Cancel'));
      expect(meds.changes, isEmpty);
      await tester.tapOn(called('Remove Metformin 500 mg: '));
      meds.has(page: 'plan.page.removed', lines: 'plan.lines.removed');
      await tester.tapOn(find.descendant(of: find.byType(AlertDialog), matching: find.text('Remove')));
      expect(meds.changes.single.what, 'DELETE medications/c18f8cceb7aa87da/schedule/4');
      expect(find.text(refused('plan.removed.again')), findsOneWidget);
      expect(find.text(planSaid), findsNothing);
    });

    testWidgets('removed: its words, and the page as it is then', (tester) async {
      final meds = planned()..next.add('plan.removed');
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(called('Remove Metformin 500 mg: '));
      meds.has(page: 'plan.page.removed', lines: 'plan.lines.removed');
      await tester.tapOn(find.descendant(of: find.byType(AlertDialog), matching: find.text('Remove')));
      expect(find.text(done('plan.removed')), findsOneWidget);
      expect(find.text(planSaid), findsNothing);
    });

    testWidgets("two people's: an answer that comes after a switch says nothing on the other's", (tester) async {
      final meds = planned()
        ..shows['2 GET medications'] = 'none.list'
        ..next.add('plan.on');
      await openPage(tester, meds, 'Metformin 500 mg', names: ['Ada', 'Ben']);
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(find.byType(Switch), settles: false);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.bySemanticsLabel(RegExp('^Ada')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(ListTile, 'Ben'));
      await tester.pump();
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(find.text('No medications yet'), findsOneWidget);
      expect(find.text(done('plan.on')), findsNothing);
    });
  });

  group("the schedule's form", () {
    Future<void> openForm(WidgetTester tester, FakeMeds meds, {bool isNew = false}) async {
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(isNew ? find.text('Add another schedule') : called('Change Metformin 500 mg: '));
      expect(find.byType(ScheduleForm), findsOneWidget);
      if (!isNew) return;
      await tester.tapOn(find.text('Choose a time'));
      await tester.pickTime(8, 0, 'AM');
    }

    Finder field(int index) => find.byType(TextField).at(index);
    String textIn(WidgetTester tester, int index) => tester.widget<TextField>(field(index)).controller!.text;
    Map<String, Object?> sent(FakeMeds meds) => (meds.changes.last.body as Map).cast<String, Object?>();
    const adds = 'POST medications/c18f8cceb7aa87da/schedule';

    testWidgets('a change starts with the line and sends all of it with what it was', (tester) async {
      final meds = planned()..next.add('plan.changed');
      await openForm(tester, meds);
      expect(find.widgetWithText(ListTile, '8:00 AM'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'tablet'), findsNWidgets(2));
      await tester.tapOn(find.text('Time 1'));
      await tester.pickTime(9, 30, 'AM');
      meds.has(page: 'plan.page.changed', lines: 'plan.lines.changed');
      await tester.tapOn(find.text('Save'));
      expect(meds.changes.single.what, 'PUT medications/c18f8cceb7aa87da/schedule/4');
      expect(sent(meds), {
        'times': [
          {'at': '09:30', 'amount': '1', 'unit': 'tablet'},
          {'at': '18:00', 'amount': '1', 'unit': 'tablet'},
        ],
        'days': ['mo', 'tu', 'we', 'th', 'fr', 'sa', 'su'],
        'from': '2026-12-01',
        'until': null,
        'asneeded': false,
        'usual': {'amount': '', 'unit': ''},
        'on': false,
        'was': line('plan.lines')['was'],
      });
      expect(find.byType(ScheduleForm), findsNothing);
      expect([find.text(done('plan.changed')).evaluate().length, find.text(changedSaid).evaluate().length], [1, 1]);
    });

    testWidgets("a new one: every field, from the engine's own start", (tester) async {
      final meds = planned()..next.add('plan.added');
      await openForm(tester, meds, isNew: true);
      await tester.tapOn(find.text('Time 1'));
      await tester.pickTime(9, 0, 'PM');
      await tester.enterText(field(0), '2');
      await tester.tapOn(find.byTooltip('Choose a unit, at time 1'));
      await tester.tapOn(find.text('tablets').last);
      await tester.tapOn(find.text('Add another time'));
      await tester.pickTime(10, 0, 'PM');
      expect(find.byType(TextField), findsNWidgets(4));
      await tester.tapOn(called('Remove time 2'));
      for (final day in ['Tue', 'Thu', 'Fri', 'Sat', 'Sun']) {
        await tester.tapOn(find.text(day));
      }
      await tester.tapOn(find.text('Until (optional)'));
      await tester.tapOn(find.text('31'));
      await tester.tapOn(find.text('OK'));
      expect(find.text('No end date'), findsOneWidget); // now what takes it away again
      await tester.tapOn(find.text('Save'));
      expect(meds.changes.single.what, adds);
      expect(meds.changes.single.once, hasLength(32));
      expect(sent(meds), {
        'times': [
          {'at': '21:00', 'amount': '2', 'unit': 'tablets'},
        ],
        'days': ['mo', 'we'],
        'from': '2026-12-11',
        'until': '2026-12-31',
        'asneeded': false,
        'usual': {'amount': '', 'unit': ''},
        'on': true,
      });
      expect(find.text(done('plan.added')), findsOneWidget);
    });

    for (final (does, answer) in [('Pause', 'plan.paused'), ('Remove', 'plan.removed')]) {
      testWidgets('what a new one asks for goes once that line gives none any more: $does', (tester) async {
        const asks = 'Schedule saved. If you took the one for 9:00 PM today, mark that one Skipped.';
        recorded['asks'] = {
          'status': 201,
          'answer': {...answered('plan.added'), 'done_said': asks},
        };
        addTearDown(() => recorded.remove('asks'));
        final meds = planned()
          ..has(page: 'plan.page.changed', lines: 'plan.lines.changed')
          ..next.addAll(['asks', 'plan.paused', answer]);
        await openForm(tester, meds, isNew: true);
        await tester.enterText(field(0), '2');
        meds.shows['GET medications/c18f8cceb7aa87da/schedule'] = 'plan.lines.added';
        await tester.tapOn(find.text('Save'));
        expect(find.text(asks), findsOneWidget);
        await tester.tapOn(called('Pause Metformin 500 mg: 1 tablet at 9:30')); // another line
        expect(find.text(asks), findsOneWidget);
        await tester.later();
        await tester.tapOn(called('$does Metformin 500 mg: 2 tablets at 9:00'));
        if (does == 'Remove') await tester.tapOn(find.text('Remove').last);
        expect(meds.changes.last.what, endsWith('/schedule/8'));
        expect(find.text(asks), findsNothing);
      });
    }

    testWidgets('that a schedule was saved goes as its page is left, once it was seen there', (tester) async {
      final meds = planned()..next.add('plan.added');
      await openForm(tester, meds, isNew: true);
      await tester.tapOn(find.text('Save'));
      expect(find.text(scheduleSavedSaid), findsOneWidget);
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.byType(ToldNotes), findsNothing);
      // Saved once its page was left: it's said over the tab, and goes with that
      await openIts(tester, 'Metformin 500 mg');
      await tester.tapOn(find.text('Add another schedule'));
      final hold = meds.holdsChanges = Completer<void>();
      meds.next.add('plan.added');
      await tester.tapOn(find.text('Save'), settles: false);
      for (final page in [ScheduleForm, MedPageBody]) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(page), findsNothing);
      }
      hold.complete();
      meds.holdsChanges = null;
      await tester.pumpAndSettle();
      expect(find.text(scheduleSavedSaid), findsOneWidget);
      await tester.goes('Labs');
      await tester.goes('Medicines');
      expect(find.byType(ToldNotes), findsNothing);
    });

    testWidgets('what can ask for something on the day stays on the tab, also once that was left, until it is closed', (
      tester,
    ) async {
      const more = "Schedule saved. It counts from tomorrow: today's dose is already logged.";
      recorded['more'] = {
        'status': 201,
        'answer': {...answered('plan.added'), 'done_said': more},
      };
      addTearDown(() => recorded.remove('more'));
      final meds = planned()..next.add('more');
      await openForm(tester, meds, isNew: true);
      await tester.tapOn(find.text('Save'));
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.text(more).hitTestable(), findsOneWidget);
      await tester.goes('Labs');
      await tester.goes('Medicines');
      expect(find.text(more).hitTestable(), findsOneWidget);
      await tester.tapOn(find.text('OK'));
      expect(find.byType(ToldNotes), findsNothing);
    });

    testWidgets('and any of it goes once the medication is not in the records any more', (tester) async {
      const more = "Schedule saved. It counts from tomorrow: today's dose is already logged.";
      recorded['more'] = {
        'status': 201,
        'answer': {...answered('plan.added'), 'done_said': more},
      };
      recorded['gone'] = {
        'status': 404,
        'answer': {'detail': 'That medication is not here any more.'},
      };
      addTearDown(() => ['more', 'gone'].forEach(recorded.remove));
      final meds = planned()..next.add('more');
      await openForm(tester, meds, isNew: true);
      await tester.tapOn(find.text('Save'));
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.text(more), findsOneWidget);
      // One that the list has not got to yet is still there
      final list = recorded['plan.list']!, was = list['answer'];
      addTearDown(() => list['answer'] = was);
      list['answer'] = {...answered('plan.list'), 'now': const <Object>[], 'today': const <Object>[]};
      Future<void> again() async {
        await appIs(AppLifecycleState.inactive);
        await appIs(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
      }

      await again();
      expect(find.text(more), findsOneWidget);
      meds.shows['GET medications/c18f8cceb7aa87da'] = 'gone';
      await again();
      expect(find.text(more), findsNothing);
    });

    testWidgets('a new one has no time until one is chosen, and says how the medicine is taken', (tester) async {
      final meds = planned()..next.addAll(['plan.no.times', 'plan.added']);
      await openPage(tester, meds, 'Metformin 500 mg');
      final directions = answered('plan.page')['dose_said'] as String;
      await tester.tapOn(find.text('Add another schedule'));
      expect(find.descendant(of: find.byType(ScheduleForm), matching: find.text(directions)), findsOneWidget);
      expect([find.text('Time 1').evaluate(), find.text('Add another time').evaluate()], [isEmpty, isEmpty]);
      await tester.tapOn(find.text('Save'));
      expect(sent(meds)['times'], isEmpty);
      expect(find.text(refused('plan.no.times')), findsOneWidget);
      await tester.tapOn(find.text('Choose a time'));
      await tester.pickTime(8, 0, 'PM');
      await tester.enterText(field(0), '1');
      await tester.enterText(field(1), 'tablet');
      await tester.tapOn(find.text('Save'));
      expect(sent(meds)['times'], [
        {'at': '20:00', 'amount': '1', 'unit': 'tablet'},
      ]);
    });

    testWidgets('Until opens on today, never on the day it starts', (tester) async {
      final fresh = answered('plan.lines')['new'] as Map, was = fresh['from'];
      addTearDown(() => fresh['from'] = was);
      fresh['from'] = '2025-11-07';
      await openForm(tester, planned(), isNew: true);
      await tester.tapOn(find.text('Until (optional)'));
      final asked = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog)).initialDate;
      expect(asked, DateTime(2026, 12, 11)); // the engine's day
    });

    testWidgets('another time has the amount and the unit of the one above, to be changed', (tester) async {
      smallPhone(tester, text: 2);
      final meds = planned()..next.add('plan.added');
      await openForm(tester, meds, isNew: true);
      Future<void> another() async {
        await tester.tapOn(find.text('Add another time'));
        await tester.tapOn(find.text('OK'));
      }

      await tester.enterText(field(0), '2,5');
      await tester.enterText(field(1), 'drops');
      await another();
      expect([textIn(tester, 2), textIn(tester, 3)], ['2,5', 'drops']); // as it was typed: the engine reads it
      await tester.enterText(field(2), '1');
      await another();
      expect(textIn(tester, 4), '1');
      // Each is its own from then on
      await tester.enterText(field(0), '7');
      expect([textIn(tester, 2), textIn(tester, 4)], ['1', '1']);
      // One that's cleared stays so, and there's nothing for the next to take over
      await tester.enterText(field(4), '');
      await another();
      expect([textIn(tester, 0), textIn(tester, 2), textIn(tester, 4), textIn(tester, 6)], ['7', '1', '', '']);
      await tester.tapOn(find.text('Save'));
      expect([for (final time in sent(meds)['times'] as List) (time as Map)['amount']], ['7', '1', '', '']);
    });

    testWidgets('another time is scrolled to, as nobody typed its amount', (tester) async {
      smallPhone(tester, text: 2);
      await openForm(tester, planned(), isNew: true);
      // Tapped at the bottom of the screen, where the new time comes in its place
      final adds = find.text('Add another time');
      await Scrollable.ensureVisible(tester.element(adds), alignment: 1);
      await tester.pumpAndSettle();
      final below = tester.getTopLeft(adds).dy;
      await tester.tap(adds);
      await tester.pumpAndSettle();
      await tester.tapOn(find.text('OK'));
      expect(field(2).hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text('Time 2')).dy, lessThan(below));
    });

    testWidgets('an amount taken over from the time above goes as its unit is another; one that was typed stays', (
      tester,
    ) async {
      await openForm(tester, planned(), isNew: true);
      Future<void> another() async {
        await tester.tapOn(find.text('Add another time'));
        await tester.tapOn(find.text('OK'));
      }

      Future<void> picks(int time, String unit) async {
        await tester.tapOn(find.byTooltip('Choose a unit, at time $time'));
        await tester.tapOn(find.text(unit).last);
      }

      await tester.enterText(field(0), '500');
      await picks(1, 'puffs');
      expect(textIn(tester, 0), '500'); // the person's own
      await another();
      await picks(2, 'puffs'); // the same one
      expect(textIn(tester, 2), '500');
      await picks(2, 'tablets');
      expect([textIn(tester, 0), textIn(tester, 2), textIn(tester, 3)], ['500', '', 'tablets']);
      await tester.enterText(field(2), '1');
      await picks(2, 'ml');
      expect(textIn(tester, 2), '1');
      // The unit typed, too
      await another();
      await tester.enterText(field(5), 'mg');
      expect([textIn(tester, 2), textIn(tester, 4)], ['1', '']);
      // Edited, it's the person's
      await another();
      await tester.enterText(field(6), '2');
      await another();
      await tester.enterText(field(8), '3');
      await tester.enterText(field(9), 'drops');
      expect([textIn(tester, 6), textIn(tester, 8)], ['2', '3']);
    });

    testWidgets('another time starts at the next full hour', (tester) async {
      await openForm(tester, planned(), isNew: true);
      final before = DateTime.now();
      await tester.tapOn(find.text('Add another time'));
      final asks = tester.widget<TimePickerDialog>(find.byType(TimePickerDialog)).initialTime;
      expect([nextHour(before), nextHour(DateTime.now())], contains(asks));
      expect(asks.minute, 0);
      expect(nextHour(DateTime(2026, 12, 11, 18, 37)), const TimeOfDay(hour: 19, minute: 0));
      expect(nextHour(DateTime(2026, 12, 11, 23, 5)), const TimeOfDay(hour: 0, minute: 0));
    });

    testWidgets("a new one reminds as the engine starts it, right under its times; one that's there keeps its own", (
      tester,
    ) async {
      final meds = planned()..next.add('plan.added');
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(find.text('Add another schedule'));
      bool on() => tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Remind me').last).value;
      double top(String text) => tester.getTopLeft(find.text(text).last).dy;
      expect(on(), isTrue);
      expect([top('Remind me') > top('Choose a time'), top('Remind me') < top('Days')], [true, true]);
      await tester.tapOn(find.text('Cancel')); // nothing was changed, so nothing is asked
      expect(find.byType(ScheduleForm), findsNothing);
      await tester.tapOn(find.text('Add another schedule'));
      await tester.tapOn(find.text('Remind me').last);
      await tester.tapOn(find.text('Save'));
      expect(sent(meds)['on'], isFalse);
      await tester.tapOn(called('Change Metformin 500 mg: '));
      expect(on(), isFalse);
    });

    testWidgets('as needed: the usual amount instead of times, and no reminder to set', (tester) async {
      final meds = planned()..next.add('plan.added');
      await openForm(tester, meds, isNew: true);
      await tester.tapOn(find.text('As needed'));
      expect([find.text('Time 1').evaluate(), find.text('Remind me').hitTestable().evaluate()], [isEmpty, isEmpty]);
      await tester.enterText(field(0), '2');
      await tester.enterText(field(1), 'puffs');
      await tester.tapOn(find.text('Save'));
      expect(
        [sent(meds)['asneeded'], sent(meds)['usual']],
        [
          true,
          {'amount': '2', 'unit': 'puffs'},
        ],
      );
    });

    for (final (answer, below, above) in [
      ('plan.no.times', 'Unit', 'Add another time'),
      ('plan.no.amount', 'Unit', 'Add another time'),
      ('plan.no.days', 'Sun', 'From'),
      ('plan.no.from', 'From', 'Until (optional)'),
      ('plan.no.until', 'Until (optional)', 'Save'),
    ]) {
      testWidgets('refused ($answer): said at its field, where one sees it, and nothing typed is lost', (tester) async {
        final meds = planned()..next.addAll([answer, 'plan.changed']);
        await openForm(tester, meds);
        await tester.enterText(field(0), '0');
        await tester.tapOn(find.text('Save'));
        final said = find.text(refused(answer));
        expect(said.hitTestable(), findsOneWidget);
        double top(String text) => tester.getTopLeft(find.text(text).last).dy;
        expect(tester.getTopLeft(said).dy, allOf(greaterThan(top(below)), lessThan(top(above))));
        expect(find.widgetWithText(TextField, '0'), findsOneWidget);
        expect(sent(meds)['times'], contains(containsPair('amount', '0')));
        await tester.tapOn(find.text('Save'));
        expect([find.byType(ScheduleForm).evaluate(), meds.changes.length], [isEmpty, 2]);
      });
    }

    testWidgets('a very small amount is in the form as it was typed, never as 2.5e-5', (tester) async {
      final small = LineFields(((answered('small.lines.saved')['lines'] as List).single as Map).cast());
      expect(small.times.single.amount, '0.000025');
      final least = LineFields({
        ...((answered('small.lines.saved')['lines'] as List).single as Map).cast<String, Object?>(),
        'times': [
          {'at': '08:00', 'amount': 0.000001, 'unit': 'mg'},
        ],
      });
      expect(least.times.single.amount, '0.000001'); // the least the engine keeps
    });

    testWidgets('with more decimals than are kept: the engine says so at its field', (tester) async {
      final meds = planned()..next.add('small.refused');
      await openForm(tester, meds);
      await tester.enterText(field(0), '0.0000025');
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('small.refused')).hitTestable(), findsOneWidget);
      expect(find.widgetWithText(TextField, '0.0000025'), findsOneWidget);
    });

    testWidgets('a comma for the decimals goes as typed: the engine reads it', (tester) async {
      final meds = planned()..next.add('plan.changed');
      await openForm(tester, meds);
      await tester.enterText(field(0), '0,5');
      await tester.tapOn(find.text('Save'));
      expect(sent(meds)['times'], contains(containsPair('amount', '0,5')));
    });

    for (final (answer, typedIn, below, above) in [
      ('comma.first', 0, 'Time 1', 'Time 2'),
      ('comma.second', 2, 'Time 2', 'Add another time'),
      ('comma.usual', 0, 'Usual amount (optional)', 'Days'),
    ]) {
      testWidgets("an amount that may be two isn't guessed ($answer): the engine says how to write it, at its field", (
        tester,
      ) async {
        final meds = planned()..next.addAll([answer, 'plan.changed']);
        await openForm(tester, meds);
        if (answer == 'comma.usual') await tester.tapOn(find.text('As needed'));
        await tester.enterText(field(typedIn), '1,250');
        await tester.tapOn(find.text('Save'));
        expect(jsonEncode(sent(meds)), contains('"1,250"'));
        final said = find.text(refused(answer));
        expect(said.hitTestable(), findsOneWidget);
        double top(String text) => tester.getTopLeft(find.text(text).last).dy;
        expect(tester.getTopLeft(said).dy, allOf(greaterThan(top(below)), lessThan(top(above))));
        await tester.enterText(field(typedIn), '1.250');
        await tester.tapOn(find.text('Save'));
        expect([meds.changes.length, find.byType(ScheduleForm).evaluate()], [2, isEmpty]);
      });
    }

    testWidgets('a refused amount is said of no other dose: not once a time is removed, nor as needed', (tester) async {
      final said = find.text(refused('comma.second'));
      final meds = planned()..next.addAll(['comma.second', 'comma.second']);
      await openForm(tester, meds);
      await tester.enterText(field(2), '1,250');
      await tester.tapOn(find.text('Save'));
      expect(said, findsOneWidget);
      await tester.tapOn(find.text('As needed'));
      expect(said, findsNothing);
      await tester.tapOn(find.text('As needed'));
      await tester.tapOn(find.text('Save'));
      expect(said, findsOneWidget);
      await tester.tapOn(find.text('Remove').first);
      expect([said.evaluate(), find.text('1,250').evaluate().length], [isEmpty, 1]);
    });

    testWidgets("a full phone's no to a new line is said as it is, though the schedule can't be read either", (
      tester,
    ) async {
      const full = "There isn't enough space on this phone. Free some space and try again.";
      recorded['full'] = {
        'status': 507,
        'answer': {'detail': full},
      };
      final meds = planned();
      await openForm(tester, meds, isNew: true);
      meds.next.add(() {
        meds.shows['GET medications/c18f8cceb7aa87da/schedule'] = FakeMeds.lost;
        return 'full';
      });
      await tester.tapOn(find.text('Save'));
      expect([find.text(full).evaluate().length, find.text(brokeSaid).evaluate()], [1, isEmpty]);
    });

    testWidgets('a line without a start says so, and goes back without one', (tester) async {
      final meds = planned()
        ..has(page: 'nostart.page', lines: 'nostart.lines')
        ..next.add('nostart.saved');
      await openForm(tester, meds);
      expect([find.text('No start date').evaluate().length, find.text('No end date').evaluate().length], [1, 1]);
      await tester.tapOn(find.text('Remind me').last);
      await tester.tapOn(find.text('Save'));
      expect(sent(meds), allOf(containsPair('from', null), containsPair('until', null), containsPair('on', true)));
      expect(find.text(done('nostart.saved')), findsOneWidget);
    });

    testWidgets('the usual amount refused is said there', (tester) async {
      final meds = planned()..next.add('plan.no.usual');
      await openForm(tester, meds);
      await tester.tapOn(find.text('As needed'));
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('plan.no.usual')).hitTestable(), findsOneWidget);
    });

    testWidgets('changed meanwhile: how it is now; saved again, it replaces that', (tester) async {
      final meds = planned()..next.addAll(['plan.changed.meanwhile', 'plan.changed']);
      await openForm(tester, meds);
      await tester.enterText(field(0), '3');
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('plan.changed.meanwhile')).hitTestable(), findsOneWidget);
      expect(find.text(changedSaid), findsOneWidget);
      expect(find.widgetWithText(TextField, '3'), findsOneWidget);
      await tester.tapOn(find.text('Save'));
      expect(sent(meds)['was'], line('plan.changed.meanwhile')['was']);
      expect(sent(meds)['was'], isNot(line('plan.lines')['was']));
    });

    testWidgets('removed meanwhile: it says so and keeps what was typed', (tester) async {
      final meds = planned()..next.add('plan.removed.again');
      await openForm(tester, meds);
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('plan.removed.again')).hitTestable(), findsOneWidget);
    });

    testWidgets('Save tapped twice is one', (tester) async {
      final meds = planned()..next.add('plan.added');
      await openForm(tester, meds, isNew: true);
      final hold = meds.holds = Completer<void>();
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      final save = tester.getCenter(find.text('Save'));
      await tester.tapAt(save);
      await tester.tapAt(save);
      await tester.pump();
      expect([find.text('Saving…').evaluate().length, find.byType(ScheduleForm).evaluate().length], [1, 1]);
      await tester.tapAt(save);
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(meds.changes, hasLength(1));
    });

    group('an answer that got lost', () {
      testWidgets('to a new line that is there: not sent again; the page shows it', (tester) async {
        final meds = planned();
        await openForm(tester, meds, isNew: true);
        meds.next.add(() {
          meds.has(page: 'plan.page.added', lines: 'plan.lines.added');
          return FakeMeds.lost;
        });
        await tester.tapOn(find.text('Save'));
        expect([find.byType(ScheduleForm).evaluate(), meds.changes.length], [isEmpty, 1]);
        expect(find.text(line('plan.lines.added', 1)['said'] as String), findsOneWidget);
        expect(find.text(brokeSaid), findsOneWidget);
        expect(find.text(done('plan.added')), findsNothing);
      });

      testWidgets("to one that isn't: it says so, and goes again the same", (tester) async {
        final meds = planned()..next.addAll([FakeMeds.lost, 'plan.added']);
        await openForm(tester, meds, isNew: true);
        await tester.tapOn(find.text('Save'));
        expect(find.text(brokeSaid).hitTestable(), findsOneWidget);
        await tester.tapOn(find.text('Save'));
        final [first, second] = meds.changes;
        expect([second.once, second.body], [first.once, first.body]);
        expect(find.byType(ScheduleForm), findsNothing);
      });

      testWidgets('it may be saved, and the page shows it: what is said is the same', (tester) async {
        final meds = planned();
        await openForm(tester, meds, isNew: true);
        meds.next.add(() {
          meds.has(page: 'plan.page.added', lines: 'plan.lines.added');
          return FakeMeds.maybe;
        });
        await tester.tapOn(find.text('Save'));
        expect([find.byType(ScheduleForm).evaluate(), meds.changes.length], [isEmpty, 1]);
        expect([find.text(maybeSaid).evaluate().length, find.text(brokeSaid).evaluate()], [1, isEmpty]);
      });

      testWidgets("it may be saved, and the schedule can't be read: the same, and leaving does not say it isn't", (
        tester,
      ) async {
        final meds = planned();
        await openForm(tester, meds, isNew: true);
        await tester.enterText(field(0), '2');
        meds.next.add(() {
          meds.shows['GET medications/c18f8cceb7aa87da/schedule'] = FakeMeds.lost;
          return FakeMeds.maybe;
        });
        for (var n = 0; n < 2; n++) {
          await tester.tapOn(find.text('Save'));
          expect([find.text(maybeSaid).evaluate().length, find.text(brokeSaid).evaluate()], [1, isEmpty]);
        }
        expect(meds.changes, hasLength(1));
        await tester.tapOn(find.byTooltip('Back').last);
        expect(find.text(mayBeTyped), findsOneWidget);
      });

      testWidgets('to a change, and the next one is refused: both are said, and leaving says that it may be saved', (
        tester,
      ) async {
        final meds = planned()..next.addAll([FakeMeds.maybe, 'plan.no.days']);
        await openForm(tester, meds);
        await tester.enterText(field(0), '2');
        await tester.tapOn(find.text('Save'));
        expect(find.text(maybeSaid), findsOneWidget);
        await tester.tapOn(find.text('Save'));
        expect([find.text(maybeSaid).evaluate().length, find.text(refused('plan.no.days')).evaluate().length], [1, 1]);
        await tester.tapOn(find.byTooltip('Back').last);
        expect([find.text(mayBeTyped).evaluate().length, find.text(notTyped).evaluate()], [1, isEmpty]);
      });

      testWidgets('or is on its way: leaving says that it may be saved', (tester) async {
        final meds = planned()..next.add('plan.changed');
        await openForm(tester, meds);
        await tester.enterText(field(0), '2');
        final hold = meds.holdsChanges = Completer<void>();
        await tester.pumpAndSettle(); // the field just typed in scrolls to itself first
        await tester.tapOn(find.text('Save'), settles: false);
        await tester.tap(find.byTooltip('Back').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect([find.text(mayBeTyped).evaluate().length, find.text(notTyped).evaluate()], [1, isEmpty]);
        hold.complete();
        await tester.pumpAndSettle();
      });

      testWidgets("and the schedule can't be read either: nothing is sent until it can", (tester) async {
        final meds = planned();
        await openForm(tester, meds, isNew: true);
        const schedule = 'GET medications/c18f8cceb7aa87da/schedule';
        meds.next.add(() {
          meds.shows[schedule] = FakeMeds.lost;
          return FakeMeds.lost;
        });
        await tester.tapOn(find.text('Save'));
        await tester.tapOn(find.text('Save'));
        expect([meds.changes.length, find.text(brokeSaid).evaluate().length], [1, 1]);
        meds.shows[schedule] = 'plan.lines.added';
        await tester.tapOn(find.text('Save'));
        expect([meds.changes.length, find.byType(ScheduleForm).evaluate()], [1, isEmpty]);
      });

      testWidgets('and it is left without saving as the schedule is read: not sent again', (tester) async {
        final meds = planned()..next.addAll([FakeMeds.lost, 'plan.added']);
        await openForm(tester, meds, isNew: true);
        await tester.enterText(field(0), '2');
        meds.shows['GET medications/c18f8cceb7aa87da/schedule'] = FakeMeds.lost;
        await tester.tapOn(find.text('Save'));
        meds
          ..shows['GET medications/c18f8cceb7aa87da/schedule'] = 'plan.lines'
          ..readingsOf = 'GET medications/c18f8cceb7aa87da/schedule'
          ..readings = [];
        await tester.ensureVisible(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pump();
        await tester.tap(find.byTooltip('Back').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.reads(find.text('Leave'));
        await tester.tap(find.text('Leave'));
        await tester.pump();
        final reading = meds.readings!.first;
        meds.readings = null;
        reading.complete();
        await tester.pumpAndSettle();
        expect([meds.changes.length, find.byType(ScheduleForm).evaluate()], [1, isEmpty]);
      });

      testWidgets('to a change: the very same goes again', (tester) async {
        final meds = planned()..next.addAll([FakeMeds.lost, 'plan.changed.again']);
        await openForm(tester, meds);
        await tester.enterText(field(0), '3');
        await tester.tapOn(find.text('Save'));
        expect(find.text(brokeSaid).hitTestable(), findsOneWidget);
        await tester.tapOn(find.text('Save'));
        expect(jsonEncode(meds.changes[1].body), jsonEncode(meds.changes[0].body));
        expect(find.text(done('plan.changed.again')), findsOneWidget);
      });
    });

    testWidgets('left with something typed: asked first; with nothing, not', (tester) async {
      final meds = planned();
      await openForm(tester, meds);
      await tester.tapOn(find.text('Cancel'));
      expect(find.byType(ScheduleForm), findsNothing);
      await tester.tapOn(called('Change Metformin 500 mg: '));
      await tester.enterText(field(0), '3');
      await tester.tapOn(find.text('Cancel'));
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '3'), findsOneWidget);
      await tester.enterText(field(0), '1'); // as it was
      await tester.pump();
      await tester.tapOn(find.text('Cancel'));
      expect([find.byType(ScheduleForm).evaluate(), meds.changes], [isEmpty, isEmpty]);
    });

    testWidgets('midnight, a new zone and a lock take nothing that was typed', (tester) async {
      final semantics = tester.ensureSemantics();
      final meds = planned();
      await openForm(tester, meds);
      await tester.enterText(field(0), '3');
      asker.answer = null;
      await appIs(AppLifecycleState.paused);
      world
        ..zone = 'Asia/Tokyo'
        ..now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Sanguity is locked'), findsOneWidget);
      expect(find.semantics.byLabel(RegExp('Metformin|tablet')), findsNothing);
      asker.answer = Asked.yes;
      await tester.tapOn(find.text('Unlock'));
      expect(find.widgetWithText(TextField, '3'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('left before the answer came: saved all the same, and said on the page', (tester) async {
      final meds = planned()..next.add('plan.changed');
      await openForm(tester, meds);
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(find.text('Save'), settles: false);
      await tester.tap(find.text('Cancel'), warnIfMissed: false);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleForm), findsNothing);
      expect(find.text(done('plan.changed')), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget); // not one page too many gone
    });

    testWidgets('each change says so to the reminders; one refused does not', (tester) async {
      var told = 0;
      final meds = planned()..next.addAll(['plan.no.days', FakeMeds.lost, 'plan.changed']);
      await openMeds(tester, meds);
      final api = Meds(engine, 1);
      final schedule = Schedule(answered('plan.lines'));
      final reminders = _Counted(() => told++);
      addTearDown(reminders.dispose);
      final form = ScheduleForm(
        meds: api,
        med: (key: 'c18f8cceb7aa87da', name: 'Metformin 500 mg'),
        schedule: schedule,
        line: schedule.lines.single,
        told: ToldList(),
        reminders: reminders,
      );
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(body: SingleChildScrollView(child: form)),
              ),
            ),
      );
      await tester.pumpAndSettle();
      await tester.tapOn(find.text('Save'));
      expect(told, 0);
      await tester.tapOn(find.text('Save'));
      expect(told, 1); // its answer got lost, so it may have been saved
      await tester.tapOn(find.text('Save'));
      expect(told, 2);
    });
  });

  group("a dose's form", () {
    Future<void> openForm(WidgetTester tester, FakeMeds meds) async {
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(find.text('Log a dose'));
      expect(find.text('Which dose'), findsOneWidget);
    }

    Map<String, Object?> sent(FakeMeds meds) => (meds.changes.last.body as Map).cast<String, Object?>();
    Map<String, Object?> log(String page) => (answered(page)['log'] as Map).cast<String, Object?>();

    testWidgets("one of yesterday's that's open says that one was logged in another time zone", (tester) async {
      await openForm(tester, bensMeds()..has(page: 'flight.page.next', lines: 'flight.lines'));
      expect(saying('Dec 11, 2026\nYou logged one yesterday at 6:00 PM (8:00 AM Tokyo time).'), findsOneWidget);
    });

    testWidgets("today's: one tap on Save; its words stay, with a way to take it back", (tester) async {
      final meds = bensMeds()..next.addAll(['ben.page.today', 'ben.undone']);
      await openForm(tester, meds);
      expect(find.text('Dec 11, 2026'), findsOneWidget);
      meds.has(page: 'ben.metformin.logged', lines: 'ben.metformin.schedule');
      await tester.tapOn(find.text('Save'));
      expect(sent(meds), {'dose': (log('ben.metformin')['dose'] as Map)['id'], 'state': 'taken', 'seen': isEmpty});
      expect(meds.changes.single.once, hasLength(32));
      expect(find.text('Which dose'), findsNothing);
      expect(find.text(answered('ben.page.today')['logged_said'] as String), findsOneWidget);
      await tester.tapOn(find.widgetWithText(TextButton, 'Undo').first);
      expect(meds.changes.last.what, 'DELETE doses/9');
      expect(find.text(answered('ben.page.today')['logged_said'] as String), findsNothing);
    });

    testWidgets("yesterday's that is still open, and another of yesterday's with its time", (tester) async {
      final meds = bensMeds()
        ..next.addAll(['ben.page.yesterday', 'ben.page.when', 'ben.page.early', 'ben.page.yesterday']);
      await openForm(tester, meds);
      await tester.tapOn(saying('Yesterday · 6:00 PM · 1 tablet'));
      await tester.tapOn(find.text('Save'));
      final yesterday = log('ben.metformin')['yesterday'] as Map;
      expect(
        [sent(meds)['dose'], sent(meds)['seen']],
        [
          ((yesterday['open'] as List).single as Map)['id'],
          [2],
        ],
      );

      await tester.tapOn(find.text('Log a dose'));
      await tester.tapOn(find.text('Yesterday, another dose'));
      await tester.tapOn(find.text('Skipped'));
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('ben.page.when')).hitTestable(), findsOneWidget);
      await tester.tapOn(find.text('Time'));
      await tester.pickTime(5, 15, 'PM');
      await tester.later();
      await tester.tapOn(find.text('Save'));
      expect(sent(meds), {
        'dose': yesterday['id'],
        'state': 'skipped',
        'seen': [2],
        'at': '17:15',
      });
      expect(find.text(refused('ben.page.early')), findsOneWidget);
      await tester.later();
      await tester.tapOn(find.text('No time'));
      await tester.tapOn(find.text('Save'));
      expect(sent(meds).containsKey('at'), isFalse);
    });

    testWidgets('others came in between: said, and only a later tap logs it, knowing of them', (tester) async {
      final meds = bensMeds()..next.addAll(['ben.page.unseen', 'ben.page.today']);
      await openForm(tester, meds);
      meds.has(page: 'ben.metformin.logged', lines: 'ben.metformin.schedule');
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('ben.page.unseen')).hitTestable(), findsOneWidget);
      await tester.tap(find.text('Save')); // the second of a double tap
      await tester.pump();
      expect(meds.changes, hasLength(1));
      await tester.later();
      await tester.tapOn(find.text('Save'));
      expect(
        [meds.changes.length, sent(meds)['seen']],
        [
          2,
          [9],
        ],
      );
      expect(meds.changes[1].once, isNot(meds.changes[0].once));
    });

    group('left open over midnight', () {
      const med = 'Metformin 500 mg', itsNow = "It's Dec 12 now. Choose which dose it was.";
      const key = 'GET medications/c18f8cceb7aa87da';

      /// The form at 23:59:00, on the phone's clock.
      Future<FakeMeds> openLate(WidgetTester tester) async {
        final start = tester.binding.clock.now();
        final meds = since();
        await openPage(
          tester,
          meds,
          med,
          now: () => DateTime(2026, 12, 11, 23, 59).add(tester.binding.clock.now().difference(start)),
        );
        await tester.tapOn(find.text('Log a dose'));
        return meds;
      }

      void isNextDay(FakeMeds meds) => meds.shows
        ..['GET medications'] = 'since.list.newday'
        ..[key] = 'since.page.newday';

      /// "Today" is the 12th, and what's sent is what the engine took for it.
      Future<void> logsTheNewDays(WidgetTester tester, FakeMeds meds) async {
        await tester.tapOn(find.text('Today').last);
        expect(find.text(itsNow), findsNothing);
        await tester.later();
        meds.next.add('since.form.newday');
        await tester.tapOn(find.text('Save'));
        expect(meds.changes.last.body, recorded['since.form.newday']!['body']);
      }

      testWidgets('no dose is chosen then, what else was is kept, and it says why', (tester) async {
        final meds = await openLate(tester);
        await tester.tapOn(find.text('Time'));
        await tester.pickTime(12, 5, 'AM');
        isNextDay(meds);
        await tester.pump(const Duration(seconds: 61));
        await tester.pumpAndSettle();
        expect(find.text(itsNow).hitTestable(), findsOneWidget);
        expect([find.text('Dec 12, 2026').evaluate().length, find.text('12:05 AM').evaluate().length], [1, 1]);
        await tester.tapOn(find.text('Save'));
        expect([meds.changes, find.text(itsNow).evaluate().length], [isEmpty, 1]);
        await logsTheNewDays(tester, meds);
      });

      for (final (what, answer, more) in [
        ('without a time', 'since.form.late', null),
        ('with one', 'since.form.late.at', 5),
      ]) {
        testWidgets('Save before it has heard of the new day, $what: nothing is sent for the old one', (tester) async {
          final meds = since();
          await openPage(tester, meds, med);
          await tester.tapOn(find.text('Log a dose'));
          await tester.tapOn(find.text('Time'));
          await tester.pickTime(12, more ?? 5, 'AM');
          if (more == null) await tester.tapOn(find.text('No time'));
          isNextDay(meds);
          meds.next.add(answer); // as the engine answers the old one
          await tester.tapOn(find.text('Save'));
          expect([meds.changes, find.text(itsNow).evaluate().length], [isEmpty, 1]);
          meds.next.clear();
          if (more != null) await logsTheNewDays(tester, meds);
        });
      }

      testWidgets('midnight comes between the look and the dose: the refusal asks which', (tester) async {
        final meds = since();
        await openPage(tester, meds, med);
        await tester.tapOn(find.text('Log a dose'));
        meds.next.add(() {
          isNextDay(meds);
          return 'since.form.late';
        });
        await tester.tapOn(find.text('Save'));
        expect(find.text(itsNow), findsOneWidget);
        expect(find.text(refused('since.form.late')), findsNothing);
      });

      testWidgets('in a time zone where it is the next day already', (tester) async {
        final meds = since();
        await openPage(tester, meds, med);
        await tester.tapOn(find.text('Log a dose'));
        isNextDay(meds);
        engine.onZone!();
        await tester.pumpAndSettle();
        expect(find.text(itsNow), findsOneWidget);
      });

      /// "Log a dose" with 12:05 AM given; the new day comes, but not before the test lets each reading of the page come.
      Future<FakeMeds> openWithTime(WidgetTester tester) async {
        final meds = since();
        await openPage(tester, meds, med);
        await tester.tapOn(find.text('Log a dose'));
        await tester.tapOn(find.text('Time'));
        await tester.pickTime(12, 5, 'AM');
        await tester.ensureVisible(find.text('Save'));
        await tester.pumpAndSettle();
        meds.next.add('since.form.late.at');
        return meds
          ..readingsOf = key
          ..readings = [];
      }

      Future<void> comes(WidgetTester tester, Completer<void> reading) async {
        reading.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }

      testWidgets("Save right as the new day comes, the form's own look answered first: nothing is sent", (
        tester,
      ) async {
        final meds = await openWithTime(tester);
        isNextDay(meds);
        engine.onZone!();
        await tester.pump();
        final [behind, look] = [...meds.readings!];
        await tester.tap(find.text('Save'));
        await tester.pump();
        final save = meds.readings!.last;
        expect(save, isNot(same(look)));
        for (final reading in [behind, look, save]) {
          await comes(tester, reading);
        }
        meds.readings = null;
        await tester.pumpAndSettle();
        expect([meds.changes, find.text(itsNow).evaluate().length], [isEmpty, 1]);
      });

      testWidgets("Save's own older reading answered last: nothing is sent, and the new day stays", (tester) async {
        final meds = await openWithTime(tester);
        await tester.tap(find.text('Save'));
        await tester.pump();
        final save = meds.readings!.single;
        isNextDay(meds);
        engine.onZone!();
        await tester.pump();
        final [_, behind, look] = [...meds.readings!];
        for (final reading in [behind, look, save]) {
          await comes(tester, reading);
        }
        meds.readings = null;
        await tester.pumpAndSettle();
        expect([meds.changes, find.text(itsNow).evaluate().length], [isEmpty, 1]);
        meds.next.clear();
        await logsTheNewDays(tester, meds);
      });

      testWidgets('the day ends as it is sent: the engine refuses it, and it asks which', (tester) async {
        final meds = await openWithTime(tester);
        meds
          ..readings = null
          ..next.clear()
          ..next.add(() {
            isNextDay(meds);
            return 'since.form.late.at';
          });
        await tester.tapOn(find.text('Save'));
        expect(meds.changes.single.body, recorded['since.form.late.at']!['body']);
        expect([find.text(itsNow).evaluate().length, find.text('12:05 AM').evaluate().length], [1, 1]);
        expect(find.text(refused('since.form.late.at')), findsNothing);
      });

      testWidgets('refused for the new day, and the page cannot be read: it does not say that today shows again', (
        tester,
      ) async {
        final meds = await openWithTime(tester);
        meds
          ..readings = null
          ..next.clear()
          ..next.add(() {
            meds.shows[key] = FakeMeds.lost;
            return 'since.form.late.at';
          });
        await tester.tapOn(find.text('Save'));
        expect(find.text(refused('since.form.late.at')), findsNothing);
        expect(find.text("Nothing was logged. The day's list has changed."), findsOneWidget);
        isNextDay(meds);
        await tester.later();
        await tester.tapOn(find.text('Save'));
        expect([meds.changes.length, find.text(itsNow).evaluate().length], [1, 1]);
      });

      testWidgets('left then, with nothing chosen by the person: not asked about', (tester) async {
        final meds = since();
        await openPage(tester, meds, med);
        await tester.tapOn(find.text('Log a dose'));
        isNextDay(meds);
        engine.onZone!();
        await tester.pumpAndSettle();
        expect(find.text(itsNow), findsOneWidget);
        await tester.tapOn(find.byTooltip('Back'));
        expect([find.text('Leave without saving?').evaluate(), find.text('Which dose').evaluate()], [isEmpty, isEmpty]);
      });

      testWidgets('the day cannot be read: nothing is sent', (tester) async {
        final meds = since();
        await openPage(tester, meds, med);
        await tester.tapOn(find.text('Log a dose'));
        meds.shows[key] = FakeMeds.lost;
        await tester.tapOn(find.text('Save'));
        expect([meds.changes, find.text(brokeSaid).evaluate().length], [isEmpty, 1]);
      });

      testWidgets('an answer from before it got lost: the dose is found on the day before', (tester) async {
        final meds = await openLate(tester);
        meds.next.add(() {
          meds.shows[key] = FakeMeds.lost;
          return FakeMeds.lost;
        });
        await tester.tapOn(find.text('Save'));
        meds.shows
          ..['GET medications'] = 'since.list.newday.logged'
          ..[key] = 'since.page.newday.logged';
        await tester.pump(const Duration(seconds: 61));
        await tester.pumpAndSettle();
        await tester.tapOn(find.text('Today').last);
        await tester.later();
        await tester.tapOn(find.text('Save'));
        expect([meds.changes.length, find.text('Which dose').evaluate()], [1, isEmpty]);
        expect(find.text(brokeSaid), findsOneWidget);
      });
    });

    testWidgets('left without saving before it was sent: it is not sent', (tester) async {
      final meds = bensMeds()..next.add('ben.page.today');
      await openForm(tester, meds);
      await tester.tapOn(find.text('Skipped'));
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      meds
        ..readingsOf = 'GET medications/c18f8cceb7aa87da'
        ..readings = [];
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pump();
      final save = meds.readings!.first;
      meds.readings = null;
      save.complete();
      await tester.pumpAndSettle();
      expect([meds.changes, find.text('Which dose').evaluate()], [isEmpty, isEmpty]);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('left with Back alone, right after Save: sent all the same', (tester) async {
      final meds = bensMeds()..next.add('ben.page.today');
      await openForm(tester, meds);
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      meds
        ..readingsOf = 'GET medications/c18f8cceb7aa87da'
        ..readings = [];
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back').last);
      await tester.pump();
      final save = meds.readings!.first;
      meds.readings = null;
      save.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(meds.changes, hasLength(1));
    });

    for (final zone in ['America/Los_Angeles', 'Europe/Berlin']) {
      testWidgets('the phone goes to $zone, and it is the same day there: that dose is still chosen', (tester) async {
        setZone('America/New_York');
        final meds = since()..next.add('since.form');
        await openForm(tester, meds);
        setZone(zone);
        engine.onZone!();
        await tester.pumpAndSettle();
        expect(
          [find.textContaining('Choose which').evaluate(), find.text('Dec 11, 2026').evaluate().length],
          [isEmpty, 1],
        );
        isAsAfter(meds, 'form');
        await tester.tapOn(find.text('Save'));
        expect(meds.changes, hasLength(1));
      });

      testWidgets('the phone goes to $zone: a note of that day stays, until another comes', (tester) async {
        setZone('America/New_York');
        final meds = since()..next.add('since.form');
        await openForm(tester, meds);
        isAsAfter(meds, 'form');
        await tester.tapOn(find.text('Save'));
        setZone(zone);
        engine.onZone!();
        await tester.pumpAndSettle();
        expect([find.byType(ToldNotes).evaluate().length, find.textContaining('Said on').evaluate()], [1, isEmpty]);
        isAsAfter(meds, 'newday.logged');
        engine.onZone!();
        await tester.pumpAndSettle();
        expect(find.byType(ToldNotes), findsNothing);
      });
    }

    testWidgets('its answer got lost, and it was logged: not sent again', (tester) async {
      final meds = bensMeds();
      await openForm(tester, meds);
      meds.next.add(() {
        meds.has(page: 'ben.metformin.logged', lines: 'ben.metformin.schedule');
        return FakeMeds.lost;
      });
      await tester.tapOn(find.text('Save'));
      expect([find.text('Which dose').evaluate(), meds.changes.length], [isEmpty, 1]);
      expect(find.text(brokeSaid), findsOneWidget);
      await tester.unfold('Doses logged');
      expect(saying('Taken · Dec 11, 2026, 12:00 PM'), findsOneWidget);
    });

    testWidgets('as it is on its way, leaving says that it may be saved', (tester) async {
      final meds = bensMeds()..next.add('ben.page.today');
      await openForm(tester, meds);
      await tester.tapOn(find.text('Taken late'));
      final hold = meds.holdsChanges = Completer<void>();
      await tester.tapOn(find.text('Save'), settles: false);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Back').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect([find.text(mayBeTyped).evaluate().length, find.text(notTyped).evaluate()], [1, isEmpty]);
      hold.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('it may be logged, and it was: what is said is the same, and it is not sent again', (tester) async {
      final meds = bensMeds();
      await openForm(tester, meds);
      meds.next.add(() {
        meds.has(page: 'ben.metformin.logged', lines: 'ben.metformin.schedule');
        return FakeMeds.maybe;
      });
      await tester.tapOn(find.text('Save'));
      expect([find.text('Which dose').evaluate(), meds.changes.length], [isEmpty, 1]);
      expect([find.text(maybeSaid).evaluate().length, find.text(brokeSaid).evaluate()], [1, isEmpty]);
    });

    testWidgets("it got lost, and it wasn't: the very same goes again", (tester) async {
      final meds = bensMeds()..next.addAll([FakeMeds.lost, 'ben.page.today']);
      await openForm(tester, meds);
      await tester.tapOn(find.text('Save'));
      expect(find.text(brokeSaid).hitTestable(), findsOneWidget);
      await tester.later();
      await tester.tapOn(find.text('Save'));
      final [first, second] = meds.changes;
      expect([second.once, second.body], [first.once, first.body]);
    });
  });

  group('what was told', () {
    const med = 'Metformin 500 mg', other = 'Lisinopril 10 mg';
    final logged = answered('since.form')['logged_said'] as String;
    Finder over(String said) => find.descendant(of: find.byType(AlertDialog), matching: find.text(said));

    // Without its day, "today" and "tomorrow" would be read as said of the day that's there now
    testWidgets('one that says "today" has its day once another day came', (tester) async {
      final meds = planned()..next.add('plan.changed');
      await openPage(tester, meds, med);
      await tester.tapOn(called('Change Metformin 500 mg: '));
      await tester.tapOn(find.text('Save'));
      expect(done('plan.changed'), allOf(contains('tomorrow'), contains("today's dose")));
      expect(
        [find.text(done('plan.changed')).evaluate().length, find.textContaining('Said on').evaluate()],
        [1, isEmpty],
      );
      isAsAfter(meds, 'newday');
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.text(done('plan.changed')), findsOneWidget);
      expect(find.text('Said on Dec 11, 2026'), findsOneWidget);
    });

    testWidgets('of one medication is not on the page of another, and has its name on the tab', (tester) async {
      final meds = planned()
        ..has(page: 'plan.lisinopril', lines: 'plan.lisinopril.lines')
        ..next.add('plan.changed');
      await openPage(tester, meds, med);
      await tester.tapOn(called('Change Metformin 500 mg: '));
      meds
        ..has(page: 'plan.page.changed', lines: 'plan.lines.changed')
        ..shows['GET medications'] = 'plan.list.changed';
      await tester.tapOn(find.text('Save'));
      expect(find.text(done('plan.changed')), findsOneWidget);
      await tester.tapOn(find.byTooltip('Back'));
      final notes = find.byType(ToldNotes);
      expect(find.descendant(of: notes, matching: find.text(med)), findsOneWidget);
      await openIts(tester, other);
      expect(find.text(other), findsOneWidget);
      expect(find.text(done('plan.changed')), findsNothing);
      await tester.tapOn(find.byTooltip('Back'));
      await openIts(tester, med);
      expect(find.text(done('plan.changed')), findsOneWidget);
    });

    testWidgets('of a dose goes once that is taken out of the log', (tester) async {
      final meds = since()..next.addAll(['since.form', 'since.form.undone']);
      await openPage(tester, meds, med);
      await tester.tapOn(find.text('Log a dose'));
      isAsAfter(meds, 'form');
      await tester.tapOn(find.text('Save'));
      expect(find.text(logged), findsOneWidget);
      isAsAfter(meds, 'form.undone');
      await tester.unfold('Doses logged');
      await tester.tapOn(called('Undo: Taken · Dec 11'));
      await tester.tapOn(find.text('Take it out'));
      expect(meds.changes.last.what, recorded['since.form.undone']!['asked']);
      expect(find.text(logged), findsNothing);
      expect(find.text('Undone: the dose is gone from the log.'), findsOneWidget);
    });

    testWidgets('that only says what was done goes as another day comes', (tester) async {
      final meds = since()..next.add('since.form');
      await openPage(tester, meds, med);
      await tester.tapOn(find.text('Log a dose'));
      isAsAfter(meds, 'form');
      await tester.tapOn(find.text('Save'));
      expect(find.text(logged), findsOneWidget);
      isAsAfter(meds, 'newday.logged');
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.byType(ToldNotes), findsNothing);
    });

    testWidgets('a dose refused after the person left its form: said over where they are now', (tester) async {
      final meds = bensMeds()..next.add('ben.page.unseen');
      await openPage(tester, meds, med);
      await tester.tapOn(find.text('Log a dose'));
      final hold = await savesAndLeaves(tester, meds);
      expect(find.text('Which dose'), findsNothing);
      meds.has(page: 'ben.metformin.logged', lines: 'ben.metformin.schedule');
      hold();
      await tester.pumpAndSettle();
      expect([over(refused('ben.page.unseen')).evaluate().length, over(med).evaluate().length], [1, 1]);
    });

    testWidgets('a tap beside it does not take it away, and it is a note until OK is tapped', (tester) async {
      final meds = bensMeds()..next.add('ben.page.unseen');
      await openPage(tester, meds, med);
      await tester.tapOn(find.text('Log a dose'));
      (await savesAndLeaves(tester, meds))();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      final said = refused('ben.page.unseen');
      expect(over(said), findsOneWidget);
      await tester.binding.handlePopRoute(); // Android's Back
      await tester.pumpAndSettle();
      expect([over(said).evaluate(), find.text(said).evaluate().length], [isEmpty, 1]);
      await tester.tapOn(find.text('OK'));
      expect(find.text(said), findsNothing);
    });

    testWidgets('its OK takes the note along', (tester) async {
      final meds = bensMeds()..next.add('ben.page.unseen');
      await openPage(tester, meds, med);
      await tester.tapOn(find.text('Log a dose'));
      (await savesAndLeaves(tester, meds))();
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('OK')));
      await tester.pumpAndSettle();
      expect(find.text(refused('ben.page.unseen')), findsNothing);
    });

    testWidgets('it comes over another form, which is saved then: it stays', (tester) async {
      final meds = bensMeds()..next.addAll(['ben.page.unseen', 'ben.page.today']);
      await openPage(tester, meds, med);
      await tester.tapOn(find.text('Log a dose'));
      final hold = await savesAndLeaves(tester, meds);
      await tester.tap(find.text('Log a dose').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 100));
      final second = meds.holdsChanges = Completer<void>();
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(meds.changes, hasLength(2));
      hold();
      await tester.pump(const Duration(milliseconds: 400));
      expect(over(refused('ben.page.unseen')), findsOneWidget);
      second.complete();
      await tester.pumpAndSettle();
      expect(find.text('Which dose', skipOffstage: false), findsNothing);
      expect(over(refused('ben.page.unseen')), findsOneWidget);
      expect(find.text(answered('ben.page.today')['logged_said'] as String), findsOneWidget);
    });

    testWidgets('and they show another person: said once these are back, and never there', (tester) async {
      final meds = bensMeds()
        ..shows['2 GET medications'] = 'none.list'
        ..next.add('ben.page.unseen');
      await openPage(tester, meds, med, names: ['Ada', 'Ben']);
      await tester.tapOn(find.text('Log a dose'));
      final hold = await savesAndLeaves(tester, meds);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await showPerson(tester, 'Ben');
      hold();
      await tester.pumpAndSettle();
      expect(
        [find.text('No medications yet').evaluate().length, find.textContaining('Not logged').evaluate()],
        [1, isEmpty],
      );
      await showPerson(tester, 'Ada');
      await tester.pumpAndSettle();
      final note = find.byType(ToldNotes);
      expect(find.descendant(of: note, matching: find.text(refused('ben.page.unseen'))), findsOneWidget);
      expect(find.descendant(of: note, matching: find.text(med)), findsOneWidget);
    });

    testWidgets('a schedule that may have been saved, after its form was left', (tester) async {
      final meds = planned()..next.add(FakeMeds.lost);
      await openPage(tester, meds, med);
      await tester.tapOn(called('Change Metformin 500 mg: '));
      final hold = await savesAndLeaves(tester, meds);
      hold();
      await tester.pumpAndSettle();
      expect([over(brokeSaid).evaluate().length, over(med).evaluate().length], [1, 1]);
    });

    testWidgets("a line's change that failed after its page was left", (tester) async {
      final meds = planned()..next.add(FakeMeds.lost);
      await openPage(tester, meds, med);
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(find.byType(Switch), settles: false);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect([over(brokeSaid).evaluate().length, over(med).evaluate().length], [1, 1]);
    });

    testWidgets('that something went wrong at a line goes once its page was read again', (tester) async {
      final meds = planned()..next.add(FakeMeds.lost);
      await openPage(tester, meds, med);
      await tester.tapOn(find.byType(Switch));
      expect(find.text(brokeSaid), findsOneWidget);
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(brokeSaid), findsNothing);
    });
  });

  // Everything at 360×640, in light and dark, and with text twice the size
  final longName = answered('long.page')['name'] as String;
  FakeMeds long() => FakeMeds({'GET medications': 'long.list'})..has(page: 'long.page', lines: 'long.lines');
  everyoneCanUse(
    "a medication's page",
    last: aboutSaid,
    show: (tester) => openPage(
      tester,
      bensMeds(),
      'Lisinopril 10 mg',
      unfolds: ['Doses logged', 'Pharmacy fills', 'In the records', aboutSaid],
    ),
  );
  everyoneCanUse(
    'the page of one with many fills, all of them there',
    last: 'Pharmacy fills',
    show: (tester) => openPage(tester, shownMany(), 'Currentolaa 5 mg', unfolds: ['Pharmacy fills']),
  );
  everyoneCanUse(
    "the page of one where a watch's data can't be read",
    last: 'In the records',
    show: (tester) async {
      final meds = FakeMeds({'GET medications': 'idle.unheard.list'})
        ..has(page: 'idle.unheard', lines: 'idle.unsure.schedule');
      await openPage(tester, meds, 'Fictinsulin 100 units/mL');
      expect(find.text(answered('idle.unheard')['unsure_said'] as String), findsOneWidget);
    },
  );
  everyoneCanUse(
    "the page of one where a watch's data can't be read, with all of it open",
    last: aboutSaid,
    show: (tester) async {
      final meds = FakeMeds({'GET medications': 'idle.unheard.list'})
        ..has(page: 'idle.unheard', lines: 'idle.unsure.schedule');
      await openPage(tester, meds, 'Fictinsulin 100 units/mL');
      await tester.unfoldAll();
    },
  );
  everyoneCanUse(
    "a schedule's form, with an amount refused",
    last: 'Save',
    show: (tester) async {
      await openPage(tester, planned()..next.add('comma.second'), 'Metformin 500 mg');
      await tester.tapOn(called('Change Metformin 500 mg: '));
      await tester.tapOn(find.text('Save'));
      expect(find.text(refused('comma.second')), findsOneWidget);
    },
  );
  everyoneCanUse(
    'one with a very long name',
    last: 'In the records',
    show: (tester) => openPage(tester, long(), longName),
  );
  everyoneCanUse(
    'one with a very long name, with all of it open',
    last: aboutSaid,
    show: (tester) async {
      await openPage(tester, long(), longName);
      await tester.unfoldAll();
    },
  );
  everyoneCanUse(
    'what was told',
    last: 'OK',
    show: (tester) async {
      await openPage(tester, planned()..next.add('plan.changed'), 'Metformin 500 mg');
      await tester.tapOn(called('Remove Metformin 500 mg: '));
      await tester.tapOn(find.descendant(of: find.byType(AlertDialog), matching: find.text('Remove')));
    },
  );
  everyoneCanUse(
    'what was told, on the tab of another day',
    last: 'OK',
    show: (tester) async {
      final meds = planned()..next.add('plan.changed');
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(called('Change Metformin 500 mg: '));
      await tester.tapOn(find.text('Save'));
      isAsAfter(meds, 'newday');
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.text('Said on Dec 11, 2026'), findsOneWidget);
    },
  );
  everyoneCanUse(
    "a dose's form on another day",
    last: 'Cancel',
    show: (tester) async {
      final meds = since();
      await openPage(tester, meds, 'Metformin 500 mg');
      await tester.tapOn(find.text('Log a dose'));
      isAsAfter(meds, 'newday');
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.textContaining("It's Dec 12 now."), findsOneWidget);
    },
  );
  everyoneCanUse(
    'removing a line',
    last: 'Cancel',
    show: (tester) async {
      await openPage(tester, planned(), 'Metformin 500 mg');
      await tester.tapOn(called('Remove Metformin 500 mg: '));
    },
  );
  for (final (name, answer, asNeeded) in [
    ('as it opens', null, false),
    ('refused', 'plan.no.amount', false),
    ('as needed', null, true),
    ('changed meanwhile', 'plan.changed.meanwhile', false),
  ]) {
    everyoneCanUse(
      "the schedule's form, $name",
      last: 'Cancel',
      show: (tester) async {
        final meds = planned();
        if (answer != null) meds.next.add(answer);
        await openPage(tester, meds, 'Metformin 500 mg');
        await tester.tapOn(called('Change Metformin 500 mg: '));
        if (asNeeded) await tester.tapOn(find.text('As needed'));
        if (answer != null) await tester.tapOn(find.text('Save'));
      },
    );
  }
  everyoneCanUse(
    "a dose's form, refused",
    last: 'Cancel',
    show: (tester) async {
      await openPage(tester, bensMeds()..next.add('ben.page.when'), 'Metformin 500 mg');
      await tester.tapOn(find.text('Log a dose'));
      await tester.tapOn(find.text('Yesterday, another dose'));
      await tester.tapOn(find.text('Save'));
    },
  );

  group('with the real letters', () {
    setUpAll(realLetters);
    for (final (choose, atLeast) in [('Time 1', 5), ('Until (optional)', 3)]) {
      testWidgets('$choose is asked for with nothing cut off, with text twice the size on a small phone', (
        tester,
      ) async {
        smallPhone(tester, text: 2);
        await openPage(tester, planned(), 'Metformin 500 mg');
        await tester.tapOn(called('Change Metformin 500 mg: '));
        await tester.tapOn(find.text(choose));
        final said = find.descendant(of: find.byType(Dialog), matching: find.byType(RichText));
        final words = [
          for (final it in tester.renderObjectList<RenderParagraph>(said))
            if (!it.text.toPlainText().contains(' ')) it, // what can't go on in a line below
        ];
        expect(words.length, greaterThanOrEqualTo(atLeast));
        for (final it in words) {
          final wide = it.getMaxIntrinsicWidth(double.infinity);
          expect(it.size.width, greaterThanOrEqualTo(wide - .5), reason: it.text.toPlainText());
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('with text that large a day is typed', (tester) async {
      smallPhone(tester, text: 2);
      await openPage(tester, planned(), 'Metformin 500 mg');
      await tester.tapOn(called('Change Metformin 500 mg: '));
      await tester.tapOn(find.text('Until (optional)'));
      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), '1/5/2027');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Jan 5, 2027'), findsOneWidget);
    });
  });
}

/// What's on the screen while the same is changed elsewhere, or the day ends.
FakeMeds since() => FakeMeds({'GET medications': 'since.list'})..has(page: 'since.page', lines: 'since.lines');

void isAsAfter(FakeMeds meds, String what) => meds
  ..shows['GET medications'] = 'since.list.$what'
  ..has(page: 'since.page.$what', lines: 'since.lines');

/// Save, and Back before the answer; what's returned lets it come.
Future<void Function()> savesAndLeaves(WidgetTester tester, FakeMeds meds) async {
  final change = Completer<void>();
  meds.holdsChanges = change;
  await tester.tapOn(find.text('Save'), settles: false);
  await tester.pump(const Duration(milliseconds: 100));
  expect(meds.changes, hasLength(1));
  await tester.tap(find.byTooltip('Back').last);
  for (var n = 0; n < 5; n++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  return () {
    meds.holdsChanges = null;
    change.complete();
  };
}

FakeMeds shownMany() => FakeMeds({'GET medications': 'many.list'})..has(page: 'many.page', lines: 'many.lines');

class _Counted extends Reminders {
  _Counted(this._told) : super(FakeReminderPhone());
  final void Function() _told;

  @override
  void changed() => _told();
}
