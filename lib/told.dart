import 'package:flutter/foundation.dart';

import 'meds.dart';

/// Said where the list a dose was chosen from is another one now.
const nothingLogged = "Nothing was logged. The day's list has changed.";

/// What the engine said of one person's medications, each with whose of them it is. It stays until it's closed: it can say
/// which dose to mark Skipped. Whoever listens asks anew for what may have changed. It's kept while another person's records
/// show, for something sent before that can fail then.
class ToldList extends ChangeNotifier {
  final all = <Told>[];

  /// The engine's day, as last heard.
  String? day;

  /// The one that has just come, while the listeners are told.
  Told? news;

  /// Shows one at once over whatever of this person's is on the screen; null while none of it is.
  void Function(Told told)? over;

  /// [day] is the one it was said on; [undo] is the dose it says was logged.
  void add(String said, Med med, {required String? day, int? undo}) => _add(Told(said, med, day, undo));

  /// [med] isn't there any more, so nothing said of it before still holds.
  void removed(String said, Med med) {
    all.removeWhere((told) => told.med.key == med.key);
    add(said, med, day: null);
  }

  void _add(Told told) {
    all
      ..removeWhere((other) => other.said == told.said && other.med.key == told.med.key)
      ..add(news = told);
    notifyListeners();
    news = null;
  }

  /// Something wasn't done, or maybe not, and where it was asked for isn't there any more to say it. It's kept as any other,
  /// however what shows it at once goes away. [on]: the day it was said on, if that isn't this one.
  void failed(String said, Med med, {String? on}) {
    _add(Told(said, med, on ?? day, null, failed: true));
    over?.call(all.last);
  }

  void close(Told told) {
    all.remove(told);
    notifyListeners();
  }

  /// The dose [id] is out of the log, whoever took it out.
  void forget(int id) {
    final before = all.length;
    all.removeWhere((told) => told.undo == id);
    if (all.length != before) notifyListeners();
  }

  /// Something else was logged, or taken back.
  void changed() => notifyListeners();

  /// Takes the dose [id] back.
  Future<void> undo(Meds meds, int id, Med med) async {
    final its = all.where((told) => told.undo == id).toList();
    if (its.any((told) => told.undoing)) return;
    void are(bool undoing) {
      for (final told in its) {
        told.undoing = undoing;
      }
      notifyListeners();
    }

    are(true);
    try {
      final done = await meds.undo(id);
      forget(id);
      add(done.said, med, day: done.today.day);
    } catch (error) {
      final failure = Failure(error);
      if (failure.refused) forget(id); // it isn't there any more
      are(false);
      failed(failure.said, med);
    }
  }
}

class Told {
  Told(this.said, this.med, this.day, this.undo, {this.failed = false});
  final String said;
  final Med med;
  final String? day;
  final int? undo;

  /// Whether it's of something that wasn't done, or maybe not.
  final bool failed;
  bool undoing = false;
}
