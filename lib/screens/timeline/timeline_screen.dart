import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../records.dart';
import '../frame.dart';
import '../page.dart';
import '../records_around.dart';
import 'card.dart';
import 'shown_list.dart';

/// How long nothing is typed before it's searched for.
const _pause = Duration(milliseconds: 300);

/// At the top of every tab: opens the Timeline with a field to search in.
class SearchButton extends StatelessWidget {
  const SearchButton(this.place, {super.key});
  final Place place;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: place,
    builder: (context, _) => place.searches && place.tab == FrameTab.timeline
        ? const SizedBox.shrink()
        : IconButton(
            onPressed: place.search,
            tooltip: 'Search',
            icon: const LucideIcon(Lucide.search),
            style: IconButton.styleFrom(
              minimumSize: const Size.square(48),
              shape: const RoundedRectangleBorder(borderRadius: Look.corner),
              side: BorderSide(color: Look.of(context).field),
            ),
          ),
  );
}

/// The Timeline tab: everything by month, newest first, and the search over it.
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
    unawaited(_all.again());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    widget.place.removeListener(_moved);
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

  void _moved() {
    final searches = widget.place.searches;
    if (searches && widget.place.tab == FrameTab.timeline) _field.requestFocus();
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
    if (_found.words.isNotEmpty) unawaited(_found.look(ask: false));
    setState(() {
      if (words.isEmpty) return;
      _soon = Timer(_pause, () {
        _soon = null;
        unawaited(_found.look(words: words));
      });
    });
  }

  void _open(RecordRow row) => _around.open(context, id: row.id, title: row.title);

  void _everything() {
    widget.place.endSearch();
    if (_all.kind != null) unawaited(_all.look());
  }

  @override
  Widget build(BuildContext context) => Named(
    FrameTab.timeline.said,
    child: IndexedStack(
      index: _searches ? 1 : 0,
      sizing: StackFit.expand,
      children: [_browse(), if (_searches) _search()],
    ),
  );

  Widget _browse() => ListenableBuilder(
    listenable: _all,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Chips(_all, (kind) => unawaited(_all.look(kind: kind))),
        Expanded(
          child: _List(
            _all,
            open: _open,
            none: _all.kind == null
                ? const [
                    Heading('No records yet'),
                    Text('Visits, lab results, letters and other records you add show here, by month.'),
                  ]
                : [const Heading('Nothing of this kind'), _back()],
            saysLater: _all.kind == null,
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
        child: TextField(
          controller: _words,
          focusNode: _field,
          autofocus: true,
          onChanged: _typed,
          textInputAction: TextInputAction.search,
          maxLength: 200, // the engine takes no more
          // What a person looks for among their records stays here: the keyboard learns nothing from it
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          autofillHints: null,
          decoration: InputDecoration(
            labelText: 'Search',
            counterText: '',
            suffixIcon: IconButton(
              onPressed: widget.place.endSearch,
              tooltip: 'Close search',
              icon: const LucideIcon(Lucide.x),
            ),
          ),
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
              : _List(
                  _found,
                  open: _open,
                  none: [
                    Semantics(liveRegion: true, child: const Heading('Nothing found')),
                    const Text('No record or document has this, as you typed it.'),
                    _back(),
                  ],
                ),
        ),
      ),
    ],
  );

  Widget _back() => OutlinedButton(onPressed: _everything, child: const Text('Show everything'));
}

/// Everything, or one of the kinds the person has.
class _Chips extends StatelessWidget {
  const _Chips(this.list, this.choose);
  final ShownList list;
  final void Function(Kind? kind) choose;

  @override
  Widget build(BuildContext context) {
    final kinds = list.kinds;
    if (kinds.isEmpty) return const SizedBox.shrink();
    final look = Look.of(context), style = Theme.of(context).textTheme.labelLarge!;
    return SingleChildScrollView(
      key: const PageStorageKey('kinds'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          for (final (kind, label) in [(null, 'Everything'), for (final it in kinds) (it.kind, it.label)])
            ChoiceChip(
              label: Text(label),
              selected: kind == list.kind,
              onSelected: (_) {
                if (kind != list.kind) choose(kind);
              },
              showCheckmark: false,
              shape: const StadiumBorder(),
              side: BorderSide(color: kind == list.kind ? look.fill : look.ring),
              backgroundColor: look.surface,
              selectedColor: look.fill,
              labelStyle: style.copyWith(color: kind == list.kind ? look.onFill : look.ink),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            ),
        ],
      ),
    );
  }
}

class _List extends StatefulWidget {
  const _List(this.list, {required this.open, required this.none, this.saysLater = false});
  final ShownList list;
  final void Function(RecordRow row) open;

  /// In the place of a list with nothing in it.
  final List<Widget> none;

  /// Whether it's said that there are records this version has no screen for.
  final bool saysLater;

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  final _scroll = ScrollController(keepScrollOffset: false); // another list starts at its top

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_look);
    widget.list.addListener(_lookSoon);
    _lookSoon();
  }

  @override
  void dispose() {
    widget.list.removeListener(_lookSoon);
    _scroll.dispose();
    super.dispose();
  }

  void _lookSoon() => WidgetsBinding.instance.addPostFrameCallback((_) => _look());

  /// The next page is asked for before its place is on the screen.
  void _look() {
    if (mounted && _scroll.hasClients && _scroll.position.extentAfter < 800) unawaited(widget.list.more());
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final later = widget.saysLater && (list.now?.hasLater ?? false)
        ? const Text("Some records are saved, but not shown in this version. They're in every backup.")
        : null;
    return switch ((list.now, list.broken)) {
      (final now?, _) when now.months.isEmpty => PageBody(
        children: later == null ? widget.none : [const Heading('Nothing to show here yet'), later],
      ),
      (final now?, _) => LongPage(
        controller: _scroll,
        parts: [
          for (final month in now.months) _MonthGroup(month, now.labelOf, widget.open),
          SliverToBoxAdapter(
            child: switch (list.moreBroken) {
              final broken? => Broken(broken.said, tryAgain: () => unawaited(list.more(again: true))),
              _ when list.asksMore => const Waiting(), // only then: it moves, also where nobody sees it
              _ => now.next == null ? later : null,
            },
          ),
        ],
      ),
      (_, final broken?) => PageBody(children: [Broken(broken.said, tryAgain: () => unawaited(list.retry()))]),
      _ => const PageBody(children: [Waiting()]),
    };
  }
}

class _MonthGroup extends StatelessWidget {
  const _MonthGroup(this.month, this.labelOf, this.open);
  final Month month;
  final String Function(Kind kind) labelOf;
  final void Function(RecordRow row) open;

  @override
  Widget build(BuildContext context) => LongGroup(
    padding: const EdgeInsets.only(top: Look.edge, bottom: 4),
    count: month.rows.length + 1,
    row: (context, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4),
          child: Heading(month.first.month(context), small: true),
        );
      }
      final row = _Row(month.rows[index - 1], labelOf, open);
      if (index == 1) return row;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(indent: Look.edge, endIndent: Look.edge),
          row,
        ],
      );
    },
  );
}

/// Its icon and its colour, light or dark.
(Lucide, Color) iconOf(Kind kind, Look look) => switch (kind) {
  Kind.stay => (Lucide.bed, look.visit),
  Kind.visit => (Lucide.stethoscope, look.visit),
  Kind.contact => (Lucide.clipboard, look.document),
  Kind.lab => (Lucide.testTubeDiagonal, look.lab),
  Kind.imaging => (Lucide.scanLine, look.imaging),
  Kind.procedure => (Lucide.bandage, look.document),
  Kind.immunization => (Lucide.syringe, look.document),
  Kind.study => (Lucide.microscope, look.document),
  Kind.message => (Lucide.messageSquare, look.message),
  Kind.letter => (Lucide.fileText, look.document),
  Kind.med => (Lucide.pill, look.document),
};

class _Row extends StatelessWidget {
  const _Row(this.row, this.labelOf, this.open);
  final RecordRow row;
  final String Function(Kind kind) labelOf;
  final void Function(RecordRow row) open;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context);
    final (icon, colour) = iconOf(row.kind, Look.of(context));
    final day = Text(row.day.short(context), style: styles.textTheme.bodySmall);
    // With large text there's no room beside the title
    final below = MediaQuery.textScalerOf(context).scale(10) > 13;
    void tap() => open(row);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [labelOf(row.kind), row.title, if (row.under.isNotEmpty) row.under, row.day.full(context)].join('\n'),
      hint: 'Opens its page',
      onTap: tap,
      child: InkWell(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              LucideIcon(icon, color: colour),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.title, style: styles.listTileTheme.titleTextStyle),
                    if (row.under.isNotEmpty) Text(row.under, style: styles.textTheme.bodySmall),
                    if (below) day,
                  ],
                ),
              ),
              if (!below) day,
            ],
          ),
        ),
      ),
    );
  }
}
