import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../more.dart';
import '../../shown.dart';
import '../frame.dart';
import '../meds/form.dart' show showAt;
import '../page.dart';
import '../shape.dart';
import '../whole.dart';

/// What Records has of what's kept of the person that the app has no list for: the way to its page, or, where the engine gives
/// no names, all there's to say of it. Nothing where there's nothing.
List<Widget> alsoOnRecords(BuildContext context, AlsoSaved now, VoidCallback open) => [
  if (now.unread case final said?) Note(said),
  if (now.tells)
    _row(context, now, open)
  else if (!now.isEmpty) ...[
    const Heading(alsoSaid, small: true),
    ..._rest(context, now),
  ],
];

/// The way to the page. An allergy is told of here already.
Widget _row(BuildContext context, AlsoSaved now, VoidCallback open) {
  final many = now.allergies?.length ?? 0;
  final said = [if (many > 0) many == 1 ? '1 allergy' : '$many allergies', ?now.allergiesSaid];
  return Group(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: ListTile(
      leading: now.warnsOfAllergies
          ? LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn)
          : const LucideIcon(Lucide.clipboard),
      title: Text(RecordsPage.alsoSaved.said),
      subtitle: said.isEmpty
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final one in said) Whole(one)]),
      trailing: const LucideIcon(Lucide.arrowRight),
      onTap: open,
    ),
  );
}

const alsoSaid = 'Also saved';

/// Said under the allergies: no other page of the app has all of them.
const noteOfAllergies =
    'Allergies are shown only here and on Today. Keep your own note of them too: records can miss some.';

/// In their place where the records name none: silence would read as if there were none.
const noAllergiesSaid = "No allergies to show. There can be some that these records don't name.";

/// The other kinds, and what's said of those.
List<Widget> _rest(BuildContext context, AlsoSaved now) => [
  if (now.kinds.isNotEmpty) ...[
    Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [for (final said in now.kinds) Whole(said)],
      ),
    ),
    if (now.said case final said?) Text(said, style: Theme.of(context).textTheme.bodySmall),
  ],
];

/// The page of all that: the allergies first, by name.
class AlsoPage extends StatefulWidget {
  const AlsoPage({super.key, required this.more, required this.lock, required this.changes, required this.place});
  final More more;
  final Lock lock;
  final Changes changes;

  /// It says whether it's opened for the allergies: they're brought into sight, whatever is said above them.
  final Place place;

  @override
  State<AlsoPage> createState() => _AlsoPageState();
}

class _AlsoPageState extends State<AlsoPage> {
  late final _also = Shown<AlsoSaved>(widget.lock, widget.more.also);
  late bool _isHere = widget.place.spot == RecordsPage.alsoSaved, _seeks = widget.place.takeAllergies();
  final _allergies = GlobalKey();

  @override
  void initState() {
    super.initState();
    _also.addListener(_seek);
    widget.place.addListener(_moved);
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.place.removeListener(_moved);
    widget.changes.removeListener(_again);
    _also.dispose();
    super.dispose();
  }

  void _again() => unawaited(_also.again());

  void _moved() {
    final isHere = widget.place.spot == RecordsPage.alsoSaved;
    if (isHere == _isHere) return;
    _isHere = isHere;
    if (!isHere) return;
    _seeks = widget.place.takeAllergies();
    _again();
  }

  /// Once they're there; not again as they're read anew, wherever the person has scrolled by then.
  void _seek() {
    if (!_seeks || _also.now == null) return;
    _seeks = false;
    showAt(_allergies);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _also,
    builder: (context, _) => TabBody(
      RecordsPage.alsoSaved.said,
      children: [
        ...switch ((_also.now, _also.broken)) {
          (final now?, _) => [
            if (now.unread case final said?) Note(said),
            if (now.tellsOfAllergies) ...[
              _Named('Allergies', now.allergies, key: _allergies, said: now.allergiesSaid, warns: now.warnsOfAllergies),
              if (now.warnsOfAllergies) const Text(noteOfAllergies),
            ] else if (now.allergies != null)
              const _Named('Allergies', null, said: noAllergiesSaid),
            if (now.tellsOfConditions) _Named('Conditions', now.conditions, said: now.conditionsSaid),
            if (now.isEmpty && now.unread == null) const Text('Nothing else is saved.'),
            if (now.kinds.isNotEmpty) const Heading(alsoSaid, small: true),
            ..._rest(context, now),
          ],
          (_, final broken?) => [Broken(broken, tryAgain: _again)],
          _ => const [GreyShape(lines: 4)],
        },
      ],
    ),
  );
}

class _Named extends StatelessWidget {
  const _Named(this.what, this.all, {super.key, required this.said, this.warns = false});
  final String what;
  final List<NamedOne>? all;

  /// What the records say of them, below the names.
  final String? said;
  final bool warns;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 10,
            children: [
              if (warns) LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn),
              Expanded(child: Heading(what, small: true)),
            ],
          ),
          for (final one in all ?? const <NamedOne>[])
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Whole(one.name),
                  for (final said in one.under) Whole(said, style: small),
                ],
              ),
            ),
          if (said case final said?) Whole(said),
        ],
      ),
    );
  }
}
