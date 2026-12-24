import 'package:material_ui/material_ui.dart';

import 'page.dart';

const keyUnreadSaid = [
  "Your phone didn't give Sanguity the key to your records. The records haven't been changed. Try again, and if that "
      "doesn't help, restart your phone.",
  "If it still doesn't open after that and you have a backup, you can remove Sanguity from this phone, install it again "
      'and bring the backup back. Removing it deletes the records on this phone.',
];

/// Where the records are there but don't open just now.
class CouldntOpenScreen extends StatelessWidget {
  const CouldntOpenScreen({super.key, required this.said, required this.tryAgain, this.useBackup, this.bringBack});
  final List<String> said;
  final VoidCallback tryAgain;

  /// null where a backup would take the place of records that may well open the next time.
  final VoidCallback? useBackup;

  /// To the page about a backup in the place of what's here, where the records are damaged; else null.
  final VoidCallback? bringBack;

  @override
  Widget build(BuildContext context) => StepPage(
    title: "Sanguity couldn't open",
    hasBack: false,
    children: [
      for (final said in said) Text(said),
      FilledButton(onPressed: tryAgain, child: const Text('Try again')),
      if (useBackup != null) OutlinedButton(onPressed: useBackup, child: const Text('I have a backup')),
      if (bringBack != null) OutlinedButton(onPressed: bringBack, child: const Text('Bring back a backup')),
    ],
  );
}
