import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../phone/phone.dart' show PhoneFailed;
import 'frame.dart';
import 'page.dart';

/// What the other tabs have no place for: a list, or the page chosen from it.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, required this.place, required this.lock, required this.added, required this.backup});
  final Place place;
  final Lock lock;

  /// The part about what was added before.
  final Widget added;

  /// The part about backups.
  final Widget backup;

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
            null => [_list()],
            MorePage.added => [added],
            MorePage.backups => [backup],
            MorePage.lock => [if (!lock.phoneHasLock) const Note(noLockSaid), _LockAfter(lock)],
            MorePage.about => _about(context),
          },
        ],
      );
    },
  );

  Widget _list() => Group(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      children: [
        for (final page in MorePage.values) ...[
          if (page.index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
          ListTile(
            leading: LucideIcon(page.icon),
            title: Text(page.said),
            subtitle: page == MorePage.lock ? Text('$afterSaid: ${lockAfterSaid[lock.after]}') : null,
            trailing: const LucideIcon(Lucide.arrowRight),
            onTap: () => place.open(page),
          ),
        ],
      ],
    ),
  );

  List<Widget> _about(BuildContext context) => [
    const Text("Sanguity helps you keep track. It doesn't replace your doctor."),
    const Text('Everything you add stays on this phone.'),
    const Text(
      'It is free software, under the GNU Affero General Public License v3.0. Its code is at '
      'github.com/sanguity/sanguity-app.',
    ),
    const Text(
      "The letters are Inter and the icons Lucide's. Their licenses are in the list, with those of the other "
      'parts it is built from.',
    ),
    OutlinedButton(onPressed: () => showLicenses(context), child: const Text('Licenses')),
  ];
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

bool _added = false;

/// Flutter's own page has the licenses of all that's written in Dart; the letters and the icons it doesn't know of.
void showLicenses(BuildContext context) {
  if (!_added) {
    _added = true;
    LicenseRegistry.addLicense(() async* {
      for (final (what, file) in [
        ('Inter (letters)', 'assets/fonts/Inter-OFL.txt'),
        ('Lucide (icons)', 'assets/icons/Lucide-LICENSE.txt'),
      ]) {
        yield LicenseEntryWithLineBreaks([what], await rootBundle.loadString(file));
      }
    });
  }
  showLicensePage(context: context, applicationName: 'Sanguity');
}
