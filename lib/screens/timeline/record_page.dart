import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../corrections.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../../records.dart';
import '../../shown.dart';
import '../frame.dart';
import '../labs/value.dart';
import '../page.dart';
import '../records_around.dart';
import '../shape.dart';
import '../whole.dart';
import 'card.dart';
import 'correct.dart';
import 'record_line.dart';

/// One record in words, and what can be put right in it.
class OneRecordPage extends StatefulWidget {
  const OneRecordPage({
    super.key,
    required this.profile,
    required this.id,
    required this.title,
    required this.records,
    required this.corrections,
    required this.lock,
    required this.changes,
  });
  final Profile profile;

  final int id;

  /// As it was where it's opened from: it shows until the record is there.
  final String title;
  final Records records;
  final Corrections corrections;
  final Lock lock;
  final Changes changes;

  @override
  State<OneRecordPage> createState() => _OneRecordPageState();
}

class _OneRecordPageState extends State<OneRecordPage> {
  late final Shown<RecordWords> _record;
  final _scroll = ScrollController();
  late String _title = widget.title;

  /// Why the last correction wasn't saved.
  String? _wrong;

  /// What the last one made of what's set for a medication.
  List<String> _notes = const [];

  /// What was said not to be the same here: the record doesn't list those, so this page alone can take them back.
  final _apart = <({int link, Match match})>[];

  /// Whether something was put right from here, which is then read out.
  bool _corrected = false;

  /// Whether it closes as the record is hidden.
  bool _closes = false;

  Corrections get _corrections => widget.corrections;

  @override
  void initState() {
    super.initState();
    _record = Shown(widget.lock, () => widget.records.one(widget.id));
    widget.changes.addListener(_again);
    _record.addListener(_read);
    unawaited(_record.again());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _record.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _again() => unawaited(_record.again());
  void _read() => setState(() => _title = _record.now?.title ?? _title);

  bool get _isHere => mounted && (ModalRoute.of(context)?.isActive ?? false);

  /// Sends one, and shows what came of it here, or over the tab if this page is closed by then.
  Future<Sent?> _send(Future<Sent?> Function() what, {bool Function()? saysItself, bool undoes = false}) async {
    if (_wrong != null || _notes.isNotEmpty) {
      setState(() {
        _wrong = null;
        _notes = const [];
      });
    }
    final sent = await what();
    if (sent == null) return null;
    if (_isHere) {
      setState(() {
        _corrected |= sent.done;
        _notes = sent.notes;
        if (!sent.done && !(saysItself?.call() ?? false)) _wrong = sent.said;
      });
      // The top has what was done, with its Undo, and what went wrong
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else if (!_closes) {
      _corrections.tell(sent, undoes: undoes); // (what's hidden has its own note)
    }
    return sent;
  }

  Future<void> _shows() => _record.settled;

  Future<void> _correct() async {
    final it = _record.now;
    if (it == null) return;
    final what = await showCorrections(context, it);
    if (!mounted || !_isHere || what == null) return;
    switch (what) {
      case Correction.rename:
        await showForm(
          context,
          (_) => RenameForm(
            title: it.title,
            corrections: _corrections,
            save: (title, isHere) => _send(() => _corrections.rename(it, title, _shows), saysItself: isHere),
          ),
        );
      case Correction.date:
        await showForm(
          context,
          (_) => DateForm(
            when: it.when,
            corrections: _corrections,
            save: (t, isHere) => _send(() => _corrections.move(it, t, _shows), saysItself: isHere),
          ),
        );
      case Correction.hide:
        await _send(() => _corrections.hide(it, _shows, close: _close));
    }
  }

  /// As it is: it isn't read again meanwhile.
  void _close() {
    if (!mounted) return;
    widget.changes.removeListener(_again);
    setState(() => _closes = true);
    if (!_isHere) return;
    final page = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((route) => route == page)
      ..pop();
  }

  void _undo(RecordWords it, Edit edit) =>
      unawaited(_send(() => _corrections.undoEdit(it, edit, _shows), undoes: true));

  Future<void> _say(RecordWords it, Match match, bool same) async {
    final sent = await _send(() => _corrections.say(it, match, same: same, shows: _shows));
    if (!same && sent?.undo != null && _isHere) setState(() => _apart.add((link: sent!.undo!, match: match)));
  }

  Future<void> _undoSame(RecordWords it, int link, [({int link, Match match})? apart]) async {
    final sent = await _send(() => _corrections.undoSame(it, link, _shows, ref: apart?.match.ref), undoes: true);
    if (apart != null && (sent?.done ?? false) && _isHere) setState(() => _apart.remove(apart));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _corrections,
    builder: (context, _) {
      final it = _record.now, broken = _record.broken;
      return RecordPage(
        profile: widget.profile,
        title: _title,
        hasNotes: !_closes,
        button: it == null || !Correction.values.any((one) => it.can.contains(one.name))
            ? null
            : IconButton(
                onPressed: _corrections.takes ? _correct : null,
                tooltip: 'Correct this record',
                icon: const LucideIcon(Lucide.ellipsis),
              ),
        child: LongPage(
          controller: _scroll,
          parts: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [Heading(_title), if (it != null) _Head(it)],
              ),
            ),
            for (final said in [?_wrong, ..._notes]) SliverToBoxAdapter(child: _News(said)),
            if (it != null)
              ..._parts(it)
            else
              SliverToBoxAdapter(
                child: switch (broken) {
                  null => const GreyShape(),
                  _ when broken.refused && !broken.damaged => Said(broken.said),
                  _ => Broken(broken, tryAgain: _again),
                },
              ),
          ],
        ),
      );
    },
  );

  List<Widget> _parts(RecordWords it) {
    final takes = _corrections.takes;
    return [
      if (it.edits.isNotEmpty)
        _group('Corrected here', [
          for (final edit in it.edits)
            _Done(
              said: edit.said,
              more: switch ((edit.from, edit.to)) {
                (final from?, final to?) => 'From ${from.said(context)} to ${to.said(context)}',
                (_, final to?) => 'To ${to.said(context)}',
                _ => null,
              },
              isNews: _corrected && edit == it.edits.last,
              button: edit.n > 1 ? 'Undo all ${edit.n}' : 'Undo',
              undo: takes ? () => _undo(it, edit) : null,
            ),
        ]),
      if (it.possible.isNotEmpty)
        _group('The same result twice?', [
          for (final match in it.possible) _Possible(match, takes ? (same) => unawaited(_say(it, match, same)) : null),
        ]),
      if (_apart.isNotEmpty)
        _group('Not the same', [
          for (final apart in _apart)
            _Done(
              said: apart.match.said,
              isNews: apart == _apart.last,
              undo: takes ? () => unawaited(_undoSame(it, apart.link, apart)) : null,
            ),
        ]),
      if (it.same.isNotEmpty)
        _group('The same', [
          for (final (index, same) in it.same.indexed)
            _Done(
              said: same.said,
              isNews: _corrected && index == it.same.length - 1,
              undo: takes ? () => unawaited(_undoSame(it, same.id)) : null,
            ),
        ]),
      ...linesOf(it.lines),
      if (it.docs.isNotEmpty)
        _group('Documents', [
          for (final doc in it.docs)
            ListTile(
              leading: LucideIcon(Lucide.fileText, color: Look.of(context).document),
              title: Whole(doc.title),
              trailing: const LucideIcon(Lucide.arrowRight),
              onTap: () => RecordsAround.of(context).openDocument(context, id: doc.id, title: doc.title),
            ),
        ]),
    ];
  }

  Widget _group(String heading, List<Widget> rows) => LongGroup(
    padding: const EdgeInsets.only(top: Look.edge, bottom: 6),
    count: rows.length + 1,
    row: (context, index) => index == 0
        ? Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4), child: Heading(heading, small: true))
        : rows[index - 1],
  );
}

/// What it is, when, and the line the list has under its title.
class _Head extends StatelessWidget {
  const _Head(this.it);
  final RecordWords it;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final start = it.when.said(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        Text(it.kindSaid, style: small),
        Text(start),
        if (it.end case final end?) Text('Until ${end.said(context)}'),
        if (it.flagged case (:final flag, :final said)?) FlagWord(flag, said),
        if (it.under.isNotEmpty && it.under != it.kindSaid) Whole(it.under, style: small),
      ],
    );
  }
}

/// What went wrong, or what became of a schedule.
class _News extends StatelessWidget {
  const _News(this.said);
  final String said;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Note(said));
}

/// Something put right, and the button that takes it back.
class _Done extends StatelessWidget {
  const _Done({required this.said, this.more, this.isNews = false, this.button = 'Undo', required this.undo});
  final String said;
  final String? more;

  /// Whether it's read out as it comes.
  final bool isNews;
  final String button;

  /// null: not just now.
  final VoidCallback? undo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 4, 8, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        isNews ? Said(said) : Whole(said),
        if (more case final more?) Whole(more, style: Theme.of(context).textTheme.bodySmall),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: undo, child: Text(button)),
        ),
      ],
    ),
  );
}

class _Possible extends StatelessWidget {
  const _Possible(this.match, this.say);
  final Match match;

  /// null: not just now.
  final void Function(bool same)? say;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 4, Look.edge, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Whole(match.said),
        if (match.day case final day?) Text(day.said(context), style: Theme.of(context).textTheme.bodySmall),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (same, said) in const [(true, 'Same'), (false, 'Not the same')])
              OutlinedButton(onPressed: say == null ? null : () => say!(same), child: Text(said)),
          ],
        ),
      ],
    ),
  );
}
