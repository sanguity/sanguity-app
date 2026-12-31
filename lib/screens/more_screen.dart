import 'package:material_ui/material_ui.dart';

import '../lock/lock.dart';
import '../look.dart';
import '../phone/phone.dart' show PhoneFailed;
import 'frame.dart';
import 'page.dart';

/// One of the app's own pages behind a person's initial.
class MoreScreen extends StatelessWidget {
  const MoreScreen(
    this.page, {
    super.key,
    required this.lock,
    required this.added,
    required this.backup,
    required this.about,
  });
  final MorePage page;
  final Lock lock;

  /// The part about what was added before.
  final Widget added;

  /// The part about backups.
  final Widget backup;

  /// The page about the app.
  final Widget about;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lock,
    builder: (context, _) => TabBody(
      page.said,
      children: [
        Heading(page.said),
        ...switch (page) {
          MorePage.added => [added],
          MorePage.backups => [backup],
          MorePage.lock => [if (!lock.phoneHasLock) const Note(noLockSaid), _LockAfter(lock)],
          MorePage.about => [about],
        },
      ],
    ),
  );
}

class _LockAfter extends StatefulWidget {
  const _LockAfter(this.lock);
  final Lock lock;

  @override
  State<_LockAfter> createState() => _LockAfterState();
}

class _LockAfterState extends State<_LockAfter> {
  String? _said; // why the choice wasn't kept
  bool _choosing = false;

  /// Longer makes it less safe, so the phone is asked first: it may be in someone else's hands.
  Future<void> _choose(Duration? after) async {
    final lock = widget.lock;
    if (after == null || after == lock.after || _choosing) return;
    _choosing = true;
    String? said;
    try {
      if (after < lock.after || await lock.askAgain()) await lock.setAfter(after);
    } on PhoneFailed catch (e) {
      said = e.said;
    }
    _choosing = false;
    if (mounted) setState(() => _said = said);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      const Heading(afterSaid, small: true),
      Group(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: RadioGroup<Duration>(
          groupValue: widget.lock.after,
          onChanged: _choose,
          child: Column(
            children: [
              for (final MapEntry(key: after, value: said) in lockAfterSaid.entries)
                RadioListTile(value: after, title: Text(said)),
            ],
          ),
        ),
      ),
      if (_said case final said?) Said(said),
    ],
  );
}
