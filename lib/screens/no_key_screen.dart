import 'package:material_ui/material_ui.dart';

import 'page.dart';

/// Where there are records and the phone's keys don't open them.
class NoKeyScreen extends StatelessWidget {
  const NoKeyScreen({super.key, required this.useBackup});
  final VoidCallback useBackup;

  @override
  Widget build(BuildContext context) => StepPage(
    title: "The key to your records isn't on this phone",
    hasBack: false,
    children: [
      const Text(
        "Your records are locked with a key that was kept on this phone, and it's gone. Nobody can open them without "
        'it. A backup brings your records back.',
      ),
      const Text('If you have no backup, remove Sanguity from this phone and install it again to start over.'),
      FilledButton(onPressed: useBackup, child: const Text('I have a backup')),
    ],
  );
}

/// Whether the person wants the backup in the place of the records on this phone.
Future<bool> sureToUseBackup(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Use the backup instead?'),
        content: const Text(
          "The records on this phone can't be opened. A backup of them opens them again. Any other backup takes their "
          "place, and they're deleted.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Use the backup')),
        ],
      ),
    ) ??
    false;
