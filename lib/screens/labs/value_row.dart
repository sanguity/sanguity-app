import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../labs.dart';
import '../../look.dart';
import '../whole.dart';
import 'value.dart';

/// A lab's row, or a result's: what it is, with small lines under that; the strip; the value with its flag. Nothing in it is
/// ever cut short. Where the words want more room, the strip goes first, and then the value goes under the rest.
///
/// A screen reader hears it as one: the title, the values with their unit and flag, then the lines, always with the range.
class ValueRow extends StatelessWidget {
  const ValueRow({
    super.key,
    required this.title,
    this.isNew = false,
    this.first = const [],
    required this.lines,
    required this.value,
    this.also = const [],
    this.hasStrip = true,
    this.onTap,
  });
  final String title;
  final bool isNew;

  /// The small lines: its range is between [first] and [lines], unless the strip shows it. [lines] never have it.
  final List<String> first, lines;
  final LabValue value;

  /// Others at the same time.
  final List<LabValue> also;
  final bool hasStrip;
  final VoidCallback? onTap;

  static const _gap = 12.0;

  /// Its latest result, as a list of labs has it. The change since the one before, and what its report printed in another
  /// unit, are on its page. [panel] is its panel's name, where no heading has it.
  factory ValueRow.ofLab(BuildContext context, LabRow row, {Key? key, String? panel, required VoidCallback onTap}) {
    final latest = row.latest;
    return ValueRow(
      key: key,
      title: row.name,
      isNew: row.isNew,
      first: [latest.value.day.said(context), if (latest.isOld) latest.ageSaid, ?panel],
      lines: [...warnsOf(latest.value), ?row.beforeSaid],
      value: latest.value,
      also: latest.also,
      onTap: onTap,
    );
  }

  /// What's said of a value beside its flag and its range.
  static List<String> linesOf(LabValue value) => [?value.reportedSaid, ...warnsOf(value)];

  /// Of that, what's to be known before the value is taken for what it seems.
  static List<String> warnsOf(LabValue value) => [?value.note, ?value.aheadSaid];

  /// Of [other], beside [value]: a range that isn't the same is said too.
  List<String> _linesOf(LabValue other) => [
    if (other.rangeSaid != value.rangeSaid) ?other.rangeSaid,
    ...warnsOf(other),
  ];

  static List<String> _heard(LabValue value) => [value.withUnit, ?value.flagSaid];

  @override
  Widget build(BuildContext context) {
    final label = [
      title,
      ..._heard(value),
      for (final other in also) ...[..._heard(other), ..._linesOf(other)],
      ...first,
      ?value.rangeSaid,
      ...lines,
      if (isNew) NewWord.said,
    ].join('\n');
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 12),
      child: LayoutBuilder(builder: _laidOut),
    );
    return Semantics(
      container: true,
      button: onTap == null ? null : true,
      excludeSemantics: true,
      label: label,
      hint: onTap == null ? null : 'Opens its page',
      onTap: onTap,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }

  Widget _laidOut(BuildContext context, BoxConstraints space) {
    final styles = Theme.of(context),
        titleStyle = styles.listTileTheme.titleTextStyle!,
        small = styles.textTheme.bodySmall!;
    final scaler = MediaQuery.textScalerOf(context);
    double wide(InlineSpan text) {
      final painter = TextPainter(text: text, textDirection: TextDirection.ltr, textScaler: scaler)..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    final all = [value, ...also];
    final valueWide = [
      for (final it in all) ...[
        wide(ValueWords.spanOf(context, it)),
        if (it.flagSaid case final said?)
          FlagWord.iconIn(context) + FlagWord.gap + wide(TextSpan(text: said, style: FlagWord.styleIn(context))),
      ],
    ].reduce(math.max);
    // The title's longest word and the day aren't broken apart either
    final leastTitle = [
      for (final word in title.split(' ')) wide(TextSpan(text: word, style: titleStyle)),
      if (first.isNotEmpty) wide(TextSpan(text: first.first, style: small)),
    ].reduce(math.max);
    final titleWide = wide(TextSpan(text: title, style: titleStyle));
    final beside = math.max(valueWide, 96.0); // so that most strips are below each other
    final withStrip = space.maxWidth - beside - Strip.size.width - 2 * _gap,
        without = space.maxWidth - valueWide - _gap;
    final place = hasStrip ? value.place : null;
    final isBeside = leastTitle <= without && titleWide <= 2 * without && also.every((it) => _linesOf(it).isEmpty);
    final showsStrip = isBeside && place != null && math.max(leastTitle, titleWide) <= withStrip;

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: titleStyle),
            if (isNew) const NewWord(),
          ],
        ),
        for (final line in [...first, if (!showsStrip) ?value.rangeSaid, ...lines]) Whole(line, style: small),
      ],
    );
    Widget values(CrossAxisAlignment align, {required bool saysAll}) => Column(
      crossAxisAlignment: align,
      children: [
        for (final it in all) ...[
          ValueWords(it, align: align == CrossAxisAlignment.end ? TextAlign.end : null),
          if (it.flag case final flag?) FlagWord(flag, it.flagSaid!),
          if (saysAll && it != value)
            for (final line in _linesOf(it)) Whole(line, style: small),
        ],
      ],
    );
    if (!isBeside) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [words, values(CrossAxisAlignment.start, saysAll: true)],
      );
    }
    return Row(
      spacing: _gap,
      children: [
        Expanded(child: words),
        if (showsStrip) Strip(place, isFlagged: value.flag != null),
        SizedBox(width: showsStrip ? beside : valueWide, child: values(CrossAxisAlignment.end, saysAll: false)),
      ],
    );
  }
}
