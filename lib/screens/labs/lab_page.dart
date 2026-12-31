import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../changes.dart';
import '../../engine/answer.dart';
import '../../labs.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../opening.dart' show Profile;
import '../../phone/phone.dart';
import '../../shown.dart';
import '../fold.dart';
import '../frame.dart';
import '../page.dart';
import '../question.dart';
import '../records_around.dart';
import '../shape.dart';
import '../timeline/card.dart';
import '../whole.dart';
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
    required this.changes,
    required this.phone,
  });
  final Profile profile;

  /// As the list has it, until its page is there.
  final String name;
  final String labKey;
  final Labs labs;
  final Lock lock;
  final Changes changes;
  final Phone phone;

  /// Over a tab. Ends once it's closed.
  static Future<void> open(
    BuildContext context, {
    required Profile profile,
    required String name,
    required String labKey,
    required Labs labs,
    required Lock lock,
    required Changes changes,
    required Phone phone,
  }) => RecordPage.push(
    context,
    profile: profile,
    page: (profile) =>
        LabPage(profile: profile, name: name, labKey: labKey, labs: labs, lock: lock, changes: changes, phone: phone),
  );

  @override
  State<LabPage> createState() => _LabPageState();
}

class _LabPageState extends State<LabPage> {
  late final _lab = _ShownLab(widget.lock, widget.labs, widget.labKey);
  String? _browserSaid;
  bool _isDrawn = false; // the chart's line has drawn itself, which it does once

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    unawaited(_lab.again());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _lab.dispose();
    super.dispose();
  }

  void _again() => _lab.changed();

  /// The app itself doesn't go there: the phone's browser does, once the person says so.
  Future<void> _read(TestPage page) async {
    final opens = await Question.ask(
      context,
      title: 'Open ${page.site}?',
      about: [
        "“${page.title}” opens in your phone's browser, on the internet. ${Uri.parse(page.url).host} can see that this page "
            'was opened from your phone. Nothing from your records is sent.',
      ],
      does: 'Open',
    );
    if (!opens || !mounted) return;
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
              // The value is what leads, and a long name in the largest letters would push a flagged one off the screen
              _one(MediaQuery.withClampedTextScaling(maxScaleFactor: Look.largest, child: Heading(name, small: true))),
              ...switch ((now, _lab.broken)) {
                (final now?, _) => _all(now),
                (_, final broken?) => [_one(broken.isGone ? _Gone(broken.said) : Broken(broken, tryAgain: _tryAgain))],
                _ => [_one(Comes(_lab))],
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
    if (now.chart case final chart?)
      _one(
        _ChartCard(
          now,
          chart,
          chosen: _lab.span ?? now.span,
          choose: _lab.choose,
          broken: _lab.spanBroken,
          draws: !_isDrawn && _lab.span == null,
          drawn: () => _isDrawn = true,
        ),
      ),
    if (now.about != null || now.page != null)
      SliverToBoxAdapter(key: const ValueKey('about'), child: _About(now, _read, _browserSaid)),
    if (now.results.isNotEmpty) _Results(now.results),
    if (now.goesOn) _one(RestOf(_lab)),
    if (RecordsAround.maybeOf(context) case final around?)
      _one(
        OutlinedButton(
          onPressed: () => around.openProfile(context, toRanges: true),
          child: const Text('Your own ranges'),
        ),
      ),
  ];
}

/// A lab's page, of the span the person chose, for as long as the page is open; until then the engine's own.
class _ShownLab extends ShownPages<Lab> {
  _ShownLab(super.lock, this._labs, this._key);
  final Labs _labs;
  final String _key;
  bool _isOld = false; // what's shown: the records may have changed since

  Span? get span => _span;
  Span? _span;

  /// Why the span last chosen isn't there. The one before it still is.
  String? get spanBroken => _spanBroken;
  String? _spanBroken;
  int? _brokenAt; // which question it was

  @override
  Future<Lab> first() => _labs.lab(_key, span);
  @override
  bool goesOn(Lab here) => here.goesOn;
  @override
  Future<Lab> withNext(Lab here) => _labs.labAnd(_key, span, here);

  void choose(Span span) {
    _span = span;
    _spanBroken = null;
    tell();
    unawaited(again());
  }

  /// The records or the days may be others.
  void changed() {
    _isOld = true;
    unawaited(again());
  }

  @override
  void put(Lab? now, Failure? broken) {
    final before = this.now;
    if (broken != null && before != null && span != null && span != before.span && !broken.isGone) {
      _span = before.span; // for another try too
      if (!_isOld) {
        _spanBroken = broken.said;
        _brokenAt = asked;
        return super.put(before, null);
      }
    }
    if (now != null) {
      _isOld = false;
      if (asked != _brokenAt) _spanBroken = null; // (a next page is still the same question)
    }
    super.put(now, broken);
  }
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

/// What leads, and right under it the other result the engine gives with it, as large where it's flagged. Long words would
/// push that far down, so a flagged one of the same day is then over them.
class _Top extends StatelessWidget {
  const _Top(this.lab);
  final Lab lab;

  @override
  Widget build(BuildContext context) {
    final beside = lab.beside, latest = lab.latest.value;
    final isOver =
        beside != null &&
        beside.value.flag != null &&
        beside.value.isoDay == latest.isoDay && // an older one never comes before the latest
        _LatestWords.isLong(latest) &&
        !_LatestWords.isLong(beside.value);
    final other = beside == null ? null : _LatestWords(beside, isLarge: beside.value.flag != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (isOver) ...[?other, const Divider()],
        _LatestWords(lab.latest, leads: true),
        if (!isOver && other != null) ...[const Divider(), other],
        if (lab.recordedSaid case final said?) Whole(said, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _LatestWords extends StatelessWidget {
  const _LatestWords(this.it, {this.isLarge = true, this.leads = false});
  final Latest it;
  final bool isLarge;

  /// Whether the page is about this one.
  final bool leads;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall!, value = it.value;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          _flagged(value, isLarge: isLarge, leads: leads),
          for (final other in it.also) ...[
            _flagged(other, isLarge: isLarge && other.flag != null),
            for (final line in [?other.rangeSaid, ...ValueRow.linesOf(other)]) Whole(line, style: small),
          ],
          for (final line in [
            [value.day.said(context), ?it.fromSaid].join(' · '),
            if (it.isOld) it.ageSaid,
            ...ValueRow.warnsOf(value),
            ?changeOf(context, it),
          ])
            Whole(line, style: small),
          if (value.place case final place? when leads)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: Gauge(place, isFlagged: value.flag != null),
            ),
          for (final line in [?value.rangeSaid, ?value.reportedSaid]) Whole(line, style: small),
        ],
      ),
    );
  }

  /// Long words are of the usual size, with their flag before them: after them it could be screens away.
  static Widget _flagged(LabValue value, {required bool isLarge, bool leads = false}) {
    final flag = switch (value.flag) {
      final flag? => FlagWord(flag, value.flagSaid!),
      _ => null,
    };
    if (isLong(value)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [?flag, ValueWords(value)]);
    }
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ValueWords(value, isLarge: isLarge, leads: leads),
        ?flag,
      ],
    );
  }

  /// More than a few words, which a report can give for a result.
  static bool isLong(LabValue value) => value.said.length > 60;
}

class _ChartCard extends StatelessWidget {
  const _ChartCard(
    this.lab,
    this.chart, {
    required this.chosen,
    required this.choose,
    required this.broken,
    required this.draws,
    required this.drawn,
  });
  final Lab lab;
  final Chart chart;
  final Span chosen;
  final void Function(Span span) choose;

  /// Why the one last chosen isn't there.
  final String? broken;

  /// The chart's own.
  final bool draws;
  final VoidCallback drawn;

  @override
  Widget build(BuildContext context) => Group(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Choices('spans', of: {for (final span in Span.values) span: span.said}, chosen: chosen, choose: choose),
        if (broken case final said?) Said(said),
        if (chosen != lab.span)
          const SizedBox(height: 260, child: Waiting()) // not another span's chart under this one's name
        else if (chart.points.isEmpty)
          Whole(chart.said)
        else
          LabChart(chart, unit: lab.numbers.first.value.unit, draws: draws, drawn: drawn),
      ],
    ),
  );
}

class _About extends StatelessWidget {
  const _About(this.lab, this.read, this.browserSaid);
  final Lab lab;
  final void Function(TestPage page) read;

  /// Why the browser didn't open.
  final String? browserSaid;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Fold(
      'What is this test?',
      child: (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (lab.about case final about?) ...[
            Whole(about.said),
            Whole(about.why),
            Whole(about.general, style: small),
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
