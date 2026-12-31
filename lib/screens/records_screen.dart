import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../changes.dart';
import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../more.dart';
import '../records.dart';
import '../shown.dart';
import 'adding/add_sheet.dart' show AddRecords;
import 'adding/adding_around.dart' show IconBox;
import 'frame.dart';
import 'more/also.dart';
import 'page.dart';
import 'records_around.dart';
import 'shape.dart';
import 'timeline/shown_list.dart';
import 'timeline/timeline_list.dart' show TimelineRow;

/// All that's in a person's records: the search, the ways to each part of them, and the latest.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key, required this.place, required this.more, required this.lock, required this.changes});
  final Place place;
  final More more;
  final Lock lock;
  final Changes changes;

  /// How many of the latest stand here.
  static const latest = 6;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  late final _around = RecordsAround.of(context);
  late final _also = Shown<AlsoSaved>(widget.lock, widget.more.also);
  late final _latest = ShownList(widget.lock, _around.records);

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_changed);
    widget.place.addListener(_moved);
    _again();
  }

  @override
  void dispose() {
    widget.place.removeListener(_moved);
    widget.changes.removeListener(_changed);
    _also.dispose();
    _latest.dispose();
    super.dispose();
  }

  bool get _isHere => widget.place.spot == FrameTab.records;
  bool _isOld = false;

  /// While something else shows, it's only asked for once this does.
  void _changed() => _isHere ? _again() : _isOld = true;

  void _moved() {
    if (_isHere && _isOld) _again();
  }

  void _again() {
    _isOld = false;
    unawaited(_also.again());
    unawaited(_latest.again());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_also, _latest]),
    builder: (context, _) {
      final broken = _also.broken, isDamaged = broken?.damaged ?? false;
      return TabBody(
        FrameTab.records.said,
        children: [
          if (isDamaged) Damaged(broken!.said),
          _Search(widget.place.search),
          _Tiles([
            _Tile(
              Lucide.testTubeDiagonal,
              RecordsPage.labs.said,
              () => widget.place.open(RecordsPage.labs),
              under: _around.outside,
            ),
            _Tile(Lucide.pill, RecordsPage.meds.said, () => widget.place.open(RecordsPage.meds)),
            _Tile(Lucide.stethoscope, 'Visits', () => widget.place.openTimeline(kind: Kind.visit)),
            _Tile(Lucide.files, RecordsPage.documents.said, () => widget.place.open(RecordsPage.documents)),
          ]),
          if (_also.now case final now?) ...alsoOnRecords(context, now, () => widget.place.open(RecordsPage.alsoSaved)),
          // (what's damaged is said once; and with both of them missing there's one way to try again)
          if (!isDamaged) ..._list(),
          if (broken != null && !isDamaged && _latest.broken == null) Broken(broken, tryAgain: _again),
        ],
      );
    },
  );

  List<Widget> _list() {
    final now = _latest.now;
    if (_latest.broken case final broken?) return [Broken(broken, tryAgain: _again)];
    if (now == null) return const [GreyShape(lines: 4)];
    final rows = [for (final month in now.months) ...month.rows].take(RecordsScreen.latest);
    final all = OutlinedButton(onPressed: widget.place.openTimeline, child: const Text('See all'));
    if (rows.isEmpty) return now.hasLater ? [all] : const [Heading('No records yet', small: true), AddRecords()];
    return [
      const Heading('Latest', small: true),
      Group(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
              TimelineRow(
                row,
                now.labelOf,
                (row) => _around.open(context, id: row.id, title: row.title),
                hasYear: true, // no month stands over them
              ),
            ],
          ],
        ),
      ),
      all,
    ];
  }
}

/// It looks like a field, and leads to the one that searches.
class _Search extends StatelessWidget {
  const _Search(this.open);
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Semantics(
      button: true,
      child: Material(
        color: look.surface,
        shape: RoundedRectangleBorder(
          borderRadius: Look.corner,
          side: BorderSide(color: look.field),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 16),
            child: Row(
              spacing: 12,
              children: [
                LucideIcon(Lucide.search, color: look.muted),
                Expanded(
                  child: Text(
                    'Search records',
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: look.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Two beside each other, or with large text one.
class _Tiles extends StatelessWidget {
  const _Tiles(this.all);
  final List<Widget> all;

  @override
  Widget build(BuildContext context) {
    final beside = MediaQuery.textScalerOf(context).scale(10) > 13 ? 1 : 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        for (var at = 0; at < all.length; at += beside)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [for (final tile in all.skip(at).take(beside)) Expanded(child: tile)],
            ),
          ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.icon, this.said, this.open, {this.under});
  final Lucide icon;
  final String said;
  final VoidCallback open;

  /// A sentence of the engine's that's known already.
  final ValueListenable<String?>? under;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Group(
      padding: EdgeInsets.zero,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.all(Look.edge),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 14,
                children: [
                  IconBox(LucideIcon(icon)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(said, style: styles.titleMedium),
                      if (under case final under?)
                        ValueListenableBuilder(
                          valueListenable: under,
                          builder: (context, said, _) =>
                              said == null ? const SizedBox.shrink() : Text(said, style: styles.bodySmall),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
