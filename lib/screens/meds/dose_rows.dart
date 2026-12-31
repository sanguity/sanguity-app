import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../doses.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../meds.dart';
import '../../motion.dart';
import '../../when.dart';
import '../choose.dart';
import '../fold.dart';
import '../over.dart';
import '../page.dart';
import '../steady.dart';
import '../whole.dart';

const todaysDosesSaid = "Today's doses";

/// Today's doses on Medicines, folded until they're asked for, as Today has them too: those with a time, each with a box to
/// tick, and then the medications without one. The card for them on Today is MedicineCard.
class TodayCard extends StatelessWidget {
  const TodayCard(this.doses, this.today, {super.key, this.isOpen = false, this.open, this.sought});
  final Doses doses;
  final Today today;

  /// As a [Fold]'s: it opens once this becomes true.
  final bool isOpen;
  final Set<String>? open;

  /// The row to be found by this key.
  final (String, GlobalKey)? sought;

  @override
  Widget build(BuildContext context) => Placed(
    Placed.list,
    child: Fold(
      todaysDosesSaid,
      under: today.weekSaid,
      isOpen: isOpen,
      open: open,
      // What went wrong is said at its row, which can't be out of sight then
      staysOpen: [...today.timed, ...today.untimed].any((row) => doses.failedAt(row.id)),
      padding: const EdgeInsets.fromLTRB(6, 0, 4, 8),
      child: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in today.timed.indexed) ...[
            if (index > 0) const DoseLine(),
            // Not around the row: it would be made anew as another one is sought
            if (sought case (final id, final key) when id == row.id) SizedBox.shrink(key: key),
            TimedRow(doses, row, key: ValueKey(row.id)),
          ],
          for (final (index, row) in today.untimed.indexed) ...[
            if (index > 0 || today.timed.isNotEmpty) const DoseLine(),
            UntimedRow(doses, row, key: ValueKey(row.id)),
          ],
        ],
      ),
    ),
  );
}

/// Between two of them.
class DoseLine extends StatelessWidget {
  const DoseLine({super.key});

  @override
  Widget build(BuildContext context) => const Divider(indent: 10, endIndent: 12);
}

/// Said of a dose whose time has gone by, and no more than that: whether it was taken, nobody has said.
const pastSaid = 'Past its time, not logged yet';

class TimedRow extends StatelessWidget {
  const TimedRow(this.doses, this.row, {super.key, this.isPast = false}) : isOnHero = false;

  /// On the medicine card: with a round tick that fills, and its words are a place for the tap too.
  const TimedRow.onHero(this.doses, this.row, {super.key, required this.isPast}) : isOnHero = true;
  final Doses doses;
  final TimedDose row;
  final bool isOnHero;

  /// Whether to say [pastSaid].
  final bool isPast;

  @override
  Widget build(BuildContext context) {
    final saves = doses.saves(row.id), logged = row.state != null, id = row.loggedId;
    void log() => doses.log(row, 'taken');
    final box = _Box(
      state: row.state,
      saves: saves,
      isRound: isOnHero,
      // What a tap does comes first; the row's words follow in the text beside it
      label: !logged && isOnHero
          ? null // the row is the button
          : !logged
          ? 'Mark taken: ${row.what}'
          : id != null
          ? 'Undo: ${row.what}'
          : row.what,
      onTap: saves
          ? null
          : !logged
          ? log
          : id != null
          ? () => doses.undo(row, id)
          : null,
    );
    final before = row.beforeSaid ?? row.thereSaid, news = doses.saidAt(row.id);
    final words = Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: _Words(
        name: row.name,
        when: _dots([row.atSaid, row.amountSaid]),
        saves: saves,
        state: row.said,
        room: logged ? null : _dots(['Taken', row.atSaid, row.amountSaid]),
        before: before,
        news: news,
        warns: isOnHero && doses.failedAt(row.id),
        isPast: isPast,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isOnHero) ...[
            Placed(row.id, child: box),
            const SizedBox(width: 4),
            Expanded(child: words),
          ] else
            Expanded(
              child: Placed(
                row.id,
                // Only to log it: what's logged is taken back by its tick alone, never by a tap beside it. So an open one is
                // one button for a screen reader too, and says all that's in it
                child: Semantics(
                  container: !logged,
                  excludeSemantics: !logged,
                  button: logged ? null : true,
                  enabled: logged ? null : !saves,
                  checked: logged ? null : false,
                  liveRegion: logged ? null : saves || news != null,
                  label: logged
                      ? null
                      : [
                          'Mark taken: ${row.what}',
                          ?before,
                          if (saves) savingSaid else ...[if (isPast) pastSaid, ?news],
                        ].join('\n'),
                  onTap: saves || logged ? null : log,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: saves || logged ? null : log,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        box,
                        Expanded(child: words),
                      ],
                    ),
                  ),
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

class UntimedRow extends StatelessWidget {
  const UntimedRow(this.doses, this.row, {super.key, this.isOnHero = false});
  final Doses doses;
  final UntimedDose row;
  final bool isOnHero;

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
                if (doses.saidAt(row.id) case final said?) _Said(said, warns: isOnHero && doses.failedAt(row.id)),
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
    this.warns = false,
    this.isPast = false,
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

  /// Whether [news] has the sign: something wasn't done.
  final bool warns;

  /// Whether [pastSaid] stands there, over any [news].
  final bool isPast;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    Widget over(Widget line, Widget? said) => Stack(
      children: [
        Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: line),
        ?said,
      ],
    );
    Widget saving(Widget line) => saves ? over(line, const _Said(savingSaid)) : line;
    final past = isPast ? const _Said(pastSaid, icon: Lucide.history, isNews: false) : null;
    final its = news == null ? null : _Said(news!, warns: warns);
    final said = past == null || its == null
        ? past ?? its
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [past, its]);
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
          over(Whole(room, style: styles.bodySmall), saves ? const _Said(savingSaid) : said)
        else
          ?said,
      ],
    );
  }
}

/// News of a row, read out as it comes; or, not [isNews], what's so by itself. What [warns], or has an [icon], stands out by
/// that and by its colour, which is never red.
class _Said extends StatelessWidget {
  const _Said(this.text, {bool warns = false, Lucide? icon, this.isNews = true})
    : icon = warns ? Lucide.triangleAlert : icon;
  final String text;
  final Lucide? icon;
  final bool isNews;

  @override
  Widget build(BuildContext context) {
    final its = Theme.of(context), colours = its.colorScheme;
    final colour = icon == null ? colours.onSurfaceVariant : colours.onSurface;
    final style = its.textTheme.bodySmall!.copyWith(color: colour), words = Whole(text, style: style);
    return Semantics(
      container: true,
      liveRegion: isNews,
      child: icon == null ? words : IconBeside(icon!, style: style, child: words),
    );
  }
}

/// An icon beside the first line of words, and as large as its letters.
class IconBeside extends StatelessWidget {
  const IconBeside(this.icon, {super.key, required this.style, required this.child});
  final Lucide icon;

  /// The words', whose colour the icon has too.
  final TextStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line = Look.lineOf(context, style);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        SizedBox(
          height: line.floorToDouble(), // (so the row is no higher than the words by themselves)
          child: IconTheme.merge(
            data: IconThemeData(size: line * 0.8),
            child: LucideIcon(icon, color: style.color),
          ),
        ),
        Flexible(child: child),
      ],
    );
  }
}

/// The box of a dose: empty, ticked once it's taken, with a dash if it was skipped. While it's being saved it's neither.
class _Box extends StatelessWidget {
  const _Box({
    required this.state,
    required this.saves,
    this.isRound = false,
    required this.label,
    required this.onTap,
  });
  final String? state;
  final bool saves;

  /// Whether it's the medicine card's, which fills as it's ticked.
  final bool isRound;

  /// null: what's around it says it all to a screen reader.
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = Theme.of(context).colorScheme, isSaid = label != null, taken = state == 'taken' || state == 'late';
    return Semantics(
      container: isSaid,
      button: isSaid ? onTap != null : null,
      enabled: isSaid ? onTap != null : null,
      checked: isSaid ? taken : null,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: isRound
                ? _Tick(state, saves: saves)
                : saves
                ? const _Spins()
                : Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: taken ? look.primary : null,
                      border: taken ? null : Border.all(color: look.outline, width: 2),
                      borderRadius: Look.boxCorner,
                    ),
                    child: switch (state) {
                      null => null,
                      'skipped' => IconTheme.merge(
                        data: const IconThemeData(size: 18),
                        child: LucideIcon(Lucide.minus, color: look.onSurface),
                      ),
                      _ => IconTheme.merge(
                        data: const IconThemeData(size: 18),
                        child: LucideIcon(Lucide.check, color: look.onPrimary),
                      ),
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class _Spins extends StatelessWidget {
  const _Spins();

  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5));
}

/// A round one, that fills from its middle once it's saved. It stays there meanwhile, or it would come full.
class _Tick extends StatelessWidget {
  const _Tick(this.state, {required this.saves});
  final String? state;
  final bool saves;
  static const _wide = 32.0;

  @override
  Widget build(BuildContext context) {
    final look = Theme.of(context).colorScheme, taken = !saves && (state == 'taken' || state == 'late');
    return Container(
      width: _wide,
      height: _wide,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: look.outline, width: 2),
      ),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (saves)
            const _Spins()
          else if (state == 'skipped')
            IconTheme.merge(
              data: const IconThemeData(size: 18),
              child: LucideIcon(Lucide.minus, color: look.onSurface),
            ),
          AnimatedScale(
            key: const ValueKey('fills'),
            scale: taken ? 1 : 0,
            duration: Motion.of(context, Motion.quick),
            curve: Motion.curve,
            child: OverflowBox(
              maxWidth: _wide,
              maxHeight: _wide,
              child: Container(
                width: _wide,
                height: _wide,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: look.primary),
                child: IconTheme.merge(
                  data: const IconThemeData(size: 18),
                  child: LucideIcon(Lucide.check, color: look.onPrimary),
                ),
              ),
            ),
          ),
        ],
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
  // From there it has the page's colours, not those of the card it's opened from
  final chosen = await openSheet<String>(pages.context, builder: (context) => _Choices(what, logged: undo != null));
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
