import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../changes.dart';
import '../corrections.dart';
import '../engine/engine.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../opening.dart' show Profile;
import '../records.dart';
import 'frame.dart';
import 'page.dart';
import 'timeline/record_page.dart';

/// Around one person's tabs: any of them opens a record by [of], and what was put right in one is said here, whichever tab
/// it was opened from. With one [Corrections] for all of them, one thing at a time is put right, and sent once.
class RecordsAround extends StatefulWidget {
  const RecordsAround({
    super.key,
    required this.engine,
    required this.profile,
    required this.place,
    required this.lock,
    required this.changes,
    required this.child,
  });
  final Engine engine;
  final Profile profile;
  final Place place;
  final Lock lock;
  final Changes changes;

  /// The tabs.
  final Widget child;

  static RecordsAroundState of(BuildContext context) => context.findAncestorStateOfType<RecordsAroundState>()!;

  @override
  State<RecordsAround> createState() => RecordsAroundState();
}

class RecordsAroundState extends State<RecordsAround> {
  late final Records records;
  late final Corrections _corrections;
  late FrameTab _tab = widget.place.tab;

  @override
  void initState() {
    super.initState();
    records = Records(widget.engine, widget.profile.id);
    _corrections = Corrections(records, widget.changes.told);
    widget.place.addListener(_moved);
  }

  @override
  void dispose() {
    widget.place.removeListener(_moved);
    _corrections.dispose();
    super.dispose();
  }

  void _moved() {
    if (widget.place.tab == _tab) return;
    _tab = widget.place.tab;
    _corrections.left();
  }

  /// Opens the page of a record. Its [title] shows until the record is there.
  void open(BuildContext context, {required int id, required String title}) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      page: (profile) => OneRecordPage(
        profile: profile,
        id: id,
        title: title,
        records: records,
        corrections: _corrections,
        lock: widget.lock,
        changes: widget.changes,
      ),
    ),
  );

  /// What the tabs keep of the height, however little a keyboard leaves: a field with large letters, and some of what's
  /// below it.
  static const _tabsKeep = 140.0;

  /// Less than its button isn't a note.
  static const _least = 56.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final most = math.min(space.maxHeight * .35, space.maxHeight - _tabsKeep);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: widget.child),
          if (most >= _least) _Notes(_corrections, most: most),
        ],
      );
    },
  );
}

/// What was hidden, each with its Undo, over the tabs' foot until the person leaves the tab.
class _Notes extends StatelessWidget {
  const _Notes(this.corrections, {required this.most});
  final Corrections corrections;

  /// Its height at most.
  final double most;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: corrections,
    builder: (context, _) {
      if (corrections.notes.isEmpty) return const SizedBox.shrink();
      final look = Look.of(context);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: look.raised,
          border: Border(top: BorderSide(color: look.ring)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: most),
          child: SingleChildScrollView(
            reverse: true, // the last one first
            padding: const EdgeInsets.fromLTRB(Look.edge, 10, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final note in corrections.notes) ...[
                  Said(note.said),
                  if (note.wrong case final wrong?) Said(wrong),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: note.undo == null
                        ? TextButton(onPressed: () => corrections.close(note), child: const Text('OK'))
                        : TextButton(
                            onPressed: corrections.takes ? () => unawaited(corrections.unhide(note)) : null,
                            child: const Text('Undo'),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
