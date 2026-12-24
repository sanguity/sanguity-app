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
import '../page.dart';
import '../records_around.dart';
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
          else if (now.hasNames)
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
    final many = now.allergies!.length;
    return Group(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: many == 0
            ? const LucideIcon(Lucide.clipboard)
            : LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn),
        title: const Text(alsoSaid),
        subtitle: many == 0 ? null : Text(many == 1 ? '1 allergy' : '$many allergies'),
        trailing: const LucideIcon(Lucide.arrowRight),
        onTap: () => RecordsAround.of(context).openAlso(context),
      ),
    );
  }
}

const alsoSaid = 'Also saved';

/// Said of allergies wherever they're named: nothing else in the app has them.
const noAllergyPageSaid = 'Sanguity has no page for allergies yet. Keep your own note of them.';

List<Widget> _rest(BuildContext context, AlsoSaved now) => [
  if (now.kinds.isNotEmpty)
    Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [for (final said in now.kinds) Whole(said)],
      ),
    ),
  if (now.said case final said?) Text(said, style: Theme.of(context).textTheme.bodySmall),
];

/// The page of all that: the allergies first, by name.
class AlsoPage extends StatefulWidget {
  const AlsoPage({super.key, required this.profile, required this.more, required this.lock, required this.changes});
  final Profile profile;
  final More more;
  final Lock lock;
  final Changes changes;

  @override
  State<AlsoPage> createState() => _AlsoPageState();
}

class _AlsoPageState extends State<AlsoPage> {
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
              if (now.allergies case final all? when all.isNotEmpty) ...[
                _Named('Allergies', all, warns: true),
                const Text(noAllergyPageSaid),
              ],
              if (now.conditions case final all? when all.isNotEmpty) _Named('Conditions', all),
              if (now.isEmpty) const Text('Nothing else is saved.') else ..._rest(context, now),
            ],
            (_, final broken?) => [Broken(broken, tryAgain: _again)],
            _ => const [Waiting()],
          },
        ],
      ),
    ),
  );
}

class _Named extends StatelessWidget {
  const _Named(this.what, this.all, {this.warns = false});
  final String what;
  final List<NamedOne> all;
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
          for (final one in all)
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Whole(one.name),
                  if (one.daySaid case final said?) Whole(said, style: small),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
