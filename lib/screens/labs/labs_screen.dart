import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../asks.dart';
import '../../day_watch.dart';
import '../../engine/engine.dart';
import '../../labs.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../opening.dart' show Profile;
import '../../phone/phone.dart';
import '../frame.dart';
import '../long.dart';
import '../page.dart';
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
    required this.watch,
    required this.phone,
  });
  final Engine engine;
  final Profile profile;
  final Place place;
  final Lock lock;
  final DayWatch watch;
  final Phone phone;

  @override
  State<LabsScreen> createState() => _LabsScreenState();
}

class _LabsScreenState extends State<LabsScreen> with WidgetsBindingObserver {
  late final _labs = Labs(widget.engine, widget.profile.id);
  late final _list = Asks(
    widget.lock,
    () => _labs.list(_show),
    (until) => until.goesOn,
    (until) => _labs.listAnd(_show, until),
  );
  final _scroll = ScrollController();
  Show _show = Show.all;
  Map<Show, int>? _counts; // of the last list, for while another is on its way; empty over an error
  int? _shown; // the newest there was in the list that was on the screen, until that's told
  late bool _isHere;

  bool get _isTab => widget.place.tab == FrameTab.labs;

  @override
  void initState() {
    super.initState();
    _isHere = _isTab;
    WidgetsBinding.instance.addObserver(this);
    widget.watch.addListener(_again);
    widget.place.addListener(_moved);
    _list.addListener(_came);
    unawaited(_list.again());
  }

  @override
  void dispose() {
    _leave();
    WidgetsBinding.instance.removeObserver(this);
    widget.watch.removeListener(_again);
    widget.place.removeListener(_moved);
    _list.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _again() => unawaited(_list.again());

  void _came() {
    if (_list.now case final now?) _counts = now.counts;
    if (_list.broken != null && _counts != null) _counts = const {};
    _look();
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
    if (_isHere) return _look();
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
    setState(() => _show = show);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_list.anew());
  }

  Future<void> _open(LabRow row) async {
    await RecordPage.push(
      context,
      profile: widget.profile,
      page: (profile) => LabPage(
        profile: profile,
        name: row.name,
        labKey: row.key,
        labs: _labs,
        lock: widget.lock,
        watch: widget.watch,
        phone: widget.phone,
      ),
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
        final isEmpty = now != null && now.groups.isEmpty && _show == Show.all;
        return AsksAsScrolled(
          _list,
          child: LongPage(
            key: const PageStorageKey('labs'),
            controller: _scroll,
            parts: [
              if (_counts case final counts? when !isEmpty)
                _one(
                  Choices(
                    'shows',
                    of: {
                      for (final show in Show.values) show: [show.said, ?counts[show]].join(' '),
                    },
                    chosen: _show,
                    choose: _choose,
                  ),
                ),
              ...switch ((now, _list.broken)) {
                (final now?, _) => _all(now, isEmpty: isEmpty),
                (_, final broken?) => [_one(Broken(broken.said, tryAgain: _tryAgain))],
                _ => [_one(const Waiting())],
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
    if (now.said case final said?) _one(Text(said)),
    if (now.noneSaid case final said?) _one(isEmpty ? Heading(said, small: true) : Text(said)),
    if (isEmpty) _one(const Text('Lab results in the records you add show here.')),
    for (final group in now.groups) _GroupOf(group, _open),
    if (now.goesOn) _one(RestOf(_list)),
  ];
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
