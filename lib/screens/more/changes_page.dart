import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../doses.dart' show Held;
import '../../lock/lock.dart';
import '../../look.dart';
import '../../more.dart';
import '../../opening.dart' show Profile;
import '../frame.dart';
import '../labs/parts.dart';
import '../page.dart';
import '../timeline/card.dart';

/// What the person changed in the records, newest first, each with its Undo.
class ChangesPage extends StatefulWidget {
  const ChangesPage({super.key, required this.profile, required this.more, required this.lock, required this.changes});
  final Profile profile;
  final More more;
  final Lock lock;
  final Changes changes;

  @override
  State<ChangesPage> createState() => _ChangesPageState();
}

class _ChangesPageState extends State<ChangesPage> {
  late final _list = ShownChanges(widget.lock, widget.more);
  final _held = Held(); // for a moment after the rows moved, no tap is for the one under it
  String? _undoing; // the row
  ({String id, Failure broken})? _wrong;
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

  Future<void> _undo(ChangeRow row) async {
    if (_asks || _undoing != null || _held.holds(_list)) return;
    _asks = true;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Undo this?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [Text(row.said), Text(row.again)],
        ),
        actions: [
          Late(
            child: TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Undo')),
          ),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
        ],
      ),
    );
    _asks = false;
    if (sure != true || !mounted) return;
    setState(() {
      _undoing = row.id;
      _wrong = null;
    });
    final changes = widget.changes;
    Failure? broken;
    try {
      await widget.more.undo(row);
    } catch (error) {
      broken = Failure(error);
    }
    // Gone, or nobody knows, or it was already: all that shows records asks again, this list too
    if (broken == null || !broken.refused || broken.isGone) changes.told();
    if (!mounted) return;
    setState(() {
      _undoing = null;
      _wrong = broken == null ? null : (id: row.id, broken: broken);
    });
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
            parts: [
              _one(const Heading(MoreRow.changes)),
              if (now?.unread case final said?) _one(Note(said)),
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
                _ => [_one(const Waiting())],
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
                Text(row.said),
                if (row.under case final under?) Text(under, style: small),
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
