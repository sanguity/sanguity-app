import 'package:material_ui/material_ui.dart';

import '../../hospital/connection.dart' show Connection;
import '../../hospital/their_hospitals.dart' show AtHospital;
import '../../hospital/updating.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../frame.dart' show RecordPage;
import '../page.dart';
import 'words.dart';

/// The hospitals a person's records come from, each with the way to its page.
class HospitalsPage extends StatelessWidget {
  const HospitalsPage(
    this.all, {
    super.key,
    required this.profile,
    required this.now,
    this.updates = updatesRecords,
    required this.open,
    required this.find,
  });
  final List<AtHospital> all;
  final Profile profile;
  final DateTime now;

  /// Whether the records are fetched again later.
  final bool updates;
  final void Function(Connection one) open;
  final VoidCallback find;

  String _under(BuildContext context, AtHospital it) => switch (it.connection) {
    _ when updates && it.isUpdating => 'Updating…',
    Connection(signInNeeded: true) when updates => signInAgainToSaid,
    Connection(lastGood: final last?) when !updates => 'Records from ${dayShort(context, last, now)}',
    Connection(lastGood: final last?) => 'Updated ${agoSaid(context, last, now)}',
    _ => 'No records yet',
  };

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: profile,
    title: hospitalsSaid,
    hasNotes: false,
    child: PageBody(
      children: [
        const Heading(hospitalsSaid),
        if (all.isEmpty)
          const Text('No hospital yet.')
        else
          Group(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (index, it) in all.indexed) ...[
                  if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
                  ListTile(
                    title: Text(nameOf(it.connection.hospital)),
                    subtitle: Text(_under(context, it)),
                    trailing: const LucideIcon(Lucide.arrowRight),
                    onTap: () => open(it.connection),
                  ),
                ],
              ],
            ),
          ),
        all.isEmpty
            ? FilledButton(onPressed: find, child: const Text(findHospitalSaid))
            : OutlinedButton(onPressed: find, child: const Text('Find another hospital')),
      ],
    ),
  );
}
