import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/screens/meds/meds_screen.dart' show MedsScreen;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/meds/dose_rows.dart';
import 'package:sanguity_app/screens/meds/meds_screen.dart' show Warned;
import 'package:sanguity_app/screens/meds/told.dart';
import 'package:sanguity_app/screens/page.dart' show Note, pageBrokeSaid;
import 'package:sanguity_app/screens/shape.dart';

import 'fake_asker.dart';
import 'fake_meds.dart';
import 'meds_app.dart';
import 'small_phone.dart';
import 'ways.dart';

const morning = 'Metformin 500 mg, 1 tablet at 8:00 AM', evening = 'Metformin 500 mg, 1 tablet at 6:00 PM';
final longName = answered('long.page')['name'] as String;

void main() {
  FakeMeds shows(String list) => FakeMeds({'GET medications': list});
  FakeMeds unheard() => shows('idle.unheard.list')..has(page: 'idle.unheard', lines: 'idle.unsure.schedule');
  Object? sent(FakeMeds meds, String what) => (meds.changes.last.body as Map)[what];
  Map<String, Object?> row(String list, int index) =>
      ((answered(list)['today'] as List)[index] as Map).cast<String, Object?>();

  group('what it shows', () {
    testWidgets('while it waits, nothing that could be taken for an answer', (tester) async {
      final meds = bensMeds()..holds = Completer();
      await openMeds(tester, meds, settles: false);
      expect(find.descendant(of: find.byType(MedsScreen), matching: find.byType(GreyShape)), findsOneWidget);
      expect(find.textContaining('No medications'), findsNothing);
      meds.holds!.complete();
      await tester.pumpAndSettle();
      expect(above(todaysDosesSaid), findsOneWidget);
    });

    testWidgets('no medications: a sentence and what to do, and no card', (tester) async {
      await openMeds(tester, shows('none.list'));
      expect(find.text('No medications yet'), findsOneWidget);
      for (final heading in [todaysDosesSaid, 'Taking now', 'Ended']) {
        expect(above(heading), findsNothing);
      }
    });

    testWidgets('only what ended: no empty cards beside it', (tester) async {
      await openMeds(tester, shows('onlyended.list'));
      expect([find.text('Ended').evaluate().length, find.text('Taking now').evaluate()], [1, isEmpty]);
      expect(above(todaysDosesSaid), findsNothing);
    });

    testWidgets("the engine's words for each dose and medication; what ended is folded", (tester) async {
      await openMeds(tester, bensMeds(), unfolds: true);
      for (final said in [
        '8:00 AM · 1 tablet',
        'Taken · 8:06 AM · 1 tablet',
        'As needed · 2 puffs',
        'This week: 2 of 14 scheduled doses taken',
        'Take 1 tablet daily · Since Jun 12, 2023',
        '1 tablet at 8:00 AM every day',
        'about 5 days left',
        'Running low',
      ]) {
        expect(saying(said), findsAtLeast(1), reason: said);
      }
      expect(find.text('Amoxicillin 500 mg'), findsNothing);
      await tester.tapOn(find.text('Ended'));
      expect(find.text('Jan 10, 2022 – Jan 20, 2022'), findsOneWidget);
    });

    for (final said in ['Paused: not on Today, and no reminders, until you resume it.', '']) {
      testWidgets('one that is paused ${said.isEmpty ? 'in no words has no sign' : 'says so with the sign'}', (
        tester,
      ) async {
        final list = answered('rules.list'), now = (list['now'] as List).cast<Map<String, dynamic>>();
        final paused = now.firstWhere((med) => med['name'] == 'Pausatine 5 mg');
        recorded['paused.list'] = {
          'status': 200,
          'answer': {
            ...list,
            'now': [
              for (final med in now) {...med, if (med == paused) 'paused_said': said},
            ],
          },
        };
        await openMeds(tester, shows('paused.list'), unfolds: true);
        final row = find.ancestor(of: find.widgetWithText(Warned, said), matching: find.byType(ListTile));
        expect(
          find.descendant(of: row, matching: find.text('Pausatine 5 mg')),
          said.isEmpty ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('a schedule that gives none today: why, last of all, with nothing to press', (tester) async {
      await openMeds(tester, shows('idle.list'), unfolds: true);
      for (final (med, why, has) in [
        ('Anytol 5 mg', 'Any time', true),
        ('Weeklol 5 mg', 'Not today', false),
        ('Pausol 5 mg', 'Paused', false),
      ]) {
        expect(
          find.descendant(of: find.byType(TodayCard), matching: find.text(why)),
          findsAtLeast(1),
          reason: why,
        );
        for (final button in ['Mark taken: $med · $why', 'More for $med · $why']) {
          expect(called(button), has ? findsOneWidget : findsNothing, reason: button);
        }
      }
    });

    testWidgets('one of them that was logged from its page can still be taken back here', (tester) async {
      final meds = shows('idle.list.logged')..next.add('idle.undone');
      await openMeds(tester, meds, unfolds: true);
      expect(called('More for Weeklol'), findsNothing);
      meds.shows['GET medications'] = 'idle.list';
      await tester.tapOn(called('Undo: Weeklol 5 mg, Taken'));
      expect(meds.changes.single.what, recorded['idle.undone']!['asked']);
      expect(called('Undo: Weeklol 5 mg'), findsNothing);
    });

    testWidgets("the medications come first; today's doses are folded under them, with the week's sentence", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openMeds(tester, bensMeds());
      final week = answered('ben.list')['week_said'] as String;
      final tops = [
        for (final it in ['Taking now', 'Add a medication', todaysDosesSaid, week, 'Ended'])
          tester.getTopLeft(find.text(it)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(isUnfolded(tester, todaysDosesSaid), isFalse);
      expect(called('Mark taken'), findsNothing);
      await tester.unfold(todaysDosesSaid);
      expect(isUnfolded(tester, todaysDosesSaid), isTrue);
      expect(called('Mark taken'), findsNWidgets(2));
      await tester.unfold(todaysDosesSaid);
      expect(called('Mark taken'), findsNothing);
      semantics.dispose();
    });

    testWidgets("what the records don't settle is said on the list, and on its page", (tester) async {
      final said = answered('idle.unsure')['unsure_said'] as String,
          named = (answered('idle.list')['unsure_said'] as List).single as String;
      final meds = shows('idle.list')..has(page: 'idle.unsure', lines: 'idle.unsure.schedule');
      await openMeds(tester, meds);
      expect(find.widgetWithText(Note, named), findsOneWidget);
      await tester.tapOn(find.widgetWithText(ListTile, 'Fictinsulin 100 units/mL'));
      expect(find.widgetWithText(Warned, said), findsOneWidget);
    });

    testWidgets("where a watch's data can't be read, the list says so first, and so does its page", (tester) async {
      await openMeds(tester, unheard());
      final [lost, named] = (answered('idle.unheard.list')['unsure_said'] as List).cast<String>();
      expect(lost, contains('a dose logged on a watch may not show here'));
      expect([for (final note in tester.widgetList<Note>(find.byType(Note))) note.text], [lost, named]);
      await tester.tapOn(find.widgetWithText(ListTile, 'Fictinsulin 100 units/mL'));
      final said = answered('idle.unheard')['unsure_said'] as String;
      expect(said, startsWith(lost));
      expect(find.widgetWithText(Warned, said), findsOneWidget);
    });

    testWidgets('two at one time with different amounts: each says its own', (tester) async {
      await openMeds(tester, shows('rules.list'), unfolds: true);
      expect(saying('10:15 AM · 1 tablet'), findsOneWidget);
      expect(saying('10:15 AM · 5 ml'), findsOneWidget);
    });

    testWidgets('a screen reader hears what each row is, what is done and what a tap does', (tester) async {
      final semantics = tester.ensureSemantics();
      await openMeds(tester, bensMeds(), unfolds: true);
      expect(node(tester, 'Mark taken: $morning'), isTicked(false));
      expect(node(tester, 'Undo: Lisinopril 10 mg, 1 tablet at 8:00 AM'), isTicked(true));
      expect(node(tester, 'More for $evening'), isSemantics(isButton: true, hasTapAction: true));
      expect(called('Log a dose: Albuterol inhaler · As needed'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('about 5 days left')),
        isSemantics(isButton: true, hasTapAction: true, hint: 'Opens its page'),
      );
      expect(tester.getSemantics(find.text('Ended')), isSemantics(isExpanded: false, isHeader: true));
      expect(tester.getSemantics(find.text('Ended')).getSemanticsData().label, 'Ended\n4 medications');
      semantics.dispose();
    });

    testWidgets(
      'after a flight: the row of a dose logged there has its time there, and one still open says it was logged',
      (tester) async {
        await openMeds(tester, shows('flight.list'), unfolds: true);
        final open = tester.getTopLeft(called('Mark taken: $morning')).dy,
            taken = tester.getTopLeft(called('Undo: $evening')).dy;
        double top(String said) => tester.getTopLeft(saying(said)).dy;
        expect(top('You logged one at 6:00 PM (8:00 AM Tokyo time).'), allOf(greaterThan(open), lessThan(taken)));
        expect(top('Taken · 6:00 PM (8:00 AM Tokyo time) · 1 tablet'), greaterThan(taken));
      },
    );

    testWidgets('and over Today what comes of the doses logged there, as the Overview says it', (tester) async {
      final said = answered('flight.list')['doses_said'] as String;
      await openMeds(tester, shows('flight.list'));
      final note = find.widgetWithText(Note, said);
      expect(note, findsOneWidget);
      expect(tester.getTopLeft(note).dy, lessThan(tester.getTopLeft(find.byType(TodayCard)).dy));
      expect(answered('ben.list')['doses_said'], isNull);
      await tester.pumpWidget(const SizedBox());
      await openMeds(tester, shows('ben.list'));
      expect(find.text(said), findsNothing);
    });

    testWidgets("a tick that is another time zone's dose says which one, under its row", (tester) async {
      for (final list in ['flight.list', 'berlin.list']) {
        final rows = [for (final row in answered(list)['today'] as List) (row as Map)['there_said'] as String?]
            .nonNulls;
        expect(rows, isNotEmpty, reason: list);
        await tester.pumpWidget(const SizedBox());
        await openMeds(tester, shows(list), unfolds: true);
        for (final said in rows) {
          final row = find.ancestor(of: find.text(said), matching: find.byType(TodayCard));
          expect(row, findsOneWidget, reason: said);
        }
      }
      final near = [for (final row in answered('berlin.list')['today'] as List) ?(row as Map)['there_said']].single;
      expect(near, contains('You took it 6 hours and 5 minutes ago.'));
      final said = tester.getTopLeft(saying('Taken · 2:00 AM (8:00 PM New York time) · 1 tablet')).dy;
      expect(tester.getTopLeft(find.text(near as String)).dy, greaterThan(said));
    });

    testWidgets('a supply that ran out by the count is said so, with no sign of running low', (tester) async {
      final list = answered('ranout.list'), its = ((list['now'] as List).single as Map).cast<String, Object?>();
      final page = answered('ranout.page')['supply'] as Map;
      await openMeds(tester, shows('ranout.list')..has(page: 'ranout.page', lines: 'ranout.lines'));
      expect(find.textContaining(its['supply_said'] as String), findsOneWidget);
      expect(find.byType(Warned), findsNothing);
      await tester.tapOn(find.widgetWithText(ListTile, its['name'] as String));
      expect((page['lines'] as List).first, contains('ran out about'));
      expect(find.text((page['lines'] as List).first as String), findsOneWidget);
      expect(find.byType(Warned), findsNothing);
    });

    testWidgets('how many ended is the number of all of them, not of those that are here', (tester) async {
      final meds = shows('many.list');
      await openMeds(tester, meds);
      expect(answered('many.list')['ended'], hasLength(100));
      expect(find.text('120 medications'), findsOneWidget);
      meds.shows['GET medications'] = 'onlyended.list';
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.text('1 medication'), findsOneWidget);
    });

    testWidgets('it fails: the words, a way to try again, and no empty list', (tester) async {
      final meds = shows(FakeMeds.lost);
      await openMeds(tester, meds);
      expect(
        [find.text(pageBrokeSaid).evaluate().length, find.textContaining('No medications').evaluate()],
        [1, isEmpty],
      );
      meds.shows['GET medications'] = 'ben.list';
      await tester.tapOn(find.text('Try again'));
      expect([above(todaysDosesSaid).evaluate().length, find.text(pageBrokeSaid).evaluate()], [1, isEmpty]);
    });

    testWidgets("an answer that isn't as the app knows it is a fault, not an empty list", (tester) async {
      recorded['odd'] = {
        'status': 200,
        'answer': {...answered('ben.list'), 'now': 'none'},
      };
      await openMeds(tester, shows('odd'));
      expect(find.text(pageBrokeSaid), findsOneWidget);
    });

    testWidgets("where more of what's taken now is still to come, today's doses stand above it, and stay there", (
      tester,
    ) async {
      final meds = shows('many.list')..shows['GET medications?now=100'] = 'many.list.now';
      await openMeds(tester, meds);
      List<double> tops() => [
        for (final it in [todaysDosesSaid, 'Taking now', 'Add a medication'])
          tester.getTopLeft(find.text(it, skipOffstage: false)).dy,
      ];
      expect(tops(), [...tops()]..sort());
      await tester.scrollUntilVisible(find.text('Currentolez 5 mg'), 3000, scrollable: find.byType(Scrollable).first);
      expect(tops(), [...tops()]..sort()); // all of them are there now
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(tops(), [...tops()]..sort());
    });

    testWidgets('more than a page of them comes as one scrolls, and what failed is asked for again', (tester) async {
      final meds = shows('many.list')..shows['GET medications?now=100'] = FakeMeds.lost;
      await openMeds(tester, meds);
      int asked(String what) => meds.asked.where((ask) => ask.what == what).length;
      expect(asked('GET medications?now=100'), 0);
      expect(find.widgetWithText(ListTile, 'Currentolez 5 mg'), findsNothing);
      await tester.scrollUntilVisible(find.text('Try again'), 3000, scrollable: find.byType(Scrollable).first);
      meds.shows['GET medications?now=100'] = 'many.list.now';
      await tester.tapOn(find.text('Try again'));
      expect(find.widgetWithText(ListTile, 'Currentolez 5 mg'), findsOneWidget);
      // A page it's in stays as long as it was when it's asked for again
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Currentolez 5 mg'), findsOneWidget);

      meds.shows['GET medications?ended=100'] = 'many.list.ended';
      expect(asked('GET medications?ended=100'), 0);
      await tester.tapOn(find.text('Ended'));
      await tester.scrollUntilVisible(find.text('Pastineep 5 mg'), 3000, scrollable: find.byType(Scrollable).first);
    });
  });

  group('a dose ticked', () {
    testWidgets('it looks saved only once it is; then one tap takes it back', (tester) async {
      final semantics = tester.ensureSemantics();
      final meds = bensMeds()..next.add('ben.taken');
      await openMeds(tester, meds, unfolds: true);
      meds.holds = Completer();
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      expect(find.text(savingSaid), findsOneWidget);
      expect(node(tester, 'Mark taken: $morning'), isSemantics(isChecked: false));
      expect(meds.changes, hasLength(1));
      expect(
        [sent(meds, 'dose'), sent(meds, 'state'), sent(meds, 'seen')],
        [row('ben.list', 1)['id'], 'taken', isEmpty],
      );
      expect((meds.changes.single.body as Map).containsKey('at'), isFalse);
      expect(meds.changes.single.once, hasLength(32));

      meds.shows['GET medications'] = 'ben.list.taken';
      meds.holds!.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect([find.text(savingSaid).evaluate(), saying('Taken · 8:00 AM · 1 tablet').evaluate().length], [isEmpty, 1]);
      expect(node(tester, 'Undo: $morning'), isTicked(true));

      await tester.later();
      meds.next.add('ben.undone');
      meds.shows['GET medications'] = 'ben.list';
      await tester.tapOn(called('Undo: $morning'));
      expect(meds.changes.last.what, 'DELETE doses/${row('ben.list.taken', 1)['logged_id']}');
      expect(node(tester, 'Mark taken: $morning'), isTicked(false));
      expect(find.text('Undone: the dose is gone from the log.'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('tapped twice, before the answer and just after it: one dose, and it stays logged', (tester) async {
      final meds = bensMeds()..next.add('ben.taken');
      await openMeds(tester, meds, unfolds: true);
      meds.holds = Completer();
      final box = tester.getCenter(called('Mark taken: $morning'));
      await tester.tapAt(box);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(box);
      await tester.pump(const Duration(milliseconds: 50));
      meds.shows['GET medications'] = 'ben.list.taken';
      meds.holds!.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      await tester.tapAt(box); // now it says Undo there
      await tester.pumpAndSettle();
      expect(meds.changes, hasLength(1));
      expect(called('Undo: $morning'), findsOneWidget);
    });

    testWidgets('while it is being saved nothing else can be said of it from "..."', (tester) async {
      final meds = bensMeds()..next.add('ben.taken');
      await openMeds(tester, meds, unfolds: true);
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await tester.tap(called('More for $morning'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Mark skipped'), findsNothing);
      meds.shows['GET medications'] = 'ben.list.taken';
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(meds.changes, hasLength(1));
    });

    testWidgets('as needed, tapped twice: one, though the button is there still', (tester) async {
      final meds = bensMeds()..next.add('ben.needed');
      await openMeds(tester, meds, unfolds: true);
      meds.shows['GET medications'] = 'ben.list.needed';
      await tester.tapOn(find.text('Log a dose'));
      await tester.tap(find.text('Log a dose'));
      await tester.pumpAndSettle();
      expect(meds.changes, hasLength(1));
      await tester.later();
      meds.next.add('ben.needed.undone');
      await tester.tapOn(called('Undo: Albuterol inhaler'));
      expect(meds.changes.last.what, startsWith('DELETE doses/'));
    });

    testWidgets('two of one medication, one after the other: sent in turn, the second knowing of the first', (
      tester,
    ) async {
      final meds = bensMeds()..next.addAll(['ben.taken', 'ben.evening.taken']);
      await openMeds(tester, meds, unfolds: true);
      meds.holds = Completer();
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await tester.tap(called('Mark taken: $evening'));
      await tester.pump(const Duration(milliseconds: 50));
      expect([meds.changes.length, find.text(savingSaid).evaluate().length], [1, 2]);
      meds.shows['GET medications'] = 'ben.list.both';
      meds.holds!.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(meds.changes, hasLength(2));
      expect(sent(meds, 'seen'), [answered('ben.taken')['logged_id']]);
      expect(meds.changes[0].once, isNot(meds.changes[1].once));
      expect(called('Undo: Metformin'), findsNWidgets(2));
    });

    for (final (choice, answer, state) in [
      ('Mark taken', 'ben.taken', 'taken'),
      ('Mark taken late', 'ben.late', 'late'),
      ('Mark skipped', 'ben.skipped', 'skipped'),
    ]) {
      testWidgets('$choice, from its "..."', (tester) async {
        final meds = bensMeds()..next.add(answer);
        await openMeds(tester, meds, unfolds: true);
        await tester.tapOn(called('More for $morning'));
        await tester.tapOn(find.text(choice));
        expect([meds.changes.length, sent(meds, 'state')], [1, state]);
      });
    }

    testWidgets('taken at another time: the time chosen goes with it, and is said with its day', (tester) async {
      final meds = bensMeds()..next.add('since.at');
      await openMeds(tester, meds, unfolds: true);
      await tester.tapOn(called('More for $morning'));
      await tester.tapOn(find.text('Taken at another time…'));
      meds.shows['GET medications'] = 'since.list.at';
      await tester.pickTime(9, 15, 'AM');
      expect([sent(meds, 'state'), sent(meds, 'at')], ['taken', '09:15']);
      expect(find.text(answered('since.at')['logged_said'] as String), findsOneWidget);
    });

    testWidgets('a time still to come is refused at the row, and nothing looks logged', (tester) async {
      final semantics = tester.ensureSemantics();
      final meds = bensMeds()..next.add('ben.future');
      await openMeds(tester, meds, unfolds: true);
      await tester.tapOn(called('Mark taken: $morning'));
      expect(find.text("That time hasn't come yet."), findsOneWidget);
      expect(node(tester, 'Mark taken: $morning'), isTicked(false));
      semantics.dispose();
    });

    testWidgets('others came in between: said at the row, which then has them; tapped again it goes', (tester) async {
      final meds = bensMeds()..next.addAll(['ben.evening.unseen', 'ben.evening.taken']);
      await openMeds(tester, meds, unfolds: true);
      meds.shows['GET medications'] = 'ben.list.taken';
      await tester.ensureVisible(called('Mark taken: $evening'));
      await tester.pumpAndSettle();
      final box = tester.getCenter(called('Mark taken: $evening'));
      await tester.tapAt(box);
      await tester.pumpAndSettle();
      expect(find.textContaining('If another was taken, log it again.'), findsOneWidget);
      await tester.tapAt(box); // the second of a double tap doesn't answer it
      await tester.pumpAndSettle();
      expect(meds.changes, hasLength(1));
      await tester.later();
      await tester.tapOn(called('Mark taken: $evening'));
      expect(meds.changes, hasLength(2));
      expect(sent(meds, 'seen'), row('ben.list.taken', 2)['seen']);
      expect(meds.changes[0].once, isNot(meds.changes[1].once));
    });

    for (final (what, answer, after) in [
      ('a new day', 'ben.newday', 'ben.list.newday'),
      ('the schedule changed', 'idle.tap', 'idle.list'),
      ('it was stopped', 'ben.stopped', 'onlyended.list'),
    ]) {
      testWidgets('$what: said over the page, with the list as it is now', (tester) async {
        final meds = bensMeds()..next.add(answer);
        await openMeds(tester, meds, unfolds: true);
        meds.shows['GET medications'] = after;
        await tester.tapOn(called('Mark taken: $morning'));
        final said = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(answered(answer)['detail'] as String),
        );
        expect(said, findsOneWidget);
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();
        expect([find.byType(AlertDialog).evaluate(), find.byType(ToldNotes).evaluate()], [isEmpty, isEmpty]);
      });
    }
  });

  group('what a row says', () {
    const med = 'Metformin 500 mg';
    final at = answered('since.at')['logged_said'] as String;
    const undone = 'Undone: the dose is gone from the log.', gone = "Nothing was logged. The day's list has changed.";
    FakeMeds since() => FakeMeds({'GET medications': 'since.list'})..has(page: 'since.page', lines: 'since.lines');
    void isAsAfter(FakeMeds meds, String what) => meds
      ..shows['GET medications'] = 'since.list.$what'
      ..has(page: 'since.page.$what', lines: 'since.lines');
    Future<void> openIts(WidgetTester tester) => tester.tapOn(find.widgetWithText(ListTile, med));

    testWidgets('that a dose is logged goes with the dose, wherever it was taken back', (tester) async {
      final meds = since()..next.addAll(['since.at', 'since.at.undone']);
      await openMeds(tester, meds, unfolds: true);
      await tester.tapOn(called('More for $morning'));
      await tester.tapOn(find.text('Taken at another time…'));
      isAsAfter(meds, 'at');
      await tester.pickTime(9, 15, 'AM');
      expect(find.text(at), findsOneWidget);
      await openIts(tester);
      isAsAfter(meds, 'at.undone');
      await tester.unfold('Doses logged');
      await tester.tapOn(called('Undo: Taken · Dec 11'));
      await tester.tapOn(find.text('Take it out'));
      expect(meds.changes.last.what, recorded['since.at.undone']!['asked']);
      await tester.tapOn(find.byTooltip('Back'));
      expect([called('Mark taken: $morning').evaluate().length, find.text(at).evaluate()], [1, isEmpty]);
    });

    testWidgets('that one is undone goes once another is logged', (tester) async {
      final meds = since()..next.addAll(['since.row', 'since.row.undone', 'since.form']);
      await openMeds(tester, meds, unfolds: true);
      meds.shows['GET medications'] = 'since.list.row';
      await tester.tapOn(called('Mark taken: $morning'));
      await tester.later();
      meds.shows['GET medications'] = 'since.list';
      await tester.tapOn(called('Undo: $morning'));
      expect(find.text(undone), findsOneWidget);
      await openIts(tester);
      await tester.tapOn(find.text('Log a dose').last);
      isAsAfter(meds, 'form');
      await tester.tapOn(find.text('Save'));
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.text(undone), findsNothing);
    });

    testWidgets('that nothing was logged goes once the dose that was in the way is gone', (tester) async {
      final meds = since()..next.add('since.row.unseen');
      await openMeds(tester, meds, unfolds: true);
      isAsAfter(meds, 'form');
      await tester.tapOn(called('Mark taken: $morning'));
      final said = find.text(answered('since.row.unseen')['detail'] as String);
      expect(said, findsOneWidget);
      isAsAfter(meds, 'form.undone');
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(said, findsNothing);
    });

    for (final lost in [false, true]) {
      testWidgets('that one ${lost ? 'may not be' : 'was not'} logged stays as another of its medication is', (
        tester,
      ) async {
        final meds = since()..next.addAll([lost ? FakeMeds.lost : 'since.row.future', 'since.evening']);
        await openMeds(tester, meds, unfolds: true);
        final hold = meds.holdsChanges = Completer<void>();
        await tester.tapOn(called('Mark taken: $morning'), settles: false);
        await tester.tap(called('Mark taken: $evening'));
        await tester.pump();
        meds
          ..shows['GET medications'] = 'since.list.evening'
          ..holdsChanges = null;
        hold.complete();
        await tester.pumpAndSettle();
        expect([called('Undo: $evening').evaluate().length, called('Mark taken: $morning').evaluate().length], [1, 1]);
        final said = find.text(lost ? brokeSaid : answered('since.row.future')['detail'] as String);
        expect(said, findsOneWidget);
        await tester.later();
        meds.next.add('since.row');
        await tester.tapOn(called('Mark taken: $morning'));
        expect(said, findsNothing);
      });
    }

    for (final lost in [false, true]) {
      testWidgets('that it ${lost ? 'may not be' : 'was not'} logged is a note once the day is another', (
        tester,
      ) async {
        final meds = since()..next.add(lost ? FakeMeds.lost : 'since.row.future');
        await openMeds(tester, meds, unfolds: true);
        final hold = meds.holdsChanges = Completer<void>();
        await tester.tapOn(called('Mark taken: $morning'), settles: false);
        final list = Completer<void>();
        meds.holds = list;
        hold.complete();
        await tester.pump();
        await tester.pump();
        isAsAfter(meds, 'newday');
        engine.onZone!();
        meds.holds = null;
        list.complete();
        await tester.pumpAndSettle();
        final said = lost ? brokeSaid : answered('since.row.future')['detail'] as String;
        for (final where in [AlertDialog, ToldNotes]) {
          for (final it in [said, med, 'Said on Dec 11, 2026']) {
            expect(find.descendant(of: find.byType(where), matching: find.text(it)), findsOneWidget);
          }
        }
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();
        expect(find.text(said), findsNothing);
        expect(meds.changes, hasLength(1));
      });
    }

    for (final time in [false, true]) {
      testWidgets('the day ends under ${time ? 'the time dialog' : '"..."'}: nothing is sent, and it says so', (
        tester,
      ) async {
        final meds = since();
        await openMeds(tester, meds, unfolds: true);
        await tester.tapOn(called('More for $morning'));
        if (time) await tester.tapOn(find.text('Taken at another time…'));
        isAsAfter(meds, 'newday');
        engine.onZone!();
        await tester.pumpAndSettle();
        if (time) {
          await tester.pickTime(12, 5, 'AM');
        } else {
          await tester.tapOn(find.text('Taken at another time…'));
        }
        expect(meds.changes, isEmpty);
        for (final it in [gone, med]) {
          expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(it)), findsOneWidget);
        }
        expect(find.byType(Dialog), findsOneWidget); // and no time is asked for
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();
        expect(find.text(gone), findsNothing);
      });
    }

    testWidgets('chosen from "..." right as the list came anew: the same dose, so it is sent as it was shown', (
      tester,
    ) async {
      final meds = since()..next.add('since.row.unseen');
      await openMeds(tester, meds, unfolds: true);
      await tester.tapOn(called('More for $morning'));
      isAsAfter(meds, 'form');
      engine.onZone!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Mark taken').last);
      await tester.pumpAndSettle();
      expect(meds.changes.single.body, recorded['since.row.unseen']!['body']);
      expect(find.text(answered('since.row.unseen')['detail'] as String), findsOneWidget);
    });
  });

  group('an answer that got lost', () {
    testWidgets('it was logged: today is read again, and shows it', (tester) async {
      final meds = bensMeds();
      await openMeds(tester, meds, unfolds: true);
      meds.next.add(() {
        meds.shows['GET medications'] = 'ben.list.taken';
        return FakeMeds.lost;
      });
      await tester.tapOn(called('Mark taken: $morning'));
      expect(called('Undo: $morning'), findsOneWidget);
      expect([find.text(brokeSaid).evaluate(), meds.changes.length], [isEmpty, 1]);
    });

    testWidgets("it wasn't: it says so; tapped again, the very same is sent", (tester) async {
      final meds = bensMeds()..next.addAll([FakeMeds.lost, 'ben.taken']);
      await openMeds(tester, meds, unfolds: true);
      await tester.tapOn(called('Mark taken: $morning'));
      expect([find.text(brokeSaid).evaluate().length, called('Mark taken: $morning').evaluate().length], [1, 1]);
      await tester.later();
      meds.shows['GET medications'] = 'ben.list.taken';
      await tester.tapOn(called('Mark taken: $morning'));
      final [first, second] = meds.changes;
      expect([second.once, second.body], [first.once, first.body]);
      expect([find.text(brokeSaid).evaluate(), called('Undo: $morning').evaluate().length], [isEmpty, 1]);
    });

    testWidgets('something else said of it then is another request', (tester) async {
      final meds = bensMeds()..next.addAll([FakeMeds.lost, 'ben.skipped']);
      await openMeds(tester, meds, unfolds: true);
      await tester.tapOn(called('Mark taken: $morning'));
      await tester.later();
      await tester.tapOn(called('More for $morning'));
      await tester.tapOn(find.text('Mark skipped'));
      expect(meds.changes[1].once, isNot(meds.changes[0].once));
    });

    testWidgets("today can't be read either: no list, and no guess", (tester) async {
      final meds = bensMeds();
      await openMeds(tester, meds, unfolds: true);
      meds.next.add(() {
        meds.shows['GET medications'] = FakeMeds.lost;
        return FakeMeds.lost;
      });
      await tester.tapOn(called('Mark taken: $morning'));
      expect([find.text(pageBrokeSaid).evaluate().length, above(todaysDosesSaid).evaluate()], [1, isEmpty]);
    });
  });

  group("today's doses are open", () {
    testWidgets("as long as one wasn't saved, also one ticked on Today; and they stay so while it's sent again", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final meds = bensMeds()
        ..shows['GET overview'] = 'bens.overview'
        ..next.addAll([FakeMeds.lost, 'ben.taken']);
      await openMeds(tester, meds);
      await tester.goes('Today');
      await tester.tapOn(called('Mark taken: $morning'));
      await tester.goes('Medicines');
      final said = find.descendant(of: find.byType(TodayCard), matching: find.text(brokeSaid));
      expect([said.evaluate().length, isUnfolded(tester, todaysDosesSaid)], [1, null]);
      await tester.unfold(todaysDosesSaid); // nothing to close there
      expect(said, findsOneWidget);
      await tester.later();
      final hold = meds.holdsChanges = Completer<void>();
      meds.shows['GET medications'] = 'ben.list.taken';
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      expect([said.evaluate(), find.text(savingSaid).evaluate().length], [isEmpty, 1]);
      hold.complete();
      await tester.pumpAndSettle();
      expect(called('Undo: $morning'), findsOneWidget);
      await tester.unfold(todaysDosesSaid);
      expect(called('Undo: $morning'), findsNothing);
      semantics.dispose();
    });

    testWidgets("as the person left them, also after the list couldn't be read", (tester) async {
      final semantics = tester.ensureSemantics(), meds = bensMeds();
      await openMeds(tester, meds);
      for (final open in [true, false]) {
        await tester.unfold(todaysDosesSaid);
        meds.shows['GET medications'] = FakeMeds.lost;
        engine.onZone!();
        await tester.pumpAndSettle();
        expect(find.byType(TodayCard), findsNothing);
        meds.shows['GET medications'] = 'ben.list';
        await tester.tapOn(find.text('Try again'));
        expect(isUnfolded(tester, todaysDosesSaid), open);
      }
      semantics.dispose();
    });

    testWidgets("until another person's are there, which are folded again", (tester) async {
      final meds = bensMeds()..shows['2 GET medications'] = 'since.list';
      await openMeds(tester, meds, names: ['Ada', 'Ben'], unfolds: true);
      expect(called('Mark taken'), findsNWidgets(2));
      await showPerson(tester, 'Ben');
      await tester.pumpAndSettle();
      expect(isUnfolded(tester, todaysDosesSaid), isFalse);
      expect(called('Mark taken'), findsNothing);
    });
  });

  group('whose they are', () {
    Future<void> switchTo(WidgetTester tester, String name) async {
      await tester.tap(find.byType(Avatar).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(ListTile, name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('an answer that comes after a switch is dropped, and so is what a tap came to', (tester) async {
      final meds = bensMeds()..shows['2 GET medications'] = 'none.list';
      await openMeds(tester, meds, names: ['Ada', 'Ben'], unfolds: true);
      expect(meds.asked.map((ask) => ask.profile), everyElement('1'));
      final hold = meds.holds = Completer<void>();
      meds.next.add('ben.newday');
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await switchTo(tester, 'Ben');
      expect(find.textContaining('Metformin', skipOffstage: false), findsNothing);
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(find.text('No medications yet'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Metformin', skipOffstage: false), findsNothing);
    });

    testWidgets("one tapped and still waiting for its turn is sent for the one it's of", (tester) async {
      final meds = bensMeds()
        ..shows['2 GET medications'] = 'none.list'
        ..next.addAll(['ben.taken', 'ben.evening.taken']);
      await openMeds(tester, meds, names: ['Ada', 'Ben'], unfolds: true);
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await tester.tap(called('Mark taken: $evening'));
      await switchTo(tester, 'Ben');
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(meds.changes.map((ask) => ask.profile), ['1', '1']);
    });

    testWidgets('back again before the last one was logged: the list is read once it was', (tester) async {
      final meds = bensMeds()
        ..shows['2 GET medications'] = 'none.list'
        ..next.add('ben.taken');
      await openMeds(tester, meds, names: ['Ada', 'Ben'], unfolds: true);
      final hold = meds.holdsChanges = Completer<void>();
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await switchTo(tester, 'Ben');
      await switchTo(tester, 'Ada');
      await tester.pumpAndSettle();
      expect(isUnfolded(tester, todaysDosesSaid), isFalse);
      await tester.unfold(todaysDosesSaid);
      expect(called('Mark taken: $morning'), findsOneWidget);
      meds
        ..shows['GET medications'] = 'ben.list.taken'
        ..holdsChanges = null;
      hold.complete();
      await tester.pumpAndSettle();
      expect(called('Undo: $morning'), findsOneWidget);
    });

    testWidgets('locked while an answer is on its way: nothing is drawn or read out', (tester) async {
      final semantics = tester.ensureSemantics();
      final meds = bensMeds()..next.add('ben.newday');
      await openMeds(tester, meds, unfolds: true);
      final hold = meds.holds = Completer<void>();
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      asker.answer = null;
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      hold.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(find.text('Sanguity is locked'), findsOneWidget);
      expect([find.textContaining('Metformin').evaluate(), find.byType(AlertDialog).evaluate()], [isEmpty, isEmpty]);
      expect(find.semantics.byLabel(RegExp('Metformin|new day')), findsNothing);
      semantics.dispose();
    });
  });

  group('another day', () {
    testWidgets('midnight on the phone', (tester) async {
      final start = tester.binding.clock.now();
      final meds = bensMeds();
      await openMeds(
        tester,
        meds,
        now: () => DateTime(2026, 12, 11, 23, 59).add(tester.binding.clock.now().difference(start)),
        unfolds: true,
      );
      final before = meds.asked.length;
      await tester.pump(const Duration(seconds: 50));
      expect(meds.asked, hasLength(before));
      meds.shows['GET medications'] = 'ben.list.newday';
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(meds.asked, hasLength(before + 1));
      expect(find.text(answered('ben.list.newday')['week_said'] as String), findsOneWidget);
      await tester.pump(const Duration(hours: 24)); // and the night after
      expect(meds.asked, hasLength(before + 2));
    });

    testWidgets("back in front, and in another time zone: the last one's answer shows", (tester) async {
      final meds = bensMeds();
      await openMeds(tester, meds, unfolds: true);
      await appIs(AppLifecycleState.paused);
      meds.shows['GET medications'] = 'ben.list.tokyo';
      world.zone = 'Asia/Tokyo';
      world.log.clear();
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      final asked = world.log.where((step) => step.contains('zone') || step.contains('medications')).toList();
      expect(asked.first, 'zone Asia/Tokyo'); // before anything is asked
      expect(asked.length, greaterThan(1));
      expect(find.text(answered('ben.list.tokyo')['week_said'] as String), findsOneWidget);
    });

    testWidgets("Python's days become another zone's, however late it says so", (tester) async {
      final meds = bensMeds();
      await openMeds(tester, meds, unfolds: true);
      meds.shows['GET medications'] = 'ben.list.tokyo';
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.text(answered('ben.list.tokyo')['week_said'] as String), findsOneWidget);
    });

    testWidgets("an answer from before a dose was logged isn't shown after it", (tester) async {
      final meds = bensMeds()..next.add('ben.taken');
      await openMeds(tester, meds, unfolds: true);
      final slow = meds.holds = Completer<void>();
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed); // asks, and waits
      await tester.pump();
      meds.holds = null;
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await tester.pump();
      final saved = saying('Taken · 8:00 AM · 1 tablet');
      expect(saved, findsOneWidget);
      meds.shows['GET medications'] = 'ben.list.taken';
      final next = meds.holds = Completer<void>(); // so that the old answer is the last there is for now
      slow.complete();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(saved, findsOneWidget);
      next.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(saved, findsOneWidget);
    });
  });

  everyoneCanUse('today', last: 'Ended', show: (tester) => openMeds(tester, bensMeds(), unfolds: true));
  everyoneCanUse(
    'what ended, unfolded',
    last: 'Cetirizine 10 mg',
    show: (tester) async {
      await openMeds(tester, bensMeds(), unfolds: true);
      await tester.tapOn(find.text('Ended'));
    },
  );
  everyoneCanUse(
    'very long names',
    last: 'Ended',
    show: (tester) => openMeds(tester, shows('long.list'), unfolds: true),
  );
  everyoneCanUse(
    'after a night flight, with a tick that says which dose it is',
    last: 'Taking now',
    show: (tester) => openMeds(tester, shows('berlin.list'), unfolds: true),
  );
  everyoneCanUse(
    'after a flight from a zone with a long name',
    last: 'Ended',
    show: (tester) => openMeds(tester, shows('far.list'), unfolds: true),
  );
  everyoneCanUse(
    "a watch's data that can't be read",
    last: 'Add a medication',
    show: (tester) => openMeds(tester, unheard(), unfolds: true),
  );
  everyoneCanUse('no medications', last: 'No medications yet', show: (tester) => openMeds(tester, shows('none.list')));
  everyoneCanUse('it fails', last: 'Try again', show: (tester) => openMeds(tester, FakeMeds({})));
  everyoneCanUse(
    'the other things said of a dose',
    last: 'Taken at another time…',
    show: (tester) async {
      await openMeds(tester, bensMeds(), unfolds: true);
      await tester.tapOn(called('More for $morning'));
    },
  );
  everyoneCanUse(
    'a dose refused',
    last: 'Ended',
    show: (tester) async {
      await openMeds(tester, bensMeds()..next.add('ben.evening.unseen'), unfolds: true);
      await tester.tapOn(called('Mark taken: $evening'));
    },
  );
}
