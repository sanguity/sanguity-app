import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../opening.dart' show Profile;
import '../phone/phone.dart' show PhoneFailed;
import 'frame.dart';
import 'page.dart';
import 'records_around.dart';

/// What the other tabs have no place for: a list, or the page chosen from it.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.place,
    required this.lock,
    required this.profile,
    required this.added,
    required this.around,
    required this.backup,
    required this.about,
  });
  final Place place;
  final Lock lock;

  /// Whose tabs these are.
  final Profile profile;

  /// The part about what was added before.
  final Widget added;

  /// The list, with what there's to say of their records over and below it.
  final Widget Function(Widget list) around;

  /// The part about backups.
  final Widget backup;

  /// The page about the app.
  final Widget about;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([place, lock]),
    builder: (context, _) {
      final page = place.page;
      final name = page?.said ?? FrameTab.more.said;
      return TabBody(
        key: ValueKey(page), // another page to a screen reader, and scrolled by itself
        name,
        children: [
          Heading(name),
          ...switch (page) {
            null => [around(_list(context))],
            MorePage.added => [added],
            MorePage.backups => [backup],
            MorePage.lock => [if (!lock.phoneHasLock) const Note(noLockSaid), _LockAfter(lock)],
            MorePage.about => [about],
          },
        ],
      );
    },
  );

  Widget _list(BuildContext context) {
    // The app's own, in the tab
    Widget own(MorePage page, {String? under}) => _row(page.icon, page.said, () => place.open(page), under: under);
    // About the person whose tabs these are, over the tabs
    final theirs = RecordsAround.of;
    final rows = [
      _row(Lucide.files, 'Documents', () => theirs(context).openDocuments(context)),
      own(MorePage.added),
      _row(Lucide.user, "${profile.name}'s profile", () => theirs(context).openProfile(context)),
      _row(Lucide.history, MoreRow.changes, () => theirs(context).openChanges(context)),
      _row(Lucide.upload, MoreRow.export, () => theirs(context).openExport(context)),
      own(MorePage.backups),
      own(MorePage.lock, under: '$afterSaid: ${lockAfterSaid[lock.after]}'),
      own(MorePage.about),
    ];
    return Group(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
            row,
          ],
        ],
      ),
    );
  }

  static Widget _row(Lucide icon, String said, VoidCallback open, {String? under}) => ListTile(
    leading: LucideIcon(icon),
    title: Text(said),
    subtitle: under == null ? null : Text(under),
    trailing: const LucideIcon(Lucide.arrowRight),
    onTap: open,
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
