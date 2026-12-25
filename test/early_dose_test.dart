import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/doses.dart' show forLaterSaid;
import 'package:sanguity_app/lock/lock.dart' show Asked;
import 'package:sanguity_app/screens/meds/dose_rows.dart';
import 'package:sanguity_app/screens/meds/told.dart';
import 'package:sanguity_app/screens/question.dart';

import 'fake_asker.dart';
import 'fake_meds.dart';
import 'fake_reminder_phone.dart';
import 'meds_app.dart';
import 'small_phone.dart';

// A tap on the list of today's doses that isn't what it seems: on one for later, and on a row that has just moved.

const morning = 'Metformin 500 mg, 1 tablet at 8:00 AM', evening = 'Metformin 500 mg, 1 tablet at 6:00 PM';
const asksSaid = 'This dose is for 6:00 PM. Did you take it now?', yes = 'Yes, I took it';

/// The engine's answer to a tick of a dose for later, with today as it is in [list].
void asksOf(String list) => recorded['early'] = {
  'status': 409,
  'answer': {
    for (final what in ['day', 'today', 'any_time', 'week_said']) what: answered(list)[what],
    'detail': asksSaid,
    'early': true,
  },
};

void main() {
  setUp(() => asksOf('ben.list.taken'));
  tearDownAll(() => recorded.remove('early'));
  FakeMeds bens() => bensMeds()..shows['GET medications'] = 'ben.list.taken';
  Map<Object?, Object?> body(FakeMeds meds, int index) => meds.changes[index].body as Map;

  /// Ticks the evening's dose early.
  Future<FakeMeds> tick(WidgetTester tester, [List<Object> then = const []]) async {
    final meds = bens()..next.addAll(['early', ...then]);
    await openMeds(tester, meds);
    await tester.tapOn(called('Mark taken: $evening'));
    return meds;
  }

  group('a dose for later is ticked:', () {
    testWidgets('it asks whose it is and whether it was taken; yes sends it anew and says so', (tester) async {
      final meds = await tick(tester, ['ben.evening.taken']);
      final question = find.byType(Question);
      for (final said in [asksSaid, 'Metformin 500 mg', yes, 'No']) {
        expect(
          find.descendant(of: question, matching: find.text(said)),
          findsOneWidget,
          reason: said,
        );
      }
      expect([find.text('OK').evaluate(), find.byType(ToldNotes).evaluate()], [isEmpty, isEmpty]);
      expect(body(meds, 0).containsKey('early'), isFalse);
      meds.shows['GET medications'] = 'ben.list.both';
      await tester.tapOn(find.text(yes));
      expect(body(meds, 1), {...body(meds, 0), 'early': true});
      expect(meds.changes[1].once, isNot(meds.changes[0].once));
      expect([called('Undo: $evening').evaluate().length, question.evaluate()], [1, isEmpty]);
    });

    for (final how in ['No', 'Back']) {
      testWidgets('$how: the row is as it was, and nothing is said', (tester) async {
        final meds = await tick(tester);
        how == 'No' ? await tester.tapOn(find.text('No')) : await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(Question), findsNothing);
        expect(called('Mark taken: $evening'), findsOneWidget);
        expect([meds.changes.length, find.textContaining('This dose is for').evaluate()], [1, isEmpty]);
        expect(find.byType(ToldNotes), findsNothing);
        // And another day it can be asked again
        await tester.later();
        meds.next.add('early');
        await tester.tapOn(called('Mark taken: $evening'));
        expect(find.text(asksSaid), findsOneWidget);
      });
    }

    testWidgets("a second tap neither says yes nor takes the question away", (tester) async {
      final meds = bens()..next.add('early');
      await openMeds(tester, meds);
      await tester.tapOn(called('Mark taken: $evening'), settles: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tapAt(const Offset(4, 4));
      await tester.tap(find.text(yes), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect([find.text(asksSaid).evaluate().length, meds.changes.length], [1, 1]);
    });

    testWidgets('something else was logged there before the yes: nothing is, and it says so', (tester) async {
      final meds = await tick(tester);
      meds.shows['GET medications'] = 'ben.list.both';
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.tapOn(find.text(yes));
      expect(meds.changes, hasLength(1));
      expect(find.textContaining('Nothing was logged.'), findsWidgets);
    });

    testWidgets('the answer to a yes got lost: ticked again, the very same is sent', (tester) async {
      final meds = await tick(tester, [FakeMeds.lost, 'ben.evening.taken']);
      await tester.tapOn(find.text(yes));
      await tester.later();
      await tester.tapOn(called('Mark taken: $evening'));
      expect(body(meds, 2), body(meds, 1));
      expect(meds.changes[2].once, meds.changes[1].once);
    });

    testWidgets("another person's records show by then: it's said once these are back, with nothing to answer", (
      tester,
    ) async {
      final meds = bens()
        ..shows['2 GET medications'] = 'none.list'
        ..next.add('early');
      await openMeds(tester, meds, names: ['Ben', 'Ada']);
      final hold = meds.holdsChanges = Completer<void>();
      await tester.tapOn(called('Mark taken: $evening'), settles: false);
      await showPerson(tester, 'Ben', 'Ada');
      hold.complete();
      await tester.pumpAndSettle();
      expect([find.byType(Question).evaluate(), find.text(forLaterSaid).evaluate()], [isEmpty, isEmpty]);
      await showPerson(tester, 'Ada', 'Ben');
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(ToldNotes), matching: find.text(forLaterSaid)), findsOneWidget);
    });

    testWidgets('on the Overview too', (tester) async {
      final meds = bens()
        ..shows['GET overview'] = 'bens.overview'
        ..next.add('early');
      await openMeds(tester, meds);
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      final doses = answered('bens.overview')['doses'] as Map;
      recorded['early']!['answer'] = {
        ...recorded['early']!['answer'] as Map,
        'today': doses['today'],
        'day': doses['day'],
      };
      await tester.tapOn(called('Mark taken: ').first);
      expect(find.text(asksSaid), findsOneWidget);
    });

    everyoneCanUse('the question', last: yes, show: tick);
  });

  group('a note above the list goes, so all the rows move:', () {
    Future<FakeMeds> withNote(WidgetTester tester) async {
      final meds = bensMeds()..next.add('plan.on');
      await openMeds(tester, meds);
      await tester.tapOn(find.widgetWithText(ListTile, 'Lisinopril 10 mg'));
      await tester.tapOn(find.byType(Switch));
      await tester.tapOn(find.byTooltip('Back'));
      await tester.later();
      expect(find.byType(ToldNotes), findsOneWidget);
      return meds;
    }

    /// What the finger is over 0.3 s later.
    Future<void> tapsWhatCame(WidgetTester tester, String row) async {
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ToldNotes), findsNothing);
      await tester.ensureVisible(called(row));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(called(row));
      await tester.pumpAndSettle();
    }

    testWidgets('a second tap logs no other dose', (tester) async {
      final meds = await withNote(tester);
      final next = tester.getCenter(called('Mark taken: $evening'));
      meds
        ..next.add('ben.taken')
        ..shows['GET medications'] = 'ben.list.taken';
      await tester.tapOn(called('Mark taken: $morning'), settles: false);
      await tapsWhatCame(tester, 'Mark taken: $evening');
      expect(tester.getCenter(called('Mark taken: $evening')), isNot(next));
      expect(meds.changes, hasLength(2));
      await tester.later();
      meds.next.add('ben.evening.taken');
      await tester.tapOn(called('Mark taken: $evening')); // and then it does
      expect(meds.changes, hasLength(3));
    });

    testWidgets('nor after OK, or after one was taken back', (tester) async {
      final meds = await withNote(tester);
      await tester.tapOn(find.text('OK'), settles: false);
      await tapsWhatCame(tester, 'Mark taken: $evening');
      expect(meds.changes, hasLength(1));
      await tester.later();
      meds
        ..next.addAll(['ben.taken', 'plan.on', 'ben.undone'])
        ..shows['GET medications'] = 'ben.list.taken';
      await tester.tapOn(called('Mark taken: $morning'));
      await tester.tapOn(find.widgetWithText(ListTile, 'Lisinopril 10 mg'));
      await tester.tapOn(find.byType(Switch));
      await tester.tapOn(find.byTooltip('Back'));
      await tester.later();
      await tester.tapOn(called('Undo: $morning'), settles: false);
      await tapsWhatCame(tester, 'Mark taken: $evening');
      expect(meds.changes, hasLength(4));
    });
  });

  group('two doses for later are ticked one right after the other:', () {
    const late = 'Metformin 500 mg, 1 tablet at 9:00 PM', asksLate = 'This dose is for 9:00 PM. Did you take it now?';
    setUp(() {
      final today = answered('ben.list.taken')['today'] as List, one = today.last as Map;
      recorded['two.list'] = {
        ...recorded['ben.list.taken']!,
        'answer': {
          ...answered('ben.list.taken'),
          'today': [
            ...today,
            {
              ...one,
              'id': '${one['id']}.late',
              'at': '21:00',
              'at_said': '9:00\u00a0PM',
              'what': late.replaceAll(' PM', '\u00a0PM'),
            },
          ],
        },
      };
      asksOf('two.list');
      final evenings = answered('ben.evening.taken');
      recorded['two.taken'] = {
        ...recorded['ben.evening.taken']!,
        'answer': {
          ...evenings,
          'today': [...evenings['today']! as List, (answered('two.list')['today']! as List).last],
        },
      };
      final its = recorded['early']!;
      recorded['two.late'] = {
        ...its,
        'answer': {...its['answer'] as Map, 'detail': asksLate},
      };
    });
    tearDown(() => recorded.removeWhere((name, _) => name.startsWith('two.')));

    Future<FakeMeds> tickBoth(WidgetTester tester) async {
      smallPhone(tester);
      tester.view.physicalSize = const Size(390, 1600);
      final meds = bensMeds()
        ..shows['GET medications'] = 'two.list'
        ..next.addAll(['early', 'two.late']);
      await openMeds(tester, meds);
      final hold = meds.holdsChanges = Completer<void>();
      await tester.tap(called('Mark taken: $evening'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(called('Mark taken: $late'));
      hold.complete();
      await tester.pumpAndSettle();
      return meds;
    }

    testWidgets('they are asked about one after the other, and a double tap on yes answers only the one that shows', (
      tester,
    ) async {
      final meds = await tickBoth(tester);
      expect([find.byType(Question).evaluate().length, find.text(asksSaid).evaluate().length], [1, 1]);
      await tester.later();
      meds.next.addAll(['two.taken', 'two.taken']);
      final at = tester.getCenter(find.text(yes));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect([find.byType(Question).evaluate().length, find.text(asksLate).evaluate().length], [1, 1]);
      expect(meds.changes.where((it) => (it.body as Map)['early'] == true), hasLength(1));
      await tester.later();
      await tester.tapOn(find.text(yes));
      final sure = [
        for (final it in meds.changes)
          if ((it.body as Map)['early'] == true) (it.body as Map)['dose'],
      ];
      expect([sure.length, '${sure.last}'.endsWith('.late')], [2, true]);
    });

    final meanwhile = <String, Map<String, Object?> Function(Map<String, Object?>)>{
      'its dose was logged': (all) => {
        ...all,
        'today': [
          for (final (index, row) in (all['today']! as List).indexed)
            index == 3
                ? {
                    ...row as Map,
                    'state': 'taken',
                    'said': 'Taken',
                    'logged_id': 77,
                    'seen': [77],
                  }
                : row,
        ],
      },
      'another day came': (all) => {
        ...all,
        'day': '2026-12-12',
        'today': [
          for (final row in (all['today']! as List).cast<Map<dynamic, dynamic>>())
            {...row, 'id': (row['id'] as String).replaceFirst('2026-12-11', '2026-12-12')},
        ],
      },
    };
    for (final MapEntry(key: what, value: change) in meanwhile.entries) {
      testWidgets("the second isn't asked where $what meanwhile", (tester) async {
        final meds = await tickBoth(tester);
        recorded['two.now'] = {...recorded['two.list']!, 'answer': change(answered('two.list'))};
        meds.shows['GET medications'] = 'two.now';
        await appIs(AppLifecycleState.paused);
        await appIs(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        await tester.tapOn(find.text('No'));
        expect([find.byType(Question).evaluate(), find.text(asksLate).evaluate()], [isEmpty, isEmpty]);
        expect(find.textContaining('Nothing was logged.'), findsWidgets);
        expect(meds.changes, hasLength(2));
      });
    }

    testWidgets('neither shows over the lock', (tester) async {
      final meds = await tickBoth(tester);
      expect(find.text(asksSaid), findsOneWidget);
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(asksSaid).hitTestable(), findsNothing);
      expect(find.text(asksLate).hitTestable(), findsNothing);
      expect(meds.changes, hasLength(2));
    });
  });

  for (final text in [1.0, 2.0]) {
    testWidgets("what's said at a row goes at the tap, and the rows below move up: a second tap logs no other dose, "
        'text at ${text * 100}%', (tester) async {
      smallPhone(tester, text: text);
      tester.view.physicalSize = const Size(360, 4000);
      const said =
          'Something went wrong, and nobody can say whether this dose was logged. Look at the list before you try again. ';
      final rows = answered('ben.list')['today'] as List;
      recorded['rows.list'] = {
        ...recorded['ben.list']!,
        'answer': {
          ...answered('ben.list'),
          'today': [
            ...rows,
            for (var n = 1; n < 9; n++)
              {...rows.last as Map, 'id': 'more.$n', 'name': 'Quixotin $n', 'what': 'Quixotin $n'},
          ],
        },
      };
      recorded['rows.fails'] = {
        'status': 409,
        'answer': {'detail': said * (text == 1 ? 4 : 3)},
      };
      addTearDown(() => recorded.removeWhere((name, _) => name.startsWith('rows.')));
      final meds = bensMeds()
        ..shows['GET medications'] = 'rows.list'
        ..next.addAll(['rows.fails', 'rows.fails', 'rows.fails']);
      await openMeds(tester, meds);
      await tester.tapOn(called('Mark taken: $morning'));
      await tester.later();
      Map<int, Rect> places() => {for (var n = 1; n < 9; n++) n: tester.getRect(called('Mark taken: Quixotin $n'))};
      final before = places();
      final hold = meds.holdsChanges = Completer<void>();
      await tester.tap(called('Mark taken: $morning'));
      await tester.pump(const Duration(milliseconds: 300));
      final now = places();
      // Where a finger was over one row's box, and is over another's
      final at = [
        for (final MapEntry(key: n, value: was) in before.entries)
          for (final MapEntry(key: m, value: its) in now.entries)
            if (n != m && was.overlaps(its)) was.intersect(its).center,
      ];
      expect(at, isNotEmpty);
      for (final it in at) {
        await tester.tapAt(it);
      }
      expect(meds.changes, hasLength(2));
      expect(find.text('Saving…'), findsOneWidget);
      // A moment later it's meant for what is there
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(at.first);
      await tester.pump();
      expect(find.text('Saving…'), findsNWidgets(2));
      hold.complete();
      await tester.pumpAndSettle();
      await tester.later();
    });
  }

  testWidgets('a line above the whole tab comes, so all of it moves: no tap for what came under the finger', (
    tester,
  ) async {
    final meds = bensMeds()..next.add('ben.taken');
    await openMeds(tester, meds);
    await tester.later();
    final was = tester.getCenter(called('Mark taken: $morning'));
    world.copying.value = true;
    while (tester.getCenter(called('Mark taken: $morning')) == was) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getCenter(called('Mark taken: $morning')).dy - was.dy, greaterThan(40));
    await tester.tapAt(tester.getCenter(called('Mark taken: $morning')));
    await tester.pump();
    expect(meds.changes, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(tester.getCenter(called('Mark taken: $morning')));
    await tester.pump();
    expect(meds.changes, hasLength(1));
    world.copying.value = false;
    await tester.pumpAndSettle();
    await tester.later();
  });

  testWidgets('the row a reminder led to stays the one it was as it is ticked, and as another one is sought', (
    tester,
  ) async {
    final phone = FakeReminderPhone(), meds = FakeMeds({'GET medications': 'ben.list'})..next.add('ben.taken');
    await openMeds(tester, meds, reminders: phone, now: () => DateTime(2026, 12, 11, 9));
    phone
      ..tap = (profile: 1, at: null)
      ..tapped();
    await tester.pumpAndSettle();
    final row = find.byKey(ValueKey((answered('ben.list')['today'] as List)[1]['id'] as String));
    final box = tester.element(row);
    meds.shows['GET medications'] = 'ben.list.taken';
    await tester.tapOn(called('Mark taken: $morning'));
    expect(called('Undo: $morning'), findsOneWidget);
    expect(box.mounted, isTrue);
    expect(find.byType(TodayCard), findsOneWidget);
  });
}
