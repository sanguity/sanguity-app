import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../engine/answer.dart';
import '../../engine/engine.dart';
import '../../icon.dart';
import '../../imports.dart';
import '../../intake.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../../shown.dart';
import '../../when.dart';
import '../frame.dart';
import '../page.dart';
import '../question.dart';
import '../shape.dart';
import '../timeline/timeline_list.dart' show whereReadingsAre;
import '../whole.dart';
import 'add_sheet.dart' show AddRecords;
import 'review.dart';

/// On the phone's clock.
String _at(BuildContext context, int seconds) =>
    When.at(DateTime.fromMillisecondsSinceEpoch(seconds * 1000)).said(context);

typedef FromThere = ({String title, bool known});
const fromHospitalSaid = 'From your hospital';

/// What it's called, and what kind of thing it is where that doesn't say.
(String, String?) _calledOf(Added it, FromThere? from) => switch (from) {
  (:final title, :final known) => (title, known ? fromHospitalSaid : null),
  null => (it.title, it.kind),
};

/// All that was added to one person's records, the newest first.
class AddedFiles extends StatefulWidget {
  const AddedFiles({
    super.key,
    required this.engine,
    required this.profile,
    required this.lock,
    required this.changes,
    required this.intake,
    this.fromHospital = _never,
  });
  final Engine engine;
  final Profile profile;
  final Lock lock;
  final Changes changes;
  final Intake intake;

  /// What one is called that came from a hospital, and whether that's surely its name. null: it's something else.
  final FromThere? Function(Added it) fromHospital;
  static FromThere? _never(Added it) => null;

  @override
  State<AddedFiles> createState() => _AddedFilesState();
}

class _AddedFilesState extends State<AddedFiles> {
  late final _imports = Imports(widget.engine, widget.profile.id);
  late final _list = Shown<List<Added>>(widget.lock, _imports.added);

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

  Future<void> _open(Added it) => RecordPage.push(
    context,
    profile: widget.profile,
    page: (profile) => _AddedPage(
      it,
      profile: profile,
      imports: _imports,
      lock: widget.lock,
      changes: widget.changes,
      intake: widget.intake,
      fromHospital: widget.fromHospital,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _list,
    builder: (context, _) => switch ((_list.now, _list.broken)) {
      (final all?, _) when all.isEmpty => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Look.gap,
        children: [Text('Nothing added yet.'), AddRecords()],
      ),
      (final all?, _) => Group(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            for (final (index, it, (title, kind)) in [
              for (final (index, it) in all.indexed) (index, it, _calledOf(it, widget.fromHospital(it))),
            ]) ...[
              if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
              ListTile(
                title: Text(it.undoneAt == null ? title : 'Undone: $title'),
                subtitle: Text(
                  [
                    ?kind,
                    'Added ${_at(context, it.at)}',
                    if (it.undoneAt case final at?) 'Undone ${_at(context, at)}',
                  ].join('\n'),
                ),
                trailing: const LucideIcon(Lucide.arrowRight),
                onTap: () => unawaited(_open(it)),
              ),
            ],
          ],
        ),
      ),
      (_, final broken?) => Broken(broken, tryAgain: _again),
      _ => const GreyShape(lines: 5),
    },
  );
}

/// One of them: what it brought, and its undo.
class _AddedPage extends StatefulWidget {
  const _AddedPage(
    this.it, {
    required this.profile,
    required this.imports,
    required this.lock,
    required this.changes,
    required this.intake,
    required this.fromHospital,
  });
  final Added it;
  final Profile profile;
  final Imports imports;
  final Lock lock;
  final Changes changes;
  final Intake intake;
  final FromThere? Function(Added it) fromHospital;

  @override
  State<_AddedPage> createState() => _AddedPageState();
}

class _AddedPageState extends State<_AddedPage> {
  late Added _it = widget.it;
  late final _brought = Shown<Review?>(widget.lock, _ask);
  bool _undoing = false, _justUndone = false;
  String? _wrong;

  /// What it brought, and first how the import is now: what its undo leaves may be other than when the list was asked for.
  Future<Review?> _ask() async {
    final now = _same(await widget.imports.added());
    if (now != null) _it = now;
    final job = _job;
    return job == null ? null : widget.imports.review(job);
  }

  /// Whose review says what it brought. One document's is of all that were kept with it, and its name says enough.
  int? get _job => _it.from == CameFrom.keptFile ? null : _it.job;

  Added? _same(List<Added> all) => all.where((one) => one.id == _it.id && one.at == _it.at).firstOrNull;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _brought.dispose();
    super.dispose();
  }

  void _again() => unawaited(_brought.again());

  bool get _isHere => mounted && (ModalRoute.of(context)?.isActive ?? false);

  FromThere? get _from => widget.fromHospital(_it);
  String _what() => _it.isNamed ? '“${_it.title}”' : 'What this brought';

  /// What goes, and whether there's another copy of it somewhere.
  String _goes(String who) => switch (_it.from) {
    _ when _from != null =>
      "What ${_from!.known ? 'came from ${_from!.title}' : 'this brought'} goes from $who's records.",
    CameFrom.scan => "${_what()} goes from $who's records for good. Sanguity has the only copy.",
    CameFrom.keptFile =>
      "“${_it.title}” goes from $who's records. Sanguity's copy goes. You can add the file again if you still have it.",
    CameFrom.typed => "${_what()} goes from $who's records. You can type it in again.",
    CameFrom.file => "What this brought goes from $who's records. You can add the file again.",
    CameFrom.unknown => "What this brought goes from $who's records.",
  };

  Future<void> _undo() async {
    if (_undoing) return;
    final who = widget.profile;
    final sure = await Question.ask(
      context,
      title: 'Undo this?',
      about: [_goes(who.name), ..._it.notes],
      does: 'Undo',
      loses: true,
    );
    if (!sure || !mounted || _undoing) return;
    setState(() {
      _undoing = true;
      _wrong = null;
    });
    Added? now;
    Failure? failure;
    try {
      now = await widget.imports.undo(_it);
    } catch (error) {
      failure = Failure(error);
      try {
        now = _same(await widget.imports.added()); // it may be undone all the same
      } catch (_) {}
    }
    final done = now?.undoneAt != null;
    if (_isHere) {
      setState(() {
        _it = now ?? _it;
        _undoing = false;
        _justUndone = done;
        _wrong = done ? null : failure?.said;
      });
    } else if (!done) {
      widget.intake.tell(who, failure?.said ?? brokeSaid);
    } else if (now!.notes.isNotEmpty) {
      // What it did to a schedule, first: there may be room for little
      widget.intake.tell(who, [...now.notes, 'Undone: ${_calledOf(now, _from).$1}'].join('\n'));
    }
    if (done || !(failure?.refused ?? false)) widget.intake.changed(); // it's gone, or nobody knows
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _brought,
    builder: (context, _) {
      final brought = _brought.now, broken = _brought.broken, undone = _it.undoneAt;
      final (title, kind) = _calledOf(_it, _from);
      return RecordPage(
        profile: widget.profile,
        title: title,
        child: PageBody(
          children: [
            Heading(title),
            if (kind != null) Text(kind),
            Text('Added ${_at(context, _it.at)}'),
            if (undone != null) ...[
              _justUndone ? const Said('Undone. What it brought is gone.') : Text('Undone ${_at(context, undone)}'),
              for (final said in _it.notes) Whole(said),
            ] else ...[
              if (brought != null) ...[
                if (brought.headline case final headline?) Heading(headline, small: true),
                if (brought.isExport) const Text(whereReadingsAre),
                if (brought.later case final later?) Whole(later),
              ] else if (broken != null)
                Broken(broken, tryAgain: _again)
              else if (_job != null)
                const GreyShape(hasCard: false),
              if (_wrong case final wrong?) Semantics(liveRegion: true, child: Note(wrong)),
              if (!_it.canUndo)
                for (final said in _it.notes) Note(said)
              else if (!(broken?.damaged ?? false))
                OutlinedButton(
                  onPressed: _undoing ? null : () => unawaited(_undo()),
                  child: Text(_undoing ? 'Undoing…' : 'Undo'),
                ),
              if (brought != null) NotesOf(brought),
            ],
          ],
        ),
      );
    },
  );
}
