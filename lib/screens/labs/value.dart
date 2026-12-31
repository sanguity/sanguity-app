import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../labs.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../whole.dart';

// The parts a lab's value is shown with, on any screen.

/// The arrow of a result that's out of its range, or the mark of one its report flags without saying which way.
Lucide iconOf(Flag flag) => switch (flag) {
  Flag.low => Lucide.arrowDown,
  Flag.high => Lucide.arrowUp,
  Flag.flagged => Lucide.triangleAlert,
};

/// How large words are as they're drawn on a page [wide], in the person's size of text or at the [most] so much larger.
Size wordsIn(BuildContext context, InlineSpan words, {double wide = double.infinity, double? most}) {
  final scaler = MediaQuery.textScalerOf(context);
  final painter = TextPainter(
    text: words,
    textDirection: TextDirection.ltr,
    textScaler: most == null ? scaler : scaler.clamp(maxScaleFactor: most),
  )..layout(maxWidth: wide);
  final size = painter.size;
  painter.dispose();
  return size;
}

/// "↓ Low"
class FlagWord extends StatelessWidget {
  const FlagWord(this.flag, this.said, {super.key});
  final Flag flag;
  final String said;
  static const gap = 4.0;

  /// As large as its word.
  static double iconIn(BuildContext context) => MediaQuery.textScalerOf(context).scale(16);

  static TextStyle styleIn(BuildContext context) => Theme.of(context).textTheme.labelLarge!;

  /// On one line.
  static Size sizeIn(BuildContext context, String said) {
    final words = wordsIn(context, TextSpan(text: said, style: styleIn(context)));
    return Size(iconIn(context) + gap + words.width.ceilToDouble(), math.max(iconIn(context), words.height));
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [
        IconTheme.merge(
          data: IconThemeData(size: iconIn(context)),
          child: LucideIcon(iconOf(flag), color: look.crit),
        ),
        Flexible(
          child: Text(said, style: styleIn(context).copyWith(color: look.crit)),
        ),
      ],
    );
  }
}

/// The unit after a value, which never stands on another line than its number, but for one so long that it would be torn.
String unitAfter(String unit) => switch (unit.length) {
  0 => '',
  <= 14 => '\u00a0${whole('1 $unit').substring(2)}', // "mL/min/1.73 m²"
  _ => ' $unit',
};

/// A value and its unit, on as many lines as they need.
class ValueWords extends StatelessWidget {
  const ValueWords(this.value, {super.key, this.isLarge = false, this.leads = false, this.align});
  final LabValue value;
  final bool isLarge;

  /// Whether it's the one its page is about, which is larger still.
  final bool leads;
  final TextAlign? align;

  static TextSpan spanOf(BuildContext context, LabValue value, {bool isLarge = false, bool leads = false}) {
    final look = Look.of(context);
    final style = leads
        ? Look.leadingValueOf(context, value.said, beside: _unitWide(context, value.unit))
        : isLarge
        ? look.largeValue(MediaQuery.textScalerOf(context))
        : look.value;
    return TextSpan(
      text: value.said,
      style: value.flag == null ? style : style.copyWith(color: look.crit),
      children: [
        if (value.unit.isNotEmpty)
          TextSpan(
            text: unitAfter(value.unit),
            style: Theme.of(context).textTheme.bodySmall!.copyWith(color: look.ink2),
          ),
      ],
    );
  }

  /// Of one that stays beside its number; 0 for another.
  static double _unitWide(BuildContext context, String unit) {
    final after = unitAfter(unit);
    if (!after.startsWith('\u00a0')) return 0;
    return wordsIn(context, TextSpan(text: after, style: Theme.of(context).textTheme.bodySmall)).width.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) => Text.rich(
    spanOf(context, value, isLarge: isLarge, leads: leads),
    textAlign: align,
    semanticsLabel: value.withUnit,
  );
}

/// A strip whose middle half is the range, and a mark where the value lies. For the eye only: the words say it too.
class Strip extends StatelessWidget {
  const Strip(this.place, {super.key, required this.isFlagged});
  final double place;
  final bool isFlagged;
  static const size = Size(72, 10);

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: size,
    painter: _StripPainter(place, Look.of(context), isFlagged: isFlagged, line: 2, range: 8, end: Look.stripEnd),
  );
}

/// The same as wide as there's room, for the value that leads a page.
class Gauge extends StatelessWidget {
  const Gauge(this.place, {super.key, required this.isFlagged});
  final double place;
  final bool isFlagged;
  static const high = 24.0;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, high),
    painter: _StripPainter(place, Look.of(context), isFlagged: isFlagged, line: 4, range: 12, end: Look.gaugeEnd),
  );
}

class _StripPainter extends CustomPainter {
  _StripPainter(
    this.place,
    this.look, {
    required this.isFlagged,
    required this.line,
    required this.range,
    required this.end,
  });
  final double place;
  final Look look;
  final bool isFlagged;

  /// How high each is, and how round.
  final double line, range;
  final Radius end;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2, dot = size.height / 2;
    // The mark and the range on one scale, so that a value just past a limit isn't drawn within it
    double x(double place) => dot + (size.width - 2 * dot) * place;
    final its = RRect.fromLTRBR(x(.25), middle - range / 2, x(.75), middle + range / 2, end);
    final at = Offset(x(place), middle);
    canvas
      ..drawRRect(RRect.fromLTRBR(0, middle - line / 2, size.width, middle + line / 2, end), Paint()..color = look.axis)
      ..drawRRect(its, Paint()..color = look.range)
      ..drawRRect(
        its,
        Paint()
          ..color = look.lab.withValues(alpha: .4)
          ..style = PaintingStyle.stroke,
      )
      ..drawCircle(at, dot, Paint()..color = look.surface)
      ..drawCircle(at, dot * .8, Paint()..color = isFlagged ? look.crit : look.lab);
  }

  @override
  bool shouldRepaint(_StripPainter old) => place != old.place || look != old.look || isFlagged != old.isFlagged;
}

/// That a result came since the person last looked.
class NewWord extends StatelessWidget {
  const NewWord({super.key});
  static const said = 'New';

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: Look.of(context).selected, borderRadius: Look.corner),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Text(said, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: Look.of(context).ink)),
    ),
  );
}

/// "Down 0.1 since Aug 4, 2026"
String? changeOf(BuildContext context, Latest latest) => switch ((latest.changeSaid, latest.changeSince)) {
  (final said?, final since?) when since.day == latest.value.day.day => '$said from earlier that day',
  (final said?, final since?) => '$said since ${since.said(context)}',
  (final said, _) => said,
};
