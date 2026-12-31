import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/meds.dart';
import 'package:sanguity_app/screens/meds/dose_rows.dart' show TodayCard, pastSaid, savingSaid;
import 'package:sanguity_app/screens/meds/today_card.dart';
import 'package:sanguity_app/screens/today_screen.dart';

import 'fake_meds.dart';
import 'meds_app.dart' show isTicked;
import 'overview_app.dart';
import 'small_phone.dart';
import 'ways.dart';

// Today's medicines on Today, and the greeting over them.

void main() {
  bool there(String said) => find.text(said).evaluate().isNotEmpty;
  final card = find.byType(MedicineCard);
  const first = 'Lisinopril 10 mg, 1 tablet at 8:00', second = 'Metformin 500 mg, 1 tablet at 8:00';
  const third = 'Metformin 500 mg, 1 tablet at 6:00';
  Finder box(String what) => called('$what: $second');
  Finder inCard(Finder what) => find.descendant(of: card, matching: what);
  bool counts(int done, int all) =>
      find.bySemanticsLabel('$done of $all done today').evaluate().length == 1 && there('$done/$all');
  DateTime at(int hour, [int minute = 0]) => DateTime(2026, 12, 11, hour, minute);

  /// Its Today, with what [dosesAre] of that name.
  Future<FakeMeds> opens(WidgetTester tester, String name, {DateTime Function()? now, List<String>? names}) async {
    final has = bookOf('bens')..shows['GET overview'] = name;
    await openOverview(tester, has, now: now ?? () => at(7), names: names ?? ['Ben']);
    return has;
  }

  /// Longer than a second tap is let go of.
  Future<void> moment(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
  }

  /// What was felt in the hand from now on.
  List<Object?> feels(WidgetTester tester) {
    final felt = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    return felt;
  }

  const light = 'HapticFeedbackType.lightImpact', longer = 'HapticFeedbackType.successNotification';

  group('the greeting', () {
    test('goes by the hour', () {
      expect(
        [for (final hour in [0, 3, 4, 11, 12, 16, 17, 23]) greetingAt(hour)],
        [
          for (final (said, times) in [('evening', 2), ('morning', 2), ('afternoon', 2), ('evening', 2)])
            for (var i = 0; i < times; i++) 'Good $said',
        ],
      );
    });

    testWidgets('is there before any answer, and another one as the hours go by with the app open', (tester) async {
      var now = at(11, 59);
      final has = bookOf('bens')..holds = Completer();
      await openOverview(tester, has, now: () => now, settles: false);
      expect(there('Good morning, Ben'), isTrue);
      has.holds!.complete();
      await tester.pumpAndSettle();
      now = at(12);
      await tester.pump(const Duration(seconds: 62));
      expect([there('Good morning, Ben'), there('Good afternoon, Ben')], [false, true]);
      now = at(17, 30);
      await tester.awayFor(const Duration(seconds: 5)); // no timer runs while the phone sleeps
      expect(there('Good evening, Ben'), isTrue);
    });

    testWidgets('has the name alone for one person; with several the bar keeps it, as the greeting scrolls away', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openOverview(tester, bookOf('bens'), now: () => at(9));
      expect(find.textContaining('Ben'), findsOneWidget);
      await openOverview(tester, bookOf('bens'), names: ['Ben', 'Ada', 'Zoë'], now: () => at(9));
      expect([there('Good morning, Ben'), there('Ben')], [true, true]);
      final at0 = tester.state<ScrollableState>(theList).position;
      at0.jumpTo(at0.maxScrollExtent);
      await tester.pumpAndSettle();
      expect([find.text('Good morning, Ben').hitTestable().evaluate(), find.text('Ben').hitTestable().evaluate().length], [
        isEmpty,
        1,
      ]);
      await tester.choose('Zoë');
      expect([there('Good morning, Zoë'), there('Zoë'), find.textContaining('Ben').evaluate()], [true, true, isEmpty]);
      semantics.dispose();
    });
  });

  group('the ring', () {
    testWidgets('counts those with a time that are taken, late or skipped; the rest of the card says which', (
      tester,
    ) async {
      for (final (index, (states, done)) in [
        (['taken', null, null], 1),
        (['taken', 'skipped', null], 2),
        (['late', null, 'taken'], 2),
        ([null, null, null], 0),
      ].indexed) {
        dosesAre('ring$index', timedAs(states));
        await opens(tester, 'ring$index');
        expect(counts(done, 3), isTrue, reason: '$states');
        expect([there(yourMedicinesSaid), there(allDoneSaid)], [true, false], reason: '$states');
      }
    });

    testWidgets("not those without a time, and there's none where only those are", (tester) async {
      dosesAre('needed', const [], untimed: [untimedAs('As needed', 'Mint drops', does: 'Log a dose')]);
      await opens(tester, 'needed');
      expect([there(yourMedicinesSaid), there('Mint drops'), there('Log a dose')], [true, true, true]);
      expect(find.bySemanticsLabel(RegExp('done today')), findsNothing);
      expect(there(allDoneSaid), isFalse);
    });

    testWidgets("none on a day of so many that only some are here, and that isn't said to be done", (tester) async {
      await openOverview(tester, bookOf('many'));
      expect([find.bySemanticsLabel(RegExp('done today')).evaluate(), there(yourMedicinesSaid)], [isEmpty, true]);
      final doses = (answered('many.overview')['doses']! as Map).cast<String, Object?>();
      expect(TodayInShort({...doses, 'today': timedAs(['taken', 'taken', 'taken'])}).isAllDone, isFalse);
    });

    testWidgets('no medicines at all: no card', (tester) async {
      await openOverview(tester, bookOf('fine'));
      expect(card, findsNothing);
    });
  });

  group("that's everything", () {
    testWidgets('once each is taken or skipped, and every one can be undone there', (tester) async {
      dosesAre('all', timedAs(['taken', 'skipped', 'late']));
      await opens(tester, 'all', now: () => at(23, 30));
      expect([there(allDoneSaid), there(yourMedicinesSaid), counts(3, 3), there(pastSaid)], [true, false, true, false]);
      for (final what in [first, second, third]) {
        expect(called('Undo: $what'), findsOneWidget);
      }
    });

    testWidgets("never while this morning's is left, however late it is and whatever else was taken", (tester) async {
      dosesAre('overdue', timedAs(['taken', null, 'taken']));
      for (final hour in [7, 12, 23]) {
        await opens(tester, 'overdue', now: () => at(hour));
        expect([there(allDoneSaid), counts(2, 3), box('Mark taken').evaluate().length], [false, true, 1], reason: '$hour');
        expect(there(pastSaid), hour > 8, reason: '$hour');
      }
    });

    test('not where a dose may be missing, or a medication without a time has nothing logged that may be due', () {
      final its = (answered('bens.overview')['doses']! as Map).cast<String, Object?>();
      bool done(List<DoseRow> untimed, {Object? damaged}) => TodayInShort({
        ...its,
        'today': timedAs(['taken', 'taken', 'taken']),
        'any_time': untimed,
        'damaged': damaged,
      }).isAllDone;
      final taken = [
        {'id': 7, 'said': 'Taken · 9:00 AM'},
      ];
      expect(done([]), isTrue);
      expect(done([untimedAs('As needed', 'a', does: 'Log a dose')]), isTrue);
      expect(done([untimedAs('Not today', 'a', does: null)]), isTrue);
      expect(done([untimedAs('Any time', 'a', logged: taken)]), isTrue);
      expect(done([untimedAs('Any time', 'a')]), isFalse);
      expect(done([untimedAs('Words from a later engine', 'a')]), isFalse);
      expect(done([], damaged: {'said': "One line can't be read."}), isFalse);
    });
  });

  group('past its time', () {
    testWidgets('is said from the minute after, while the page is open, with a sign and not in red', (tester) async {
      var now = at(8);
      await opens(tester, 'bens.overview', now: () => now);
      expect(there(pastSaid), isFalse);
      now = at(8, 1);
      await tester.pump(const Duration(seconds: 62));
      expect(find.text(pastSaid), findsOneWidget); // not of the one that's taken, nor of tonight's
      expect(inCard(find.byWidgetPredicate((it) => it is LucideIcon && it.icon == Lucide.history)), findsOneWidget);
      expect(tester.widget<Text>(find.text(pastSaid)).style!.color, Look.onHero);
      now = at(18, 1);
      await tester.awayFor(const Duration(seconds: 5));
      expect(find.text(pastSaid), findsNWidgets(2));
    });

    testWidgets("not by a clock whose day isn't the engine's", (tester) async {
      await opens(tester, 'bens.overview', now: () => DateTime(2026, 12, 12, 9));
      expect(there(pastSaid), isFalse);
    });

    testWidgets('logging it moves no other row', (tester) async {
      dosesAre('one', timedAs(['taken', 'taken', null]));
      final has = await opens(tester, 'bens.overview', now: () => at(9));
      final before = tester.getTopLeft(called('Mark taken: $third'));
      has
        ..holdsChanges = Completer()
        ..next.add(() {
          has.shows['GET overview'] = 'one';
          return 'one.done';
        });
      await tester.tap(box('Mark taken'));
      await tester.pump();
      expect([there(savingSaid), there(pastSaid)], [true, false]);
      expect(tester.getTopLeft(called('Mark taken: $third')), before);
      has.holdsChanges!.complete();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(called('Mark taken: $third')), before);
      await moment(tester);
    });
  });

  group('a tick', () {
    testWidgets('shows, counts and is felt once the engine has saved it; a second tap meanwhile does nothing', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics(), felt = feels(tester);
      dosesAre('two', timedAs(['taken', 'taken', null]));
      final has = await opens(tester, 'bens.overview');
      has
        ..holdsChanges = Completer()
        ..next.add(() {
          has.shows['GET overview'] = 'two';
          return 'two.done';
        });
      final middle = tester.getCenter(box('Mark taken'));
      await tester.tapAt(middle);
      await tester.tapAt(middle);
      await tester.pump(const Duration(seconds: 2)); // longer than a second tap is let go of by itself
      await tester.tapAt(middle);
      await tester.tap(find.text('Metformin 500 mg').first);
      await tester.pump();
      expect([counts(1, 3), there(savingSaid), box('Undo').evaluate(), felt], [true, true, isEmpty, isEmpty]);
      expect(has.changes, hasLength(1));
      has.holdsChanges!.complete();
      await tester.pumpAndSettle();
      expect(tester.getSemantics(box('Undo')), isTicked(true));
      expect([counts(2, 3), felt], [true, [light]]);
      await moment(tester);
      semantics.dispose();
    });

    testWidgets("that isn't saved: the row goes back, and says so with the sign, in white", (tester) async {
      final felt = feels(tester), has = await opens(tester, 'bens.overview', now: () => at(9));
      has.next.add(FakeMeds.lost);
      await tester.tap(box('Mark taken'));
      await tester.pumpAndSettle();
      expect([counts(1, 3), box('Mark taken').evaluate().length, felt], [true, 1, isEmpty]);
      expect(tester.widget<Text>(find.text(brokeSaid)).style!.color, Look.onHero);
      expect(inCard(find.byWidgetPredicate((it) => it is LucideIcon && it.icon == Lucide.triangleAlert)), findsOneWidget);
      // Nothing on the card is red
      final reds = {Look.light.crit, Look.dark.crit};
      expect(
        tester.widgetList<Text>(inCard(find.byType(Text))).map((it) => it.style?.color).where(reds.contains),
        isEmpty,
      );
      await moment(tester);
    });

    testWidgets('of the last one is felt longer, and the card says that it was', (tester) async {
      final felt = feels(tester);
      dosesAre('left', timedAs(['taken', null, 'taken']));
      dosesAre('none left', timedAs(['taken', 'taken', 'taken']));
      final has = await opens(tester, 'left');
      has.next.add(() {
        has.shows['GET overview'] = 'none left';
        return 'none left.done';
      });
      await tester.tap(box('Mark taken'));
      await tester.pumpAndSettle();
      expect([there(allDoneSaid), counts(3, 3), felt], [true, true, [longer]]);
      await moment(tester);
      has.next.add(() {
        has.shows['GET overview'] = 'left';
        return 'left.done';
      });
      await tester.tap(box('Undo'));
      await tester.pumpAndSettle();
      expect([there(allDoneSaid), counts(2, 3), felt], [false, true, [longer]]);
      await moment(tester);
    });

    testWidgets("a tap on its words logs it too, and never takes one back", (tester) async {
      dosesAre('two', timedAs(['taken', 'taken', null]));
      final has = await opens(tester, 'bens.overview');
      await tester.tap(find.text('Lisinopril 10 mg')); // it's taken
      await tester.pumpAndSettle();
      expect(has.changes, isEmpty);
      has.next.add(() {
        has.shows['GET overview'] = 'two';
        return 'two.done';
      });
      await tester.tap(find.text('Metformin 500 mg').first);
      await tester.pumpAndSettle();
      expect([has.changes.length, counts(2, 3)], [1, true]);
      await moment(tester);
    });

    testWidgets('logged elsewhere, and seen as the app comes back', (tester) async {
      final felt = feels(tester);
      dosesAre('two', timedAs(['taken', 'taken', null]));
      final has = await opens(tester, 'bens.overview');
      has.shows['GET overview'] = 'two';
      await tester.awayFor(const Duration(seconds: 5));
      expect([counts(2, 3), box('Undo').evaluate().length, felt], [true, 1, isEmpty]);
      await moment(tester);
    });

    testWidgets('on Medicines it is counted here, and felt only where Today shows', (tester) async {
      final felt = feels(tester);
      dosesAre('two', timedAs(['taken', 'taken', null]));
      final has = await opens(tester, 'bens.overview');
      await tester.goes('Medicines');
      expect(find.byType(TodayCard), findsOneWidget);
      has.next.add(() {
        has.shows['GET overview'] = 'two';
        return 'two.done';
      });
      await tester.tap(box('Mark taken').first);
      await tester.pumpAndSettle();
      await tester.goes('Today');
      expect([counts(2, 3), felt], [true, isEmpty]);
      await moment(tester);
    });

    testWidgets('its sheet has the colours of the page, and skipping one counts', (tester) async {
      dosesAre('skipped', timedAs(['taken', 'skipped', null]));
      final has = await opens(tester, 'bens.overview');
      await tester.tap(find.bySemanticsLabel('More for Metformin 500 mg, 1 tablet at 8:00\u00a0AM'));
      await tester.pumpAndSettle();
      final row = tester.element(find.text('Mark skipped'));
      expect(DefaultTextStyle.of(row).style.color, Look.light.ink);
      has.next.add(() {
        has.shows['GET overview'] = 'skipped';
        return 'skipped.done';
      });
      await tester.tap(find.text('Mark skipped'));
      await tester.pumpAndSettle();
      expect([(has.changes.single.body as Map)['state'], counts(2, 3)], ['skipped', true]);
      await moment(tester);
    });

    testWidgets('and the ring stand still where the phone asks for less motion', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await opens(tester, 'bens.overview');
      expect(
        [
          for (final one in tester.widgetList<ImplicitlyAnimatedWidget>(
            inCard(find.byWidgetPredicate((it) => it is AnimatedScale || it is TweenAnimationBuilder)),
          ))
            one.duration,
        ],
        everyElement(Duration.zero),
      );
    });
  });

  testWidgets("midnight: the new day's doses, and none of the old one's is said to be done", (tester) async {
    var now = DateTime(2026, 12, 11, 23, 59, 30);
    dosesAre('all', timedAs(['taken', 'taken', 'taken']));
    final has = await opens(tester, 'all', now: () => now);
    expect(there(allDoneSaid), isTrue);
    has.shows['GET overview'] = 'bens.overview.newday';
    now = DateTime(2026, 12, 12, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect([there(allDoneSaid), counts(0, 3), there(pastSaid)], [false, true, false]);
  });

  /// Everything the card can have at once.
  Future<void> full(WidgetTester tester) async {
    dosesAre(
      'full',
      timedAs(['skipped', null, null]),
      untimed: [
        untimedAs('As needed', 'Mint drops', does: 'Log a dose', logged: [
          {'id': 7, 'said': 'Taken · 9:00 AM · 2 drops'},
        ]),
        untimedAs('Not today', 'Oat syrup', does: null),
      ],
    );
    final has = await opens(tester, 'full', now: () => at(19));
    has.next.add(FakeMeds.lost);
    await tester.tapOn(box('Mark taken'));
    await moment(tester);
  }

  everyoneCanUse('The medicine card', last: 'Make a backup', show: full);

  everyoneCanUse(
    'The medicine card, all done',
    last: 'Make a backup',
    show: (tester) async {
      dosesAre('all', timedAs(['taken', 'skipped', 'late']));
      await opens(tester, 'all', names: ['Ben', 'Ada']);
    },
  );

  group('in the letters of the app', () {
    setUpAll(realLetters);
    for (final text in [1.0, 2.0]) {
      testWidgets('no word is torn, text at ${text * 100}%', (tester) async {
        smallPhone(tester, text: text);
        await full(tester);
        expect(torn(tester), isEmpty);
        dosesAre('all', timedAs(['taken', 'taken', 'taken']));
        await opens(tester, 'all');
        expect([there(allDoneSaid), torn(tester)], [true, isEmpty]);
      });
    }
  });
}
