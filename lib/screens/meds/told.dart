import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import '../../meds.dart';
import '../../told.dart';
import '../../when.dart';
import '../page.dart';

/// The day something was said on, once it's another: the engine's words can be about "today", and which of its doses to mark
/// Skipped. Without this they'd be read as said of the day that's there now.
Widget? saidOn(BuildContext context, ToldList told, Told it) => switch (it.day) {
  final day? when told.day != null && day != told.day => Text(
    'Said on ${When(day).said(context)}',
    style: Theme.of(context).textTheme.bodySmall,
  ),
  _ => null,
};

/// What was said, each with a way to close it. On a medication's own page only what's about that one ([of]); elsewhere each
/// has its medication's name. Away from Medications, only what wasn't done ([onlyFailed]).
class ToldNotes extends StatelessWidget {
  const ToldNotes(this.told, this.meds, {super.key, this.of, this.onlyFailed = false});
  final ToldList told;
  final Meds meds;
  final Med? of;
  final bool onlyFailed;

  static bool any(ToldList told, {Med? of, bool onlyFailed = false}) => _shown(told, of, onlyFailed).isNotEmpty;
  static Iterable<Told> _shown(ToldList told, Med? of, bool onlyFailed) =>
      told.all.where((it) => (of == null || it.med.key == of.key) && (it.failed || !onlyFailed));

  @override
  Widget build(BuildContext context) {
    // Not under the lock, on another tab or under a page
    final isUncovered = TickerMode.valuesOf(context).enabled && Visibility.of(context);
    final isSeen = isUncovered && (ModalRoute.of(context)?.isCurrent ?? true);
    final shown = [..._shown(told, of, onlyFailed)];
    if (isSeen) {
      for (final it in shown) {
        it.wasSeen = true;
      }
    }
    return _notes(context, shown);
  }

  Widget _notes(BuildContext context, List<Told> shown) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      for (final it in shown)
        Group(
          key: ObjectKey(it),
          padding: const EdgeInsets.fromLTRB(Look.edge, 14, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    if (of == null) Heading(it.med.name, small: true),
                    Said(it.said),
                    ?saidOn(context, told, it),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  if (it.undo case final id?)
                    TextButton(
                      onPressed: it.undoing ? null : () => unawaited(told.undo(meds, id, it.med)),
                      child: const Text('Undo'),
                    ),
                  TextButton(onPressed: () => told.close(it), child: const Text('OK')),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}
