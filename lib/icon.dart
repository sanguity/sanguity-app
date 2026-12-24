import 'package:material_ui/material_ui.dart';

import 'lucide.dart';

/// One of Lucide's icons, in the size and colour of the icons around it. A screen reader skips it: the words beside it say
/// what it's for.
class LucideIcon extends StatelessWidget {
  const LucideIcon(this.icon, {super.key, this.color});
  final Lucide icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final around = IconTheme.of(context);
    return CustomPaint(size: Size.square(around.size!), painter: _Lines(icon, color ?? around.color!));
  }
}

class _Lines extends CustomPainter {
  _Lines(this.icon, this.color);
  final Lucide icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(
      pathOf(icon),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Lines old) => icon != old.icon || color != old.color;
}

/// An icon's lines, on a square of 24.
Path pathOf(Lucide icon) {
  final path = Path(), steps = icon.lines.split(' ').iterator;
  double next() => double.parse((steps..moveNext()).current);
  while (steps.moveNext()) {
    switch (steps.current) {
      case 'M':
        path.moveTo(next(), next());
      case 'L':
        path.lineTo(next(), next());
      case 'C':
        path.cubicTo(next(), next(), next(), next(), next(), next());
      case 'Z':
        path.close();
      case final other:
        throw FormatException('Not a step of an icon', other);
    }
  }
  return path;
}
