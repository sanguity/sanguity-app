import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../../changes.dart';
import '../../engine/answer.dart';
import '../../engine/engine.dart';
import '../../labs.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../opening.dart' show Profile;
import '../../phone/phone.dart';
import '../../shown.dart';
import '../adding/add_sheet.dart' show AddRecords;
import '../frame.dart';
import '../page.dart';
import '../shape.dart';
import '../timeline/card.dart';
import '../whole.dart';
import 'lab_page.dart';
import 'parts.dart';
import 'value_row.dart';

/// Labs: each lab's latest result, those outside their range first, and the others by panel.
///
/// What's new stays so until the person leaves: for another tab or profile, or as the app is put away. The engine is told
/// then, once, of the profile the list is of, and only of a list that was on the screen.
class LabsScreen extends StatefulWidget {
  const LabsScreen({
    super.key,
    required this.engine,
    required this.profile,
    required this.place,
    required this.lock,
    required this.changes,
    required this.phone,
  });
  final Engine engine;
  final Profile profile;
  final Place place;
  final Lock lock;
  final Changes changes;
  final Phone phone;

  @override
  State<LabsScreen> createState() => _LabsScreenState();
}

class _LabsScreenState extends State<LabsScreen> with WidgetsBindingObserver {
  late final _labs = Labs(widget.engine, widget.profile.id);
  late final _list = _ShownLabs(widget.lock, _labs);
  final _scroll = ScrollController();
  int? _shown; // the newest there was in the list that was on the screen, until that's told
  late bool _isHere;
  bool _toldMeanwhile = false;

  bool get _isTab => widget.place.spot == RecordsPage.labs;

  @override
  void initState() {
    super.initState();
    _isHere = _isTab;
    WidgetsBinding.instance.addObserver(this);
    widget.changes.addListener(_told);
    widget.place.addListener(_moved);
    _list.addListener(_look);
    unawaited(_list.again());
  }

  @override
  void dispose() {
    _leave();
    WidgetsBinding.instance.removeObserver(this);
    widget.changes.removeListener(_told);
    widget.place.removeListener(_moved);
    _list.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _again() => unawaited(_list.again());

  /// The records or the days may be others. It's asked at once, on any tab, and once more as they come back to this one.
  void _told() {
    if (!_isHere) _toldMeanwhile = true;
    _again();
  }

  /// Once it's drawn: whether the list is on the screen, not under another tab, a page or the lock.
  void _look() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final now = _list.now;
    if (!mounted || now == null || !_isTab || widget.lock.state != LockState.open) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _shown = now.list.newest;
  });

  void _moved() {
    if (_isTab == _isHere) return;
    _isHere = _isTab;
    if (_isHere) {
      if (_toldMeanwhile) _again();
      _toldMeanwhile = false;
      return _look();
    }
    _leave();
    _again(); // so that nothing is New once they're back
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // (inactive is no leaving: a call or the notifications are over it)
    if (state != AppLifecycleState.resumed && state != AppLifecycleState.inactive) _leave();
  }

  void _leave() {
    final shown = _shown;
    if (shown == null) return;
    _shown = null;
    _labs.leave(shown);
  }

  void _choose(Show show) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _list.choose(show);
  }

  Future<void> _open(LabRow row) async {
    await LabPage.open(
      context,
      profile: widget.profile,
      name: row.name,
      labKey: row.key,
      labs: _labs,
      lock: widget.lock,
      changes: widget.changes,
      phone: widget.phone,
    );
    if (mounted) _again(); // it may be gone, as its page said
  }

  @override
  Widget build(BuildContext context) => Named(
    RecordsPage.labs.said,
    child: ListenableBuilder(
      listenable: _list,
      builder: (context, _) {
        final now = _list.now;
        final isEmpty = now != null && now.list.groups.isEmpty && _list.show == Show.all;
        return AsksAsScrolled(
          _list,
          child: LongPage(
            key: const PageStorageKey('labs'),
            controller: _scroll,
            parts: [
              if (_list.counts case final counts? when !isEmpty)
                _one(
                  Choices(
                    'shows',
                    of: {
                      for (final show in Show.values) show: [show.said, ?counts[show]].join(' '),
                    },
                    chosen: _list.show,
                    choose: _choose,
                  ),
                ),
              ...switch ((now, _list.broken)) {
                (final now?, _) => _all(now, isEmpty: isEmpty),
                (_, final broken?) => [_one(Broken(broken, tryAgain: _tryAgain))],
                _ => [_one(Comes(_list, lines: 6))],
              },
            ],
          ),
        );
      },
    ),
  );

  void _tryAgain() => unawaited(_list.anew());

  static Widget _one(Widget part) => SliverToBoxAdapter(child: part);

  List<Widget> _all(_Listed all, {required bool isEmpty}) {
    final (list: now, :outside) = all;
    final first = {for (final row in outside) row.lab.id};
    return [
      if (now.said case final said?) _one(Whole(said)),
      if (now.noneSaid case final said?) _one(isEmpty ? Heading(said, small: true) : Whole(said)),
      if (isEmpty) ...[_one(const Text('Lab results in the records you add show here.')), _one(const AddRecords())],
      if (outside.isNotEmpty) _GroupOf(key: const ValueKey('outside'), Show.outside.said, outside, _open),
      for (final group in now.groups)
        if ([
              for (final lab in group.rows)
                if (!first.contains(lab.id)) (lab: lab, panel: null),
            ]
            case final List<_Row> rows when rows.isNotEmpty)
          // The one group there is has no name, and here it isn't the only one
          _GroupOf(group.name ?? (first.isEmpty ? null : 'Other labs'), rows, _open),
      if (now.goesOn) _one(RestOf(_list)),
    ];
  }
}

/// A list, and the rows of it that are outside their range, which come first there. None of those: it's all by panel.
typedef _Listed = ({LabList list, List<_Row> outside});

/// A lab's row; in the card of those outside their range with its panel's name, where it has one.
typedef _Row = ({LabRow lab, String? panel});

/// The labs that [show] lists.
class _ShownLabs extends ShownPages<_Listed> {
  _ShownLabs(super.lock, this._labs);
  final Labs _labs;

  Show get show => _show;
  Show _show = Show.all;

  /// Of the last list, also while another is on its way; empty over an error.
  Map<Show, int>? get counts => _counts;
  Map<Show, int>? _counts;

  @override
  Future<_Listed> first() async {
    final show = this.show, list = await _labs.list(show);
    return (list: list, outside: show == Show.all ? await _outsideOf(list) : const <_Row>[]);
  }

  /// Those the engine lists as outside, which a lab's row has the same id in. Only all of them, and of the same records as
  /// [all]: else none, as a lab could be missing or be shown as it was.
  Future<List<_Row>> _outsideOf(LabList all) async {
    if (all.counts[Show.outside] == 0) return const [];
    try {
      final its = await _labs.list(Show.outside);
      if (its.goesOn || its.newest != all.newest || !mapEquals(its.counts, all.counts)) return const [];
      return [
        for (final group in its.groups)
          for (final lab in group.rows) (lab: lab, panel: group.name),
      ];
    } catch (_) {
      return const []; // each has its flag in the list too
    }
  }

  @override
  bool goesOn(_Listed here) => here.list.goesOn;
  @override
  Future<_Listed> withNext(_Listed here) async => (list: await _labs.listAnd(show, here.list), outside: here.outside);

  void choose(Show show) {
    _show = show;
    unawaited(anew());
  }

  @override
  void put(_Listed? now, Failure? broken) {
    if (now != null) _counts = now.list.counts;
    if (broken != null && _counts != null) _counts = const {};
    super.put(now, broken);
  }
}

/// A card with some labs, under a name if they have one.
class _GroupOf extends StatelessWidget {
  const _GroupOf(this.name, this.rows, this.open, {super.key});
  final String? name;
  final List<_Row> rows;
  final void Function(LabRow row) open;

  @override
  Widget build(BuildContext context) {
    final name = this.name, before = name == null ? 0 : 1;
    return LongGroup(
      key: key,
      padding: EdgeInsets.only(top: name == null ? 4 : Look.edge, bottom: 4),
      count: rows.length + before,
      row: (context, index) {
        if (index < before) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4),
            child: Heading(name!, small: true),
          );
        }
        final (:lab, :panel) = rows[index - before];
        return Lined(
          key: ValueKey(lab.id),
          isFirst: index == before,
          child: ValueRow.ofLab(context, lab, panel: panel, onTap: () => open(lab)),
        );
      },
    );
  }
}
