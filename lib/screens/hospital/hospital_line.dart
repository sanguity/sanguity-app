import 'package:material_ui/material_ui.dart';

import '../../hospital/connection.dart';
import '../../hospital/updating.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import 'words.dart';

/// One of a person's hospitals, whether the last fetch [failed], and whether one is going on.
typedef AtHospital = ({Connection connection, bool failed, bool isUpdating});

/// Under the greeting on Today: when the records last came from the person's hospitals, or what's wrong with one, in one line. A
/// tap opens the hospital's page, and does nothing else.
class HospitalLine extends StatelessWidget {
  const HospitalLine(this.all, {super.key, required this.now, this.updates = updatesRecords, required this.open});
  final List<AtHospital> all;
  final DateTime now;

  /// Whether the records are fetched again later: else there's nothing to sign in for.
  final bool updates;
  final VoidCallback open;

  String _said(BuildContext context) {
    String nameIf(AtHospital it) => all.length > 1 ? ' ${nameOf(it.connection.hospital)}' : '';
    if (updates) {
      if (all.any((it) => it.isUpdating)) return 'Updating…';
      final ended = all.where((it) => it.connection.signInNeeded).firstOrNull;
      if (ended != null) return '$signInAgainToSaid${nameIf(ended)}';
      final failed = all.where((it) => it.failed).firstOrNull;
      if (failed != null) {
        final last = failed.connection.lastGood;
        return "Couldn't update${nameIf(failed)}."
            '${last == null ? '' : ' Last updated ${agoSaid(context, last, now)}.'}';
      }
    }
    // The one that's the longest behind: none may look newer than it is
    final its = all.map((it) => it.connection).reduce((one, other) => _isBefore(other, one) ? other : one);
    final last = its.lastGood;
    final when = last == null ? 'no records yet' : 'updated ${agoSaid(context, last, now)}';
    return '${nameOf(its.hospital)}, $when${all.length > 1 ? ', and ${all.length - 1} more' : ''}';
  }

  static bool _isBefore(Connection one, Connection other) => switch ((one.lastGood, other.lastGood)) {
    (_, null) => false,
    (null, _) => true,
    (final one?, final other?) => one.isBefore(other),
  };

  @override
  Widget build(BuildContext context) => all.isEmpty
      ? const SizedBox.shrink()
      : MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: open,
              borderRadius: Look.boxCorner,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  spacing: 8,
                  children: [
                    Flexible(child: Text(_said(context), style: Theme.of(context).textTheme.bodySmall)),
                    LucideIcon(Lucide.arrowRight, color: Look.of(context).muted),
                  ],
                ),
              ),
            ),
          ),
        );
}
