import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../lock/lock.dart';
import '../../opening.dart' show Profile;
import '../frame.dart';
import '../page.dart';
import '../records_around.dart';
import '../whole.dart';
import 'shown_list.dart';
import 'timeline_list.dart';

/// What one import brought, as the Timeline has it: only those records and documents.
class AddedRecordsPage extends StatefulWidget {
  const AddedRecordsPage({
    super.key,
    required this.profile,
    required this.import,
    required this.around,
    required this.lock,
    required this.changes,
  });
  final Profile profile;

  /// Its number.
  final int import;
  final RecordsAroundState around;
  final Lock lock;
  final Changes changes;

  @override
  State<AddedRecordsPage> createState() => _AddedRecordsPageState();
}

class _AddedRecordsPageState extends State<AddedRecordsPage> {
  late final _list = ShownList(widget.lock, widget.around.records, added: widget.import);

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _list.dispose();
    super.dispose();
  }

  void _again() => unawaited(_list.again());

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: widget.profile,
    title: "What's new",
    child: ListenableBuilder(
      listenable: _list,
      builder: (context, _) {
        final its = _list.added;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KindChips(_list, (kind) => unawaited(_list.look(kind: kind))),
            Expanded(
              child: TimelineList(
                _list,
                // (it goes with the list: with large letters it would leave no room for one)
                top: [
                  const Heading("What's new"),
                  if (its != null) ...[
                    Whole(its.title, style: Theme.of(context).textTheme.titleMedium),
                    if (its.said case final said?) Whole(said),
                    if (its.day case final day?)
                      Text('Added ${day.said(context)}', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
                open: (row) => widget.around.open(context, id: row.id, title: row.title),
                end: _list.kind == null ? const Text(whereReadingsAre) : null,
                none: [Text(_list.kind == null ? 'Nothing of it is in the Timeline.' : 'Nothing of this kind')],
              ),
            ),
          ],
        );
      },
    ),
  );
}
