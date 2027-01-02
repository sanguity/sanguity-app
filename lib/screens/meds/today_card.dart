import 'dart:math' as math;

import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:material_ui/material_ui.dart';

import '../../doses.dart';
import '../../look.dart';
import '../../meds.dart';
import '../../motion.dart';
import '../steady.dart';
import '../whole.dart';
import 'dose_rows.dart';

const yourMedicinesSaid = 'Your medicines', allDoneSaid = "That's everything for today";
const setReminderSaid = 'Set a reminder';

/// Today's medicines, on the app's one burgundy card: a ring of how many of the doses with a time are done with, each of them
/// with a tick, and below them those without a time, which aren't counted.
///
/// Nothing here is red, which nobody could tell from the card: what's past its time or wasn't saved says so in words, with a
/// sign. All of it is as the engine has it saved, never as it was just tapped.
class MedicineCard extends StatelessWidget {
  const MedicineCard(this.doses, this.short, {super.key, required this.now, required this.openAll, this.setReminder});
  final Doses doses;
  final TodayInShort short;

  /// By the phone's clock.
  final DateTime now;

  /// To all of the day's doses, from the line that says there are more.
  final VoidCallback openAll;

  /// To the medicines, where each can have its times: offered as long as none of today's has any, as after a hospital's came.
  final VoidCallback? setReminder;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), today = short.today;
    return Placed(
      Placed.list,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: Look.heroCorner,
          boxShadow: look.shadow,
          gradient: RadialGradient(center: Alignment.topRight, radius: 1.3, colors: [look.hero, look.heroDeep]),
        ),
        child: Theme(
          data: look.heroTheme(context),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 20, 6, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(padding: const EdgeInsets.fromLTRB(10, 0, 14, 8), child: _Head(short)),
                  for (final (index, row) in today.timed.indexed) ...[
                    if (index > 0) const DoseLine(),
                    TimedRow.onHero(doses, row, key: ValueKey(row.id), isPast: today.isPast(row, now)),
                  ],
                  for (final (index, row) in today.untimed.indexed) ...[
                    if (index > 0 || today.timed.isNotEmpty) const DoseLine(),
                    UntimedRow(doses, row, key: ValueKey(row.id), isOnHero: true),
                  ],
                  if (short.noneSaid case final said?)
                    Padding(padding: const EdgeInsets.fromLTRB(10, 0, 14, 8), child: Whole(said)),
                  if (today.weekSaid case final said?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
                      child: Builder(builder: (context) => Whole(said, style: Theme.of(context).textTheme.bodySmall)),
                    ),
                  if (setReminder case final then? when short.hasNoTimes)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(onPressed: then, child: const Text(setReminderSaid)),
                    ),
                  if (short.moreSaid case final said?)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(onPressed: openAll, child: Text(said)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the card is, with the ring beside it, or over it where the words need all of the line.
///
/// On a day of so many doses that only some are here there's no ring: it would count those alone.
class _Head extends StatelessWidget {
  const _Head(this.short);
  final TodayInShort short;

  @override
  Widget build(BuildContext context) {
    final today = short.today, said = short.isAllDone ? allDoneSaid : yourMedicinesSaid;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: Look.largest,
        child: LayoutBuilder(
          builder: (context, space) {
            final style = Look.of(context).heroHeading, scaler = MediaQuery.textScalerOf(context);
            // Read first, though the ring stands before it
            final words = Semantics(
              sortKey: const OrdinalSortKey(0),
              header: true,
              liveRegion: short.isAllDone, // it comes with the last tick
              child: Text(said, style: style),
            );
            if (today.timed.isEmpty || !short.isWhole) return words;
            final ring = _Ring(today.done, today.timed.length), wide = _Ring.wideIn(scaler);
            final widest = [for (final word in said.split(' ')) _wide(word, style, scaler)].reduce(math.max);
            return widest > space.maxWidth - wide - _gap
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [ring, words])
                : Row(
                    spacing: _gap,
                    children: [
                      ring,
                      Expanded(child: words),
                    ],
                  );
          },
        ),
      ),
    );
  }

  static const _gap = 18.0;

  static double _wide(String word, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: word, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }
}

/// So many of them done with, taken or skipped on purpose: the rows say which.
class _Ring extends StatelessWidget {
  const _Ring(this.done, this.all);
  final int done, all;

  static double wideIn(TextScaler scaler) => scaler.scale(74);

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    sortKey: const OrdinalSortKey(1),
    label: '$done of $all logged today',
    excludeSemantics: true,
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: done / all),
      duration: Motion.of(context, Motion.chart),
      curve: Motion.curve,
      builder: (context, part, words) => CustomPaint(painter: _Arc(part), child: words),
      child: SizedBox.square(
        dimension: wideIn(MediaQuery.textScalerOf(context)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$done/$all', style: Look.of(context).heroFigures),
          ),
        ),
      ),
    ),
  );
}

class _Arc extends CustomPainter {
  const _Arc(this.part);
  final double part;
  static const _thick = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final around = (Offset.zero & size).deflate(_thick / 2 + 1);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _thick
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(around, line..color = Look.heroLine);
    if (part > 0) canvas.drawArc(around, -math.pi / 2, 2 * math.pi * part, false, line..color = Look.onHero);
  }

  @override
  bool shouldRepaint(_Arc old) => part != old.part;
}
