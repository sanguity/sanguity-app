import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../opening.dart' show Profile;
import 'adding/add_sheet.dart' show SheetBody;
import 'frame.dart';
import 'hospital/words.dart' show hospitalsSaid;
import 'page.dart';

/// Behind the initial: everyone whose records are on the phone, and what the two places have no room for. It ends with the
/// number of the person that's tapped, with [another], or with a [MorePage] or a [PersonPage].
class PersonSheet extends StatelessWidget {
  const PersonSheet(
    this.profiles,
    this.shown, {
    super.key,
    required this.lock,
    required this.adds,
    required this.hasTheirs,
    this.hospitals,
  });
  static const another = 'another';
  final List<Profile> profiles;
  final Profile shown;
  final Lock lock;

  /// Whether another person can be added.
  final bool adds;

  /// Whether the pages that are this person's can be opened.
  final bool hasTheirs;

  /// To the hospitals of who shows, once this is closed. null: this build can't connect to any.
  final VoidCallback? hospitals;

  @override
  Widget build(BuildContext context) {
    void end(Object what) => Navigator.pop(context, what);
    Widget own(MorePage page, {String? under}) => _row(page.icon, page.said, () => end(page), under: under);
    return SheetBody(
      'Whose records?',
      children: [
        _card([
          for (final profile in profiles)
            ListTile(
              leading: Avatar(profile),
              title: Text(profile.name),
              selected: profile == shown,
              trailing: profile == shown ? const LucideIcon(Lucide.check) : null,
              onTap: () => end(profile.id),
            ),
          if (adds)
            ListTile(
              leading: const SizedBox(
                width: Look.avatar,
                child: Center(child: LucideIcon(Lucide.plus)),
              ),
              title: const Text(addPersonSaid),
              onTap: () => end(another),
            ),
        ]),
        const SizedBox(height: Look.gap),
        _card([
          if (hospitals case final open? when hasTheirs)
            _row(Lucide.stethoscope, hospitalsSaid, () {
              Navigator.pop(context);
              open();
            }),
          own(MorePage.backups),
          own(MorePage.lock, under: '$afterSaid: ${lockAfterSaid[lock.after]}'),
          if (hasTheirs) _row(Lucide.history, MoreRow.changes, () => end(PersonPage.changes)),
          own(MorePage.added),
          if (hasTheirs) ...[
            _row(Lucide.upload, MoreRow.export, () => end(PersonPage.export)),
            _row(Lucide.user, "${shown.name}'s profile", () => end(PersonPage.profile)),
          ],
          own(MorePage.about),
        ]),
      ],
    );
  }

  static Widget _card(List<Widget> rows) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Look.edge),
    child: Group(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
            row,
          ],
        ],
      ),
    ),
  );

  static Widget _row(Lucide icon, String said, VoidCallback open, {String? under}) => ListTile(
    leading: LucideIcon(icon),
    title: Text(said),
    subtitle: under == null ? null : Text(under),
    trailing: const LucideIcon(Lucide.arrowRight),
    onTap: open,
  );
}
