import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// The app's logo, a drop with a heartbeat on it, by the numbers of assets/icons/drop.svg. A screen reader says the app's name.
class Logo extends StatelessWidget {
  const Logo({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Sanguity',
    child: CustomPaint(size: _Drop.its.size * (height / _Drop.its.height), painter: _Drop(Look.of(context).brand)),
  );
}

class _Drop extends CustomPainter {
  const _Drop(this.colour);
  final Color colour;

  /// Where the drop is in the drawing, with none of the room around it: so it stands in line with the words below it.
  static const its = Rect.fromLTRB(11, 7, 53, 59.5);

  static final _drop = Path()
    ..moveTo(32, 7)
    ..cubicTo(35.5, 14, 53, 24.5, 53, 38.5)
    ..arcTo(Rect.fromCircle(center: const Offset(32, 38.5), radius: 21), 0, math.pi, false)
    ..cubicTo(11, 24.5, 28.5, 14, 32, 7)
    ..close();

  static final _beat = Path()
    ..moveTo(19, 43)
    ..lineTo(24, 43)
    ..lineTo(28.5, 34)
    ..lineTo(33.5, 49)
    ..lineTo(37.5, 40)
    ..lineTo(44, 40);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / its.width)
      ..translate(-its.left, -its.top)
      ..drawPath(_drop, Paint()..color = colour)
      ..drawPath(
        _beat,
        Paint()
          ..color = Look.onBrand
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(const Offset(44, 40), 3.4, Paint()..color = Look.onBrand);
  }

  @override
  bool shouldRepaint(_Drop old) => colour != old.colour;
}
