import 'package:material_ui/material_ui.dart';

import '../look.dart';
import '../reminders.dart';
import 'page.dart';

const blockedSaid = "This phone doesn't let Sanguity show reminders.";
const notAskedSaid = "Reminders can't show until you allow them.";
const _title = 'Reminders on this phone';
const _whatFor =
    'So that Sanguity can remind you when a dose is due, your phone asks next whether it may show notifications.';

/// For Medications and the Overview, above Today: what the engine couldn't work out of the reminders, and that the phone
/// doesn't show them, with the way to change that. Draw it again as [reminders] tell, and only while [Reminders.saysSomething], or
/// it leaves a gap.
class ReminderNotes extends StatelessWidget {
  const ReminderNotes(this.reminders, {super.key});
  final Reminders reminders;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reminders,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        for (final notice in reminders.notices) Note(notice),
        if (reminders.blocked != null) BlockedNote(reminders),
      ],
    ),
  );
}

/// That the phone doesn't show them, and the way to change that. Only while [Reminders.blocked] says so.
class BlockedNote extends StatelessWidget {
  const BlockedNote(this.reminders, {super.key});
  final Reminders reminders;

  @override
  Widget build(BuildContext context) {
    final isAsked = reminders.blocked != Allowed.notAsked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        Note(isAsked ? blockedSaid : notAskedSaid),
        isAsked
            ? OutlinedButton(onPressed: reminders.openSettings, child: const RoomyWords("Open the phone's settings"))
            : OutlinedButton(onPressed: () => askToRemind(context, reminders), child: const Text('Allow reminders')),
      ],
    );
  }
}

final _asking = Expando<bool>();

/// To be called when "Remind me" was turned on. The first time it says what for, and then the phone asks; after an answer,
/// whichever it was, it does nothing. "Remind me" itself stays as the person set it.
Future<void> askToRemind(BuildContext context, Reminders reminders) async {
  if (_asking[reminders] ?? false) return; // a second tap, before the question is there
  _asking[reminders] = true;
  try {
    if (!await reminders.canAsk || !context.mounted) return;
    final goesOn = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text(_title),
        content: const Text(_whatFor),
        actions: [TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue'))],
      ),
    );
    if (goesOn == true) await reminders.ask();
  } finally {
    _asking[reminders] = false;
  }
}
