import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../doses.dart' show Held;
import '../../engine/as_written.dart';
import '../../look.dart';
import '../../meds.dart';
import '../../opening.dart' show Profile;
import '../../reminders.dart';
import '../../told.dart';
import '../../typing.dart' show savedSaid;
import '../fold.dart';
import '../frame.dart';
import '../page.dart';
import '../records_around.dart';
import '../reminders.dart';
import '../shape.dart';
import '../typing/taking_screen.dart' show SendTaking;
import '../whole.dart';
import 'dose_form.dart';
import 'dose_rows.dart' show savingSaid;
import 'form.dart' show areTheySure, isHere, showAt;
import 'meds_screen.dart' show Warned, divided;
import 'schedule_form.dart';
import 'told.dart';

const aboutSaid = 'About this medication';
const iStoppedSaid = 'I stopped taking this', takingAgainSaid = "I'm taking this again";
const removedSaid = 'This medication is removed.';

/// To the form for a medication of the person's own. Ends once that's closed, and tells [saved] of a change.
/// [stops]: it asks at once for the day it stopped.
typedef ChangeMed = Future<void> Function(
  Profile profile,
  OwnMed own,
  void Function(Med med, List<String> notes, {required bool isOver}) saved, {
  bool stops,
});

/// To the form that says that a medication the records brought isn't taken any more, or is again.
typedef TakeMed = Future<void> Function(
  Profile profile,
  Med med,
  Taking taking, {
  required Future<MedPage> Function() read,
  required SendTaking send,
  required void Function(TakingDone done, {required bool isOver}) saved,
});

/// The page of one medication. Its name can be changed there.
class MedScreen extends StatefulWidget {
  const MedScreen({super.key, required this.med, required this.profile, required this.body});
  final Med med;
  final Profile profile;

  /// What's below its name; [isNow] is told what it's called.
  final Widget Function(Med med, void Function(Med med) isNow) body;

  @override
  State<MedScreen> createState() => _MedScreenState();
}

class _MedScreenState extends State<MedScreen> {
  late Med _med = widget.med;

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: widget.profile,
    title: _med.name,
    child: PageBody(children: [Heading(_med.name), widget.body(_med, (med) => setState(() => _med = med))]),
  );
}

/// What there is about one medication, below its name.
class MedPageBody extends StatefulWidget {
  const MedPageBody({
    super.key,
    required this.meds,
    required this.med,
    required this.isNow,
    required this.change,
    required this.take,
    required this.profile,
    required this.told,
    required this.changes,
    required this.reminders,
  });
  final Meds meds;

  final Med med;

  /// Told once it's called something else.
  final void Function(Med med) isNow;
  final ChangeMed change;
  final TakeMed take;
  final Profile profile;
  final ToldList told;
  final Changes changes;
  final Reminders reminders;

  @override
  State<MedPageBody> createState() => _MedPageBodyState();
}

class _MedPageBodyState extends State<MedPageBody> {
  MedPage? _page;
  Schedule? _schedule;
  Failure? _broken;
  final _rows = <MedRows, Part<MedRow>>{};
  int _asked = 0;

  int? _saving; // the line whose change is on its way
  ({int line, String said})? _refused; // why one wasn't made
  bool _isOnOwn = false, _isRemoving = false, _isRemoved = false; // the medication itself, by its Remove
  bool _mayBeRemoved = false; // it was sent, and not answered with a yes: the first reading that finds it gone says so
  String? _staysSaid; // why the medication itself is still there
  final _held = Held();
  String get _key => widget.med.key;
  final _notes = GlobalKey(), _stays = GlobalKey();
  final _openFolds = <String>{};

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_ask);
    widget.told.addListener(_heard);
    widget.reminders.addListener(_redraw);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_ask);
    widget.told.removeListener(_heard);
    widget.reminders.removeListener(_redraw);
    _held.dispose();
    super.dispose();
  }

  void _redraw() => setState(() {});

  /// Something was told, or closed.
  void _heard() {
    if (widget.told.news?.med.key == _key) showAt(_notes);
    _ask();
  }

  void _ask() {
    if (_isRemoved) return; // its page is closing
    unawaited(_load());
    setState(() {}); // for what was told
  }

  /// All of it anew, as long as it was. Only the last one asked for counts.
  Future<void> _load() async {
    final mine = ++_asked, before = _refused, stayed = _staysSaid;
    try {
      final (page, schedule) = await (widget.meds.page(_key), widget.meds.schedule(_key)).wait;
      final rows = {...page.rows};
      for (final kind in MedRows.values) {
        final was = _rows[kind]?.rows.length ?? 0;
        while (rows[kind]!.next != null && rows[kind]!.rows.length < was) {
          rows[kind] = rows[kind]!.and(await _next(kind, rows[kind]!));
        }
      }
      if (!mounted || mine != _asked) return;
      setState(() {
        _page = page;
        _schedule = schedule;
        _broken = null;
        _rows.addAll(rows);
        if (_refused == before) _refused = null; // what's shown is how it is now
        if (_staysSaid == stayed) _staysSaid = null;
      });
      if (page.name != widget.med.name) widget.isNow((key: _key, name: page.name));
      if (page.today?.day case final day?) widget.told.day = day;
    } catch (error) {
      if (!mounted || mine != _asked) return;
      final broken = Failure(error is ParallelWaitError ? _firstOf(error) : error);
      if (broken.isGone && _mayBeRemoved) return _removed(widget.med, widget.changes, widget.told);
      setState(() {
        _page = null;
        _broken = broken;
      });
    }
  }

  static Object _firstOf(ParallelWaitError<Object?, Object?> error) => switch (error.errors) {
    (final AsyncError one, _) || (_, final AsyncError one) => one.error,
    _ => error,
  };

  Future<Part<MedRow>> _next(MedRows kind, Part<MedRow> from) async =>
      (await widget.meds.page(_key, {kind.query: '${from.next}'})).rows[kind]!;

  Future<void> _showMore(MedRows kind) async {
    final from = _rows[kind]!;
    final more = await _next(kind, from);
    if (mounted && identical(_rows[kind], from)) setState(() => _rows[kind] = from.and(more));
  }

  /// One change of the line [id]; what's here shows it only once the engine has it. [isOff]: it gives no doses then.
  /// [resumes]: only then the engine can have more to say than what was done.
  Future<void> _change(
    int id,
    Future<Done> Function() what, {
    bool reminds = false,
    bool isOff = false,
    bool resumes = false,
  }) async {
    if (_saving != null || _isOnOwn || _held.holds('schedule')) return;
    setState(() {
      _saving = id;
      _refused = null;
    });
    ({int line, String said})? refused;
    try {
      final done = await what();
      widget.reminders.changed();
      widget.told.add(
        done.said,
        widget.med,
        day: done.day,
        did: Did.schedule,
        till: resumes ? Till.closed : Till.next,
        line: id,
        isOff: isOff,
      );
      if (reminds) _askToRemind();
    } catch (error) {
      final failure = Failure(error);
      if (!failure.refused) widget.reminders.changed(); // it may have been done
      if (!isHere(this)) return widget.told.failed(failure.said, widget.med);
      refused = (line: id, said: failure.said);
    }
    if (!mounted) return;
    await _load(); // refused or lost too: what's there now
    if (!mounted) return;
    _held.hold('schedule');
    setState(() {
      _saving = null;
      _refused = refused;
    });
  }

  /// What "Remind me" leads to where nobody is reminded: with the made-up records.
  VoidCallback? get _instead => RecordsAround.maybeOf(context)?.instead;

  /// "Remind me" is on: the phone may have to be asked for leave to.
  void _askToRemind() {
    if (isHere(this)) unawaited(askToRemind(context, widget.reminders));
  }

  Future<void> _remove(ScheduleLine line) async {
    final sure = await areTheySure(context, title: 'Remove this from the schedule?', about: line.said, yes: 'Remove');
    if (sure && mounted) await _change(line.id, () => widget.meds.remove(_key, line.id), isOff: true);
  }

  Future<void> _undo(MedRow row) async {
    final sure = await areTheySure(
      context,
      title: 'Take this dose out of the log?',
      about: row.said,
      yes: 'Take it out',
    );
    if (sure && mounted) await widget.told.undo(widget.meds, row.id!, widget.med);
  }

  Future<void> _changeOwn(OwnMed own, {bool stops = false}) =>
      widget.change(widget.profile, own, stops: stops, (med, notes, {required isOver}) {
        // What it made of a schedule can say "today", which another day isn't
        final day = notes.isEmpty ? null : widget.told.day, till = notes.isEmpty ? Till.next : Till.closed;
        widget.told.add([savedSaid, ...notes].join('\n'), med, day: day, did: Did.itself, till: till, isOff: isOver);
      });

  Future<void> _take(Taking taking) {
    final MedPageBody(:meds, :med, :told) = widget;
    return widget.take(
      widget.profile,
      med,
      taking,
      read: () => meds.page(med.key),
      send: (form, {required once}) => meds.taking(med.key, form, once: once),
      saved: (done, {required isOver}) {
        final now = (key: done.page, name: med.name);
        if (mounted && now.key != _key) widget.isNow(now);
        // What it made of a schedule stays, as it can say "today", which another day isn't
        final till = done.notes.isEmpty ? Till.next : Till.closed;
        told.add(
          [done.said, ...done.notes].join('\n'),
          now,
          day: done.day,
          did: Did.itself,
          till: till,
          isOff: isOver,
          isTaking: true,
        );
      },
    );
  }

  Future<void> _removeOwn(OwnMed shown) async {
    final med = widget.med, changes = widget.changes, told = widget.told;
    setState(() {
      _isOnOwn = true;
      _staysSaid = null;
    });
    try {
      // What goes with it can be more than when this page was read, and only the question says so
      final own = (await widget.meds.page(_key)).own;
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (own == null) return _ask();
      if (own.refused case final said?) return _saysItStays(said);
      final sure = await areTheySure(context, title: 'Remove ${med.name}?', about: own.asks!, yes: 'Remove');
      if (!sure || !mounted) return;
      setState(() => _isRemoving = true);
      await widget.meds.removeOwn(own.id);
      _removed(med, changes, told);
    } catch (error) {
      final failure = Failure(error);
      if (failure.isGone) return _removed(med, changes, told);
      if (!isHere(this)) {
        told.failed(failure.said, med);
        return failure.refused ? null : changes.told();
      }
      _mayBeRemoved = _isRemoving;
      await _load(); // refused or lost: what's there now
      if (_isRemoved) return;
      if (!failure.refused) changes.told();
      if (mounted) _saysItStays(failure.said); // (after what clears it)
    } finally {
      _isOnOwn = _isRemoving = false;
      if (mounted) setState(() {});
    }
  }

  /// At the top of the page, far from its Remove.
  void _saysItStays(String said) {
    setState(() => _staysSaid = said);
    showAt(_stays);
  }

  void _removed(Med med, Changes changes, ToldList told) {
    if (_isRemoved) return;
    _isRemoved = true;
    if (isHere(this)) OpenPages.close(Navigator.of(context), ModalRoute.of(context)!);
    told.removed(removedSaid, med);
    changes.told();
  }

  Future<void> _edit(ScheduleLine? line) async {
    final schedule = _schedule!;
    var reminds = false;
    await RecordPage.open(
      context,
      profile: widget.profile,
      title: line == null ? 'New schedule' : 'Change the schedule',
      body: (_) => ScheduleForm(
        meds: widget.meds,
        med: widget.med,
        schedule: schedule,
        line: line,
        directions: _page?.doseSaid,
        told: widget.told,
        reminders: widget.reminders,
        willRemind: () => reminds = true,
        instead: _instead,
      ),
    );
    if (!mounted) return;
    _ask();
    if (reminds) _askToRemind();
  }

  Future<void> _log() async {
    final page = _page!;
    await RecordPage.open(
      context,
      profile: widget.profile,
      title: 'Log a dose',
      body: (_) => DoseForm(meds: widget.meds, med: widget.med, page: page, told: widget.told, changes: widget.changes),
    );
    if (mounted) _ask();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      if (ToldNotes.any(widget.told, of: widget.med)) ToldNotes(widget.told, widget.meds, key: _notes, of: widget.med),
      ...switch ((_page, _schedule, _broken)) {
        (_, _, final broken?) => [Broken(broken, tryAgain: _ask)],
        (final page?, final schedule?, _) => _all(page, schedule),
        _ => const [GreyShape()],
      },
    ],
  );

  List<Widget> _all(MedPage page, Schedule schedule) => [
    if (_staysSaid case final said?) Semantics(key: _stays, liveRegion: true, child: Note(said)),
    if (page.doseSaid case final said?) Whole(said),
    if (page.unsureSaid case final said?) Warned(said, isSmall: false),
    if (page.sinceSaid != null || page.found != null) _When(page),
    if (_noteOf(page) case final note?) _Fact(noteSaid, [note]),
    for (final it in page.change)
      if (_isNote(it)) _Fact(it.label, [it.said, if (_saysSomething(it.listed)) _inRecords(it.listed)]),
    if (page.own case final own?) _way('Change', () => _changeOwn(own)),
    if (page.today != null) FilledButton(onPressed: _isOnOwn ? null : _log, child: const Text('Log a dose')),
    if (schedule.lines.isNotEmpty || schedule.fresh != null) ...[
      const Heading('Schedule', small: true),
      // "On" alone would say that they come
      if (schedule.lines.any((line) => line.reminds && line.can.contains('remind')))
        if (widget.reminders.blocked != null)
          BlockedNote(widget.reminders)
        else if (Theme.of(context).platform == TargetPlatform.iOS)
          Text(zoneSaid, style: Theme.of(context).textTheme.bodySmall),
      for (final line in schedule.lines) _lineCard(line),
      if (_refused case (:final line, :final said) when !schedule.lines.any((it) => it.id == line)) Said(said),
      if (schedule.fresh != null)
        OutlinedButton(
          onPressed: _isOnOwn ? null : () => _edit(null),
          child: RoomyWords(schedule.lines.isEmpty ? 'Add a schedule' : 'Add another schedule'),
        ),
    ],
    if (_endsOrGoesOn(page) case (:final said, :final then)?)
      OutlinedButton(
        onPressed: _isOnOwn || _saving != null ? null : () => unawaited(then()),
        child: Text(said, semanticsLabel: '$said: ${widget.med.name}', textAlign: TextAlign.center),
      ),
    if (page.supply case final supply?) ...[const Heading('Supply', small: true), _SupplyCard(supply)],
    ..._list(MedRows.log, 'Doses logged', page.weekSaid),
    ..._list(MedRows.changes, 'Dose changes'),
    ..._list(MedRows.fills, 'Pharmacy fills'),
    ..._list(MedRows.listings, 'In the records'),
    Fold(
      aboutSaid,
      key: const ValueKey(aboutSaid),
      open: _openFolds,
      padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 8),
      child: (context) => _about(page),
    ),
  ];

  /// That it isn't taken any more, or is again. One of their own has the day among its fields, and any other a form for that.
  ({String said, Future<void> Function() then})? _endsOrGoesOn(MedPage page) => switch ((page.own, page.taking)) {
    (final own?, _) =>
      own.fields['stop']!.isEmpty ? (said: iStoppedSaid, then: () => _changeOwn(own, stops: true)) : null,
    (_, final taking?) => (said: taking.can == 'stop' ? iStoppedSaid : takingAgainSaid, then: () => _take(taking)),
    _ => null,
  };

  Widget _about(MedPage page) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      _About(page),
      if (page.own case final own?) _way('Remove', () => _removeOwn(own)),
      if (_isRemoving) const Said('Removing…'),
    ],
  );

  /// What can be done with the medication itself, its words right under the others.
  Widget _way(String does, Future<void> Function() then) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      style: TextButton.styleFrom(padding: const EdgeInsets.only(right: 16), alignment: Alignment.centerLeft),
      onPressed: _isOnOwn || _saving != null ? null : () => unawaited(then()),
      child: Text(does, semanticsLabel: '$does this medication'),
    ),
  );

  Widget _lineCard(ScheduleLine line) {
    final saves = _saving == line.id, styles = Theme.of(context).textTheme;
    Widget button(String does, VoidCallback then) => TextButton(
      onPressed: _saving != null || _isOnOwn ? null : then,
      child: Text(does, semanticsLabel: '$does ${widget.med.name}: ${line.said}'),
    );
    return Group(
      key: ValueKey(line.id),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Look.edge, 6, Look.edge, 2),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Whole(line.said),
                  if (line.paused)
                    Warned(line.stateSaid)
                  else if (!line.can.contains('remind'))
                    Text(line.stateSaid, style: styles.bodySmall),
                ],
              ),
            ),
          ),
          if (line.can.contains('remind'))
            SwitchListTile(
              title: const Text('Remind me'),
              subtitle: ExcludeSemantics(child: Text(line.reminds ? 'On' : 'Off')), // a switch says that itself
              value: line.reminds,
              onChanged: _saving != null || _isOnOwn
                  ? null
                  : (on) => switch (_instead) {
                      final instead? when on => instead(),
                      _ => _change(line.id, () => widget.meds.remind(_key, line.id, on), reminds: on),
                    },
            ),
          if (saves || _refused?.line == line.id)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 6),
              child: Said(saves ? savingSaid : _refused!.said),
            ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _doesOf(line, button)),
        ],
      ),
    );
  }

  /// Remove away from the others, and never right under one: with large letters those go under each other, beside it, and with
  /// larger ones still it has a line of its own, as no word is torn.
  Widget _doesOf(ScheduleLine line, Widget Function(String does, VoidCallback then) button) {
    final others = Wrap(
      children: [
        if (line.can.contains('edit')) button('Change', () => _edit(line)),
        if (line.can.contains('pause'))
          button(
            line.paused ? 'Resume' : 'Pause',
            () => _change(
              line.id,
              () => widget.meds.pause(_key, line.id, !line.paused),
              isOff: !line.paused,
              resumes: line.paused,
            ),
          ),
      ],
    );
    if (!line.can.contains('remove')) return others;
    final remove = button('Remove', () => _remove(line));
    return MediaQuery.textScalerOf(context).scale(10) > 22
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Look.gap,
            children: [
              others,
              Align(alignment: Alignment.centerRight, child: remove),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: others),
              remove,
            ],
          );
  }

  /// One of the lists, if there's anything in it.
  List<Widget> _list(MedRows kind, String heading, [String? about]) {
    final list = _rows[kind]!;
    if (list.rows.isEmpty) return const [];
    return [
      Fold(
        heading,
        key: ValueKey(kind), // another list can come above it, which isn't open then
        under: about,
        open: _openFolds,
        padding: const EdgeInsets.only(bottom: 4),
        child: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...divided([
              for (final row in list.rows)
                _Row(row, undo: kind == MedRows.log && row.id != null ? () => _undo(row) : null),
            ]),
            if (list.next != null) _ShowMore('Show more: $heading', () => _showMore(kind), key: ValueKey(list.next)),
          ],
        ),
      ),
    ];
  }
}

class _About extends StatelessWidget {
  const _About(this.page);
  final MedPage page;

  /// Whether it's the strength or the dose of one of the person's own, which its name or its first line has already.
  /// (50 mcg isn't said by 250 mcg.)
  bool _isAbove(String said) =>
      [page.own?.fields['strength'], page.own?.fields['dose']].nonNulls.map(asWritten).contains(said) &&
      RegExp('(?<![\\d.,])${RegExp.escape(said)}(?!\\w)').hasMatch('${page.doseSaid}\n${page.name}');

  @override
  Widget build(BuildContext context) {
    final note = _noteAmong(page);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(page.kindSaid, style: Theme.of(context).textTheme.bodySmall),
        for (final fact in page.facts)
          if (!_isAbove(fact.said) && fact != note) _Fact(fact.label, [fact.said]),
        for (final it in page.change)
          if (!_isNote(it)) _Fact(it.label, [it.said, _inRecords(it.listed)]),
        if (page.again.isNotEmpty) _Fact('Started again', page.again),
      ],
    );
  }
}

/// The engine's name for the note too (FIELDS in its phone_meds.py).
const noteSaid = 'Note';

/// Whether it's the person's note on a medication the records brought. The answer says only by its label what a change is of.
bool _isNote(MedChange it) => it.label == noteSaid;

/// The engine says "None" where the records have nothing there.
bool _saysSomething(String listed) => listed.isNotEmpty && listed != 'None';

String _inRecords(String listed) => 'In the records: $listed';

/// Without what a text field lets through and the engine's words don't have.
String _plain(String text) => asWritten(text).trim().replaceAll(RegExp(r'\s+'), ' ');

/// The person's own note among the facts: the last that says what they typed there, as why it stopped can be the same words.
({String label, String said})? _noteAmong(MedPage page) {
  final typed = _plain(page.own?.fields['note'] ?? '');
  return typed.isEmpty ? null : page.facts.where((fact) => _plain(fact.said) == typed).lastOrNull;
}

/// What the person noted of it themselves. Should the engine not say it, it's as they typed it.
String? _noteOf(MedPage page) {
  final typed = asWritten(page.own?.fields['note'] ?? '').trim();
  return typed.isEmpty ? null : _noteAmong(page)?.said ?? typed;
}

/// Since when it's taken or until when, and what the records have of it: whatever the engine says there, as it can be that it
/// stops soon, is over or still to start.
class _When extends StatelessWidget {
  const _When(this.page);
  final MedPage page;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      for (final said in [?page.sinceSaid, ?page.found]) Whole(said, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.said);
  final String label;
  final List<String> said;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        for (final it in said) Whole(it),
      ],
    ),
  );
}

class _SupplyCard extends StatelessWidget {
  const _SupplyCard(this.supply);
  final Supply supply;

  @override
  Widget build(BuildContext context) => Group(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        if (supply.lowSaid case final said?) Warned(said),
        for (final it in supply.lines) Whole(it),
        for (final it in supply.counts) Whole(it, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.row, {this.undo});
  final MedRow row;
  final VoidCallback? undo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 10, 8, 10),
    child: Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Whole(row.said),
                for (final it in row.more) Whole(it, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
        if (undo != null)
          TextButton(
            onPressed: undo,
            child: Text('Undo', semanticsLabel: 'Undo: ${row.said}'),
          ),
      ],
    ),
  );
}

/// At the end of a list that goes on. Not by itself as one scrolls: what's below the list could then never be reached.
class _ShowMore extends StatefulWidget {
  const _ShowMore(this.label, this.ask, {super.key});
  final String label;

  /// Throws what the engine's answer does. This goes once it's done.
  final Future<void> Function() ask;

  @override
  State<_ShowMore> createState() => _ShowMoreState();
}

class _ShowMoreState extends State<_ShowMore> {
  bool _asks = false;
  String? _broken;

  Future<void> _ask() async {
    setState(() {
      _asks = true;
      _broken = null;
    });
    String? broken;
    try {
      await widget.ask();
    } catch (error) {
      broken = Failure(error).said;
    }
    if (!mounted) return;
    setState(() {
      _asks = false;
      _broken = broken;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_broken case final said?) Padding(padding: const EdgeInsets.all(12), child: Said(said)),
        TextButton(
          onPressed: _asks ? null : _ask,
          child: Text('Show more', semanticsLabel: widget.label),
        ),
      ],
    ),
  );
}
