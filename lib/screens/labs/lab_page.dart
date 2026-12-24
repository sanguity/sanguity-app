import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../asks.dart';
import '../../day_watch.dart';
import '../../labs.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../opening.dart' show Profile;
import '../../phone/phone.dart';
import '../frame.dart';
import '../long.dart';
import '../page.dart';
import 'chart.dart';
import 'parts.dart';
import 'value.dart';
import 'value_row.dart';

/// One lab: its latest result and the one beside it, its chart, what the test is, and all its results.
class LabPage extends StatefulWidget {
  const LabPage({
    super.key,
    required this.profile,
    required this.name,
    required this.labKey,
    required this.labs,
    required this.lock,
    required this.watch,
    required this.phone,
  });
  final Profile profile;

  /// As the list has it, until its page is there.
  final String name;
  final String labKey;
  final Labs labs;
  final Lock lock;
  final DayWatch watch;
  final Phone phone;

  @override
  State<LabPage> createState() => _LabPageState();
}

class _LabPageState extends State<LabPage> {
  late final _lab = Asks(
    widget.lock,
    () => widget.labs.lab(widget.labKey, _span),
    (until) => until.goesOn,
    (until) => widget.labs.labAnd(widget.labKey, _span, until),
  );
  Span? _span; // the one the person chose, for as long as the page is open
  String? _browserSaid;

  @override
  void initState() {
    super.initState();
    widget.watch.addListener(_again);
    unawaited(_lab.again());
  }

  @override
  void dispose() {
    widget.watch.removeListener(_again);
    _lab.dispose();
    super.dispose();
  }

  void _again() => unawaited(_lab.again());

  void _choose(Span span) {
    setState(() => _span = span);
    _again();
  }

  /// The app itself doesn't go there: the phone's browser does, once the person says so.
  Future<void> _read(TestPage page) async {
    final opens = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Open ${page.site}?'),
        content: Text(
          "“${page.title}” opens in your phone's browser, on the internet. ${page.url.host} can see that this page was "
          'opened from your phone. Nothing from your records is sent.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Open')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        ],
      ),
    );
    if (opens != true || !mounted) return;
    String? said;
    try {
      await widget.phone.openPage(page.url);
    } on PhoneFailed catch (error) {
      said = error.said;
    }
    if (mounted) setState(() => _browserSaid = said);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _lab,
    builder: (context, _) {
      final now = _lab.now, name = now?.name ?? widget.name;
      return RecordPage(
        profile: widget.profile,
        title: name,
        child: AsksAsScrolled(
          _lab,
          child: LongPage(
            parts: [
              // Large as it is: larger still, a long one would push a flagged result off the screen
              _one(MediaQuery.withClampedTextScaling(maxScaleFactor: Look.largest, child: Heading(name))),
              ...switch ((now, _lab.broken)) {
                (final now?, _) => _all(now),
                (_, final broken?) => [
                  _one(_lab.isGone ? _Gone(broken.said) : Broken(broken.said, tryAgain: _tryAgain)),
                ],
                _ => [_one(const Waiting())],
              },
            ],
          ),
        ),
      );
    },
  );

  void _tryAgain() => unawaited(_lab.anew());

  static Widget _one(Widget part) => SliverToBoxAdapter(child: part);

  List<Widget> _all(Lab now) => [
    _one(_Top(now)),
    if (now.chart case final chart?) _one(_ChartCard(now, chart, chosen: _span ?? now.span, choose: _choose)),
    if (now.about != null || now.page != null) _one(_AboutCard(now, _read, _browserSaid)),
    if (now.results.isNotEmpty) _Results(now.results),
    if (now.goesOn) _one(RestOf(_lab)),
  ];
}

/// The lab isn't there any more.
class _Gone extends StatelessWidget {
  const _Gone(this.said);
  final String said;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      Said(said),
      OutlinedButton(onPressed: () => Navigator.maybePop(context), child: const Text('Back to Labs')),
    ],
  );
}

/// What leads, and the other of its day right under it, where a flagged one is as large: neither is ever further down.
class _Top extends StatelessWidget {
  const _Top(this.lab);
  final Lab lab;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      _LatestWords(lab.latest),
      if (lab.beside case final beside?) ...[const Divider(), _LatestWords(beside, isLarge: beside.value.flag != null)],
      if (lab.recordedSaid case final said?) Text(said, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _LatestWords extends StatelessWidget {
  const _LatestWords(this.it, {this.isLarge = true});
  final Latest it;
  final bool isLarge;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall!, value = it.value;
    final change = changeOf(context, it);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          _flagged(value, isLarge: isLarge),
          for (final other in it.also) ...[
            _flagged(other, isLarge: isLarge && other.flag != null),
            for (final line in ValueRow.linesOf(other)) Text(line, style: small),
          ],
          Text([value.day.said(context), ?it.fromSaid].join(' · '), style: small),
          if (it.isOld) Text(it.ageSaid, style: small),
          for (final line in ValueRow.linesOf(value)) Text(line, style: small),
          if (change != null) Text(change, style: small),
        ],
      ),
    );
  }

  static Widget _flagged(LabValue value, {required bool isLarge}) => Wrap(
    spacing: 12,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      ValueWords(value, isLarge: isLarge),
      if (value.flag case final flag?) FlagWord(flag, value.flagSaid!),
    ],
  );
}

class _ChartCard extends StatelessWidget {
  const _ChartCard(this.lab, this.chart, {required this.chosen, required this.choose});
  final Lab lab;
  final Chart chart;
  final Span chosen;
  final void Function(Span span) choose;

  @override
  Widget build(BuildContext context) => Group(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Choices('spans', of: {for (final span in Span.values) span: span.said}, chosen: chosen, choose: choose),
        if (chosen != lab.span)
          const SizedBox(height: 260, child: Waiting()) // not another span's chart under this one's name
        else if (chart.points.isEmpty)
          Text(chart.said)
        else
          LabChart(chart, unit: lab.numbers.first.value.unit),
      ],
    ),
  );
}

class _AboutCard extends StatelessWidget {
  const _AboutCard(this.lab, this.read, this.browserSaid);
  final Lab lab;
  final void Function(TestPage page) read;

  /// Why the browser didn't open.
  final String? browserSaid;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Heading('What is this test?', small: true),
          if (lab.about case final about?) ...[
            Text(about.said),
            Text(about.why),
            Text(about.general, style: small),
            Text(about.source, style: small),
          ],
          if (lab.page case final page?)
            OutlinedButton(onPressed: () => read(page), child: Text('Read more at ${page.site}')),
          if (browserSaid case final said?) Said(said),
        ],
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results(this.results);
  final List<LabResult> results;

  @override
  Widget build(BuildContext context) => LongGroup(
    padding: const EdgeInsets.only(top: Look.edge, bottom: 4),
    count: results.length + 1,
    row: (context, index) {
      if (index == 0) {
        return const Padding(
          padding: EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4),
          child: Heading('All results', small: true),
        );
      }
      final it = results[index - 1];
      return Lined(
        isFirst: index == 1,
        child: ValueRow(
          title: it.value.day.said(context),
          isNew: it.isNew,
          lines: [...ValueRow.linesOf(it.value), ?it.fromSaid],
          value: it.value,
          hasStrip: false,
        ),
      );
    },
  );
}
