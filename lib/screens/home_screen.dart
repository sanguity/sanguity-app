import 'package:material_ui/material_ui.dart';

import '../lock/lock.dart';
import 'page.dart';

const keptSaid =
    "This backup opened the records that were already on this phone, so it didn't replace them. To use "
    'the backup instead, remove Sanguity from this phone, install it again, and bring the backup back. That '
    'deletes the records on this phone, which may be newer than the backup.';

/// The Overview, until it has records to show: whose they are, and the part about backups.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.name, required this.lock, this.backup, this.kept = false});
  final String name;
  final Lock lock;

  /// The part about backups.
  final Widget? backup;

  /// Whether to say that a backup was not put in these records' place.
  final bool kept;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lock,
    builder: (context, _) => TabBody(
      'Overview',
      children: [
        const Heading('Records kept on this phone'),
        if (kept) const Note(keptSaid),
        Text(name, style: Theme.of(context).textTheme.titleMedium),
        ?backup,
        if (!lock.phoneHasLock) const Note(noLockSaid),
      ],
    ),
  );
}
