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

/// "↓ Low"
class FlagWord extends StatelessWidget {
  const FlagWord(this.flag, this.said, {super.key});
  final Flag flag;
  final String said;
  static const gap = 4.0;

  /// As large as its word.
  static double iconIn(BuildContext context) => MediaQuery.textScalerOf(context).scale(16);

  static TextStyle styleIn(BuildContext context) => Theme.of(context).textTheme.labelLarge!;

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
  const ValueWords(this.value, {super.key, this.isLarge = false, this.align});
  final LabValue value;
  final bool isLarge;
  final TextAlign? align;

  static TextSpan spanOf(BuildContext context, LabValue value, {bool isLarge = false}) {
    final look = Look.of(context), style = isLarge ? look.largeValue(MediaQuery.textScalerOf(context)) : look.value;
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

  @override
  Widget build(BuildContext context) => Text.rich(
    spanOf(context, value, isLarge: isLarge),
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
    painter: _StripPainter(place, Look.of(context), isFlagged: isFlagged),
  );
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.place, this.look, {required this.isFlagged});
  final double place;
  final Look look;
  final bool isFlagged;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2, dot = size.height / 2;
    final range = RRect.fromLTRBR(size.width / 4, middle - 4, size.width * 3 / 4, middle + 4, Look.stripEnd);
    final at = Offset(dot + (size.width - 2 * dot) * place, middle);
    canvas
      ..drawRRect(RRect.fromLTRBR(0, middle - 1, size.width, middle + 1, Look.stripEnd), Paint()..color = look.axis)
      ..drawRRect(range, Paint()..color = look.range)
      ..drawRRect(
        range,
        Paint()
          ..color = look.lab.withValues(alpha: .4)
          ..style = PaintingStyle.stroke,
      )
      ..drawCircle(at, dot, Paint()..color = look.surface)
      ..drawCircle(at, dot - 1, Paint()..color = isFlagged ? look.crit : look.lab);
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
