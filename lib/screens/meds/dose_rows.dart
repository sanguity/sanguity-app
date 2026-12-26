import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../doses.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../meds.dart';
import '../../when.dart';
import '../choose.dart';
import '../page.dart';
import '../steady.dart';
import '../whole.dart';

/// Today's doses: those with a time, each with a box to tick, and then the medications without one.
class TodayCard extends StatelessWidget {
  const TodayCard(this.doses, this.today, {super.key, this.after = const [], this.sought});
  final Doses doses;
  final Today today;

  /// Under them all.
  final List<Widget> after;

  /// The row to be found by this key.
  final (String, GlobalKey)? sought;

  @override
  Widget build(BuildContext context) => Placed(
    Placed.list,
    child: Group(
      padding: const EdgeInsets.fromLTRB(6, Look.edge, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(10, 0, 12, 4), child: Heading('Today', small: true)),
          for (final (index, row) in today.timed.indexed) ...[
            if (index > 0) const _Line(),
            // Not around the row: it would be made anew as another one is sought
            if (sought case (final id, final key) when id == row.id) SizedBox.shrink(key: key),
            _TimedRow(doses, row, key: ValueKey(row.id)),
          ],
          for (final (index, row) in today.untimed.indexed) ...[
            if (index > 0 || today.timed.isNotEmpty) const _Line(),
            _UntimedRow(doses, row, key: ValueKey(row.id)),
          ],
          if (today.weekSaid case final said?)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
              child: Whole(said, style: Theme.of(context).textTheme.bodySmall),
            ),
          ...after,
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => const Divider(indent: 10, endIndent: 12);
}

class _TimedRow extends StatelessWidget {
  const _TimedRow(this.doses, this.row, {super.key});
  final Doses doses;
  final TimedDose row;

  @override
  Widget build(BuildContext context) {
    final saves = doses.saves(row.id), logged = row.state != null, id = row.loggedId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Placed(
            row.id,
            child: _Box(
              state: row.state,
              saves: saves,
              // What a tap does comes first; the row's words follow in the text beside it
              label: !logged
                  ? 'Mark taken: ${row.what}'
                  : id != null
                  ? 'Undo: ${row.what}'
                  : row.what,
              onTap: saves
                  ? null
                  : !logged
                  ? () => doses.log(row, 'taken')
                  : id != null
                  ? () => doses.undo(row, id)
                  : null,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: _Words(
                name: row.name,
                when: _dots([row.atSaid, row.amountSaid]),
                saves: saves,
                state: row.said,
                room: logged ? null : _dots(['Taken', row.atSaid, row.amountSaid]),
                before: row.beforeSaid ?? row.thereSaid,
                news: doses.saidAt(row.id),
              ),
            ),
          ),
          if (!logged || id != null)
            _More(row.what, saves ? null : () => _more(context, doses, row, row.what, logged ? id : null)),
        ],
      ),
    );
  }
}

const savingSaid = 'Saving…';

String _dots(List<String?> parts) => [for (final part in parts) ?part].join(' · ');

class _UntimedRow extends StatelessWidget {
  const _UntimedRow(this.doses, this.row, {super.key});
  final Doses doses;
  final UntimedDose row;

  @override
  Widget build(BuildContext context) {
    final saves = doses.saves(row.id), what = _dots([row.name, row.atSaid]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 0, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Words(name: row.name, when: _dots([row.atSaid, row.amountSaid]), saves: saves),
                for (final it in row.logged)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Whole(it.said, style: Theme.of(context).textTheme.bodySmall),
                      if (it.id case final id?)
                        Placed(
                          (row.id, id),
                          child: TextButton(
                            onPressed: saves ? null : () => doses.undo(row, id),
                            child: Text('Undo', semanticsLabel: 'Undo: ${row.name}, ${it.said}'),
                          ),
                        ),
                    ],
                  ),
                if (doses.saidAt(row.id) case final said?) _Said(said),
                if (row.doSaid case final does?)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Placed(
                      row.id,
                      child: OutlinedButton(
                        onPressed: saves ? null : () => doses.log(row, 'taken'),
                        child: Text(does, semanticsLabel: '$does: $what'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (row.doSaid != null) _More(what, saves ? null : () => _more(context, doses, row, what, null)),
        ],
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.name,
    required this.when,
    this.saves = false,
    this.state,
    this.room,
    this.before,
    this.news,
  });
  final String name, when;

  /// Whether it's being saved. That's said in the place of [state] or [room], or else of [when], as high as those are: so a
  /// tap moves no row.
  final bool saves;

  /// What the row's dose was logged as.
  final String? state;

  /// Words as long as those that come once it's logged. Not seen: they keep the room for them, so that no row moves then.
  /// [news] stand there too.
  final String? room;

  /// What's said of it for another time zone, and what came of the last tap.
  final String? before, news;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    Widget over(Widget line, String? said) => Stack(
      children: [
        Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: line),
        if (said != null) _Said(said),
      ],
    );
    Widget saving(Widget line) => saves ? over(line, savingSaid) : line;
    final words = Whole(when, style: styles.bodySmall);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Whole(name, style: ListTileTheme.of(context).titleTextStyle),
              if (state == null && room == null) saving(words) else words,
            ],
          ),
        ),
        if (state case final state?) saving(_Said(state)),
        if (before case final before?) _Said(before),
        if (room case final room?)
          over(Whole(room, style: styles.bodySmall), saves ? savingSaid : news)
        else if (news case final news?)
          _Said(news),
      ],
    );
  }
}

/// News of a row, read out as it comes.
class _Said extends StatelessWidget {
  const _Said(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Whole(text, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: Look.of(context).ink2)),
  );
}

/// The box of a dose: empty, ticked once it's taken, with a dash if it was skipped. While it's being saved it's neither.
class _Box extends StatelessWidget {
  const _Box({required this.state, required this.saves, required this.label, required this.onTap});
  final String? state;
  final bool saves;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), taken = state == 'taken' || state == 'late';
    return Semantics(
      container: true,
      button: onTap != null,
      enabled: onTap != null,
      checked: taken,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: saves
                ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: taken ? look.fill : null,
                      border: taken ? null : Border.all(color: look.field, width: 2),
                      borderRadius: Look.boxCorner,
                    ),
                    child: switch (state) {
                      null => null,
                      'skipped' => IconTheme.merge(
                        data: const IconThemeData(size: 18),
                        child: LucideIcon(Lucide.minus, color: look.ink),
                      ),
                      _ => IconTheme.merge(
                        data: const IconThemeData(size: 18),
                        child: LucideIcon(Lucide.check, color: look.onFill),
                      ),
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class _More extends StatelessWidget {
  const _More(this.what, this.open);
  final String what;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: open,
    icon: Semantics(label: 'More for $what', child: const LucideIcon(Lucide.ellipsis)),
  );
}

/// The other things that can be said of a dose. [undo] is what's logged of it already.
Future<void> _more(BuildContext context, Doses doses, TodaysDose row, String what, int? undo) async {
  final pages = Navigator.of(context); // the row can be gone before it's chosen
  final chosen = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _Choices(what, logged: undo != null),
  );
  if (chosen == null || doses.isGone(row, undoes: undo != null)) return;
  if (undo != null) return doses.undo(row, undo, meant: true);
  if (chosen != 'at') return doses.log(row, chosen, meant: true);
  if (!pages.mounted) return;
  final at = await chooseTime(pages.context, TimeOfDay.now());
  if (at == null || doses.isGone(row)) return;
  doses.log(row, 'taken', at: isoTime(at), meant: true);
}

class _Choices extends StatelessWidget {
  const _Choices(this.what, {required this.logged});
  final String what;
  final bool logged;

  @override
  Widget build(BuildContext context) => Named(
    what,
    child: SingleChildScrollView(
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 8), child: Heading(what, small: true)),
            for (final (it, said) in [
              if (logged)
                ('undo', 'Undo')
              else ...[
                ('taken', 'Mark taken'),
                ('late', 'Mark taken late'),
                ('skipped', 'Mark skipped'),
                ('at', 'Taken at another time…'),
              ],
            ])
              ListTile(title: Text(said), onTap: () => Navigator.pop(context, it)),
          ],
        ),
      ),
    ),
  );
}
