import 'dart:async';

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

/// The Labs tab: each lab's latest result, by panel.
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

  bool get _isTab => widget.place.tab == FrameTab.labs;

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
    if (ModalRoute.of(context)?.isCurrent ?? true) _shown = now.newest;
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
    FrameTab.labs.said,
    child: ListenableBuilder(
      listenable: _list,
      builder: (context, _) {
        final now = _list.now;
        final isEmpty = now != null && now.groups.isEmpty && _list.show == Show.all;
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

  List<Widget> _all(LabList now, {required bool isEmpty}) => [
    if (now.said case final said?) _one(Whole(said)),
    if (now.noneSaid case final said?) _one(isEmpty ? Heading(said, small: true) : Whole(said)),
    if (isEmpty) ...[_one(const Text('Lab results in the records you add show here.')), _one(const AddRecords())],
    for (final group in now.groups) _GroupOf(group, _open),
    if (now.goesOn) _one(RestOf(_list)),
  ];
}

/// The labs that [show] lists.
class _ShownLabs extends ShownPages<LabList> {
  _ShownLabs(super.lock, this._labs);
  final Labs _labs;

  Show get show => _show;
  Show _show = Show.all;

  /// Of the last list, also while another is on its way; empty over an error.
  Map<Show, int>? get counts => _counts;
  Map<Show, int>? _counts;

  @override
  Future<LabList> first() => _labs.list(show);
  @override
  bool goesOn(LabList here) => here.goesOn;
  @override
  Future<LabList> withNext(LabList here) => _labs.listAnd(show, here);

  void choose(Show show) {
    _show = show;
    unawaited(anew());
  }

  @override
  void put(LabList? now, Failure? broken) {
    if (now != null) _counts = now.counts;
    if (broken != null && _counts != null) _counts = const {};
    super.put(now, broken);
  }
}

/// A card with a panel's labs, under its name.
class _GroupOf extends StatelessWidget {
  const _GroupOf(this.group, this.open);
  final LabGroup group;
  final void Function(LabRow row) open;

  @override
  Widget build(BuildContext context) {
    final name = group.name, before = name == null ? 0 : 1;
    return LongGroup(
      padding: EdgeInsets.only(top: name == null ? 4 : Look.edge, bottom: 4),
      count: group.rows.length + before,
      row: (context, index) {
        if (index < before) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4),
            child: Heading(name!, small: true),
          );
        }
        final row = group.rows[index - before];
        return Lined(
          key: ValueKey(row.id),
          isFirst: index == before,
          child: ValueRow.ofLab(context, row, onTap: () => open(row)),
        );
      },
    );
  }
}
