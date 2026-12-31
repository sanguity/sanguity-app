import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../more.dart';
import '../../opening.dart' show Profile;
import '../../shown.dart';
import '../frame.dart';
import '../meds/form.dart' show showAt;
import '../page.dart';
import '../records_around.dart';
import '../shape.dart';
import '../whole.dart';

/// More's [list], and below it "Also saved", what's kept of the person that the app has no page for: the way to its page, or,
/// where the engine gives no names, all there's to say of it. Nothing where there's nothing. That the records can't be read at
/// all comes before the list.
class AlsoSavedPart extends StatefulWidget {
  const AlsoSavedPart({super.key, required this.more, required this.lock, required this.changes, required this.list});
  final More more;
  final Lock lock;
  final Changes changes;
  final Widget list;

  @override
  State<AlsoSavedPart> createState() => _AlsoSavedPartState();
}

class _AlsoSavedPartState extends State<AlsoSavedPart> {
  late final _also = Shown<AlsoSaved>(widget.lock, widget.more.also);

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _also.dispose();
    super.dispose();
  }

  void _again() => unawaited(_also.again());

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _also,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: switch ((_also.now, _also.broken)) {
        (final now?, _) => [
          widget.list,
          if (now.unread case final said?) Note(said),
          if (now.isEmpty)
            ...const <Widget>[]
          else if (now.tells)
            _row(context, now)
          else ...[
            const Heading(alsoSaid, small: true),
            ..._rest(context, now),
          ],
        ],
        (_, final broken?) => [
          if (broken.damaged) Damaged(broken.said),
          widget.list,
          if (!broken.damaged) Broken(broken, tryAgain: _again),
        ],
        _ => [widget.list], // the rest comes below the list, and nobody waits for it
      },
    ),
  );

  /// The way to the page. An allergy is told of here already.
  Widget _row(BuildContext context, AlsoSaved now) {
    final many = now.allergies?.length ?? 0;
    final said = [if (many > 0) many == 1 ? '1 allergy' : '$many allergies', ?now.allergiesSaid];
    return Group(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: now.warnsOfAllergies
            ? LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn)
            : const LucideIcon(Lucide.clipboard),
        title: const Text(alsoSaid),
        subtitle: said.isEmpty
            ? null
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final one in said) Whole(one)]),
        trailing: const LucideIcon(Lucide.arrowRight),
        onTap: () => RecordsAround.of(context).openAlso(context),
      ),
    );
  }
}

const alsoSaid = 'Also saved';

/// Said under the allergies: no other page of the app has all of them.
const noteOfAllergies = 'Allergies are shown only here and on the Overview. Keep your own note of them too.';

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
  const AlsoPage({
    super.key,
    required this.profile,
    required this.more,
    required this.lock,
    required this.changes,
    this.toAllergies = false,
  });
  final Profile profile;
  final More more;
  final Lock lock;
  final Changes changes;

  /// Whether it's opened for those: they're brought into sight, whatever is said above them.
  final bool toAllergies;

  @override
  State<AlsoPage> createState() => _AlsoPageState();
}

class _AlsoPageState extends State<AlsoPage> {
  late final _also = Shown<AlsoSaved>(widget.lock, widget.more.also);
  late bool _seeks = widget.toAllergies;
  final _allergies = GlobalKey();

  @override
  void initState() {
    super.initState();
    _also.addListener(_seek);
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _also.dispose();
    super.dispose();
  }

  void _again() => unawaited(_also.again());

  /// Once they're there; not again as they're read anew, wherever the person has scrolled by then.
  void _seek() {
    if (!_seeks || _also.now == null) return;
    _seeks = false;
    showAt(_allergies);
  }

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: widget.profile,
    title: alsoSaid,
    child: ListenableBuilder(
      listenable: _also,
      builder: (context, _) => PageBody(
        children: [
          const Heading(alsoSaid),
          ...switch ((_also.now, _also.broken)) {
            (final now?, _) => [
              if (now.unread case final said?) Note(said),
              if (now.tellsOfAllergies) ...[
                _Named(
                  'Allergies',
                  now.allergies,
                  key: _allergies,
                  said: now.allergiesSaid,
                  warns: now.warnsOfAllergies,
                ),
                if (now.warnsOfAllergies) const Text(noteOfAllergies),
              ],
              if (now.tellsOfConditions) _Named('Conditions', now.conditions, said: now.conditionsSaid),
              if (now.isEmpty && now.unread == null) const Text('Nothing else is saved.'),
              ..._rest(context, now),
            ],
            (_, final broken?) => [Broken(broken, tryAgain: _again)],
            _ => const [GreyShape(lines: 4)],
          },
        ],
      ),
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
