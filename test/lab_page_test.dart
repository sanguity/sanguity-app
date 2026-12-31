import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/labs.dart' show LabRow;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart' show browserSaid;
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/screens/labs/chart.dart';
import 'package:sanguity_app/screens/labs/lab_page.dart';
import 'package:sanguity_app/screens/labs/labs_screen.dart';
import 'package:sanguity_app/screens/labs/value.dart';
import 'package:sanguity_app/screens/labs/value_row.dart';
import 'package:sanguity_app/screens/more/profile_page.dart';
import 'package:sanguity_app/screens/page.dart' show Heading;
import 'package:sanguity_app/screens/whole.dart';
import 'package:sanguity_app/when.dart';

import 'fake_labs.dart';
import 'fake_more.dart' show FakeMore;
import 'labs_app.dart';
import 'more_app.dart' as more;
import 'small_phone.dart';
import 'ways.dart';

String keyOf(String book, String name) =>
    rowsOf('$book.all').firstWhere((row) => row['name'] == name)['key']! as String;

/// A result's day and value, as the page has them below each other.
List<(String, String)> resultsIn(List<Object?> all) => [
  for (final it in all.cast<Map<Object?, Object?>>())
    ((it['value']! as Map)['day'] as String, (it['value']! as Map)['said'] as String),
];

void main() {
  setUpAll(realLetters);

  void onAPhone(WidgetTester tester) {
    smallPhone(tester);
    tester.view.physicalSize = const Size(390, 844);
  }

  /// The page of one lab of a book, opened from the list.
  Future<void> openPage(WidgetTester tester, String book, String name, {List<String> others = const []}) async {
    await openLabs(tester, [book, ...others]);
    await tester.openLab(name);
  }

  Future<void> openAbout(WidgetTester tester) async {
    await tester.scrollTo(find.text('What is this test?'));
    await tester.tapOn(find.text('What is this test?'));
  }

  testWidgets('what the test is comes with a tap on its line, and stays open for another span', (tester) async {
    onAPhone(tester);
    await openPage(tester, 'ben', 'Hemoglobin');
    final about = (answered('ben.Hemoglobin')['about']! as Map)['said'] as String;
    await tester.scrollTo(find.text('What is this test?'));
    expect([find.text(about).evaluate().length, find.text('Read more at MedlinePlus').evaluate().length], [0, 0]);
    await openAbout(tester);
    expect(find.text(about), findsOneWidget);
    tester.state<ScrollableState>(theList).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tapOn(find.text('1 year'));
    await tester.scrollTo(find.text(about));
  });

  testWidgets('with that line open, nothing of it is seen behind the lock, nor once the records are others', (
    tester,
  ) async {
    onAPhone(tester);
    await openPage(tester, 'ben', 'Hemoglobin');
    await openAbout(tester);
    final about = find.text((answered('ben.Hemoglobin')['about']! as Map)['said'] as String);
    await tester.locks();
    expect(about.hitTestable(), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(about.hitTestable(), findsOneWidget); // as it was left
    labs.fails['labs/'] = (200, answered('odd.Virus antibody (fictional)'));
    engine.onZone!();
    await tester.pumpAndSettle();
    expect([about.evaluate().length, find.text('What is this test?').evaluate().length], [0, 0]);
  });

  testWidgets('a change since earlier the same day says that, and no day', (tester) async {
    onAPhone(tester);
    await openPage(tester, 'chart', 'One day');
    final said = await tester.allSaid();
    expect(said.where((it) => it.endsWith(' from earlier that day')), isNotEmpty);
    expect(said.where((it) => it.contains(' since May 5')), isEmpty);
  });

  testWidgets('its value with unit, flag and day, where from, the change; the chart; what the test is; all results', (
    tester,
  ) async {
    onAPhone(tester);
    await openPage(tester, 'ben', 'Hemoglobin');
    await openAbout(tester);
    tester.state<ScrollableState>(theList).position.jumpTo(0);
    await tester.pumpAndSettle();
    final said = await tester.allSaid();
    expect(
      said,
      containsAllInOrder([
        'Hemoglobin',
        '11.4 g/dL',
        'Low',
        'Nov 12, 2026 · csv-labs',
        'Down 0.1 since Aug 4, 2026',
        'Range 11.7–15.5',
        '1 year',
        '2 years',
        'All',
        'Jan 20, 2026: Iron tablets started',
        'What is this test?',
        ((answered('ben.Hemoglobin')['about']! as Map)['said'] as String),
        ((answered('ben.Hemoglobin')['about']! as Map)['why'] as String),
        'This is about the test in general, not about any result in these records.',
        'Adapted from MedlinePlus, U.S. National Library of Medicine. Not reviewed by a clinician yet.',
        'Read more at MedlinePlus',
        'All results',
        'Nov 12, 2026',
        'Aug 4, 2026',
        '11.5 g/dL',
        'Dec 3, 2024',
        '13.1 g/dL',
      ]),
    );
  });

  group('what leads', () {
    /// The page of that lab with another latest value.
    Future<void> openWith(WidgetTester tester, String said, {String? unit}) async {
      final page = jsonDecode(jsonEncode(answered('ben.Hemoglobin'))) as Map;
      (page['value'] as Map)['said'] = said;
      if (unit != null) (page['value'] as Map)['unit'] = unit;
      await openLabs(tester, ['ben'], as: () => labs.fails['labs/'] = (200, page));
      await tester.openLab('Hemoglobin');
    }

    /// The number's own.
    TextStyle styleOf(WidgetTester tester) {
      final words = find.descendant(of: find.byType(ValueWords).first, matching: find.byType(RichText));
      return ((tester.widget<RichText>(words).text as TextSpan).children!.single as TextSpan).style!;
    }

    testWidgets("is the value, in the headings' letters and 64 high, under the small name", (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      final its = styleOf(tester);
      expect([its.fontFamily, its.fontSize, its.color], ['SourceSerif4', 64, Look.light.crit]);
      final name = find.descendant(of: find.byType(LabPage), matching: find.text('Hemoglobin'));
      expect(tester.widget<Text>(name).style!.fontSize, 19);
      expect(tester.widget<Heading>(find.ancestor(of: name, matching: find.byType(Heading))).text, 'Hemoglobin');
      expect(
        tester.getRect(find.text('Low').first).left,
        greaterThan(tester.getRect(find.byType(ValueWords).first).right),
      );
    });

    for (final text in [1.0, 1.3, 2.0]) {
      testWidgets(
        'is never wider than the page, nor torn, and never smaller than a row has it: text at ${text * 100}%',
        (tester) async {
          smallPhone(tester, text: text);
          for (final (said, unit) in [
            ('11.4', 'g/dL'),
            ('<0.001', 'mL/min/1.73 m²'),
            ('1234567.89', 'mg/dL'),
            ('1,234,567,890,123', '10^9/L'),
            ('1234567.89', 'nanomol/min/mg protein'),
            ('Non-reactive', ''),
            ('Indeterminate', ''),
            ('Detected in two of the three samples', ''),
            ('Отрицательный', ''),
          ]) {
            await openWith(tester, said, unit: unit);
            final its = tester.renderObject<RenderParagraph>(
              find.descendant(of: find.byType(ValueWords).first, matching: find.byType(RichText)),
            );
            expect(its.size.width, lessThanOrEqualTo(328), reason: said);
            expect(torn(tester).where((it) => said.contains(it.split(' in ').first)), isEmpty, reason: said);
            expect(styleOf(tester).fontSize, inInclusiveRange(18, 64), reason: said);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          }
        },
      );
    }

    testWidgets('has the day and who measured it, then the change, then the range', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      final tops = [
        for (final said in ['Nov 12, 2026 · csv-labs', 'Down 0.1 since Aug 4, 2026', 'Range 11.7–15.5'])
          tester.getTopLeft(find.text(said).first).dy,
      ];
      expect(tops, [...tops]..sort());
    });

    testWidgets('its place in the range is drawn across the page, with the words under it', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      final gauge = find.byType(Gauge);
      expect(tester.getSize(gauge).width, 390 - 32);
      expect(tester.widget<Gauge>(gauge).place, (answered('ben.Hemoglobin')['value']! as Map)['place']);
      expect(
        gauge,
        paints
          ..circle(color: Look.light.surface)
          ..circle(color: Look.light.crit),
      );
      expect(
        tester.getRect(find.text('Range 11.7–15.5').first).top,
        greaterThanOrEqualTo(tester.getRect(gauge).bottom),
      );
    });

    testWidgets('without a place in its range there is no drawing, and the words stay', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'odd', 'At least (fictional)');
      expect(find.byType(Gauge), findsNothing);
      expect(find.text('Range ≥ 60'), findsWidgets);
    });

    for (final (said, isPlain) in [
      ('<60', false),
      ('>200', false),
      ('≤ 0.5', false),
      ('> OR = 60', false),
      ('less than 5', false),
      ('1,250.5', true),
      ('-0.5', true),
      ('1.2E-3', true),
      ("1'250", true),
    ]) {
      testWidgets('"$said" ${isPlain ? 'has' : 'may be in its range or out, so it has not'} a place drawn there', (
        tester,
      ) async {
        onAPhone(tester);
        await openWith(tester, said);
        expect(find.byType(Gauge), isPlain ? findsOneWidget : findsNothing);
        expect(find.text('Range 11.7–15.5'), findsWidgets);
        final row = jsonDecode(jsonEncode(rowsOf('ben.all').first)) as Map;
        (row['value'] as Map)['said'] = said;
        await tester.pumpWidget(
          alone(
            Material(
              child: Builder(builder: (context) => ValueRow.ofLab(context, LabRow(row.cast()), onTap: () {})),
            ),
          ),
        );
        expect(find.byType(Strip), isPlain ? findsOneWidget : findsNothing);
        expect(find.text('Range 11.7–15.5'), isPlain ? findsNothing : findsOneWidget);
      });
    }

    testWidgets('critical on its report: its page says so over the gauge, and so does its row', (tester) async {
      onAPhone(tester);
      const said = 'Critical on its report';
      Map changed(String name) => jsonDecode(jsonEncode(answered(name))) as Map;
      final page = changed('ben.Hemoglobin'), all = changed('ben.all'), outside = changed('ben.outside');
      (page['value'] as Map)['note'] = said;
      for (final list in [all, outside]) {
        (((list['groups'] as List).first as Map)['labs'] as List).first['value']['note'] = said;
      }
      await openLabs(
        tester,
        ['ben'],
        as: () => labs.fails
          ..['labs/'] = (200, page)
          ..['labs?show=all'] = (200, all)
          ..['labs?show=outside'] = (200, outside),
      );
      expect(
        find.descendant(of: find.widgetWithText(ValueRow, 'Hemoglobin'), matching: find.text(said)),
        findsOneWidget,
      );
      await tester.openLab('Hemoglobin');
      expect(find.text(said), findsOneWidget);
      expect(tester.getTopLeft(find.text(said)).dy, lessThan(tester.getTopLeft(find.byType(Gauge)).dy));
    });

    testWidgets('dated ahead, or without a range: it says so', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'odd', 'Ahead (fictional)');
      expect(
        tester.getTopLeft(find.text('Dated after today').first).dy,
        lessThan(tester.getTopLeft(find.byType(Gauge)).dy),
      );
      await tester.pumpWidget(const SizedBox());
      await openPage(tester, 'odd', 'No range (fictional)');
      expect(find.text('No reference range'), findsWidgets);
    });
  });

  testWidgets('it loads under its name, and Back leads to the list where it was', (tester) async {
    onAPhone(tester);
    final answers = Completer<void>();
    await openLabs(tester, ['ben'], as: () => labs.holds['labs/'] = answers);
    await tester.drag(theList, const Offset(0, -150));
    await tester.pumpAndSettle();
    final where = tester.getTopLeft(find.text('Glucose'));
    await tester.tapOn(find.text('Glucose'), settles: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(find.text('Glucose'), findsOneWidget);
    answers.complete();
    await tester.pumpAndSettle();
    expect(find.text(whole('104 mg/dL'), findRichText: true), findsWidgets);
    await tester.back();
    expect(tester.getTopLeft(find.text('Glucose')), where);
  });

  group('two results, with one more flagged one', () {
    /// The page of [of], under a longer and longer name: where the other flagged one's word ends, and whether the gauge is
    /// there and over it.
    Future<List<({double end, bool isDrawn, bool isUnder})>> under(
      WidgetTester tester,
      double text, {
      required bool atOnce,
    }) async {
      smallPhone(tester, text: text);
      final all = <({double end, bool isDrawn, bool isUnder})>[];
      for (var words = 1; words < 14; words += 2) {
        final page =
            jsonDecode(jsonEncode(answered(atOnce ? 'odd.Tie (fictional)' : 'odd.Two numbers (fictional)'))) as Map;
        page['name'] = List.filled(words, 'antibodies').join(' ');
        if (atOnce) {
          ((page['also'] as List).single as Map)
            ..['flag'] = 'high'
            ..['flag_said'] = 'High';
        }
        await openLabs(tester, ['odd'], as: () => labs.fails['labs/'] = (200, page));
        await tester.openLab(atOnce ? 'Tie (fictional)' : 'Two numbers (fictional)');
        final word = find.byType(FlagWord).at(atOnce ? 1 : 0), gauge = find.byType(Gauge);
        final isDrawn = gauge.evaluate().isNotEmpty, end = tester.getRect(word).bottom;
        all.add((
          end: end,
          isDrawn: isDrawn,
          isUnder: isDrawn && tester.getRect(word).top > tester.getRect(gauge).bottom,
        ));
        if (atOnce) {
          final day = tester.getTopLeft(find.text('May 1, 2026 · csv-labs').first).dy;
          expect(tester.getTopLeft(word).dy > day, isDrawn, reason: '$words words');
          if (!isDrawn) {
            // Right under the leading one, and each still with its range
            final [lead, other] = [
              for (final at in [0, 1]) tester.getRect(find.byType(ValueWords).at(at)),
            ];
            expect(other.top - lead.bottom, lessThan(60));
            final ranges = find.text('Range 20–200');
            expect(tester.getTopLeft(ranges.at(0)).dy, inExclusiveRange(other.top, day));
            expect(tester.getTopLeft(ranges.at(1)).dy, greaterThan(day));
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
      return all;
    }

    for (final atOnce in [true, false]) {
      final what = atOnce ? 'at one time' : 'of one day';
      testWidgets("$what: the leading one's own lines and gauge are over the other", (tester) async {
        final all = await under(tester, 1, atOnce: atOnce);
        expect(all.map((it) => it.isUnder), everyElement(isTrue));
        expect(all.map((it) => it.end), everyElement(lessThan(640)));
      });

      testWidgets('$what, with large text: without the gauge where the other one would be off the first screen', (
        tester,
      ) async {
        final all = await under(tester, 2, atOnce: atOnce);
        expect(all.map((it) => it.isDrawn).toSet(), {true, false}); // both are met on the way
        expect(all.where((it) => it.isDrawn).map((it) => it.isUnder), everyElement(isTrue));
        expect(all.where((it) => it.isDrawn).map((it) => it.end), everyElement(lessThan(640)));
        expect(all.firstWhere((it) => !it.isDrawn).end, lessThan(640));
      });
    }

    testWidgets('one at the same time that is not flagged is under them, whatever room there is', (tester) async {
      smallPhone(tester, text: 2);
      await openPage(tester, 'odd', 'Tie (fictional)');
      expect(
        tester.getTopLeft(find.byType(ValueWords).at(1)).dy,
        greaterThan(tester.getRect(find.byType(Gauge)).bottom),
      );
    });
  });

  group('two results of one day', () {
    for (final name in {
      for (final it in rowsOf('odd.all'))
        if ((answered('odd.${it['name']}')['beside'] as Map?)?['value'] != null) it['name']! as String,
    }) {
      for (final text in [1.0, 2.0]) {
        testWidgets('$name, text at ${text * 100}%: a flagged one is on the first screen, over the chart', (
          tester,
        ) async {
          smallPhone(tester, text: text);
          await openPage(tester, 'odd', name);
          final page = answered('odd.$name');
          final shown = tester.widgetList<ValueWords>(find.byType(ValueWords)).take(2).toList();
          final both = [page['value']! as Map, (page['beside']! as Map)['value'] as Map];
          expect([for (final it in shown) it.value.said], [for (final it in both) it['said']]);
          final flagged = [
            for (final (index, it) in both.indexed)
              if (it['flag'] != null) index,
          ];
          for (final (index, which) in flagged.indexed) {
            expect(shown[which].isLarge, isTrue);
            expect(tester.getRect(find.byType(ValueWords).at(which)).bottom, lessThan(640));
            expect(tester.getRect(find.byType(FlagWord).at(index)).bottom, lessThan(640));
          }
        });
      }
    }

    testWidgets('at one time: both, each with its flag', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'odd', 'Tie (fictional)');
      expect(
        await tester.allSaid(),
        containsAllInOrder(['12 ng/mL', 'Low', 'May 1, 2026 · csv-labs', 'Range 20–200', '30.25 ng/mL']),
      );
    });
  });

  group('a finger on the chart', () {
    final chart = find.byKey(const ValueKey('chart')), hint = find.text('Slide along the line to go back in time');

    Future<Rect> toTheChart(WidgetTester tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      await tester.ensureVisible(chart);
      await tester.pumpAndSettle();
      return tester.getRect(chart);
    }

    testWidgets('to the side goes back in time and never leaves the page; from the edge it goes back to the list', (
      tester,
    ) async {
      final its = await toTheChart(tester);
      for (final speed in [200.0, 4000.0]) {
        await tester.flingFrom(its.centerLeft + const Offset(1, 0), Offset(its.width - 2, 0), speed);
        await tester.pumpAndSettle();
        expect([find.byType(LabPage).evaluate().length, hint.evaluate().length], [1, 0]);
      }
      if (defaultTargetPlatform != TargetPlatform.iOS) return;
      await tester.flingFrom(Offset(3, its.center.dy), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.byType(LabPage), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

    testWidgets('up or down scrolls the page, and shows no result', (tester) async {
      final its = await toTheChart(tester);
      final before = tester.state<ScrollableState>(theList).position.pixels;
      await tester.dragFrom(its.center, const Offset(4, 150));
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(theList).position.pixels, isNot(before));
      expect(hint, findsOneWidget);
    });
  });

  testWidgets('the line draws itself as the page opens, and not once more: for another span, another answer, or on the '
      'way back up', (tester) async {
    onAPhone(tester);
    await openLabs(tester, ['ben']);
    final before = labs.holds['labs/'] = Completer<void>();
    await tester.tapOn(find.text('Hemoglobin'), settles: false);
    await tester.pump(const Duration(seconds: 1));
    labs.holds.clear();
    before.complete();
    bool draws() => (tester.widget<CustomPaint>(find.byKey(const ValueKey('chart'))).painter! as dynamic).part < 1;
    for (var i = 0; i < 20 && find.byType(LabChart).evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(draws(), isTrue);
    await tester.pumpAndSettle();
    expect(draws(), isFalse);
    Future<void> never(Future<void> Function() what) async {
      await what();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (find.byType(LabChart).evaluate().isNotEmpty) expect(draws(), isFalse);
      }
      await tester.pumpAndSettle();
      expect(find.byType(LabChart), findsOneWidget);
    }

    await never(() => tester.tap(find.text('1 year')));
    await never(() => tester.tap(find.widgetWithText(ChoiceChip, 'All')));
    await never(() async => engine.onZone!());
  });

  group('the spans', () {
    String path(String span) => '1 labs/${keyOf('ben', 'Hemoglobin')}$span';

    testWidgets("the engine picks one; the person's own stays while the page is open", (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      expect(labs.times(path('')), 1);
      bool isChosen(String said) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, said)).selected;
      expect(isChosen('2 years'), isTrue);
      await tester.tapOn(find.text('1 year'));
      expect([labs.times(path('?span=1y')), isChosen('1 year')], [1, true]);
      await tester.awayFor(const Duration(seconds: 5));
      engine.onZone!();
      await tester.pumpAndSettle();
      expect([labs.times(path('?span=1y')), labs.times(path(''))], [greaterThan(2), 1]);
      expect(isChosen('1 year'), isTrue);
    });

    testWidgets("never one span's chart under another's name", (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      final answers = labs.holds['labs/${keyOf('ben', 'Hemoglobin')}?span=all'] = Completer<void>();
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'All'), settles: false);
      expect(find.byType(LabChart), findsNothing);
      expect(find.text(whole('11.4 g/dL'), findRichText: true), findsWidgets);
      answers.complete();
      await tester.pumpAndSettle();
      expect(find.byType(LabChart), findsOneWidget);
    });

    testWidgets("no results in it: the engine's sentence, and the other spans", (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Ferritin');
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All')).selected, isTrue);
      await tester.tapOn(find.text('1 year'));
      expect(find.text('No results in this period. A longer period shows them.'), findsOneWidget);
      expect(find.byType(LabChart), findsNothing);
      expect(find.byType(ChoiceChip).hitTestable(), findsNWidgets(3));
    });

    testWidgets('words alone have no chart', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'odd', 'Virus antibody (fictional)');
      expect(
        await tester.allSaid(),
        containsAllInOrder(['Non-reactive', 'Given in words, not judged here', 'All results']),
      );
      expect(find.byType(ChoiceChip), findsNothing);
    });
  });

  group('the page about the test', () {
    testWidgets("opens in the phone's browser, after a question that names the site", (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      await openAbout(tester);
      await tester.tapOn(find.text('Read more at MedlinePlus'));
      expect(find.text('Open MedlinePlus?'), findsOneWidget);
      expect(find.textContaining('medlineplus.gov'), findsOneWidget);
      await tester.tapOn(find.text('Cancel'));
      expect(world.opened, isEmpty);
      await tester.tapOn(find.text('Read more at MedlinePlus'));
      await tester.tapOn(find.text('Open'));
      expect(world.opened, ['https://medlineplus.gov/lab-tests/hemoglobin-test/']);
    });

    testWidgets('a phone without a browser says so', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      await openAbout(tester);
      world.browserFails = true;
      await tester.tapOn(find.text('Read more at MedlinePlus'));
      await tester.tapOn(find.text('Open'));
      expect(find.text(browserSaid), findsOneWidget);
    });
  });

  group('all results', () {
    testWidgets('numbers and words in one list, newest first, more as one scrolls: each once, none left out', (
      tester,
    ) async {
      onAPhone(tester);
      await openPage(tester, 'mixed', 'Mixed (fictional)');
      final one = answered('mixed.page'), two = answered('mixed.page.2');
      final all = [
        for (final it in [one, two])
          for (final list in ['results', 'texts']) ...resultsIn(it[list]! as List),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      expect(all, hasLength(130));
      final days = <String>[];
      await tester.allSaid(
        each: () async {
          for (final row in find.byType(Text).evaluate()) {
            final said = (row.widget as Text).data ?? '';
            if (RegExp(r'^\w{3} \d+, \d{4}$').hasMatch(said) && !days.contains(said)) days.add(said);
          }
        },
      );
      final context = tester.element(theList);
      expect(days, [for (final (day, _) in all) When(day).said(context)]);
      expect(labs.asked.where((ask) => ask.contains('after=')), hasLength(1));
    });

    testWidgets('each has its own flag, range and New', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      await tester.allSaid();
      expect(find.bySemanticsLabel('Aug 4, 2026\n11.5 g/dL\nLow\nRange 11.7–15.5\ncsv-labs'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Nov 12, 2026\n11.4 g/dL\nLow\n.*\nNew\$', dotAll: true)), findsOneWidget);
    });
  });

  group("the person's own ranges", () {
    const ranges = 'Ranges for results without one';

    Future<FakeMore> openThem(WidgetTester tester) async {
      onAPhone(tester);
      final has = await more.openMore(tester, goes: false);
      await tester.go('Labs');
      await tester.openLab('Hemoglobin');
      await tester.scrollTo(find.text('Your own ranges'));
      return has;
    }

    testWidgets('are a tap away, under all the results, and in sight; Back is this lab again', (tester) async {
      await openThem(tester);
      expect(
        tester.getTopLeft(find.text('Your own ranges')).dy,
        greaterThan(tester.getTopLeft(find.text('Dec 3, 2024')).dy),
      );
      await tester.tapOn(find.text('Your own ranges'));
      expect(find.byType(ProfileFormPage), findsOneWidget);
      expect(find.text(ranges).hitTestable(), findsOneWidget);
      await tester.back();
      expect(tester.widget<LabPage>(find.byType(LabPage)).name, 'Hemoglobin');
      expect(find.text('Your own ranges').hitTestable(), findsOneWidget);
    });

    testWidgets("a screen reader is led to their heading once the page is there, not to the page's own", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics(), read = <int>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (message) async {
        if (message case {'type': 'focus', 'nodeId': final int id}) read.add(id);
        return null;
      });
      addTearDown(() => messenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, null));
      await openThem(tester);
      await tester.tapOn(find.text('Your own ranges'), settles: false);
      expect(read, isEmpty); // the page is still coming, and is said first
      await tester.pumpAndSettle();
      expect(read, [tester.getSemantics(find.text(ranges)).id]);
      engine.onZone!(); // another answer leads nowhere
      await tester.pumpAndSettle();
      expect(read, hasLength(1));
      semantics.dispose();
    });

    testWidgets('one that was added has this lab asked for again', (tester) async {
      final has = await openThem(tester);
      final its = '1 labs/${keyOf('ben', 'Hemoglobin')}';
      await tester.tapOn(find.text('Your own ranges'));
      final before = world.labs!.times(its);
      has
        ..next.add('ben.range.set')
        ..shows['GET phone/profile'] = 'ben.range.set';
      await tester.tapOn(find.text('Add a range'));
      await tester.tapOn(find.text('Save'));
      expect(find.byType(ProfileFormPage), findsOneWidget);
      expect(world.labs!.times(its), greaterThan(before));
      await tester.back();
      expect(find.byType(LabPage), findsOneWidget);
    });

    testWidgets('nothing of them is seen behind the lock', (tester) async {
      await openThem(tester);
      await tester.tapOn(find.text('Your own ranges'));
      await tester.locks();
      expect(find.text(ranges).hitTestable(), findsNothing);
      expect(find.text('Unlock'), findsOneWidget);
    });
  });

  testWidgets("a lab that isn't there any more: the engine's sentence, and the way back", (tester) async {
    onAPhone(tester);
    await openPage(tester, 'ben', 'Hemoglobin');
    labs.fails['labs/'] = (404, answered('ben.gone'));
    engine.onZone!();
    await tester.pumpAndSettle();
    expect(find.text("This lab isn't here any more. Labs lists the ones that are."), findsOneWidget);
    expect(find.text(whole('11.4 g/dL'), findRichText: true), findsNothing);
    await tester.tapOn(find.text('Back to Labs'));
    expect(find.byType(LabsScreen), findsOneWidget);
    expect(find.text('Platelets'), findsOneWidget);
  });

  testWidgets('any other error is said, and tried again', (tester) async {
    onAPhone(tester);
    for (final (answer, said) in [
      ((500, <String, Object?>{'detail': 'It went wrong.'}), 'It went wrong.'),
      ((200, <String, Object?>{'name': 'Hemoglobin'}), brokeSaid),
      ((200, {...answered('ben.Hemoglobin'), 'span': '5y'}), brokeSaid),
      (
        (
          200,
          {
            ...answered('ben.Hemoglobin'),
            'chart': <String, Object?>{'said': 'x'},
          },
        ),
        brokeSaid,
      ),
    ]) {
      await openLabs(tester, ['ben'], as: () => labs.fails['labs/'] = answer);
      await tester.openLab('Hemoglobin');
      expect(find.text(said), findsOneWidget);
      labs.fails.clear();
      await tester.tapOn(find.text('Try again'));
      expect(find.text(whole('11.4 g/dL'), findRichText: true), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an answer that comes behind the lock is dropped, and asked for again', (tester) async {
    onAPhone(tester);
    final answers = Completer<void>();
    await openLabs(tester, ['ben'], as: () => labs.holds['labs/'] = answers);
    await tester.tapOn(find.text('Hemoglobin'), settles: false);
    await tester.locks();
    answers.complete();
    await tester.pumpAndSettle();
    final page = '1 labs/${keyOf('ben', 'Hemoglobin')}', before = labs.times(page);
    expect(lock.state, LockState.locked);
    expect(find.byType(LabChart, skipOffstage: false), findsNothing);
    final again = labs.holds['labs/'] = Completer<void>();
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pump(const Duration(seconds: 1)); // open, and nothing of what came behind the lock is there
    expect(lock.state, LockState.open);
    expect(find.byType(LabChart, skipOffstage: false), findsNothing);
    again.complete();
    await tester.pumpAndSettle();
    expect(labs.times(page), before + 1);
    expect(find.byType(LabChart), findsOneWidget);
  });

  group('a span that could not be had', () {
    final page = 'labs/${keyOf('ben', 'Hemoglobin')}';

    testWidgets('leaves the chart, the chips and the span there were, and says why', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      labs.fails['$page?span=1y'] = (500, {'detail': 'It went wrong.'});
      await tester.tapOn(find.text('1 year'));
      bool isChosen(String said) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, said)).selected;
      expect(find.text('It went wrong.'), findsOneWidget);
      expect([find.byType(LabChart).evaluate().length, isChosen('1 year'), isChosen('2 years')], [1, false, true]);
      labs.fails.clear();
      await tester.tapOn(find.text('1 year')); // the way to try again
      expect(find.text('It went wrong.'), findsNothing);
      expect([find.byType(LabChart).evaluate().length, isChosen('1 year')], [1, true]);
    });

    testWidgets('says so until a good answer comes, and not only a next page', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'mixed', 'Mixed (fictional)');
      labs.fails['labs/${keyOf('mixed', 'Mixed (fictional)')}?span=1y'] = (500, {'detail': 'It went wrong.'});
      await tester.tapOn(find.text('1 year'));
      expect(find.text('It went wrong.'), findsOneWidget);
      await tester.allSaid();
      expect(labs.asked.where((ask) => ask.contains('after=')), hasLength(1));
      tester.state<ScrollableState>(theList).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('It went wrong.'), findsOneWidget);
      engine.onZone!();
      await tester.pumpAndSettle();
      expect(find.text('It went wrong.'), findsNothing);
      expect(find.byType(LabChart), findsOneWidget);
    });

    testWidgets('but nothing old stays where the records may have changed meanwhile', (tester) async {
      onAPhone(tester);
      await openPage(tester, 'ben', 'Hemoglobin');
      labs.fails[page] = labs.fails['$page?span=1y'] = (500, {'detail': 'It went wrong.'});
      final answers = labs.holds['$page?span=1y'] = Completer<void>();
      await tester.tapOn(find.text('1 year'), settles: false);
      engine.onZone!();
      await tester.pump();
      answers.complete();
      await tester.pumpAndSettle();
      expect(find.byType(LabChart), findsNothing);
      labs.fails.clear();
      await tester.tapOn(find.text('Try again'));
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2 years')).selected, isTrue);
      expect(find.byType(LabChart), findsOneWidget);
    });
  });

  testWidgets("the chart's unit is the numbers', where words lead", (tester) async {
    onAPhone(tester);
    await openPage(tester, 'odd', 'Flagged words, number (fictional)');
    await tester.ensureVisible(find.byType(LabChart));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chart')));
    await tester.pump();
    expect(
      find.descendant(of: find.byType(LabChart), matching: find.text(whole('15.08 mg/L'), findRichText: true)),
      findsOneWidget,
    );
  });

  testWidgets('a second result at the same time has its own flag, in words', (tester) async {
    onAPhone(tester);
    final page = jsonDecode(jsonEncode(answered('odd.Tie (fictional)'))) as Map;
    final other = (page['also'] as List).single as Map;
    other['flag'] = 'high';
    other['flag_said'] = 'High';
    await openLabs(tester, ['odd'], as: () => labs.fails['labs/'] = (200, page));
    await tester.openLab('Tie (fictional)');
    expect(
      await tester.allSaid(),
      containsAllInOrder(['12 ng/mL', 'Low', 'May 1, 2026 · csv-labs', '30.25 ng/mL', 'High']),
    );
  });

  testWidgets('very long words are of the usual size, their flag before them, and a flagged number is over them', (
    tester,
  ) async {
    smallPhone(tester, text: 2);
    final page = jsonDecode(jsonEncode(answered('odd.Flagged words, number (fictional)'))) as Map;
    (page['value'] as Map)['said'] = 'Detected again and again. ' * 77;
    await openLabs(tester, ['odd'], as: () => labs.fails['labs/'] = (200, page));
    await tester.openLab('Flagged words, number (fictional)');
    final [number, words] = tester.widgetList<ValueWords>(find.byType(ValueWords)).take(2).toList();
    expect([number.value.said, number.isLarge, words.isLarge], ['15.08', true, false]);
    expect(tester.getRect(find.text('High')).bottom, lessThan(640));
    expect(tester.getTopLeft(find.text('Flagged')).dy, lessThan(tester.getTopLeft(find.byType(ValueWords).at(1)).dy));
  });

  /// The first two values, from the top, of a page with these words leading and this changed in the other result.
  Future<List<String>> firstTwo(WidgetTester tester, String words, Map<String, Object?> beside) async {
    onAPhone(tester);
    final page = jsonDecode(jsonEncode(answered('odd.Flagged words, number (fictional)'))) as Map;
    (page['value'] as Map)['said'] = words;
    ((page['beside'] as Map)['value'] as Map).addAll(beside.cast<String, dynamic>());
    await openLabs(tester, ['odd'], as: () => labs.fails['labs/'] = (200, page));
    await tester.openLab('Flagged words, number (fictional)');
    return [for (final it in tester.widgetList<ValueWords>(find.byType(ValueWords)).take(2)) it.value.said];
  }

  testWidgets('a flagged number of an earlier day stays under the latest words, however long they are', (tester) async {
    final words = 'Seen again and again. ' * 77;
    expect(await firstTwo(tester, words, {'day': '2024-03-01'}), [words, '15.08']);
  });

  testWidgets("of two long flagged texts of one day the engine's leading one stays first", (tester) async {
    final one = 'Seen again and again. ' * 77, two = 'Found once more. ' * 77;
    expect(await firstTwo(tester, one, {'said': two, 'unit': ''}), [one, two]);
  });

  for (final (book, name, has) in [
    ('ben', 'Hemoglobin', '13.1 g/dL'),
    ('odd', 'Number, words (fictional)', 'Detected 8'),
    ('odd', 'Tie (fictional)', '30.25 ng/mL'),
    ('chart', 'Two ranges', '6.5 mg/L'),
    ('chart', 'Three flags', 'Flagged'),
    ('long', rowsOf('long.all').first['name']! as String, '1234567.89 nanomol/min/mg protein'),
    ('long', 'Culture (fictional)', 'All results'),
  ]) {
    labsForEveryone('The page of "$name"', has: has, show: (tester) => openPage(tester, book, name));
  }
}
