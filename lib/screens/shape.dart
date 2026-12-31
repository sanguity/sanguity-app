import 'package:material_ui/material_ui.dart';

import '../look.dart';
import '../motion.dart';
import '../shown.dart';
import 'page.dart';

/// In a page's place until it has come for the first time: its lines in grey, which breathe a little. For a wait after a tap
/// there's [Waiting].
class GreyShape extends StatefulWidget {
  const GreyShape({super.key, this.lines = 3, this.hasCard = true});

  /// How many rows there are: each with words, and smaller ones under it.
  final int lines;

  /// Whether they're in a card, as a list is.
  final bool hasCard;

  @override
  State<GreyShape> createState() => _GreyShapeState();
}

class _GreyShapeState extends State<GreyShape> with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(vsync: this, duration: Motion.chart, value: 1);
  late final _seen = _breath.drive(Tween(begin: .45, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.isOff(context)) {
      _breath.value = 1;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grey = Look.of(context).selected, line = Look.lineOf(context);
    Widget bar(double part, double high) => FractionallySizedBox(
      widthFactor: part,
      child: Container(
        height: line * high,
        decoration: BoxDecoration(color: grey, borderRadius: Look.boxCorner),
      ),
    );
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: line,
      children: [
        for (var i = 0; i < widget.lines; i++)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: line * .35,
            children: [
              bar(const [.62, .48, .7][i % 3], .7),
              bar(const [.38, .3, .44][i % 3], .5),
            ],
          ),
      ],
    );
    return Semantics(
      container: true,
      label: 'Loading',
      child: FadeTransition(
        opacity: _seen,
        child: widget.hasCard ? Group(child: rows) : rows,
      ),
    );
  }
}

/// While [shown] isn't there: the page's shape at first, and [Waiting] after a tap that asks for another list.
class Comes extends StatelessWidget {
  const Comes(this.shown, {super.key, this.lines = 3});
  final Shown<Object?> shown;
  final int lines;

  @override
  Widget build(BuildContext context) => shown.hasCome ? const Waiting() : GreyShape(lines: lines);
}
