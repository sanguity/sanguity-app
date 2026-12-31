import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../meds.dart';
import '../../motion.dart';
import '../../opening.dart' show Profile;
import '../../reminders.dart';
import '../../told.dart';
import '../../typing.dart' show savedMedSaid;
import '../doses_around.dart';
import '../frame.dart';
import '../page.dart';
import '../reminders.dart';
import '../shape.dart';
import '../whole.dart';
import 'dose_rows.dart';
import 'form.dart' show showAt;
import 'med_page.dart';
import 'told.dart';

/// Medications: what's taken now, today's doses, and what ended.
class MedsScreen extends StatefulWidget {
  const MedsScreen({
    super.key,
    required this.profile,
    required this.changes,
    required this.told,
    required this.reminders,
    required this.place,
    required this.add,
    required this.change,
    required this.take,
  });
  final Profile profile;
  final Changes changes;
  final ToldList told;
  final Reminders reminders;

  /// It can name a medication whose page is to open.
  final Place place;

  /// To the form for a medication of their own.
  final VoidCallback add;
  final ChangeMed change;
  final TakeMed take;

  @override
  State<MedsScreen> createState() => _MedsScreenState();
}

class _MedsScreenState extends State<MedsScreen> {
  late final _doses = DosesAround.of(context);
  late final _meds = _doses.meds;
  late final _told = widget.told;
  final _notes = GlobalKey(), _today = GlobalKey(), _dose = GlobalKey();
  Reminded? _sought; // the dose a reminder was of
  Object? _wish; // to have the doses open and in sight, until an answer that came after it was shown
  final _openFolds = <String>{};
  bool _showsEnded = false;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_ask);
    _told.addListener(_ask); // what was changed on a medication's page
    _doses.shownBy.add(_ask);
    unawaited(_read());
    widget.place
      ..addListener(_openNew)
      ..addListener(_moved);
    _openNew();
  }

  @override
  void dispose() {
    widget.place
      ..removeListener(_openNew)
      ..removeListener(_moved);
    _told.left();
    widget.changes.removeListener(_ask);
    _told.removeListener(_ask);
    _doses.shownBy.remove(_ask);
    super.dispose();
  }

  Future<void> _read() async {
    final isShown = await _doses.ask();
    if (isShown && mounted && _wish != null) _showSought(isLast: true);
  }

  void _ask() {
    unawaited(_read());
    setState(() {}); // for what was told
  }

  /// To another place, perhaps.
  void _moved() {
    if (widget.place.spot == RecordsPage.meds) return;
    setState(_told.left);
  }

  void _openNew() => WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.place.takeMed(widget.profile) case final med?) {
        // Also where its page can't be shown
        final till = med.said == savedMedSaid ? Till.schedule : Till.next;
        _told.add(med.said, med.med, day: null, did: Did.itself, till: till);
        unawaited(_open(med.med));
      }
      final toDoses = widget.place.takeDoses(), dose = widget.place.takeDose(widget.profile);
      if (toDoses || dose != null) _find(dose);
    })
    ..ensureVisualUpdate();

  /// Opens today's doses and brings the one a reminder was of into sight, or without one the first of them, below whatever is
  /// said above the list: as the list is, and as it comes anew, however often that has to be asked for.
  void _find(Reminded? dose) {
    setState(() {
      _sought = dose;
      _wish = Object();
    });
    unawaited(_read());
    _showSought();
  }

  void _showSought({bool isLast = false}) {
    final wish = _wish;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        if ((_dose.currentContext ?? _today.currentContext) case final at?) {
          unawaited(Scrollable.ensureVisible(at, duration: Motion.of(at, Motion.quick)));
        }
        // They stay open; the next one opens them anew
        if (isLast && identical(_wish, wish)) setState(() => _wish = null);
      })
      ..ensureVisualUpdate();
  }

  Future<void> _open(Med med) async {
    var its = med; // it can be called something else there
    await RecordPage.push(
      context,
      profile: widget.profile,
      page: (profile) => MedScreen(
        med: med,
        profile: profile,
        body: (med, isNow) => MedPageBody(
          meds: _meds,
          med: med,
          isNow: (med) => isNow(its = med),
          change: widget.change,
          take: widget.take,
          profile: profile,
          told: _told,
          changes: widget.changes,
          reminders: widget.reminders,
        ),
      ),
    );
    _told.left(its);
    if (!mounted) return;
    if (_told.all.isNotEmpty) showAt(_notes); // not closed yet: it can be about today's doses
    _ask();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_doses, widget.reminders]),
    builder: (context, _) => TabBody(
      RecordsPage.meds.said,
      children: [
        if (_told.all.isNotEmpty) ToldNotes(_told, _meds, key: _notes),
        if (widget.reminders.saysSomethingFor(widget.profile.id))
          ReminderNotes(widget.reminders, profile: widget.profile.id),
        ...switch ((_doses.list, _doses.broken)) {
          (final list?, _) when list.isEmpty => [
            const Heading('No medications yet'),
            const Text('Medications in the records you add show here, and you can log each dose.'),
            _add,
          ],
          (final list?, _) => _all(list),
          (_, final broken?) => [Broken(broken, tryAgain: _ask)],
          _ => const [GreyShape(lines: 5)],
        },
      ],
    ),
  );

  Widget get _add => OutlinedButton(onPressed: widget.add, child: const Text('Add a medication'));

  Widget? _dosesOf(MedList list) => list.today.timed.isEmpty && list.today.untimed.isEmpty
      ? null
      : TodayCard(
          _doses,
          list.today,
          key: _today,
          isOpen: _wish != null,
          open: _openFolds,
          sought: switch (_sought) {
            (:final at, :final isExact)? => switch (list.today.reminded(at, isExact: isExact)) {
              final row? => (row.id, _dose),
              _ => null,
            },
            _ => null,
          },
        );

  List<Widget> _all(MedList list) => [
    for (final said in [?list.damagedSaid, ...list.unsureSaid]) Note(said),
    if (list.dosesSaid case final said? when list.today.timed.isNotEmpty || list.today.untimed.isNotEmpty) Note(said),
    // Above a list that goes on: what comes as one scrolls would push them down
    if (list.now.goesOn) ?_dosesOf(list),
    if (list.now.rows.isNotEmpty)
      _Card(
        heading: 'Taking now',
        more: list.now.next == null ? null : MoreAsScrolled(_doses.moreNow, key: ValueKey(list.now.next)),
        rows: [
          for (final med in list.now.rows)
            _MedRow(
              name: med.name,
              said: [med.under, ?med.scheduleSaid, ?med.supplySaid],
              warns: [?med.pausedSaid, ?med.lowSaid],
              open: () => _open((key: med.key, name: med.name)),
            ),
        ],
      ),
    _add,
    if (!list.now.goesOn) ?_dosesOf(list),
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
  const _MedRow({required this.name, required this.said, this.warns = const [], required this.open});
  final String name;
  final List<String> said;

  /// What's to be seen at once, each with the sign.
  final List<String> warns;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      hint: 'Opens its page',
      child: ListTile(
        title: Whole(name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final it in said) Whole(it), for (final it in warns) Warned(it)],
        ),
        trailing: const LucideIcon(Lucide.arrowRight),
        onTap: open,
      ),
    ),
  );
}

/// That a supply runs low, or that a schedule is paused: with the sign, on its own line.
class Warned extends StatelessWidget {
  const Warned(this.said, {super.key, this.isSmall = true});
  final String said;
  final bool isSmall;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), styles = Theme.of(context).textTheme;
    final style = (isSmall ? styles.bodySmall! : styles.bodyMedium!).copyWith(color: look.warn);
    return IconBeside(
      Lucide.triangleAlert,
      style: style,
      child: Whole(said, style: style),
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
              title: Text('Ended', style: Look.of(context).smallHeading),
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
  Failure? _broken;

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
      _broken = Failure(error);
    }
    _asks = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => switch (_broken) {
    final broken? => Padding(
      padding: const EdgeInsets.all(Look.edge),
      child: Broken(broken, tryAgain: _ask),
    ),
    _ when _asks => const Waiting(),
    _ => const SizedBox(height: 48), // nothing that turns where nobody sees it
  };
}
