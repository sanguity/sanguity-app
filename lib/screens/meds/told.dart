import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import '../../meds.dart';
import '../page.dart';

/// What the engine said of a change, which stays until the person closes it: it can say which dose to mark Skipped. It's one
/// person's, on their tab and on a medication's page over it. Whoever listens shows what may have changed anew.
class ToldList extends ChangeNotifier {
  ToldList(this._meds);
  final Meds _meds;
  final all = <Told>[];

  /// Whether the last of them has just come.
  bool isNews = false;

  /// [undo] is the dose it says was logged.
  void add(String said, {int? undo}) {
    all
      ..removeWhere((told) => told.said == said)
      ..add(Told(said, undo));
    isNews = true;
    notifyListeners();
    isNews = false;
  }

  void close(Told told) {
    all.remove(told);
    notifyListeners();
  }

  /// Takes the dose [id] back; [told], which said that it was logged, goes with it.
  Future<void> undo(int id, [Told? told]) async {
    if (told?.undoing ?? false) return;
    told?.undoing = true;
    notifyListeners();
    try {
      final done = await _meds.undo(id);
      all.remove(told);
      add(done.said);
    } catch (error) {
      final failure = Failure(error);
      if (failure.refused) all.remove(told); // it isn't there any more
      told?.undoing = false;
      add(failure.said);
    }
  }
}

class Told {
  Told(this.said, this.undo);
  final String said;
  final int? undo;
  bool undoing = false;
}

/// All that was said, each with a way to close it.
class ToldNotes extends StatelessWidget {
  const ToldNotes(this.told, {super.key});
  final ToldList told;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      for (final it in told.all)
        Group(
          key: ObjectKey(it),
          padding: const EdgeInsets.fromLTRB(Look.edge, 14, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(padding: const EdgeInsets.only(right: 8), child: Said(it.said)),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  if (it.undo case final id?)
                    TextButton(
                      onPressed: it.undoing ? null : () => unawaited(told.undo(id, it)),
                      child: const Text('Undo'),
                    ),
                  TextButton(onPressed: () => told.close(it), child: const Text('OK')),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}
