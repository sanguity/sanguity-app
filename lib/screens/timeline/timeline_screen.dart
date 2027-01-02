import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../changes.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../records.dart';
import '../adding/add_sheet.dart' show AddRecords;
import '../frame.dart';
import '../page.dart';
import '../records_around.dart';
import '../search_field.dart';
import 'shown_list.dart';
import 'timeline_list.dart';

/// At the top of the Timeline: a field to search in.
class SearchButton extends StatelessWidget {
  const SearchButton(this.place, {super.key});
  final Place place;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: place.search,
    tooltip: 'Search',
    icon: const LucideIcon(Lucide.search),
    style: IconButton.styleFrom(minimumSize: const Size.square(48)),
  );
}

/// The Timeline: everything by month, newest first, or one kind of it, and the search over it.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key, required this.place, required this.lock, required this.changes});
  final Place place;
  final Lock lock;
  final Changes changes;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  late final RecordsAroundState _around;
  late final ShownList _all, _found;

  final _words = TextEditingController(), _field = FocusNode();
  late bool _searches = widget.place.searches;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    _around = RecordsAround.of(context);
    _all = ShownList(widget.lock, _around.records);
    _found = ShownList(widget.lock, _around.records);
    widget.changes.addListener(_again);
    widget.place.addListener(_moved);
    widget.lock.addListener(_locks);
    unawaited(_all.look(kind: widget.place.takeList()?.kind));
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    widget.place.removeListener(_moved);
    widget.lock.removeListener(_locks);
    _soon?.cancel();
    _all.dispose();
    _found.dispose();
    _words.dispose();
    _field.dispose();
    super.dispose();
  }

  void _again() {
    unawaited(_all.again());
    if (_found.words.isNotEmpty) unawaited(_found.again());
  }

  /// What was searched for isn't there for whoever unlocks it next.
  void _locks() {
    if (widget.lock.state == LockState.locked && _searches) widget.place.endSearch();
  }

  void _moved() {
    final searches = widget.place.searches;
    if (widget.place.takeList() case (:final kind)? when kind != _all.kind) unawaited(_all.look(kind: kind));
    if (searches && widget.place.spot == RecordsPage.timeline) _field.requestFocus();
    if (searches == _searches) return;
    setState(() => _searches = searches);
    if (!searches) {
      _words.clear();
      _typed('');
    }
  }

  void _typed(String text) {
    final words = text.trim();
    if (words == _found.words && _soon == null) return;
    _soon?.cancel();
    _soon = null;
    // What was found for other words isn't shown under these
    if (_found.words.isNotEmpty) unawaited(_found.look(asks: false));
    setState(() {
      if (words.isEmpty) return;
      _soon = Timer(searchPause, () {
        _soon = null;
        unawaited(_found.look(words: words));
      });
    });
  }

  void _open(RecordRow row) => _around.open(context, id: row.id, title: row.title);

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: _searches ? 1 : 0,
    sizing: StackFit.expand,
    children: [
      Named(RecordsPage.timeline.said, child: _browse()),
      if (_searches) Named(Place.searchSaid, child: _search()),
    ],
  );

  Widget _browse() => ListenableBuilder(
    listenable: _all,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KindChips(_all, (kind) => unawaited(_all.look(kind: kind))),
        Expanded(
          child: TimelineList(
            _all,
            open: _open,
            none: _all.kind == null
                ? const [
                    Heading('No records yet'),
                    Text('Visits, lab results, letters and other records you add show here, by month.'),
                    AddRecords(),
                  ]
                : [const Heading('Nothing of this kind'), _back()],
            saysLater: _all.kind == null,
            end: _all.kind == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(whereReadingsAre),
                      TextButton(
                        onPressed: () => widget.place.open(RecordsPage.labs),
                        child: const Text('Open Labs'),
                      ),
                    ],
                  )
                : null,
          ),
        ),
      ],
    ),
  );

  Widget _search() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 4),
        child: SearchField(
          words: _words,
          focus: _field,
          opensKeyboard: true,
          typed: _typed,
          end: widget.place.endSearch,
        ),
      ),
      Expanded(
        child: ListenableBuilder(
          listenable: _found,
          builder: (context, _) => _found.words.isEmpty && _soon == null
              ? const PageBody(
                  children: [
                    Text(
                      'Search titles, people, places and lab tests. From three letters on, also the words in documents.',
                    ),
                  ],
                )
              : TimelineList(
                  _found,
                  isSearch: true,
                  open: _open,
                  openTest: (test) => _around.openLab(context, labKey: test.key, name: test.name),
                  none: [
                    Semantics(liveRegion: true, child: const Heading('Nothing found')),
                    if (_found.now?.none case final said?) Text(said), // the engine knows where it looked
                    _back(),
                  ],
                ),
        ),
      ),
    ],
  );

  Widget _back() => OutlinedButton(onPressed: widget.place.openTimeline, child: const Text('Show all'));
}
