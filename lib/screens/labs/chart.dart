import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../labs.dart';
import '../../look.dart';
import '../whole.dart';
import 'value.dart';

/// A lab's results over time: the line and its points over the ranges they had. A touch, or a drag to the side, shows the
/// nearest one's value over the chart; a drag up or down scrolls the page. A screen reader hears it as one sentence.
class LabChart extends StatefulWidget {
  const LabChart(this.chart, {super.key, required this.unit});

  /// With at least one point.
  final Chart chart;
  final String unit;

  @override
  State<LabChart> createState() => _LabChartState();
}

class _LabChartState extends State<LabChart> {
  ChartPoint? _touched;
  ChartPlot? _plot; // kept from one touch to the next
  double _readout = 0;

  @override
  void didUpdateWidget(LabChart old) {
    super.didUpdateWidget(old);
    if (widget.chart != old.chart) _touched = null;
  }

  @override
  void dispose() {
    _plot?.dispose();
    super.dispose();
  }

  ChartPlot _plotIn(BuildContext context, double width) {
    final plot = _plot, look = Look.of(context), scaler = MediaQuery.textScalerOf(context);
    final words = MaterialLocalizations.of(context);
    if (plot != null && plot.isOf(widget.chart, width, look, scaler, words)) return plot;
    plot?.dispose();
    _readout = _readoutHeight(context, width);
    return _plot = ChartPlot(widget.chart, width, look, scaler, words);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final chart = widget.chart, look = Look.of(context), small = Theme.of(context).textTheme.bodySmall!;
      final plot = _plotIn(context, space.maxWidth);
      void touch(Offset at) {
        final nearest = plot.nearest(at);
        if (nearest != _touched) setState(() => _touched = nearest);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: _readout),
            child: MergeSemantics(
              child: Semantics(
                liveRegion: true,
                child: switch (_touched) {
                  final point? => _Readout(point, widget.unit),
                  _ => Text('Touch the chart to see a result.', style: small),
                },
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true, // the results below have the same values
            onTapUp: (tap) => touch(tap.localPosition),
            onHorizontalDragStart: (drag) => touch(drag.localPosition),
            onHorizontalDragUpdate: (drag) => touch(drag.localPosition),
            child: Semantics(
              container: true,
              image: true,
              label: chart.said,
              child: CustomPaint(key: const ValueKey('chart'), size: plot.size, painter: _ChartPainter(plot, _touched)),
            ),
          ),
          if (chart.drawnSaid case final said?) Text(said, style: small),
          if (plot.unplaced.isNotEmpty)
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                for (final said in plot.unplaced)
                  _Key(said, (canvas, size) => _drawBand(canvas, Offset.zero & size, look)),
              ],
            ),
          for (final mark in chart.marks)
            _Key(
              '${mark.day.said(context)}: ${mark.label}',
              (canvas, size) =>
                  _dashed(canvas, size.topCenter(Offset.zero), size.bottomCenter(Offset.zero), _markLine(look)),
            ),
        ],
      );
    },
  );

  /// Of the longest there can be, so that the chart stays in its place under a finger.
  double _readoutHeight(BuildContext context, double width) {
    var longest = widget.chart.points.first;
    int long(ChartPoint it) => it.said.length + (it.flag == null ? 0 : 12) + (it.aheadSaid?.length ?? 0);
    for (final point in widget.chart.points) {
      if (long(point) > long(longest)) longest = point;
    }
    final look = Look.of(context);
    final painter = TextPainter(
      text: TextSpan(
        text: [longest.said, widget.unit, ' Flagged', longest.day.said(context), ?longest.aheadSaid].join('  '),
        style: look.value,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return height;
  }
}

/// The result that's touched.
class _Readout extends StatelessWidget {
  const _Readout(this.point, this.unit);
  final ChartPoint point;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), small = Theme.of(context).textTheme.bodySmall!;
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text.rich(
          TextSpan(
            text: point.said,
            style: point.flag == null ? look.value : look.value.copyWith(color: look.crit),
            children: [
              if (unit.isNotEmpty)
                TextSpan(
                  text: unitAfter(unit),
                  style: small.copyWith(color: look.ink2),
                ),
            ],
          ),
          semanticsLabel: unit.isEmpty ? point.said : '${point.said} $unit',
        ),
        if (point.flag case final flag?) FlagWord(flag, flag.said),
        Text(point.day.said(context), style: small),
        if (point.aheadSaid case final said?) Text(said, style: small),
      ],
    );
  }
}

/// What a sign on the chart is.
class _Key extends StatelessWidget {
  const _Key(this.said, this.draw);
  final String said;
  final void Function(Canvas canvas, Size size) draw;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      CustomPaint(size: const Size(16, 14), painter: _KeyPainter(draw)),
      Flexible(child: Whole(said, style: Theme.of(context).textTheme.bodySmall)),
    ],
  );
}

class _KeyPainter extends CustomPainter {
  _KeyPainter(this.draw);
  final void Function(Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);

  @override
  bool shouldRepaint(_KeyPainter old) => true;
}

/// Where everything of a chart is, for the width there is. It places what the engine worked out, and works out nothing of
/// the results.
class ChartPlot {
  ChartPlot(this.chart, this._width, this.look, this._scaler, this._words) {
    final width = _width, words = _words;
    final levels = [for (final level in chart.levels) (level.y, _written(level.said))];
    final ticks = [
      for (final tick in chart.ticks)
        (
          tick.t,
          _written(switch (tick.by) {
            TickBy.day => words.formatShortMonthDay(tick.day.day),
            TickBy.month => words.formatMonthYear(tick.day.day),
            TickBy.year => words.formatYear(tick.day.day),
          }),
        ),
    ];
    final line = _written('0').height;
    final left = levels.fold(0.0, (most, it) => math.max(most, it.$2.width));
    // As high as the levels' words need to be below each other
    final step = chart.levels.length < 2 ? 1.0 : (_up(chart.levels[1].y) - _up(chart.levels[0].y)).abs();
    final height = (line * 1.15 / math.max(step, .05)).clamp(180.0, 420.0);
    plot = Rect.fromLTRB(math.min(left + 8, width / 2), _dot + 2, width - _dot - 2, _dot + 2 + height);
    final under = math.max(8.0, line / 2 + 2); // the lowest level's words are half under it
    size = Size(width, plot.bottom + under + line);

    var above = double.infinity;
    for (final (y, words) in levels) {
      final at = Offset(plot.left - 8 - words.width, _y(y) - words.height / 2);
      if (at.dy + words.height > above) continue; // too near the one under it
      above = at.dy;
      labels.add((words, at));
    }
    var before = double.negativeInfinity;
    for (final (t, words) in ticks) {
      final at = _x(t);
      final from = (at - words.width / 2).clamp(0.0, math.max(0.0, width - words.width));
      if (from < before) continue;
      before = from + words.width + 10;
      labels.add((words, Offset(from.toDouble(), plot.bottom + under)));
    }
    points = [for (final point in chart.points) Offset(_x(point.t), _y(point.y))];
    bands = [
      for (final band in chart.bands)
        Rect.fromLTRB(
          _x(band.from),
          band.high == null ? plot.top - _dot : _y(band.high!),
          _x(band.to),
          band.low == null ? plot.bottom : _y(band.low!),
        ),
    ];
    _nameBands();
  }

  static const _dot = 6.0;
  final Chart chart;
  final Look look;
  final double _width;
  final TextScaler _scaler;
  final MaterialLocalizations _words;
  final _all = <TextPainter>[];
  late final Size size;

  /// Where the values are.
  late final Rect plot;
  late final List<Offset> points;
  late final List<Rect> bands;
  final labels = <(TextPainter, Offset)>[];

  /// The ranges whose words have no room at their band: they're said under the chart.
  final unplaced = <String>{};

  static double _part(double it, double from, double to) {
    final part = (it - from) / (to - from);
    return part.isFinite ? part.clamp(0.0, 1.0) : .5; // the axis of numbers near the largest there are
  }

  double _up(double y) => _part(y, chart.low, chart.high);
  double _x(double t) => plot.left + _dot + (plot.width - _dot) * _part(t, chart.from, chart.to);
  double _y(double y) => plot.bottom - plot.height * _up(y);

  bool isOf(Chart chart, double width, Look look, TextScaler scaler, MaterialLocalizations words) =>
      chart == this.chart && width == _width && look == this.look && scaler == _scaler && words == _words;

  TextPainter _written(String said) {
    final words = TextPainter(
      text: TextSpan(text: said, style: look.chartText),
      textDirection: TextDirection.ltr,
      textScaler: _scaler,
    )..layout();
    _all.add(words);
    return words;
  }

  void dispose() {
    for (final words in _all) {
      words.dispose();
    }
  }

  /// Each range's words once, in a corner of a band of it where no line and no other words are.
  void _nameBands() {
    final taken = <Rect>[], placed = <String>{};
    for (final (index, band) in bands.indexed) {
      final said = chart.bands[index].said;
      if (placed.contains(said)) continue;
      final words = _written(said), room = band.deflate(4);
      final size = words.size;
      final free = size.width > room.width || size.height > room.height
          ? null
          : [
                  room.topLeft,
                  room.bottomLeft - Offset(0, size.height),
                  room.topRight - Offset(size.width, 0),
                  room.bottomRight - Offset(size.width, size.height),
                ]
                .map((at) => at & size)
                .where((it) => !taken.any(it.overlaps) && !_isCrossed(it.inflate(_dot)))
                .firstOrNull;
      if (free == null) {
        unplaced.add(said);
        continue;
      }
      placed.add(said);
      unplaced.remove(said);
      taken.add(free);
      labels.add((words, free.topLeft));
    }
  }

  /// Whether the line, a point or a milestone goes through it.
  bool _isCrossed(Rect it) {
    if (points.any(it.contains)) return true;
    if (chart.marks.any((mark) => _x(mark.t) > it.left && _x(mark.t) < it.right)) return true;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final from = math.max(a.dx, it.left), to = math.min(b.dx, it.right);
      if (from > to) continue;
      double at(double x) => b.dx == a.dx ? a.dy : a.dy + (b.dy - a.dy) * (x - a.dx) / (b.dx - a.dx);
      final one = at(from), two = b.dx == a.dx ? b.dy : at(to);
      if (math.max(one, two) >= it.top && math.min(one, two) <= it.bottom) return true;
    }
    return false;
  }

  double markAt(int index) => _x(chart.marks[index].t);
  Iterable<double> get levelsAt => chart.levels.map((level) => _y(level.y));
  Iterable<double> get ticksAt => chart.ticks.map((tick) => _x(tick.t));

  /// To the side; of those above each other the nearest up or down, and a flagged one before another in its very place.
  ChartPoint nearest(Offset to) {
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      final side = (points[i].dx - to.dx).abs() - (points[best].dx - to.dx).abs();
      final up = (points[i].dy - to.dy).abs() - (points[best].dy - to.dy).abs();
      final same = side.abs() < .5;
      if (!same && side < 0 || same && (up < 0 || up == 0 && chart.points[i].flag != null)) best = i;
    }
    return chart.points[best];
  }
}

Paint _markLine(Look look) => Paint()
  ..color = look.ink2
  ..strokeWidth = 1.5;

void _dashed(Canvas canvas, Offset from, Offset to, Paint paint) {
  final long = (to - from).distance, step = long == 0 ? Offset.zero : (to - from) / long;
  for (var at = 0.0; at < long; at += 8) {
    canvas.drawLine(from + step * at, from + step * math.min(at + 4, long), paint);
  }
}

void _drawBand(Canvas canvas, Rect band, Look look, {bool low = true, bool high = true}) {
  final edge = Paint()..color = look.lab.withValues(alpha: .6);
  canvas.drawRect(band, Paint()..color = look.range);
  if (high) _dashed(canvas, band.topLeft, band.topRight, edge);
  if (low) _dashed(canvas, band.bottomLeft, band.bottomRight, edge);
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.it, this.touched);
  final ChartPlot it;
  final ChartPoint? touched;

  @override
  void paint(Canvas canvas, Size size) {
    final look = it.look, plot = it.plot, points = it.points;
    for (final (index, band) in it.bands.indexed) {
      final its = it.chart.bands[index];
      _drawBand(canvas, band, look, low: its.low != null, high: its.high != null);
    }
    final grid = Paint()..color = look.grid;
    for (final y in it.levelsAt) {
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    }
    final axis = Paint()..color = look.axis;
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, axis);
    for (final x in it.ticksAt) {
      canvas.drawLine(Offset(x, plot.bottom), Offset(x, plot.bottom + 4), axis);
    }
    for (var i = 0; i < it.chart.marks.length; i++) {
      _dashed(canvas, Offset(it.markAt(i), plot.top - 6), Offset(it.markAt(i), plot.bottom), _markLine(look));
    }
    for (final (words, at) in it.labels) {
      words.paint(canvas, at);
    }
    if (points.length > 1) {
      canvas.drawPath(
        Path()..addPolygon(points, false),
        Paint()
          ..color = look.lab
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final isMany = points.length > 40;
    // Flagged ones last, so that no other hides them
    for (final flagged in [false, true]) {
      for (final (index, at) in points.indexed) {
        final point = it.chart.points[index];
        if ((point.flag != null) == flagged) _point(canvas, at, point, isMany ? 2.5 : 4.5);
      }
    }
    if (touched case final touched?) {
      final at = points[it.chart.points.indexOf(touched)];
      canvas
        ..drawLine(Offset(at.dx, plot.top - 6), Offset(at.dx, plot.bottom), Paint()..color = look.ink)
        ..drawCircle(
          at,
          9,
          Paint()
            ..color = look.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      _point(canvas, at, touched, 4.5);
    }
  }

  /// A round one; a triangle down for low, up for high, and a square on its corner for one flagged neither way. Only an
  /// outline where it's dated ahead.
  void _point(Canvas canvas, Offset at, ChartPoint point, double radius) {
    final look = it.look, r = point.flag == null ? radius : radius + 1, isAhead = point.aheadSaid != null;
    final colour = Paint()..color = point.flag == null ? look.lab : look.crit;
    final around = Paint()
      ..color = look.surface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round;
    final outline = Paint()
      ..color = colour.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    if (point.flag == null) {
      canvas
        ..drawCircle(at, r, around)
        ..drawCircle(at, r, isAhead ? (Paint()..color = look.surface) : colour);
      if (isAhead) canvas.drawCircle(at, r, outline);
      return;
    }
    final shape = Path()
      ..addPolygon([
        for (final corner in switch (point.flag!) {
          Flag.low => const [Offset(-1, -.8), Offset(1, -.8), Offset(0, 1)],
          Flag.high => const [Offset(-1, .8), Offset(1, .8), Offset(0, -1)],
          Flag.flagged => const [Offset(0, -1.1), Offset(1.1, 0), Offset(0, 1.1), Offset(-1.1, 0)],
        })
          at + corner * r,
      ], true);
    canvas
      ..drawPath(shape, around)
      ..drawPath(shape, isAhead ? (Paint()..color = look.surface) : colour);
    if (isAhead) canvas.drawPath(shape, outline);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => it != old.it || touched != old.touched;
}
