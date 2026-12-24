import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../days.dart';
import '../../look.dart';
import '../../meds.dart';
import '../../told.dart';
import '../page.dart';

/// The day something was said on, once it's another: it can say "today".
Widget? saidOn(BuildContext context, ToldList told, Told it) => switch (it.day) {
  final day? when told.day != null && day != told.day => Text(
    'Said on ${MaterialLocalizations.of(context).formatShortDate(dateOf(day))}',
    style: Theme.of(context).textTheme.bodySmall,
  ),
  _ => null,
};

/// What was said, each with a way to close it. On a medication's own page only what's about that one ([of]); elsewhere each
/// has its medication's name.
class ToldNotes extends StatelessWidget {
  const ToldNotes(this.told, this.meds, {super.key, this.of});
  final ToldList told;
  final Meds meds;
  final Med? of;

  static bool any(ToldList told, {Med? of}) => _shown(told, of).isNotEmpty;
  static Iterable<Told> _shown(ToldList told, Med? of) => told.all.where((it) => of == null || it.med.key == of.key);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      for (final it in _shown(told, of))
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
