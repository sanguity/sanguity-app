import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../corrections.dart';
import '../look.dart';

/// Where notes about records can be drawn: the tabs, and each page over them that isn't closing. The one on top is
/// it, so that each note shows once.
class NotePlaces extends ChangeNotifier {
  final _all = <Object>[]; // the lowest first
  bool _disposed = false;

  bool isOnTop(Object place) => identical(_all.lastOrNull, place);

  void _came(Object place) {
    _all.add(place);
    _tellSoon();
  }

  void _went(Object place) {
    _all.remove(place);
    _tellSoon();
  }

  /// Not while the screen is being made.
  void _tellSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_disposed) notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// What one person's tabs and the pages over them share. RecordsAround is it.
abstract interface class RecordsHere {
  Corrections get corrections;
  NotePlaces get places;
}

/// Hands it to what's below: the tabs, and by RecordPage.push each page over them, which isn't below them.
class RecordsScope extends InheritedWidget {
  const RecordsScope(this.here, {super.key, required super.child});
  final RecordsHere here;

  static RecordsHere? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RecordsScope>()?.here; // it's the same as long as the page is there

  @override
  bool updateShouldNotify(RecordsScope old) => false;
}

/// [child], and at its foot what was hidden, each with its Undo, until the person leaves the tab.
class RecordNotes extends StatefulWidget {
  const RecordNotes({super.key, this.isPlace = true, required this.child});

  /// Whether the notes can be drawn here just now.
  final bool isPlace;
  final Widget child;

  @override
  State<RecordNotes> createState() => _RecordNotesState();
}

class _RecordNotesState extends State<RecordNotes> {
  late final _here = RecordsScope.maybeOf(context);

  @override
  void initState() {
    super.initState();
    if (widget.isPlace) _here?.places._came(this);
  }

  @override
  void didUpdateWidget(RecordNotes old) {
    super.didUpdateWidget(old);
    if (widget.isPlace == old.isPlace) return;
    widget.isPlace ? _here?.places._came(this) : _here?.places._went(this);
  }

  @override
  void dispose() {
    _here?.places._went(this);
    _scroll.dispose();
    super.dispose();
  }

  /// What [RecordNotes.child] is laid out for at least: a field with large letters, and some of what's below it. Where a
  /// keyboard or a phone on its side leaves less, it scrolls.
  static const _childKeeps = 140.0;

  /// About what a note's row takes, with its button.
  static const _row = 52.0;

  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  Widget build(BuildContext context) {
    final here = _here;
    if (here == null) return widget.child;
    return LayoutBuilder(
      builder: (context, space) {
        final all = space.maxHeight, line = Look.lineOf(context);
        // More of it for large letters, so that a schedule that stopped is said whole
        final share = MediaQuery.textScalerOf(context).scale(1) > 1.3 ? .5 : .35;
        final below = math.min(math.max(all * share, _row + line), all - _childKeeps) - _row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, left) => SingleChildScrollView(
                  controller: _scroll,
                  child: SizedBox(height: math.max(left.maxHeight, _childKeeps), child: widget.child),
                ),
              ),
            ),
            ListenableBuilder(
              listenable: Listenable.merge([here.corrections, here.places]),
              builder: (context, _) => here.corrections.notes.isEmpty || !here.places.isOnTop(this)
                  ? const SizedBox.shrink()
                  : ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: all),
                      child: _Notes(
                        here.corrections,
                        below: below < line ? 0 : below, // a part of a line says nothing
                        isDrawn: all >= _row,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes(this.corrections, {required this.below, required this.isDrawn});
  final Corrections corrections;

  /// The height for all but the last note's row, which always stands.
  final double below;

  /// Whether there's room for that row.
  final bool isDrawn;

  @override
  Widget build(BuildContext context) {
    if (isDrawn) corrections.drawn();
    final look = Look.of(context);
    final [last, ...before] = corrections.notes.reversed.toList();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.raised,
        border: Border(top: BorderSide(color: look.ring)),
      ),
      // (It only scrolls where not even the row has room)
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Row(corrections, last),
            if (below > 0)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: below),
                child: SingleChildScrollView(
                  key: ObjectKey(last), // another one starts at its top
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _More(last),
                      for (final note in before) ...[_Row(corrections, note), _More(note)],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What happened, in a word, and what to do about it.
class _Row extends StatelessWidget {
  const _Row(this.corrections, this.note);
  final Corrections corrections;
  final ListNote note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: Look.edge, end: 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            // With what's below it, of which there may be no room for all
            label: note.said,
            excludeSemantics: true,
            child: Text(note.word, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        note.undo == null
            ? TextButton(onPressed: corrections.takes ? () => corrections.close(note) : null, child: const Text('OK'))
            : TextButton(
                onPressed: corrections.takes ? () => unawaited(corrections.unhide(note)) : null,
                child: const Text('Undo'),
              ),
      ],
    ),
  );
}

class _More extends StatelessWidget {
  const _More(this.note);
  final ListNote note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 10),
    // (Its row says it to a screen reader)
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [if (note.wrong case final wrong?) Text(wrong), Text(note.more)],
      ),
    ),
  );
}
