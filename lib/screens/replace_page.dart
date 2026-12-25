import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../lock/lock.dart';
import '../look.dart';
import '../opening.dart' show Profile;
import '../phone/phone.dart' show PhoneFailed;
import 'page.dart';
import 'restore_screen.dart' show schedulesComeBackSaid;

/// Says that a backup takes the place of everything on this phone, and asks the phone's lock before it does. It ends with
/// true then, and with nothing changed; what the file holds is another page's.
class ReplacePage extends StatefulWidget {
  const ReplacePage({super.key, required this.lock, required this.people, required this.isDamaged, required this.save});
  final Lock lock;

  /// Whose records are open, so that what can be read of them can be saved first; none where they don't open.
  final List<Profile> people;

  /// Whether some of what's here can't be read, so that a backup of it may not come to be.
  final bool isDamaged;

  /// To the page that saves what can be read of one.
  final void Function(BuildContext context, Profile profile) save;

  @override
  State<ReplacePage> createState() => _ReplacePageState();
}

class _ReplacePageState extends State<ReplacePage> {
  bool _asking = false;
  String? _said;

  Future<void> _replace() async {
    if (_asking) return;
    setState(() {
      _asking = true;
      _said = null;
    });
    var sure = false;
    String? said;
    try {
      sure = await widget.lock.askAgainAndReturn();
    } on PhoneFailed catch (e) {
      said = e.said;
    }
    if (!mounted) return;
    if (sure && (ModalRoute.of(context)?.isCurrent ?? false)) {
      return Navigator.pop(context, true);
    }
    setState(() {
      _asking = false;
      _said = said;
    });
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.people;
    return StepPage(
      title: bringBackSaid,
      back: () => Navigator.maybePop(context),
      children: [
        const Note(
          "Everything in Sanguity on this phone is replaced by what's in the backup. Anyone who isn't in the backup is "
          "removed from this phone. It can't be undone.",
        ),
        const Text(schedulesComeBackSaid),
        const Text("If the backup can't be used, nothing on this phone changes."),
        if (!widget.isDamaged)
          const Text("If you may still need what's here now, go back and make a backup of it first.")
        else if (people.isNotEmpty)
          Group(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Look.gap,
              children: [
                const Text('First, save a file with what can still be read here:'),
                for (final profile in people)
                  FilledButton(
                    onPressed: _asking ? null : () => widget.save(context, profile),
                    child: RoomyWords(people.length == 1 ? saveWhatCanSaid : '$saveWhatCanSaid: ${profile.name}'),
                  ),
              ],
            ),
          ),
        if (_said case final said?) Said(said),
        Late(
          child: FilledButton(
            style: takesAway(context),
            onPressed: _asking ? null : () => unawaited(_replace()),
            child: const Text("Replace what's on this phone"),
          ),
        ),
      ],
    );
  }
}
