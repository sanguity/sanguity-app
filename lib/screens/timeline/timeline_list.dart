import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../records.dart';
import '../dated_row.dart';
import '../page.dart';
import '../shape.dart';
import '../whole.dart';
import 'card.dart';
import 'shown_list.dart';

/// The Timeline has no single readings, and of an import with little else it looks as if most were missing. Nobody here knows
/// whether there are any.
const whereReadingsAre = 'Any blood pressure, pulse or other readings are in Records, under Labs.';

/// Everything, or one of the kinds the person has. The chosen one is brought into sight: as the page opens, as it's chosen,
/// and where the chips or their size change. Else they stay where they were scrolled to.
class KindChips extends StatefulWidget {
  const KindChips(this.list, this.choose, {super.key});
  final ShownList list;
  final void Function(Kind? kind) choose;

  @override
  State<KindChips> createState() => _KindChipsState();
}

class _KindChipsState extends State<KindChips> {
  final _chips = <Kind?, GlobalKey>{};
  Object? _shown; // what it was last brought into sight for

  void _toChosen({required bool moves}) {
    final chip = _chips[widget.list.kind]?.currentContext;
    if (!mounted || chip == null) return;
    // Only the chips' own row: where these stand in a page, that stays where it is
    final row = Scrollable.of(chip).position, its = chip.findRenderObject()! as RenderBox;
    final fits = its.size.width <= row.viewportDimension;
    unawaited(
      row.ensureVisible(
        its,
        alignment: fits ? .5 : 0,
        duration: moves && !MediaQuery.disableAnimationsOf(context) ? const Duration(milliseconds: 250) : Duration.zero,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list, kinds = list.kinds;
    if (kinds.isEmpty) return const SizedBox.shrink();
    final now = (
      list.kind,
      kinds.map((it) => it.label).join('\n'),
      MediaQuery.textScalerOf(context),
      MediaQuery.sizeOf(context).width,
    );
    if (now != _shown) {
      final moves = _shown != null;
      _shown = now;
      WidgetsBinding.instance.addPostFrameCallback((_) => _toChosen(moves: moves));
    }
    final look = Look.of(context), style = Theme.of(context).textTheme.labelLarge!;
    return SingleChildScrollView(
      key: const PageStorageKey('kinds'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          for (final (kind, label) in [(null, 'All'), for (final it in kinds) (it.kind, it.label)])
            ChoiceChip(
              key: _chips[kind] ??= GlobalKey(),
              label: Text(label),
              selected: kind == list.kind,
              onSelected: (_) {
                if (kind != list.kind) widget.choose(kind);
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

class TimelineList extends StatefulWidget {
  const TimelineList(
    this.list, {
    super.key,
    this.top = const [],
    required this.open,
    this.openTest,
    required this.none,
    this.saysLater = false,
    this.end,
    this.isSearch = false,
  });
  final ShownList list;

  /// Over it, whatever is in it.
  final List<Widget> top;
  final void Function(RecordRow row) open;

  /// To a test that was found, which a search has over the records.
  final void Function(FoundTest test)? openTest;

  /// In the place of a list with nothing in it.
  final List<Widget> none;

  /// Whether it's said that there are records this version has no screen for.
  final bool saysLater;

  /// Under all of it, once the last is there.
  final Widget? end;

  /// Whether it's for words typed over it: then each wait comes after typing, and there's no page that comes first.
  final bool isSearch;

  @override
  State<TimelineList> createState() => _TimelineListState();
}

class _TimelineListState extends State<TimelineList> {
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
    final end = widget.end;
    final later = widget.saysLater && (list.now?.hasLater ?? false)
        ? const Text("Some records are saved, but not shown in this version. They're in every backup.")
        : null;
    return switch ((list.now, list.broken)) {
      (final now?, _) when now.months.isEmpty && now.tests.isEmpty => PageBody(
        children: [
          ...widget.top,
          if (later == null) ...widget.none else ...[const Heading('Nothing to show here yet'), later],
          ?end,
        ],
      ),
      (final now?, _) => LongPage(
        controller: _scroll,
        parts: [
          for (final part in widget.top) SliverToBoxAdapter(child: part),
          if (now.tests.isNotEmpty) SliverToBoxAdapter(child: _Tests(now.tests, widget.openTest)),
          for (final month in now.months) _MonthGroup(month, now.labelOf, widget.open),
          SliverToBoxAdapter(
            child: switch (list.moreBroken) {
              final broken? => Broken(broken, tryAgain: () => unawaited(list.more(again: true))),
              _ when list.asksMore => const Waiting(), // only then: it moves, also where nobody sees it
              _ when now.next == null && (later != null || end != null) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Look.gap,
                children: [?later, ?end],
              ),
              _ => null,
            },
          ),
        ],
      ),
      (_, final broken?) when broken.isGone => PageBody(children: [...widget.top, Said(broken.said)]), // nor will it be
      (_, final broken?) => PageBody(
        children: [
          ...widget.top,
          Broken(broken, tryAgain: () => unawaited(list.anew())),
        ],
      ),
      _ => PageBody(children: [...widget.top, widget.isSearch ? const Waiting() : Comes(list, lines: 6)]),
    };
  }
}

/// The tests a search found: each opens its page.
class _Tests extends StatelessWidget {
  const _Tests(this.tests, this.open);
  final List<FoundTest> tests;
  final void Function(FoundTest test)? open;

  @override
  Widget build(BuildContext context) => Group(
    padding: const EdgeInsets.only(top: Look.edge, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4), child: Heading('Tests', small: true)),
        for (final (index, test) in tests.indexed) ...[
          if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
          ListTile(
            leading: LucideIcon(Lucide.testTubeDiagonal, color: Look.of(context).lab),
            title: Whole(test.name),
            subtitle: test.under == null ? null : Whole(test.under!),
            trailing: const LucideIcon(Lucide.arrowRight),
            onTap: open == null ? null : () => open!(test),
          ),
        ],
      ],
    ),
  );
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
      final row = TimelineRow(month.rows[index - 1], labelOf, open);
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

/// A record in a list, as the Timeline has it.
class TimelineRow extends StatelessWidget {
  const TimelineRow(this.row, this.labelOf, this.open, {super.key, this.hasYear = false});
  final RecordRow row;
  final String Function(Kind kind) labelOf;
  final void Function(RecordRow row) open;

  /// Whether its day has the year: not below its month.
  final bool hasYear;

  @override
  Widget build(BuildContext context) {
    final (icon, colour) = iconOf(row.kind, Look.of(context));
    return DatedRow(
      icon: icon,
      colour: colour,
      kind: labelOf(row.kind),
      title: row.title,
      under: row.under,
      flagged: row.flagged,
      day: row.day,
      hasYear: hasYear,
      open: () => open(row),
    );
  }
}
