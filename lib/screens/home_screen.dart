import 'package:material_ui/material_ui.dart';

import '../lock/lock.dart';
import '../phone/phone.dart' show PhoneFailed;
import 'page.dart';

const keptSaid =
    "Your recovery phrase opened the records that were already on this phone, so the backup didn't replace them. To use "
    'the backup instead, remove Sanguity from this phone, install it again, and bring the backup back. That '
    'deletes the records on this phone, which may be newer than the backup.';

/// Whose records are on this phone, and when it locks them again.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.names, required this.lock, this.backup, this.kept = false});
  final List<String> names;
  final Lock lock;

  /// The part about backups.
  final Widget? backup;

  /// Whether to say that a backup was not put in these records' place.
  final bool kept;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lock,
    builder: (context, _) => PlainPage(
      children: [
        const Heading('Records kept on this phone'),
        if (kept) const Text(keptSaid),
        for (final name in names) Text(name),
        ?backup,
        if (!lock.phoneHasLock) const Text(noLockSaid),
        _LockAfter(lock),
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
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Heading(afterSaid, small: true),
      RadioGroup<Duration>(
        groupValue: widget.lock.after,
        onChanged: _choose,
        child: Column(
          children: [
            for (final MapEntry(key: after, value: said) in lockAfterSaid.entries)
              RadioListTile(value: after, title: Text(said), contentPadding: EdgeInsets.zero),
          ],
        ),
      ),
      if (_said case final said?) Semantics(liveRegion: true, child: Text(said)),
    ],
  );
}
