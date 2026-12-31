import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../corrections.dart';
import '../../doses.dart' show Held;
import '../../intake.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../meds.dart' show Meds;
import '../../more.dart';
import '../../opening.dart' show Profile;
import '../../told.dart';
import '../frame.dart';
import '../labs/parts.dart';
import '../meds/form.dart' show isHere;
import '../page.dart';
import '../question.dart';
import '../shape.dart';
import '../timeline/card.dart';
import '../whole.dart';

/// What the person changed in the records, newest first, each with its Undo.
class ChangesPage extends StatefulWidget {
  const ChangesPage({
    super.key,
    required this.profile,
    required this.more,
    required this.corrections,
    required this.lock,
    required this.changes,
    required this.told,
    required this.meds,
    required this.intake,
  });
  final Profile profile;
  final More more;

  /// Says what came of an undo once this page is left.
  final Corrections corrections;
  final Lock lock;
  final Changes changes;

  /// What Medications says of this person's.
  final ToldList told;
  final Meds meds;

  /// It has what the tabs say of this person's.
  final Intake intake;

  @override
  State<ChangesPage> createState() => _ChangesPageState();
}

class _ChangesPageState extends State<ChangesPage> {
  late final _list = ShownChanges(widget.lock, widget.more);
  final _scroll = ScrollController();
  final _held = Held(); // for a moment after the rows moved, no tap is for the one under it
  String? _undoing; // the row
  ({String id, Failure broken})? _wrong;
  List<String> _notes = const []; // what the last undo made of a schedule
  bool _asks = false;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _held.dispose();
    _scroll.dispose();
    _list.dispose();
    super.dispose();
  }

  void _again() {
    final before = _ids;
    unawaited(
      _list.again().then((_) {
        if (mounted && before.isNotEmpty && '$before' != '$_ids') _held.hold(_list);
      }),
    );
  }

  List<String> get _ids => [for (final row in _list.now?.rows ?? const <ChangeRow>[]) row.id];

  /// The medication, of those [said] to be marked, whose mark [row] undoes. The row doesn't name it, but its page has the version
  /// that's undone. Where none has, it may be any whose page doesn't tell: what's undone is never said to stand.
  static Future<Set<String>> _marked(ChangeRow row, Set<String> said, Meds meds) async {
    final maybe = <String>{};
    for (final key in row.isTaking ? said : const <String>{}) {
      try {
        final taking = (await meds.page(key)).taking;
        if (row.isOf(taking?.was)) return {key};
        if (taking == null) maybe.add(key);
      } catch (_) {
        maybe.add(key);
      }
    }
    return maybe;
  }

  Future<void> _undo(ChangeRow row) async {
    if (_asks || _undoing != null || _held.holds(_list)) return;
    _asks = true;
    final sure = await Question.ask(
      context,
      title: 'Undo this?',
      about: [row.said, row.again],
      does: 'Undo',
      isLate: true,
    );
    _asks = false;
    if (!sure || !mounted) return;
    setState(() {
      _undoing = row.id;
      _wrong = null;
      _notes = const [];
    });
    final ChangesPage(:profile, :more, :changes, :corrections, :told, :meds, :intake) = widget;
    // Before the undo, which makes it another version
    final marked = await _marked(row, {...told.takings, ...intake.takingsOf(profile)}, meds);
    Failure? broken;
    var notes = const <String>[];
    try {
      notes = await more.undo(row);
    } catch (error) {
      broken = Failure(error);
    }
    if (marked.isNotEmpty && (broken == null || !broken.notDone || broken.isGone)) {
      told.takingUndone(marked);
      intake.takingUndone(profile, marked);
    }
    // Gone, or nobody knows, or it was already: all that shows records asks again, this list too
    if (broken == null || !broken.refused || broken.isGone) changes.told();
    if (!isHere(this)) {
      return broken == null
          ? corrections.tell(Sent.done(notes: notes), undoes: true)
          : corrections.notDone(broken, undoes: true);
    }
    setState(() {
      _undoing = null;
      _notes = notes;
      _wrong = broken == null ? null : (id: row.id, broken: broken);
    });
    // The top has what it made of a schedule, and why it wasn't done where its row goes
    if (_scroll.hasClients && (notes.isNotEmpty || (broken?.isGone ?? false))) {
      _held.hold(_list); // other rows come under the finger
      _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: widget.profile,
    title: MoreRow.changes,
    child: ListenableBuilder(
      listenable: _list,
      builder: (context, _) {
        final now = _list.now, wrong = _wrong;
        final rows = now?.rows ?? const <ChangeRow>[];
        return AsksAsScrolled(
          _list,
          child: LongPage(
            controller: _scroll,
            parts: [
              _one(const Heading(MoreRow.changes)),
              if (now?.unread case final said?) _one(Note(said)),
              for (final said in _notes) _one(Semantics(liveRegion: true, child: Note(said))),
              // (where its row is gone, or it was never here)
              if (wrong != null && !rows.any((row) => row.id == wrong.id))
                _one(wrong.broken.damaged ? Damaged(wrong.broken.said) : Wrong(wrong.broken.said)),
              ...switch ((now, _list.broken)) {
                (final now?, _) => [
                  if (now.said case final said?) _one(Said(said)),
                  if (rows.isNotEmpty)
                    LongGroup(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      count: rows.length,
                      row: (context, index) =>
                          Lined(key: ValueKey(rows[index].id), isFirst: index == 0, child: _row(context, rows[index])),
                    ),
                  if (now.next != null) _one(RestOf(_list)),
                ],
                (_, final broken?) => [_one(Broken(broken, tryAgain: _again))],
                _ => [_one(Comes(_list, lines: 5))],
              },
            ],
          ),
        );
      },
    ),
  );

  static Widget _one(Widget it) => SliverToBoxAdapter(child: it);

  Widget _row(BuildContext context, ChangeRow row) {
    final small = Theme.of(context).textTheme.bodySmall, wrong = _wrong;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Look.edge, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Whole(row.said),
                if (row.under case final under?) Whole(under, style: small),
                Text('Changed ${row.day.said(context)}', style: small),
              ],
            ),
          ),
          if (row.canUndo)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _undoing != null ? null : () => unawaited(_undo(row)),
                // The row it belongs to, for whoever hears only the button
                child: Text(
                  _undoing == row.id ? 'Undoing…' : 'Undo',
                  semanticsLabel: _undoing == row.id ? 'Undoing' : 'Undo: ${row.said}',
                ),
              ),
            ),
          if (wrong != null && wrong.id == row.id)
            wrong.broken.damaged ? Damaged(wrong.broken.said) : Wrong(wrong.broken.said),
        ],
      ),
    );
  }
}
