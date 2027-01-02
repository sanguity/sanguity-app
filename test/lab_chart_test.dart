import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/labs.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/motion.dart';
import 'package:sanguity_app/screens/labs/chart.dart';
import 'package:sanguity_app/screens/labs/value.dart';
import 'package:sanguity_app/screens/whole.dart';

import 'fake_labs.dart';
import 'labs_app.dart' show asSaid;
import 'small_phone.dart';

const look = Look.light;
const wide = 300.0, hint = 'Slide along the line to go back in time';

/// The chart of one of the recorded pages.
Chart chartOf(String page) => Chart((answered(page)['chart']! as Map).cast());

ChartPlot plotOf(Chart chart, {double text = 1}) =>
    ChartPlot(chart, wide, look, TextScaler.linear(text), const DefaultMaterialLocalizations());

void main() {
  setUpAll(realLetters);
  final canvas = find.byKey(const ValueKey('chart'));

  Future<void> show(
    WidgetTester tester,
    Chart chart, {
    double text = 1,
    double below = 0,
    bool draws = false,
    VoidCallback? drawn,
  }) async {
    smallPhone(tester, text: text);
    await tester.pumpWidget(
      alone(
        Material(
          child: SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(
                  width: wide,
                  child: LabChart(chart, unit: 'mg/L', draws: draws, drawn: drawn),
                ),
                SizedBox(height: below),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Everything it paints, in order: what's called, with what.
  List<(Symbol, List<dynamic>)> painted() {
    final all = <(Symbol, List<dynamic>)>[];
    expect(
      canvas,
      paints..everything((method, args) {
        all.add((method, args));
        return true;
      }),
    );
    return all;
  }

  /// The shapes of this colour, filled or as an outline.
  List<Path> shapes(Color color, PaintingStyle style) => [
    for (final (method, args) in painted())
      if (method == #drawPath &&
          (args[1] as Paint).style == style &&
          (args[1] as Paint).color.toARGB32() == color.toARGB32())
        args[0] as Path,
  ];

  Offset at(WidgetTester tester, Chart chart, int index) => tester.getTopLeft(canvas) + plotOf(chart).points[index];

  /// What a touch shows: value, flag, day.
  List<String> shown(WidgetTester tester) => [
    for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) asSaid(text.text.toPlainText()),
  ];

  testWidgets('a line through every point; a flagged one is of another colour, and of another shape for each flag', (
    tester,
  ) async {
    final chart = chartOf('chart.Three flags');
    await show(tester, chart);
    final points = plotOf(chart).points;
    expect([for (final point in chart.points) point.flag], [Flag.low, Flag.high, Flag.flagged, null]);
    expect(canvas, paints..path(color: look.lab, style: PaintingStyle.stroke, includes: points));
    final dots = [
      for (final (method, args) in painted())
        if (method == #drawCircle && (args[2] as Paint).color.toARGB32() == look.lab.toARGB32()) args[0] as Offset,
    ];
    expect(dots, [points[3]]);
    // Where each shape has a corner: down, up, and both
    expect(
      [
        for (final (index, shape) in shapes(look.crit, PaintingStyle.fill).indexed)
          [
            for (final up in [-5.0, 5.0]) shape.contains(points[index] + Offset(0, up)),
          ],
      ],
      [
        [false, true],
        [true, false],
        [true, true],
      ],
    );
  });

  testWidgets('each range is a band as long as it held, with a gap where there was none, and its words', (
    tester,
  ) async {
    final chart = chartOf('chart.Two ranges'), plot = plotOf(chart);
    await show(tester, chart);
    expect(plot.bands, hasLength(2));
    expect(plot.bands[0].right, lessThan(plot.bands[1].left)); // the result between them had no range
    expect([
      for (final (method, args) in painted())
        if (method == #drawRRect) (args[0] as RRect).outerRect,
    ], plot.bands);
    for (final (index, point) in chart.points.indexed) {
      for (final band in plot.bands) {
        if (plot.points[index].dx < band.left || plot.points[index].dx > band.right) continue;
        final within = plot.points[index].dy >= band.top && plot.points[index].dy <= band.bottom;
        expect(within, point.flag == null, reason: point.said);
      }
    }
    final written = [for (final (words, _) in plot.labels) words.text!.toPlainText()];
    for (final said in ['Range 3–6', 'Range 4–7']) {
      expect(written.contains(said) != plot.unplaced.contains(said), isTrue, reason: said);
    }
  });

  test("a range open on one side reaches that end of the chart, and none has no band", () {
    final open = plotOf(chartOf('odd.At least (fictional)'));
    expect(open.bands.single.top, lessThanOrEqualTo(open.plot.top));
    expect(plotOf(chartOf('chart.Flat')).bands, isEmpty);
  });

  test('no words of a chart lie over each other, or off it, at any size of text', () {
    for (final name in recorded.keys) {
      final its = answered(name)['chart'] as Map?;
      if (its == null || (its['points'] as List).isEmpty) continue;
      for (final text in [1.0, 1.3, 2.0]) {
        final plot = plotOf(chartOf(name), text: text);
        final all = [for (final (words, at) in plot.labels) at & words.size];
        for (final (index, one) in all.indexed) {
          expect(
            one.left >= 0 && one.right <= wide + .5 && one.bottom <= plot.size.height + .5,
            isTrue,
            reason: '$name $one',
          );
          for (final other in all.skip(index + 1)) {
            expect(one.deflate(.5).overlaps(other), isFalse, reason: '$name at $text: $one $other');
          }
        }
      }
    }
  });

  test('every point is within the plot, in the order of time: one alone, a day, a flat line, 200, ten years', () {
    for (final name in [
      'chart.One',
      'chart.One day',
      'chart.Flat',
      'chart.Many',
      'chart.Many.all',
      'ten.Hemoglobin.all',
      'odd.Ahead (fictional)',
    ]) {
      final plot = plotOf(chartOf(name));
      for (final (index, at) in plot.points.indexed) {
        expect(plot.plot.inflate(.01).contains(at), isTrue, reason: '$name $at');
        if (index > 0) expect(at.dx, greaterThanOrEqualTo(plot.points[index - 1].dx));
      }
    }
    final flat = plotOf(chartOf('chart.Flat'));
    expect({for (final at in flat.points) at.dy}, hasLength(1));
    expect(flat.points.first.dy, closeTo(flat.plot.center.dy, 1));
  });

  test('numbers near the largest there are break nothing', () {
    final it = answered('chart.One')['chart']! as Map;
    final chart = Chart({
      ...it,
      'low': -1.7e308,
      'high': 1.7e308,
      'points': [
        {...(it['points'] as List).first as Map, 'y': 1.7e308},
      ],
    });
    expect(plotOf(chart).points.single.dy.isFinite, isTrue);
  });

  testWidgets('one dated ahead is an outline, and says so when touched', (tester) async {
    final chart = chartOf('odd.Ahead (fictional)');
    await show(tester, chart);
    expect([shapes(look.crit, PaintingStyle.stroke).length, shapes(look.crit, PaintingStyle.fill).length], [1, 0]);
    await tester.tapAt(at(tester, chart, 0));
    await tester.pump();
    expect(shown(tester), containsAllInOrder(['130 mg/L', 'High', 'Mar 1, 2027', 'Dated after today']));
  });

  /// The recorded results, each with these words in the place of its own.
  Chart saying(String page, List<String> said) {
    final it = answered(page)['chart']! as Map, points = it['points'] as List;
    return Chart({
      ...it,
      'points': [
        for (final (index, one) in points.indexed) {...one as Map, if (index < said.length) 'said': said[index]},
      ],
    });
  }

  testWidgets("one that's only a bound is an outline with an arrow to its side, no line goes to it, and that's said", (
    tester,
  ) async {
    final chart = saying('chart.Many', ['5', '6', '<6', '7', '8', '> OR = 90', '9']);
    await show(tester, chart);
    final plot = plotOf(chart), points = plot.points;
    expect(
      [for (final point in chart.points.take(7)) point.bound],
      [null, null, Bound.below, null, null, Bound.above, null],
    );
    expect(plot.segments.take(3), [
      [points[0], points[1]],
      [points[3], points[4]],
      [points[6], points[7]],
    ]);
    expect(find.text(boundSaid), findsOneWidget);
    await show(tester, chartOf('chart.Many'));
    expect(find.text(boundSaid), findsNothing);
  });

  testWidgets('a line never says that a result rose to a bound: two results, one of them "<6"', (tester) async {
    final chart = chartOf('odd.No range (fictional)');
    expect(chart.points.map((it) => it.said), contains('<6'));
    await show(tester, chart);
    expect(plotOf(chart).segments, isEmpty);
    expect(shown(tester), contains('Touch a point to see its result'));
    final index = chart.points.indexWhere((it) => it.bound != null), at = plotOf(chart).points[index];
    final arrow = shapes(look.lab, PaintingStyle.stroke).map((it) => it.getBounds()).where((it) => it.top > at.dy);
    expect(arrow, isNotEmpty);
    final filled = [
      for (final (method, args) in painted())
        if (method == #drawCircle &&
            (args[2] as Paint).style == PaintingStyle.fill &&
            (args[2] as Paint).color.toARGB32() == look.lab.toARGB32())
          args[0] as Offset,
    ];
    expect(filled, isNot(contains(at)));
  });

  test('a bound is told however a report writes it', () {
    final it = (answered('chart.One')['chart']! as Map)['points'] as List;
    Bound? of(String said) => ChartPoint({...it.first as Map, 'said': said}).bound;
    expect([
      for (final said in ['<6', ' ≤ 0.5', '=<5', '< OR = 5']) of(said),
    ], everyElement(Bound.below));
    expect([
      for (final said in ['>90', '≥ 60', '=>5']) of(said),
    ], everyElement(Bound.above));
    expect([
      for (final said in ['6', '-2', '5 <']) of(said),
    ], everyElement(isNull));
  });

  testWidgets('a tap shows the nearest value, its flag and its day over the chart, read out, and nothing moves', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final chart = chartOf('ben.Hemoglobin');
    await show(tester, chart);
    final where = tester.getTopLeft(canvas);
    expect(find.text(hint), findsOneWidget);
    await tester.tapAt(at(tester, chart, 6) + const Offset(3, -60)); // not on it
    await tester.pump();
    expect(shown(tester), containsAllInOrder(['11.5 mg/L', 'Low', 'Aug 4, 2026']));
    expect(find.byType(FlagWord), findsOneWidget);
    expect(
      tester.getSemantics(find.text(whole('11.5 mg/L'), findRichText: true)),
      isSemantics(isLiveRegion: true, label: '11.5 mg/L\nLow\nAug 4, 2026'),
    );
    await tester.tapAt(at(tester, chart, 0));
    await tester.pump();
    expect(shown(tester), containsAllInOrder(['13.1 mg/L', 'Dec 3, 2024']));
    expect(find.byType(FlagWord), findsNothing);
    expect(tester.getTopLeft(canvas), where);
    semantics.dispose();
  });

  testWidgets('each point of a day can be touched, by how high it is', (tester) async {
    final chart = chartOf('chart.One day');
    await show(tester, chart);
    for (final (index, point) in chart.points.indexed) {
      await tester.tapAt(at(tester, chart, index));
      await tester.pump();
      expect(shown(tester), contains('${point.said} mg/L'));
    }
  });

  testWidgets('a drag to the side goes from point to point; one up or down scrolls the page', (tester) async {
    final chart = chartOf('ben.Hemoglobin');
    await show(tester, chart, below: 2000);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final finger = await tester.startGesture(at(tester, chart, 0));
    final seen = <String>{};
    for (var i = 0; i < 40; i++) {
      await finger.moveBy(const Offset(8, 0));
      await tester.pump();
      seen.addAll(shown(tester).where((it) => it.endsWith('mg/L')));
    }
    await finger.up();
    expect(seen, containsAll([for (final point in chart.points.skip(1)) '${point.said} mg/L']));
    expect(scroll.pixels, 0);
    await tester.dragFrom(tester.getCenter(canvas), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(scroll.pixels, greaterThan(80));
  });

  testWidgets("the result a finger is at is large, its point grows, and there's a light tick at each new one", (
    tester,
  ) async {
    var felt = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt++;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final chart = chartOf('ben.Hemoglobin'), points = plotOf(chart).points;
    await show(tester, chart);
    double dotAt(int index) => [
      for (final (method, args) in painted())
        if (method == #drawCircle &&
            args[0] == points[index] &&
            (args[2] as Paint).color.toARGB32() == look.lab.toARGB32())
          args[1] as double,
    ].last;
    final before = dotAt(1);
    final finger = await tester.startGesture(at(tester, chart, 0));
    await finger.moveTo(at(tester, chart, 0) + const Offset(20, 0));
    await finger.moveTo(at(tester, chart, 1));
    await tester.pump();
    expect(shown(tester), contains('${chart.points[1].said} mg/L'));
    final value = tester.widget<RichText>(find.text(whole('${chart.points[1].said} mg/L'), findRichText: true));
    expect(
      ((value.text as TextSpan).children!.single as TextSpan).style!.fontSize,
      look.largeValue(TextScaler.noScaling).fontSize,
    );
    expect(dotAt(1), greaterThan(before));
    final there = felt;
    await finger.moveBy(const Offset(1, 0));
    await finger.moveBy(const Offset(-1, 2));
    expect(felt, there); // it's the same one still
    await finger.moveTo(at(tester, chart, 2));
    expect(felt, there + 1);
    await finger.up();
    await tester.pump();
    expect(shown(tester), contains('${chart.points[2].said} mg/L'));
  });

  testWidgets('a fast finger ends at the one it was let go at', (tester) async {
    final chart = chartOf('ben.Hemoglobin');
    await show(tester, chart, below: 2000);
    final from = at(tester, chart, 7);
    await tester.flingFrom(from, at(tester, chart, 0) - from, 4000);
    await tester.pumpAndSettle();
    expect(shown(tester), contains('${chart.points.first.said} mg/L'));
  });

  for (final text in [1.0, 2.0]) {
    testWidgets('no result a finger comes to moves the chart: text at ${text * 100}%', (tester) async {
      for (final name in ['ben.Hemoglobin', 'chart.Three flags', 'odd.Ahead (fictional)', 'chart.Many']) {
        final chart = chartOf(name);
        await show(tester, chart, text: text);
        final where = tester.getTopLeft(canvas), points = plotOf(chart, text: text).points;
        for (var i = 0; i < chart.points.length; i += 1 + chart.points.length ~/ 20) {
          await tester.ensureVisible(canvas);
          await tester.tapAt(tester.getTopLeft(canvas) + points[i]);
          await tester.pump();
          expect(find.text(hint), findsNothing);
          tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
          await tester.pump();
          expect(tester.getTopLeft(canvas), where, reason: '$name ${chart.points[i].said}');
          expect(tester.takeException(), isNull);
        }
      }
    });
  }

  testWidgets('the hint is in the middle of the room there is for a result', (tester) async {
    await show(tester, chartOf('ben.Hemoglobin'));
    final room = tester.getRect(find.byKey(const ValueKey('readout'))), its = tester.getRect(find.text(hint));
    expect(its.center.dy, closeTo(room.center.dy, 1));
    expect(room.height, greaterThan(its.height + 20));
  });

  testWidgets('one result has no line to slide along, and says so in other words', (tester) async {
    await show(tester, chartOf('chart.One'));
    expect(find.text(hint), findsNothing);
    expect(find.text('Touch the point to see its result'), findsOneWidget);
  });

  testWidgets('a band has round corners where it ends inside the chart, and only there', (tester) async {
    final chart = chartOf('chart.Two ranges');
    await show(tester, chart);
    final bands = [
      for (final (method, args) in painted())
        if (method == #drawRRect) args[0] as RRect,
    ];
    bool isRound(Radius it) => it != Radius.zero;
    for (final (index, band) in bands.indexed) {
      final its = chart.bands[index], left = its.from > chart.from, right = its.to < chart.to;
      expect([band.tlRadius, band.trRadius, band.blRadius, band.brRadius].map(isRound), [
        left,
        right,
        left,
        right,
      ], reason: its.said);
    }
    expect([for (final band in bands) isRound(band.trRadius) || isRound(band.tlRadius)], [true, true]);
    await show(tester, chartOf('odd.At least (fictional)')); // open above
    final open = [
      for (final (method, args) in painted())
        if (method == #drawRRect) args[0] as RRect,
    ].single;
    expect([isRound(open.tlRadius), isRound(open.trRadius)], [false, false]);
  });

  group('the line', () {
    /// How far to the right it's drawn; its points are there all the time.
    double drawnTo() => [
      for (final (method, args) in painted())
        if (method == #drawPath &&
            (args[1] as Paint).style == PaintingStyle.stroke &&
            (args[1] as Paint).color.toARGB32() == look.lab.toARGB32())
          (args[0] as Path).getBounds().right,
    ].fold(0, math.max);

    testWidgets('draws itself as the chart comes, over points that are there', (tester) async {
      final chart = chartOf('ben.Hemoglobin'), points = plotOf(chart).points;
      var times = 0;
      await show(tester, chart, draws: true, drawn: () => times++);
      expect(shapes(look.crit, PaintingStyle.fill), hasLength(2));
      await tester.pump(Motion.chart ~/ 8);
      expect(drawnTo(), inExclusiveRange(points.first.dx, points.last.dx - 1));
      await tester.pumpAndSettle();
      expect(drawnTo(), closeTo(points.last.dx, .5));
      expect(times, 1);
    });

    testWidgets('is there at once otherwise, and where nothing may move', (tester) async {
      final chart = chartOf('ben.Hemoglobin'), end = plotOf(chart).points.last.dx;
      await show(tester, chart);
      expect(drawnTo(), closeTo(end, .5));
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
      await show(tester, chart, draws: true);
      expect(drawnTo(), closeTo(end, .5));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('every result in its range has a dot, the first one too', (tester) async {
    final chart = chartOf('ben.Hemoglobin'), points = plotOf(chart).points;
    await show(tester, chart);
    final dots = [
      for (final (method, args) in painted())
        if (method == #drawCircle && (args[2] as Paint).color.toARGB32() == look.lab.toARGB32()) args[0] as Offset,
    ];
    expect(dots, [
      for (final (index, point) in chart.points.indexed)
        if (point.flag == null) points[index],
    ]);
    expect(dots, contains(points.first));
  });

  test("points lie as far apart as their days do, each at its value's height by the levels", () {
    for (final name in ['chart.Two ranges', 'ten.Hemoglobin.all', 'ben.Hemoglobin', 'chart.One day']) {
      final chart = chartOf(name), plot = plotOf(chart), first = chart.points.first, last = chart.points.last;
      for (final (index, point) in chart.points.indexed) {
        if (last.t == first.t) continue;
        final part = (point.t - first.t) / (last.t - first.t);
        expect(
          plot.points[index].dx,
          closeTo(plot.points.first.dx + (plot.points.last.dx - plot.points.first.dx) * part, .1),
          reason: name,
        );
      }
      // By two points of other values, which the levels' own places aren't
      final other = chart.points.indexWhere((it) => it.y != first.y);
      final up = (plot.points[other].dy - plot.points.first.dy) / (chart.points[other].y - first.y);
      var levels = 0;
      for (final level in chart.levels) {
        for (final (words, at) in plot.labels) {
          if (words.text!.toPlainText() != level.said || at.dx >= plot.plot.left) continue;
          levels++;
          expect(at.dy + words.height / 2, closeTo(plot.points.first.dy + up * (level.y - first.y), .1), reason: name);
        }
      }
      expect(levels, greaterThan(1), reason: name);
    }
  });

  test("a range's words are in a band of that range", () {
    var written = 0;
    for (final name in recorded.keys) {
      final its = answered(name)['chart'] as Map?;
      if (its == null || (its['points'] as List).isEmpty) continue;
      final chart = chartOf(name), plot = plotOf(chart);
      for (final (words, at) in plot.labels) {
        final said = words.text!.toPlainText();
        if (at.dx < plot.plot.left || at.dy > plot.plot.bottom) continue;
        written++;
        final within = [
          for (final (index, band) in plot.bands.indexed)
            if (band.contains(at) && band.contains((at & words.size).bottomRight)) chart.bands[index].said,
        ];
        expect(within, contains(said), reason: name);
      }
    }
    expect(written, greaterThan(10));
  });

  testWidgets("the ring is around the result that's read out", (tester) async {
    final chart = chartOf('chart.Two ranges'), points = plotOf(chart).points;
    await show(tester, chart);
    for (final (index, point) in chart.points.indexed) {
      await tester.tapAt(at(tester, chart, index));
      await tester.pump();
      expect(shown(tester), contains('${point.said} mg/L'));
      final rings = [
        for (final (method, args) in painted())
          if (method == #drawCircle && (args[2] as Paint).color.toARGB32() == look.ink.toARGB32()) args[0] as Offset,
      ];
      expect(rings, [points[index]]);
    }
  });

  testWidgets('another chart has no result touched', (tester) async {
    await show(tester, chartOf('ben.Hemoglobin'));
    await tester.tap(canvas);
    await tester.pump();
    expect(find.text(hint), findsNothing);
    await show(tester, chartOf('chart.Two ranges'));
    expect(find.text(hint), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it is laid out once, not at each move of a finger', (tester) async {
    final chart = chartOf('ben.Hemoglobin');
    await show(tester, chart);
    Object plot() => (tester.widget<CustomPaint>(canvas).painter! as dynamic).it as Object;
    final before = plot();
    await tester.tapAt(at(tester, chart, 0));
    await tester.pump();
    await tester.tapAt(at(tester, chart, 6));
    await tester.pump();
    expect(plot(), same(before));
    await show(tester, chart, text: 2);
    expect(plot(), isNot(same(before)));
  });

  testWidgets('another chart as wide is drawn as it is, not as the one before', (tester) async {
    await show(tester, chartOf('ben.Hemoglobin'));
    final other = chartOf('chart.Two ranges'), points = plotOf(other).points;
    await show(tester, other);
    final dots = [
      for (final (method, args) in painted())
        if (method == #drawCircle && (args[2] as Paint).color.toARGB32() == look.lab.toARGB32()) args[0] as Offset,
    ];
    expect(dots, [
      for (final (index, point) in other.points.indexed)
        if (point.flag == null) points[index],
    ]);
  });

  test("a flag's word is the engine's own", () {
    final words = <String, Set<String>>{};
    void look(Object? it) {
      if (it is List) it.forEach(look);
      if (it is! Map) return;
      if (it case {'flag': final String flag, 'flag_said': final String said}) (words[flag] ??= {}).add(said);
      it.values.forEach(look);
    }

    recorded.values.forEach(look);
    expect(words, {
      for (final flag in Flag.values) flag.name: {flag.said},
    });
  });

  testWidgets('a screen reader hears it as one sentence', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, chartOf('chart.Many'));
    expect(
      tester.getSemantics(canvas),
      isSemantics(label: 'Many: 475 results, latest 101 mg/dL, 144 outside reference range.', isImage: true),
    );
    expect(find.text('Shows 198 of its 475 results.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a milestone is a dashed line, said under the chart with its day', (tester) async {
    final chart = chartOf('ben.Hemoglobin'), plot = plotOf(chart);
    await show(tester, chart);
    final x = plot.markAt(0);
    final dashes = [
      for (final (method, args) in painted())
        if (method == #drawLine && (args[2] as Paint).color.toARGB32() == look.ink2.toARGB32()) args[0] as Offset,
    ];
    expect(dashes, hasLength(greaterThan(10)));
    expect({for (final dash in dashes) dash.dx}, {x});
    expect(find.text('Jan 20, 2026: Iron tablets started'), findsOneWidget);
  });

  test('the ticks are written as long as the engine says: a day, a month, a year', () {
    final its = answered('chart.One')['chart']! as Map;
    for (final (by, said) in [('day', 'Jan 1'), ('month', 'January 2026'), ('year', '2026')]) {
      final tick = {'t': math.max(its['from'] as num, 1767243600000), 'day': '2026-01-01', 'by': by};
      final plot = plotOf(
        Chart({
          ...its,
          'ticks': [tick],
        }),
      );
      expect([for (final (words, _) in plot.labels) words.text!.toPlainText()], contains(said));
    }
  });
}
