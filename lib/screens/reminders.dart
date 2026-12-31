import 'package:material_ui/material_ui.dart';

import '../look.dart';
import '../reminders.dart';
import 'over.dart';
import 'page.dart';
import 'question.dart';

const blockedSaid = "This phone doesn't let Sanguity show reminders.";
const notAskedSaid = "Reminders can't show until you allow them.";

/// For an iPhone, which wakes no closed app as its time zone changes (reminders.dart).
const zoneSaid = 'After you change time zones, open Sanguity once so reminders come at the right time.';
const _title = 'Reminders on this phone';
const _whatFor =
    'So that Sanguity can remind you when a dose is due, your phone asks next whether it may show notifications.';

/// For Medications and the Overview, above Today: what the engine couldn't work out of the reminders, and that the phone
/// doesn't show them, with the way to change that. Draw it again as [reminders] tell, and only while
/// [Reminders.saysSomethingFor], or it leaves a gap.
class ReminderNotes extends StatelessWidget {
  const ReminderNotes(this.reminders, {super.key, required this.profile});
  final Reminders reminders;

  /// The number of whose records show.
  final int profile;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reminders,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        for (final notice in reminders.notices) Note(notice),
        if (reminders.blockedFor(profile) != null) BlockedNote(reminders),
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
    var goesOn = false; // (one way on, as the phone's own question has the choice)
    await openDialog<void>(
      context,
      builder: (_) => Notice(title: _title, about: const Text(_whatFor), ok: 'Continue', closed: () => goesOn = true),
    );
    if (goesOn) await reminders.ask();
  } finally {
    _asking[reminders] = false;
  }
}
