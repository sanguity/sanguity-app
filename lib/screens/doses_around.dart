import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../changes.dart';
import '../doses.dart';
import '../engine/engine.dart';
import '../meds.dart';
import '../opening.dart' show Profile;
import '../reminders.dart';
import '../told.dart';
import 'frame.dart';
import 'meds/told.dart';
import 'question.dart';
import 'whole.dart';

/// Around one person's tabs: their doses, which the Overview and Medications both log here. What wasn't done, and has no row
/// any more to be said at, is said over whichever tab shows.
class DosesAround extends StatefulWidget {
  const DosesAround({
    super.key,
    required this.engine,
    required this.profile,
    required this.changes,
    required this.reminders,
    required this.told,
    required this.child,
  });
  final Engine engine;
  final Profile profile;
  final Changes changes;
  final Reminders reminders;
  final ToldList told;

  /// The tabs.
  final Widget child;

  /// From a tab. It's the same as long as that is there.
  static Doses of(BuildContext context) => context.getInheritedWidgetOfExactType<_DosesScope>()!.doses;

  @override
  State<DosesAround> createState() => _DosesAroundState();
}

class _DosesAroundState extends State<DosesAround> {
  late final _told = widget.told;
  late final _doses = Doses(
    Meds(widget.engine, widget.profile.id, doseChanged: widget.reminders.changed),
    _told,
    widget.changes,
  );

  @override
  void initState() {
    super.initState();
    _told.over = _tell;
    _doses.asks = _askWhether;
  }

  /// Over whatever is open, as [_tell]: the answer can come once another page is.
  Future<bool> _askWhether(TodaysDose row, String said) => Question.ask(
    context,
    title: said,
    about: [row.name],
    does: 'Yes, I took it',
    not: 'No',
    isLate: true, // a second tap on the box isn't a yes
    isAsked: true,
  );

  @override
  void dispose() {
    if (_told.over == _tell) _told.over = null;
    _doses.dispose();
    super.dispose();
  }

  /// Over whatever is open, as the row or the form it's about is gone. Only OK closes the note as well.
  void _tell(Told it) => unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false, // the tap was meant for what was there before
      routeSettings: OpenPages.told,
      builder: (context) => Notice(
        title: it.med.name,
        about: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [Whole(it.said), ?saidOn(context, _told, it)],
        ),
        closed: () => _told.close(it),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => _DosesScope(_doses, child: widget.child);
}

class _DosesScope extends InheritedWidget {
  const _DosesScope(this.doses, {required super.child});
  final Doses doses;

  @override
  bool updateShouldNotify(_DosesScope old) => false;
}
