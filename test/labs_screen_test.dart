import 'dart:async';
import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/labs.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/screens/labs/parts.dart';
import 'package:sanguity_app/screens/labs/value.dart';
import 'package:sanguity_app/screens/labs/value_row.dart';
import 'package:sanguity_app/screens/page.dart' show pageBrokeSaid;
import 'package:sanguity_app/screens/shape.dart';
import 'package:sanguity_app/screens/timeline/card.dart';
import 'package:sanguity_app/screens/whole.dart';

import 'fake_asker.dart';
import 'fake_labs.dart';
import 'labs_app.dart';
import 'small_phone.dart';
import 'ways.dart';

const outsideSaid = '3 of 7 labs are outside their reference range at their latest results.';

/// The row with this name.
Finder row(String name) => find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
Finder inRow(String name, Finder what) => find.descendant(of: row(name), matching: what);
Finder icon(Lucide which) => find.byWidgetPredicate((it) => it is LucideIcon && it.icon == which);

String _saidOn(ChoiceChip chip) => ((chip.label as ConstrainedBox).child! as Text).data!;

/// What the list says of the result before a lab's latest.
String beforeOf(String lab) =>
    rowsOf('odd.all')
            .firstWhere((it) => '${it['id']}'.endsWith('-words') && '${it['name']}'.startsWith(lab))['before_said']
        as String;

void main() {
  setUpAll(realLetters);

  void onAPhone(WidgetTester tester) {
    smallPhone(tester);
    tester.view.physicalSize = const Size(390, 844);
  }

  group('the list', () {
    testWidgets('says that it loads, then has the counts, the sentence, and the groups in their order', (tester) async {
      onAPhone(tester);
      final answers = Completer<void>();
      await openLabs(tester, ['ben'], settles: false, as: () => labs.holds['labs?show=all'] = answers);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      expect(find.byType(GreyShape), findsOneWidget); // its own shape, as it comes for the first time
      expect(find.byType(ChoiceChip), findsNothing);
      answers.complete();
      await tester.pumpAndSettle();
      expect(find.byType(GreyShape), findsNothing);
      final said = await tester.allSaid();
      expect(
        said,
        containsAllInOrder([
          'All 7',
          'Outside range 3',
          'New 5',
          outsideSaid,
          'Outside range',
          'Hemoglobin',
          'CBC w/o diff', // the panels' names too, once each here
          'Glucose',
          'Basic metabolic panel',
          'Hemoglobin A1c',
          'Platelets',
          'White Blood Cells',
          'Creatinine',
          'Other',
          'Ferritin',
        ]),
      );
    });

    testWidgets("a row: the value and its unit, the flag's word with its arrow, the day, New; not the change", (
      tester,
    ) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      for (final text in ['11.4 g/dL', 'Low', 'Nov 12, 2026', 'New']) {
        expect(inRow('Hemoglobin', find.text(whole(text), findRichText: true)), findsOneWidget, reason: text);
      }
      expect(find.textContaining('Down 0.1'), findsNothing); // it's on the lab's page
      expect(inRow('Hemoglobin', icon(Lucide.arrowDown)), findsOneWidget);
      expect(inRow('Hemoglobin', find.byType(Strip)), findsOneWidget);
      final place = (rowsOf('ben.all').first['value']! as Map)['place'];
      expect(tester.widget<Strip>(inRow('Hemoglobin', find.byType(Strip))).place, place);
      expect(inRow('Glucose', icon(Lucide.arrowUp)), findsOneWidget);
      expect(inRow('Glucose', find.text('High')), findsOneWidget);
      await tester.scrollTo(find.text('Platelets'));
      expect(inRow('Platelets', find.byType(FlagWord)), findsNothing);
      await tester.scrollTo(find.text('Creatinine'));
      expect(inRow('Creatinine', find.text('New')), findsNothing);
      await tester.scrollUntilVisible(find.text('Ferritin'), 200, scrollable: theList);
      expect(inRow('Ferritin', find.text('last taken 3 years ago')), findsOneWidget);
    });

    testWidgets('every row is read out as one: name, value with unit, flag, day', (tester) async {
      final semantics = tester.ensureSemantics();
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      expect(
        tester.getSemantics(called('Hemoglobin\n')),
        isSemantics(
          label: 'Hemoglobin\n11.4 g/dL\nLow\nNov 12, 2026\nCBC w/o diff\nRange 11.7–15.5\nNew',
          isButton: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets(
      'words, no range, a tie, dated ahead, flagged neither way: each says so, and has no strip it has no place for',
      (tester) async {
        final semantics = tester.ensureSemantics();
        onAPhone(tester);
        await openLabs(tester, ['odd']);
        final heard = <String>{};
        await tester.allSaid(
          each: () async {
            final root = tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!;
            bool look(SemanticsNode node) {
              heard.add(node.label);
              node.visitChildren(look);
              return true;
            }

            look(root);
            for (final strip in tester.widgetList<Strip>(find.byType(Strip))) {
              expect(strip.place, inInclusiveRange(0, 1));
            }
          },
        );
        expect(
          heard,
          containsAll([
            'No range (fictional)\n<6 mg/L\nJun 1, 2026\nNo reference range',
            'Tie (fictional)\n12 ng/mL\nLow\n30.25 ng/mL\nMay 1, 2026\nRange 20–200',
            'Ahead (fictional)\n130 µg/dL\nHigh\nMar 1, 2027\nRange 60–120\nDated after today',
            'At least (fictional)\n75 mL/min\nFeb 10, 2026\nRange ≥ 60',
            'Marked (fictional)\n5 mg/dL\nFlagged\nFeb 10, 2026',
            // one lab, two rows
            'At one time (fictional)\n15.08 mg/L\nHigh\nMay 10, 2026\nRange 3–10',
            'At one time (fictional)\nDetected 8\nFlagged\nMay 10, 2026\nResults given in words\nRange: Not detected',
            // one row, with the number before its words
            'Flagged words, number (fictional)\nDetected that day\nFlagged\nMay 10, 2026\nResults given in words\nRange: Not detected\n${beforeOf('Flagged words, number')}',
            'Virus antibody (fictional)\nNon-reactive\nJan 10, 2026\nGiven in words, not judged here',
          ]),
        );
        expect(heard, contains('Results given in words'));
        semantics.dispose();
      },
    );

    testWidgets('two rows of one lab open the same page', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['odd']);
      const name = 'At one time (fictional)';
      final [one, two] = [
        for (final it in rowsOf('odd.all'))
          if (it['name'] == name) it,
      ];
      expect([one['key'], one['id'] == two['id']], [two['key'], false]);
      await tester.openLab(name);
      await tester.back();
      expect(find.text(name), findsNWidgets(2)); // both are flagged
      await tester.tapOn(find.text(name).last);
      expect(labs.times('1 labs/${one['key']}'), 2);
    });
  });

  group('those outside their range', () {
    /// How often each row is in the list, by its id, and how often under the first heading.
    Future<(Map<String, int>, Set<String>)> listed(WidgetTester tester) async {
      final at = <String, Set<int>>{}, first = <String>{};
      final position = tester.state<ScrollableState>(theList).position;
      await tester.allSaid(
        each: () async {
          for (final it in find.byWidgetPredicate((it) => it is Lined && it.key is ValueKey<String>).evaluate()) {
            final id = ((it.widget as Lined).key! as ValueKey<String>).value;
            final top = (it.renderObject! as RenderBox).localToGlobal(Offset.zero).dy + position.pixels;
            (at[id] ??= {}).add(top.round());
            if ((it.findAncestorWidgetOfExactType<LongGroup>()!.key as ValueKey?)?.value == 'outside') first.add(id);
          }
        },
      );
      return ({for (final MapEntry(:key, :value) in at.entries) key: value.length}, first);
    }

    List<String> idsOf(String list) => [for (final row in rowsOf(list)) row['id']! as String];

    for (final book in ['ben', 'odd', 'chart', 'long', 'ten', 'fine', 'mixed']) {
      testWidgets('"$book": they come first, and every row there is, is there once', (tester) async {
        onAPhone(tester);
        await openLabs(tester, [book]);
        final (all, first) = await listed(tester);
        expect(all, {for (final id in idsOf('$book.all')) id: 1});
        expect(first, idsOf('$book.outside').toSet());
      });
    }

    testWidgets("each says its panel's name there, where the group has one, also to a screen reader", (tester) async {
      onAPhone(tester);
      final semantics = tester.ensureSemantics();
      await openLabs(tester, ['ben']);
      for (final (name, panel) in [
        ('Hemoglobin', 'CBC w/o diff'),
        ('Glucose', 'Basic metabolic panel'),
        ('Hemoglobin A1c', 'Basic metabolic panel'),
      ]) {
        await tester.scrollTo(find.text(name));
        expect(inRow(name, find.text(panel)), findsOneWidget, reason: name);
        expect(tester.getSemantics(called('$name\n')).label.split('\n'), contains(panel));
      }
      await tester.scrollTo(find.text('Platelets')); // under its panel's own heading
      expect(inRow('Platelets', find.text('CBC w/o diff')), findsNothing);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      await openLabs(tester, ['chart']); // its group has no name
      expect(inRow('Two ranges', find.byType(Whole)), findsNWidgets(1));
    });

    testWidgets('the rest, where it has no panels, is under a heading of its own', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['chart']);
      final said = await tester.allSaid();
      expect(said, containsAllInOrder(['Outside range', 'Two ranges', 'Other labs']));
      await tester.pumpWidget(const SizedBox());
      await openLabs(tester, ['fine']); // none is outside: as it was
      final fine = await tester.allSaid();
      expect(fine.where(['Outside range', 'Other labs'].contains), isEmpty);
    });

    Map<String, Object?> changed(String list, Map<String, Object?> its) => {...answered(list), ...its};

    for (final (why, answer) in [
      ('fails', (500, <String, Object?>{'detail': 'No.'})),
      ('is broken', (200, <String, Object?>{'groups': 'none'})),
      ('goes on past its first page', (200, changed('ben.outside', {'next': 200}))),
      ('is of other records by now', (200, changed('ben.outside', {'newest': 3}))),
      (
        'counts otherwise',
        (
          200,
          changed('ben.outside', {
            'counts': {'all': 7, 'outside': 2, 'since': 5},
          }),
        ),
      ),
    ]) {
      testWidgets('an answer for them that $why leaves the list as it is by panel', (tester) async {
        onAPhone(tester);
        await openLabs(tester, ['ben'], as: () => labs.fails['labs?show=outside'] = answer);
        final (all, first) = await listed(tester);
        expect(all, {for (final id in idsOf('ben.all')) id: 1});
        expect(first, isEmpty);
        expect(find.text('No.'), findsNothing);
      });
    }

    testWidgets('one the list by panel has only further on is there from the start, and once', (tester) async {
      onAPhone(tester);
      final late = rowsOf('many.all.2');
      const counts = {'all': 230, 'outside': 30, 'since': 0};
      await openLabs(
        tester,
        ['many'],
        as: () => labs.fails
          ..['labs?show=all'] = (200, changed('many.all', {'counts': counts}))
          ..['labs?show=outside'] = (
            200,
            changed('many.outside', {
              'counts': counts,
              'groups': [
                {'name': null, 'labs': late},
              ],
            }),
          ),
      );
      expect(find.text(late.first['name']! as String), findsOneWidget);
      final (all, first) = await listed(tester);
      expect(all, {
        for (final id in [...idsOf('many.all'), ...idsOf('many.all.2')]) id: 1,
      });
      expect(first, {for (final row in late) row['id']});
      expect(labs.times('1 labs?show=all&after=200'), 1); // the rest was asked for, though it adds nothing
    });

    testWidgets('they are asked for only where there are any, and only for the whole list', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['fine']);
      expect(labs.times('1 labs?show=outside'), 0);
      await tester.pumpWidget(const SizedBox());
      await openLabs(tester, ['ben']);
      final before = labs.times('1 labs?show=outside');
      await tester.tapOn(find.text('New 5'));
      expect([labs.times('1 labs?show=outside') - before, find.text('Outside range').evaluate().length], [0, 0]);
    });
  });

  group('the chips', () {
    testWidgets('each shows its own list, and never the last one under its name', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      final answers = labs.holds['labs?show=outside'] = Completer<void>();
      await tester.tapOn(find.text('Outside range 3'), settles: false);
      expect(find.text('Platelets'), findsNothing);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      expect(find.byType(GreyShape), findsNothing); // a wait after a tap
      answers.complete();
      await tester.pumpAndSettle();
      expect(
        await tester.allSaid(),
        allOf(containsAll(['Hemoglobin', 'Glucose', 'Hemoglobin A1c']), isNot(contains('Platelets'))),
      );
      await tester.tapOn(find.text('New 5'));
      expect(find.text('3 of 5 labs are outside their reference range at their latest new results.'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip).last).selected, isTrue);
    });

    testWidgets('a late answer to the last chip changes nothing', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      final answers = labs.holds['labs?show=outside'] = Completer<void>();
      await tester.tapOn(find.text('Outside range 3'), settles: false);
      await tester.tap(find.text('All 7'));
      await tester.pump();
      answers.complete();
      await tester.pumpAndSettle();
      expect(find.text('Platelets'), findsOneWidget);
    });

    testWidgets('nothing outside, nothing new: the sentences of the engine', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['fine']);
      await tester.tapOn(find.text('Outside range 0'));
      expect(find.text('None of the 2 labs is outside its reference range at its latest result.'), findsOneWidget);
      expect(find.text("No lab's latest result is flagged."), findsOneWidget);
      await tester.tapOn(find.text('New 0'));
      expect(find.text('Nothing new since you last looked.'), findsOneWidget);
    });

    testWidgets('no labs yet: one sentence, and what to do; no chips', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['none']);
      expect(find.text('No lab results yet'), findsOneWidget);
      expect(find.text('Lab results in the records you add show here.'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
    });
  });

  group('more than one answer', () {
    testWidgets('comes as one scrolls; a group that goes on is joined, and each lab is there once', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['many']);
      expect(labs.asked.where((ask) => ask.contains('after')), isEmpty);
      final said = await tester.allSaid();
      final names = [
        for (final list in ['many.all', 'many.all.2'])
          for (final row in rowsOf(list)) row['name'],
      ];
      expect(said.where((it) => it.startsWith('Marker')), names);
      expect(said, containsAll(['CBC w/o diff', 'Lipid panel']));
      expect(labs.times('1 labs?show=all&after=200'), 1);
      // From the end back up: one heading of the group that went on
      final headings = <double>{};
      while (true) {
        final at = tester.state<ScrollableState>(theList).position;
        for (final it in find.text('CBC w/o diff').evaluate()) {
          headings.add(at.pixels + (it.renderObject! as RenderBox).localToGlobal(Offset.zero).dy);
        }
        if (at.pixels == 0) break;
        at.jumpTo((at.pixels - 600).clamp(0, at.maxScrollExtent));
        await tester.pump();
      }
      expect(headings, hasLength(1));
    });

    testWidgets('one that fails says so where it would be, and can be tried again', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['many'], as: () => labs.fails['labs?show=all&after=200'] = (500, {'detail': 'No.'}));
      await tester.allSaid();
      expect(find.text('No.'), findsOneWidget);
      expect(labs.times('1 labs?show=all&after=200'), 1);
      labs.fails.clear();
      await tester.tapOn(find.text('Try again'));
      expect(await tester.allSaid(), contains(rowsOf('many.all.2').last['name']));
    });

    testWidgets('asked for again, it stays as long as it was', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['many']);
      await tester.allSaid();
      await tester.awayFor(const Duration(seconds: 5));
      expect(find.text(rowsOf('many.all.2').last['name'] as String), findsOneWidget);
    });
  });

  group("what's new", () {
    testWidgets('is marked as seen once, on leaving for another tab, and then no longer New', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben', 'ada']);
      await tester.allSaid();
      expect(labs.seen, isEmpty);
      await tester.go('Today');
      await tester.pumpAndSettle();
      expect(labs.seen, ['1 seen ${answered('ben.all')['newest']}']);
      await tester.go('Medicines');
      await tester.pumpAndSettle();
      expect(labs.seen, hasLength(1));
      await tester.go('Labs');
      await tester.pumpAndSettle();
      expect(find.text('Ferritin'), findsOneWidget); // where they were
      expect(find.text('New'), findsNothing);
      tester.state<ScrollableState>(theList).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('New'), findsNothing);
      expect(find.text('New 0'), findsOneWidget);
    });

    testWidgets("on leaving for another profile it's the first one's that is marked", (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben', 'ada']);
      await tester.choose('Ada');
      await tester.pumpAndSettle();
      expect(labs.seen, ['1 seen ${answered('ben.all')['newest']}']);
      expect(find.text("Ada's own marker"), findsOneWidget);
    });

    testWidgets('as the app is put away, once; a call or a notification over it is no leaving', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      await appIs(AppLifecycleState.inactive);
      await tester.pump();
      expect(labs.seen, isEmpty);
      await tester.awayFor(const Duration(seconds: 5));
      expect(labs.seen, hasLength(1));
      expect(find.text('New'), findsNothing);
    });

    testWidgets("a lab's page is no leaving", (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      await tester.openLab('Hemoglobin');
      await tester.back();
      expect(labs.seen, isEmpty);
      expect(find.text('New'), findsWidgets);
    });

    testWidgets('never from an answer that was not shown: too late, broken, or behind the lock', (tester) async {
      onAPhone(tester);
      final answers = Completer<void>();
      await openLabs(tester, ['ben'], settles: false, as: () => labs.holds['labs?show=all'] = answers);
      await tester.go('Today');
      await tester.pump(const Duration(milliseconds: 300));
      answers.complete(); // while the Overview shows
      labs.holds.clear();
      await tester.pumpAndSettle();
      await tester.go('Medicines');
      await tester.pumpAndSettle();
      expect(labs.seen, isEmpty);
      await tester.go('Labs'); // now it's shown
      await tester.pumpAndSettle();
      expect(find.text('New'), findsWidgets);
      await tester.go('Medicines');
      await tester.pumpAndSettle();
      expect(labs.seen, hasLength(1));
    });

    testWidgets('never from an error', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben'], as: () => labs.fails['labs?show=all'] = (500, {'detail': 'No.'}));
      await tester.go('Today');
      await tester.pumpAndSettle();
      expect(labs.seen, isEmpty);
    });

    testWidgets('that could not be told is told the next time', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben'], as: () => labs.fails['seen'] = (500, {'detail': 'No.'}));
      await tester.go('Today');
      await tester.pumpAndSettle();
      labs.fails.clear();
      await tester.go('Labs');
      await tester.pumpAndSettle();
      expect(find.text('New'), findsWidgets);
      await tester.go('Today');
      await tester.pumpAndSettle();
      expect(labs.seen, hasLength(2));
    });
  });

  group('an answer on its way', () {
    testWidgets("is dropped as another profile shows: never one person's labs under another's name", (tester) async {
      onAPhone(tester);
      final answers = Completer<void>();
      await openLabs(tester, ['ben', 'ada'], settles: false, as: () => labs.holds['labs?show=all'] = answers);
      await tester.choose('Ada');
      answers.complete();
      await tester.pumpAndSettle();
      expect(find.text("Ada's own marker"), findsOneWidget);
      expect(find.text('Hemoglobin'), findsNothing);
      expect(labs.seen, isEmpty);
    });

    testWidgets("is dropped behind the lock, and asked for again once it's open", (tester) async {
      onAPhone(tester);
      final answers = Completer<void>();
      await openLabs(tester, ['ben'], settles: false, as: () => labs.holds['labs?show=all'] = answers);
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      answers.complete();
      await tester.pumpAndSettle();
      expect(lock.state, LockState.locked);
      expect(find.text('Hemoglobin'), findsNothing);
      expect(labs.seen, isEmpty);
      final before = labs.times('1 labs?show=all');
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(labs.times('1 labs?show=all'), greaterThan(before));
      expect(find.text('Hemoglobin'), findsOneWidget);
    });
  });

  testWidgets('another time zone, a new day and the way back into the app each ask again', (tester) async {
    onAPhone(tester);
    await openLabs(tester, ['ben']);
    int asked() => labs.times('1 labs?show=all');
    var before = asked();
    engine.onZone!();
    await tester.pumpAndSettle();
    expect(asked(), before + 1);
    before = asked();
    await tester.pump(const Duration(hours: 24, seconds: 2));
    await tester.pumpAndSettle();
    expect(asked(), greaterThan(before));
    before = asked();
    await tester.awayFor(const Duration(seconds: 5));
    expect(asked(), greaterThan(before));
  });

  testWidgets('each error is said, and tried again', (tester) async {
    onAPhone(tester);
    for (final (answer, said) in [
      ((500, <String, Object?>{'detail': 'It went wrong.'}), 'It went wrong.'),
      ((200, <String, Object?>{'groups': 'none'}), pageBrokeSaid),
      ((200, {...answered('ben.all'), 'counts': null}), pageBrokeSaid),
      (
        (
          200,
          {
            ...answered('ben.all'),
            'groups': [
              {
                'name': null,
                'labs': [
                  {
                    ...rowsOf('ben.all').first,
                    'value': {...rowsOf('ben.all').first['value']! as Map, 'flag': 'purple'},
                  },
                ],
              },
            ],
          },
        ),
        pageBrokeSaid,
      ),
    ]) {
      await openLabs(tester, ['ben'], as: () => labs.fails['labs?show=all'] = answer);
      expect(find.text(said), findsOneWidget);
      expect(find.text('Hemoglobin'), findsNothing);
      labs.fails.clear();
      await tester.tapOn(find.text('Try again'));
      expect(find.text('Hemoglobin'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('over an error the chips are there without the counts of before', (tester) async {
    onAPhone(tester);
    await openLabs(tester, ['ben']);
    labs.fails['labs?show=outside'] = (500, {'detail': 'It went wrong.'});
    await tester.tapOn(find.text('Outside range 3'));
    expect(find.text('It went wrong.'), findsOneWidget);
    expect(
      [for (final it in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) _saidOn(it)],
      ['All', 'Outside range', 'New'],
    );
    await tester.tapOn(find.text('All'));
    expect(find.text('Outside range 3'), findsOneWidget);
    expect(find.text('Platelets'), findsOneWidget);
  });

  group('the range', () {
    /// Every row there is, of every list recorded.
    final rows = {
      for (final name in recorded.keys)
        if (answered(name)['groups'] != null)
          for (final it in rowsOf(name)) '${it['id']} ${jsonEncode(it['value'])}': it,
    };

    for (final width in [360.0, 390.0]) {
      for (final text in [1.0, 1.3, 2.0]) {
        testWidgets('is said in every row that has one, $width wide, text at ${text * 100}%, and always read out', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          smallPhone(tester, text: text);
          tester.view.physicalSize = Size(width, 640);
          var strips = 0, ranges = 0;
          for (final it in rows.values) {
            final row = LabRow(it), said = row.latest.value.rangeSaid;
            await tester.pumpWidget(
              alone(
                Material(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: Look.edge),
                    child: Builder(builder: (context) => ValueRow.ofLab(context, row, onTap: () {})),
                  ),
                ),
              ),
            );
            expect(tester.takeException(), isNull);
            final isStrip = find.byType(Strip).evaluate().isNotEmpty;
            if (isStrip) strips++;
            if (said == null) continue;
            ranges++;
            expect(find.text(said), isStrip ? findsNothing : findsOneWidget, reason: row.name);
            expect(tester.getSemantics(find.byType(ValueRow)).label.split('\n'), contains(said), reason: row.name);
          }
          expect(ranges, greaterThan(100));
          expect(strips, text == 1 ? greaterThan(0) : greaterThanOrEqualTo(0));
          semantics.dispose();
        });
      }
    }

    for (final wide in [48.0, 72.0, 200.0, 358.0]) {
      testWidgets('a value just past a limit has its mark outside the band, $wide wide', (tester) async {
        // As the engine places 11.6 and 15.6 in 11.7–15.5, and a limit itself
        double placeOf(double value) => .25 + (value - 11.7) / (15.5 - 11.7) / 2;
        for (final isGauge in [false, true]) {
          for (final (value, side) in [(11.6, -1), (11.69, -1), (15.51, 1), (15.6, 1), (11.8, 0), (15.4, 0)]) {
            final place = placeOf(value);
            final drawn = isGauge ? Gauge(place, isFlagged: side != 0) : Strip(place, isFlagged: side != 0);
            await tester.pumpWidget(
              alone(
                Center(
                  child: SizedBox(width: wide, height: 24, child: drawn),
                ),
              ),
            );
            final bars = <RRect>[], marks = <Offset>[];
            expect(
              find.descendant(of: find.byWidget(drawn), matching: find.byType(CustomPaint)),
              paints..everything((method, args) {
                if (method == #drawRRect) bars.add(args[0] as RRect);
                if (method == #drawCircle) marks.add(args[0] as Offset);
                return true;
              }),
            );
            final band = bars[1], at = marks.first.dx;
            expect(
              at < band.left
                  ? -1
                  : at > band.right
                  ? 1
                  : 0,
              side,
              reason: '$value, gauge: $isGauge',
            );
          }
        }
      });
    }

    testWidgets("the strip's mark is red where the value is flagged, and only there", (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      for (final (name, color) in [('Hemoglobin', Look.light.crit), ('Platelets', Look.light.lab)]) {
        final strip = find.descendant(of: inRow(name, find.byType(Strip)), matching: find.byType(CustomPaint));
        expect(
          strip,
          paints
            ..circle(color: Look.light.surface)
            ..circle(color: color),
          reason: name,
        );
      }
    });
  });

  testWidgets('a second result at the same time is drawn in the row too, with its own flag', (tester) async {
    onAPhone(tester);
    Map both(String name) {
      final list = jsonDecode(jsonEncode(answered(name))) as Map;
      for (final group in list['groups'] as List) {
        for (final row in (group as Map)['labs'] as List) {
          if ((row as Map)['name'] != 'Tie (fictional)') continue;
          final other = (row['also'] as List).single as Map;
          other['flag'] = 'high';
          other['flag_said'] = 'High';
        }
      }
      return list;
    }

    await openLabs(
      tester,
      ['odd'],
      as: () => labs.fails
        ..['labs?show=all'] = (200, both('odd.all'))
        ..['labs?show=outside'] = (200, both('odd.outside')),
    );
    await tester.scrollTo(find.text('Tie (fictional)'));
    for (final said in ['12 ng/mL', 'Low', '30.25 ng/mL', 'High']) {
      expect(inRow('Tie (fictional)', find.text(whole(said), findRichText: true)), findsOneWidget, reason: said);
    }
  });

  group('no words run into each other', () {
    testWidgets('at the usual size the strip and the value are beside the name', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['ben']);
      final name = tester.getRect(find.text('Hemoglobin')),
          strip = tester.getRect(inRow('Hemoglobin', find.byType(Strip)));
      final value = tester.getRect(inRow('Hemoglobin', find.byType(ValueWords)));
      expect(name.right, lessThan(strip.left));
      expect(strip.right, lessThan(value.left));
    });

    testWidgets('a long name or unit: the strip goes first, then the value goes under the name, whole', (tester) async {
      onAPhone(tester);
      await openLabs(tester, ['long']);
      expect(inRow('Glomerular filtration rate', find.byType(Strip)), findsNothing);
      final name = rowsOf('long.all').first['name']! as String;
      expect(inRow(name, find.byType(Strip)), findsNothing);
      expect(
        tester.getRect(find.text(name)).bottom,
        lessThanOrEqualTo(tester.getRect(inRow(name, find.byType(ValueWords))).top),
      );
      expect(find.text('1234567.89 nanomol/min/mg protein', findRichText: true), findsOneWidget);
    });

    testWidgets('at 200% too', (tester) async {
      smallPhone(tester, text: 2);
      await openLabs(tester, ['ben']);
      for (final chip in tester.renderObjectList<RenderBox>(find.byType(ChoiceChip))) {
        final its = chip.localToGlobal(Offset.zero) & chip.size;
        expect([its.left >= 0, its.right <= 360], [true, true]); // none is cut off
      }
      expect(find.byType(Strip), findsNothing);
    });
  });

  for (final (book, has) in [
    ('ben', '11.4 g/dL'),
    ('odd', 'Given in words, not judged here'),
    ('long', '1234567.89 nanomol/min/mg protein'),
    ('none', 'No lab results yet'),
  ]) {
    labsForEveryone('Labs of "$book"', has: has, show: (tester) => openLabs(tester, [book]));
  }
}
