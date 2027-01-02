import 'package:material_ui/material_ui.dart';

import '../../hospital/connection.dart';
import '../../hospital/their_hospitals.dart' show AtHospital;
import '../../hospital/updating.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import 'words.dart';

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
    if (updates) {
      if (all.where((it) => it.isUpdating).firstOrNull case final it?) return '${_name(it)}: updating…';
      if (all.where((it) => it.connection.signInNeeded).firstOrNull case final it?) {
        return '${_name(it)}: sign in again to update';
      }
      if (all.where((it) => it.failed).firstOrNull case final it?) {
        final last = it.connection.lastGood;
        return "${_name(it)}: couldn't update."
            '${last == null ? '' : ' Last updated ${agoSaid(context, last, now)}.'}';
      }
    }
    // The one that's the longest behind: none may look newer than it is
    final its = all.reduce((one, other) => _isBefore(other.connection, one.connection) ? other : one);
    final last = its.connection.lastGood, name = _name(its);
    final said = last == null
        ? '$name: no records yet'
        : updates
        ? '$name, updated ${agoSaid(context, last, now)}'
        : 'From $name, ${dayShort(context, last, now)}';
    return '$said${all.length > 1 ? ', and ${all.length - 1} more' : ''}';
  }

  static String _name(AtHospital it) => nameOf(it.connection.hospital);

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
