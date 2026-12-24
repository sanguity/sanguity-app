import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../doses.dart';
import '../../engine/engine.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../meds.dart';
import '../../opening.dart' show Profile;
import '../../reminders.dart';
import '../../told.dart';
import '../frame.dart';
import '../page.dart';
import '../reminders.dart';
import 'dose_rows.dart';
import 'form.dart' show showAt;
import 'med_page.dart';
import 'told.dart';

/// The Medications tab: today's doses, what's taken now, and what ended.
class MedsScreen extends StatefulWidget {
  const MedsScreen({
    super.key,
    required this.engine,
    required this.profile,
    required this.changes,
    required this.told,
    required this.reminders,
  });
  final Engine engine;
  final Profile profile;
  final Changes changes;
  final ToldList told;
  final Reminders reminders;

  @override
  State<MedsScreen> createState() => _MedsScreenState();
}

class _MedsScreenState extends State<MedsScreen> {
  late final _meds = Meds(widget.engine, widget.profile.id, doseChanged: widget.reminders.changed);
  late final _told = widget.told;
  late final _doses = Doses(_meds, _told);
  final _notes = GlobalKey();
  bool _showsEnded = false;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_ask);
    _told
      ..addListener(_ask) // what was changed on a medication's page
      ..over = _tell;
    unawaited(_doses.ask());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_ask);
    _told.removeListener(_ask);
    if (_told.over == _tell) _told.over = null;
    _doses.dispose();
    super.dispose();
  }

  void _ask() {
    unawaited(_doses.ask());
    setState(() {}); // for what was told
  }

  /// Over whatever is open, as the row or the form it's about is gone. Only OK closes the note as well.
  void _tell(Told it) => unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false, // the tap was meant for what was there before
      routeSettings: OpenPages.told,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(it.med.name),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [Text(it.said), ?saidOn(context, _told, it)],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _told.close(it);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );

  Future<void> _open(Med med) async {
    await RecordPage.open(
      context,
      profile: widget.profile,
      title: med.name,
      body: (profile) => MedPageBody(
        meds: _meds,
        med: med,
        profile: profile,
        told: _told,
        changes: widget.changes,
        reminders: widget.reminders,
      ),
    );
    if (!mounted) return;
    if (_told.all.isNotEmpty) showAt(_notes); // not closed yet: it can be about today's doses
    _ask();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_doses, widget.reminders]),
    builder: (context, _) => TabBody(
      'Medications',
      children: [
        if (_told.all.isNotEmpty) ToldNotes(_told, _meds, key: _notes),
        if (widget.reminders.saysSomething) ReminderNotes(widget.reminders),
        ...switch ((_doses.list, _doses.broken)) {
          (final list?, _) when list.isEmpty => const [
            Heading('No medications yet'),
            Text('Medications in the records you add show here, and you can log each dose.'),
          ],
          (final list?, _) => _all(list),
          (_, final said?) => [Broken(said, tryAgain: _ask)],
          _ => const [Waiting()],
        },
      ],
    ),
  );

  List<Widget> _all(MedList list) => [
    if (list.today.timed.isNotEmpty || list.today.untimed.isNotEmpty) TodayCard(_doses, list.today),
    if (list.now.rows.isNotEmpty)
      _Card(
        heading: 'Taking now',
        more: list.now.next == null ? null : MoreAsScrolled(_doses.moreNow, key: ValueKey(list.now.next)),
        rows: [
          for (final med in list.now.rows)
            _MedRow(
              name: med.name,
              said: [med.under, ?med.scheduleSaid, ?med.supplySaid],
              low: med.lowSaid,
              open: () => _open((key: med.key, name: med.name)),
            ),
        ],
      ),
    if (list.ended.rows.isNotEmpty)
      _Ended(
        count: list.allEnded,
        shown: _showsEnded,
        toggle: () => setState(() => _showsEnded = !_showsEnded),
        more: list.ended.next == null ? null : MoreAsScrolled(_doses.moreEnded, key: ValueKey(list.ended.next)),
        rows: [
          for (final med in list.ended.rows)
            _MedRow(name: med.name, said: [med.under], open: () => _open((key: med.key, name: med.name))),
        ],
      ),
  ];
}

class _Card extends StatelessWidget {
  const _Card({required this.heading, required this.rows, this.more});
  final String heading;
  final List<Widget> rows;
  final Widget? more;

  @override
  Widget build(BuildContext context) => Group(
    padding: const EdgeInsets.only(top: Look.edge, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4), child: Heading(heading, small: true)),
        ...divided(rows),
        ?more,
      ],
    ),
  );
}

/// With a line between each two.
List<Widget> divided(List<Widget> rows) => [
  for (final (index, row) in rows.indexed) ...[
    if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
    row,
  ],
];

class _MedRow extends StatelessWidget {
  const _MedRow({required this.name, required this.said, this.low, required this.open});
  final String name;
  final List<String> said;
  final String? low;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      hint: 'Opens its page',
      child: ListTile(
        title: Text(name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final it in said) Text(it), if (low case final low?) Low(low)],
        ),
        trailing: const LucideIcon(Lucide.arrowRight),
        onTap: open,
      ),
    ),
  );
}

/// That a supply runs low.
class Low extends StatelessWidget {
  const Low(this.said, {super.key});
  final String said;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Row(
      spacing: 6,
      children: [
        IconTheme.merge(
          data: const IconThemeData(size: 16),
          child: LucideIcon(Lucide.triangleAlert, color: look.warn),
        ),
        Flexible(
          child: Text(said, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: look.warn)),
        ),
      ],
    );
  }
}

/// What ended, folded until it's tapped.
class _Ended extends StatelessWidget {
  const _Ended({required this.count, required this.shown, required this.toggle, required this.rows, this.more});
  final int count;
  final bool shown;
  final VoidCallback toggle;
  final List<Widget> rows;
  final Widget? more;

  @override
  Widget build(BuildContext context) => Group(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            header: true,
            button: true,
            expanded: shown,
            child: ListTile(
              title: Text('Ended', style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text(count == 1 ? '1 medication' : '$count medications'),
              trailing: RotatedBox(quarterTurns: shown ? 2 : 0, child: const LucideIcon(Lucide.chevronDown)),
              onTap: toggle,
            ),
          ),
        ),
        if (shown) ...[...divided(rows), ?more],
      ],
    ),
  );
}

/// At the end of a list that goes on: asks for the rest once it's nearly on the screen.
class MoreAsScrolled extends StatefulWidget {
  const MoreAsScrolled(this.ask, {super.key});

  /// Throws what the engine's answer does. This goes once it's done.
  final Future<void> Function() ask;

  @override
  State<MoreAsScrolled> createState() => _MoreAsScrolledState();
}

class _MoreAsScrolledState extends State<MoreAsScrolled> {
  ScrollPosition? _position;
  bool _asks = false;
  String? _broken;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.removeListener(_look);
    _position = Scrollable.of(context).position..addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _position?.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (!mounted || _asks || _broken != null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    if (box.localToGlobal(Offset.zero).dy < MediaQuery.sizeOf(context).height + 300) unawaited(_ask());
  }

  Future<void> _ask() async {
    setState(() {
      _asks = true;
      _broken = null;
    });
    try {
      await widget.ask();
    } catch (error) {
      _broken = Failure(error).said;
    }
    _asks = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => switch (_broken) {
    final said? => Padding(
      padding: const EdgeInsets.all(Look.edge),
      child: Broken(said, tryAgain: _ask),
    ),
    _ when _asks => const Waiting(),
    _ => const SizedBox(height: 48), // nothing that turns where nobody sees it
  };
}
