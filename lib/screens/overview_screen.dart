import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../changes.dart';
import '../doses.dart';
import '../engine/answer.dart';
import '../engine/engine.dart';
import '../icon.dart';
import '../labs.dart' show Labs;
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../opening.dart' show Profile;
import '../overview.dart';
import '../phone/phone.dart';
import '../reminders.dart';
import '../shown.dart';
import '../told.dart';
import 'doses_around.dart';
import 'frame.dart';
import 'labs/lab_page.dart';
import 'labs/parts.dart' show Lined;
import 'labs/value_row.dart';
import 'meds/dose_rows.dart';
import 'meds/told.dart';
import 'page.dart';
import 'records_around.dart';
import 'reminders.dart';
import 'shape.dart';
import 'whole.dart';

const keptSaid =
    "This backup opened the records that were already on this phone, so it didn't replace them. Removing Sanguity deletes "
    'the records on this phone, which may be newer than the backup. Do it only if you want the backup instead: then '
    'install Sanguity again and bring the backup back.';

/// The Overview: what's to know first, all of it as the engine has it (overview.dart).
///
/// What's new from a file stays so until the person has had it before them for a moment and then leaves, or taps it. The
/// engine is told then, once, of the profile it was shown for.
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({
    super.key,
    required this.engine,
    required this.profile,
    required this.place,
    required this.lock,
    required this.changes,
    required this.phone,
    required this.told,
    required this.reminders,
    this.kept = false,
    this.openAdded,
    this.add,
  });
  final Engine engine;
  final Profile profile;
  final Place place;
  final Lock lock;
  final Changes changes;
  final Phone phone;
  final ToldList told;
  final Reminders reminders;

  /// Whether to say that a backup was not put in these records' place.
  final bool kept;

  /// To what came with an import. null: there's no such page, and the card of what's new isn't a button.
  final void Function(News news)? openAdded;

  /// The way to add records. null: there's none, and no button for it.
  final VoidCallback? add;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> with WidgetsBindingObserver {
  late final _overviews = Overviews(widget.engine, widget.profile.id);
  late final _labs = Labs(widget.engine, widget.profile.id);
  late final _doses = DosesAround.of(context);
  late final _outside = RecordsAround.maybeOf(context)?.outside;
  late final _now = _ShownOverview(widget.lock, _overviews, _doses, _outside);
  late String _day; // the one it was asked on
  late bool _isHere;

  final _news = GlobalKey();
  ({Timer timer, int import})? _looking; // since that import is on the screen
  int? _seen; // its import, until that's told
  Overview? _toldOf;

  bool get _isTab => widget.place.spot == FrameTab.today;

  @override
  void initState() {
    super.initState();
    _isHere = _isTab;
    WidgetsBinding.instance.addObserver(this);
    widget.changes.addListener(_ask);
    widget.told.addListener(_ask);
    widget.place.addListener(_moved);
    widget.lock.addListener(_look);
    _now.addListener(_look);
    _doses.shownBy.add(_ask);
    _day = widget.changes.day;
    unawaited(_now.again());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.of(context); // told as something comes over it, or goes
    _look();
  }

  @override
  void dispose() {
    _leave();
    WidgetsBinding.instance.removeObserver(this);
    widget.changes.removeListener(_ask);
    widget.told.removeListener(_ask);
    widget.place.removeListener(_moved);
    widget.lock.removeListener(_look);
    _doses.shownBy.remove(_ask);
    _now.dispose();
    super.dispose();
  }

  /// On another tab it waits: it's asked as they come back to this one, whatever happened. What Records says of it may be
  /// wrong until then.
  void _ask() {
    _isTab ? unawaited(_again()) : _outside?.value = null;
  }

  /// What was told on another day isn't there any more meanwhile.
  Future<void> _again() {
    final day = widget.changes.day;
    if (day != _day) _now.clear();
    _day = day;
    return _now.again();
  }

  void _tryAgain() {
    _now.clear();
    unawaited(_again());
  }

  void _moved() {
    if (_isTab == _isHere) return;
    _isHere = _isTab;
    if (!_isHere) return _leave();
    unawaited(_again());
    _look();
  }

  void _lookNoMore() {
    _looking?.timer.cancel();
    _looking = null;
  }

  void _leave() {
    _lookNoMore();
    final seen = _seen;
    if (seen == null) return;
    _seen = null;
    _toldOf = _now.now;
    _overviews.saw(seen);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _look();

  /// Once it's drawn: whether what's new is on the screen, and if so, whether it still is in a moment.
  void _look() => WidgetsBinding.instance
    ..ensureVisualUpdate()
    ..addPostFrameCallback((_) {
      if (!mounted) return;
      final import = _inSight;
      if (import != _looking?.import) _lookNoMore();
      if (import == null || import == _seen || _looking != null) return;
      final timer = Timer(const Duration(seconds: 1), () {
        _looking = null;
        if (_inSight == import) _seen = import;
      });
      _looking = (timer: timer, import: import);
    });

  /// The import of what's new, while all of its card is on the screen: not under another tab, a page or the lock.
  int? get _inSight {
    final now = _now.now, news = now?.news, card = _news.currentContext?.findRenderObject();
    if (news == null || identical(now, _toldOf) || !_isTab || widget.lock.state != LockState.open) return null;
    if ((WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) != AppLifecycleState.resumed) return null;
    if (!(ModalRoute.of(context)?.isCurrent ?? true) || card is! RenderBox || !card.hasSize) return null;
    final around = RenderAbstractViewport.of(card) as RenderBox;
    final its = card.localToGlobal(Offset.zero, ancestor: around) & card.size, all = Offset.zero & around.size;
    return its.intersect(all).height >= math.min(its.height, all.height) - 1 ? news.import : null;
  }

  void _openAdded(News news) {
    _seen = news.import;
    _leave();
    widget.openAdded!(news);
  }

  void _open(OutsideRow row) => unawaited(
    LabPage.open(
      context,
      profile: widget.profile,
      name: row.name,
      labKey: row.key,
      labs: _labs,
      lock: widget.lock,
      changes: widget.changes,
      phone: widget.phone,
    ),
  );

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (_) {
      _look();
      return false;
    },
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (_) {
        _look();
        return false;
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([_now, _doses, widget.lock, widget.told, widget.reminders]),
        builder: (context, _) => TabBody(
          FrameTab.today.said,
          refresh: _again,
          children: [
            if (widget.kept) const Note(keptSaid),
            if (ToldNotes.any(widget.told, onlyFailed: true)) ToldNotes(widget.told, _doses.meds, onlyFailed: true),
            ...switch ((_now.now, _now.broken)) {
              (final now?, _) => _all(context, now),
              (_, final broken?) => [Broken(broken, tryAgain: _tryAgain)],
              _ => const [GreyShape(lines: 5)],
            },
            if (!widget.lock.phoneHasLock) const Note(noLockSaid),
          ],
        ),
      ),
    ),
  );

  /// Whether that a backup is asked for stands under the headline, below what's outside its range: not for a person
  /// without records, as it's of the whole phone.
  static bool _warnsOfBackup(Overview now) => now.backup.asks && !now.isEmpty;

  List<Widget> _all(BuildContext context, Overview now) {
    final styles = Theme.of(context).textTheme, doses = _doses.short;
    return [
      for (final (:id, :said, :doses) in now.notices)
        if (id == Overview.damagedNotice)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Note(said),
              if (WaysOn.maybeOf(context) case final ways?) _To(saveWhatCanSaid, () => ways.save(context)),
            ],
          )
        else
          Note([said, ?doses].join('\n\n')),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          MediaQuery.withClampedTextScaling(maxScaleFactor: Look.largest, child: Heading(now.headline)),
          if (now.under case final under?) Whole(under),
        ],
      ),
      if (widget.add case final add? when now.isEmpty) FilledButton(onPressed: add, child: const Text('Add records')),
      if (now.outside.isNotEmpty || now.outsideNotes.isNotEmpty)
        _OutsideCard(now, open: _open, all: () => widget.place.open(RecordsPage.labs)),
      if (now.allergiesSaid case final said?)
        _Card(warns: true, onTap: widget.place.openAllergies, children: [Whole(said)]),
      // Before the backup: a dose can be missed today
      if (widget.reminders.saysSomethingFor(widget.profile.id))
        ReminderNotes(widget.reminders, profile: widget.profile.id),
      if (_warnsOfBackup(now))
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Note(now.backup.said),
            OutlinedButton(
              onPressed: () => widget.place.openSettings(MorePage.backups),
              child: const Text('Make a backup'),
            ),
          ],
        ),
      if (doses?.damagedSaid case final said?)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Note(said),
            // Whichever medication's it is: its row there says so, and its page has the line
            _To('All medications', () => widget.place.open(RecordsPage.meds)),
          ],
        ),
      if (doses != null && doses.saysSomething)
        TodayCard(
          _doses,
          doses.today,
          after: [
            if (doses.noneSaid case final said?)
              Padding(padding: const EdgeInsets.fromLTRB(10, 8, 12, 8), child: Whole(said)),
            if (doses.moreSaid case final said?) _To(said, () => widget.place.open(RecordsPage.meds)),
          ],
        ),
      if (now.news case final news?)
        _Card(
          key: _news,
          onTap: widget.openAdded == null ? null : () => _openAdded(news),
          children: [
            Text(news.said, style: styles.titleMedium),
            Text(news.under, style: styles.bodySmall),
          ],
        ),
      if (now.nextSaid case final said?) _Card(children: [Whole(said)]),
      if (!now.backup.asks)
        Text(now.backup.said, style: styles.bodySmall)
      else if (!_warnsOfBackup(now))
        _Card(
          onTap: () => widget.place.openSettings(MorePage.backups),
          children: [Text(now.backup.said, style: styles.titleMedium)],
        ),
    ];
  }
}

class _ShownOverview extends Shown<Overview> {
  _ShownOverview(super.lock, this._overviews, this._doses, this._outside);
  final Overviews _overviews;
  final Doses _doses;
  final ValueNotifier<String?>? _outside; // for Records, which doesn't ask for it

  @override
  Future<Overview> ask() {
    final mine = asked;
    return _doses.settled(_overviews.now, isNeeded: () => mine == asked);
  }

  bool _hadSome = false;

  /// The doses go to Doses, which has them as they are from then on. All but the first answer may have its rows where
  /// something else was, a row or "Try again", also once that had gone meanwhile.
  @override
  void put(Overview? now, Failure? broken) {
    final stayed = this.now != null && now != null && now.sameBesideDoses(this.now!);
    _doses.putShort(now?.doses, moved: _hadSome && !stayed);
    _hadSome |= now != null || broken != null;
    _outside?.value = now?.outsideSaid;
    super.put(now, broken);
  }
}

/// The labs outside their range, each to its page.
class _OutsideCard extends StatelessWidget {
  const _OutsideCard(this.now, {required this.open, required this.all});
  final Overview now;
  final void Function(OutsideRow row) open;
  final VoidCallback all;

  @override
  Widget build(BuildContext context) => Group(
    padding: const EdgeInsets.only(top: Look.edge, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (now.outsideSaid case final said?)
          Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4), child: Heading(said, small: true)),
        for (final (index, row) in now.outside.indexed)
          Lined(
            key: ValueKey(row.id),
            isFirst: index == 0,
            child: ValueRow(
              title: row.name,
              lines: [row.said, ...ValueRow.linesOf(row.value)],
              value: row.value,
              onTap: () => open(row),
            ),
          ),
        for (final said in now.outsideNotes)
          Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 4, Look.edge, 8), child: Whole(said)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: _To('All labs', all)),
      ],
    ),
  );
}

/// The way to a page of Records, at a card's end.
class _To extends StatelessWidget {
  const _To(this.said, this.go);
  final String said;
  final VoidCallback go;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton(onPressed: go, child: Text(said)),
  );
}

/// A card of a few words; one with [onTap] is a button, and one that [warns] has the sign.
class _Card extends StatelessWidget {
  const _Card({super.key, this.onTap, this.warns = false, required this.children});
  final VoidCallback? onTap;
  final bool warns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final words = Padding(
      padding: const EdgeInsets.all(Look.edge),
      child: Row(
        spacing: 10,
        children: [
          if (warns) LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: children),
          ),
          if (onTap != null) const LucideIcon(Lucide.arrowRight),
        ],
      ),
    );
    return Group(
      padding: EdgeInsets.zero,
      child: MergeSemantics(
        child: onTap == null
            ? words
            : Semantics(
                button: true,
                child: InkWell(onTap: onTap, child: words),
              ),
      ),
    );
  }
}
