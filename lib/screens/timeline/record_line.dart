import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../records.dart';
import '../page.dart';
import 'card.dart';

/// A text this long is one part of a page: more in one would be laid out whole before any of it shows.
const _most = 1200;

/// A record's lines as cards: what belongs to one report of a lab draw in one, under its name.
List<Widget> linesOf(List<Line> lines) {
  final cards = <Widget>[];
  for (var from = 0; from < lines.length;) {
    final group = lines[from].group;
    var to = from + 1;
    while (to < lines.length && lines[to].group == group) {
      to++;
    }
    final rows = [
      if (group != null)
        Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 4, Look.edge, 4), child: Heading(group, small: true)),
      for (final line in lines.sublist(from, to)) ..._rowsOf(line),
    ];
    cards.add(
      LongGroup(
        padding: const EdgeInsets.symmetric(vertical: 10),
        count: rows.length,
        row: (context, index) => rows[index],
      ),
    );
    from = to;
  }
  return cards;
}

/// A long text by itself, as a card.
List<Widget> textOf(String text) => linesOf([
  Line({'label': '', 'said': text}),
]);

Iterable<Widget> _rowsOf(Line line) sync* {
  if (line.result case final result?) {
    final parts = _inParts(line.said);
    if (parts.length == 1) {
      yield _ResultRow(line, result, line.said);
      return;
    }
    yield _ResultRow(line, result, null); // its flag stands before a long text, not at its end
    for (final (index, part) in parts.indexed) {
      yield Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, index == parts.length - 1 ? 8 : 0),
          child: Text(part),
        ),
      );
    }
    return;
  }
  final parts = line.date == null ? _inParts(line.said) : [line.said];
  for (final (index, part) in parts.indexed) {
    yield _Words(line, part, isFirst: index == 0, isLast: index == parts.length - 1);
  }
}

/// At its line ends; a line that's longer still, after a space.
List<String> _inParts(String said) {
  final parts = <String>[];
  for (final line in said.split('\n')) {
    if (parts.isNotEmpty && parts.last.length + line.length < _most) {
      parts.last = '${parts.last}\n$line';
      continue;
    }
    var rest = line;
    while (rest.length > _most) {
      final space = rest.lastIndexOf(' ', _most);
      var at = space > 0 ? space + 1 : _most;
      if (rest.codeUnitAt(at - 1) & 0xFC00 == 0xD800) at--; // not in the middle of a letter
      parts.add(rest.substring(0, at));
      rest = rest.substring(at);
    }
    parts.add(rest);
  }
  return parts;
}

class _Words extends StatelessWidget {
  const _Words(this.line, this.part, {required this.isFirst, required this.isLast});
  final Line line;

  /// Of what the line says.
  final String part;
  final bool isFirst, isLast;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall, at = line.at;
    return Padding(
      padding: EdgeInsets.fromLTRB(Look.edge, isFirst ? 6 : 0, Look.edge, isLast ? 6 : 0),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isFirst && line.label.isNotEmpty) Text(line.label, style: small),
            if (isFirst && at != null) Text(at.said(context), style: small),
            Text(line.date?.said(context) ?? part),
          ],
        ),
      ),
    );
  }
}

/// A lab result: its value, its flag in words, its range, and where in that it lies.
class _ResultRow extends StatelessWidget {
  const _ResultRow(this.line, this.result, this.said);
  final Line line;
  final Result result;

  /// Its value; null: it's too long for here, and follows.
  final String? said;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), styles = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 8),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 2,
          children: [
            Text(line.label),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (said case final said?) Text(said, style: look.value),
                if (result.flag case final flag?)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      IconTheme.merge(
                        data: const IconThemeData(size: 16),
                        child: LucideIcon(switch (flag) {
                          Flag.low => Lucide.arrowDown,
                          Flag.high => Lucide.arrowUp,
                          Flag.flagged => Lucide.triangleAlert,
                        }, color: look.crit),
                      ),
                      Text(result.flagSaid!, style: styles.labelLarge!.copyWith(color: look.crit)),
                    ],
                  ),
              ],
            ),
            if (result.rangeSaid case final range?) Text(range, style: styles.bodySmall),
            if (result.place case final place?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: CustomPaint(
                    key: ValueKey('bar ${line.label}'),
                    size: const Size(140, 10),
                    painter: _Bar(place, look, isFlagged: result.flag != null),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A strip whose middle half is the range, and a dot where the value lies. For the eye only: the words say it too.
class _Bar extends CustomPainter {
  _Bar(this.place, this.look, {required this.isFlagged});
  final double place;
  final Look look;
  final bool isFlagged;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2, dot = size.height / 2;
    RRect strip(double from, double to) => RRect.fromLTRBR(from, middle - 3, to, middle + 3, Look.stripEnd);
    double x(double place) => dot + (size.width - 2 * dot) * place;
    canvas
      ..drawRRect(strip(0, size.width), Paint()..color = look.grid)
      ..drawRRect(strip(x(.25), x(.75)), Paint()..color = look.range)
      ..drawCircle(Offset(x(place), middle), dot, Paint()..color = isFlagged ? look.crit : look.lab);
  }

  @override
  bool shouldRepaint(_Bar old) => place != old.place || look != old.look || isFlagged != old.isFlagged;
}
