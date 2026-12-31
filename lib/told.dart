import 'package:flutter/foundation.dart';

import 'meds.dart';

/// Said where the list a dose was chosen from is another one now.
const nothingLogged = "Nothing was logged. The day's list has changed.";

/// What was done with a medication: [itself] is what a person typed of it.
enum Did { dose, schedule, itself }

/// How long what's said of something done stays, if nobody closes it before.
enum Till {
  /// Until the next thing is done with any medication, or another day comes: it says no more than what was done.
  next,

  /// It asks for a schedule: until that medication has one or is changed, or another day comes.
  schedule,

  /// Until it's closed: it can say which dose to mark Skipped, or that two lines give doses on the same days, and nobody here
  /// can tell when that was seen to.
  closed,
}

/// The engine's words for a schedule saved with nothing more to say of it. (Should it ever say it otherwise, that stays until
/// it's closed.)
const scheduleSavedSaid = 'Schedule saved.';

/// What the engine said of one person's medications, each with whose of them it is, for as long as it's [Till]. That something
/// wasn't done, or maybe not, stays until it's closed. Whoever listens asks anew for what may have changed. It's kept while
/// another person's records show, for something sent before that can fail then.
class ToldList extends ChangeNotifier {
  final all = <Told>[];

  /// The engine's day, as last heard. On another one, what was only news goes. (Whoever sets it draws the list anew.)
  String? get day => _day;
  String? _day;
  set day(String? now) {
    if (now == null) return;
    _day = now;
    all.removeWhere((told) => told.till != Till.closed && (told._since ??= now) != now);
  }

  /// The one that has just come, while the listeners are told.
  Told? news;

  /// Shows one at once over whatever of this person's is on the screen; null while none of it is.
  void Function(Told told)? over;

  /// Something was done. [day] is the one it was said on, if it has to say so; [undo] is the dose it says was logged; [line] is
  /// the one of the schedule, and [isOff] whether that gives no doses any more: without a [line] none of the medication's does.
  void add(
    String said,
    Med med, {
    required String? day,
    required Did did,
    Till till = Till.closed,
    int? undo,
    int? line,
    bool isOff = false,
    bool isTaking = false,
  }) {
    done();
    all.removeWhere((it) {
      if (it.med.key != med.key) return false;
      return it.till == Till.schedule && did != Did.dose ||
          isOff && it.did == Did.schedule && (line == null || it.line == line) ||
          // What became of its schedule, said anew
          did == Did.itself && it.did == Did.itself && till == Till.closed;
    });
    _add(Told(said, med, day, undo: undo, did: did, till: till, line: line, isTaking: isTaking));
  }

  /// Its page was left, or with no [med] Medications as a whole. That something was done with its schedule goes, if a person saw
  /// it there and it says no more than that; what can ask for something stays, as nobody here can tell when that was seen to.
  /// (It tells nobody.)
  void left([Med? med]) => all.removeWhere(
    (told) =>
        told.wasSeen && told.did == Did.schedule && told.till == Till.next && (med == null || told.med.key == med.key),
  );

  /// The medications that something done is said of, but for the doses, which are in the log whatever becomes of it.
  Set<String> get ofMeds => {
    for (final told in all)
      if (told._goesWithIt) told.med.key,
  };

  /// The medication [key] isn't in the records any more.
  void gone(String key) {
    final before = all.length;
    all.removeWhere((told) => told._goesWithIt && told.med.key == key);
    if (all.length != before) notifyListeners();
  }

  /// The medications that are said to be marked as stopped, or as started again.
  Set<String> get takings => {
    for (final told in all)
      if (told.isTaking) told.med.key,
  };

  /// That these were marked so was undone, or may have been.
  void takingUndone(Set<String> keys) {
    final before = all.length;
    all.removeWhere((told) => told.isTaking && keys.contains(told.med.key));
    if (all.length != before) notifyListeners();
  }

  /// Something was done with a medication, wherever it's said: what was only news of the last thing goes. (It tells nobody.)
  void done() => all.removeWhere((told) => told.till == Till.next);

  /// Something may have been done, and the person is told to look.
  void unsure(String said, Med med) => _add(Told(said, med, day));

  /// [med] isn't there any more, so nothing said of it before still holds.
  void removed(String said, Med med) {
    all.removeWhere((told) => told.med.key == med.key);
    done();
    _add(Told(said, med, null, did: Did.itself, till: Till.next, isRemoval: true));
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
    _add(Told(said, med, on ?? day, failed: true));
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
      add(done.said, med, day: done.today.day, did: Did.dose, till: Till.next);
    } catch (error) {
      final failure = Failure(error);
      if (failure.refused) forget(id); // it isn't there any more
      are(false);
      failed(failure.said, med);
    }
  }
}

class Told {
  Told(
    this.said,
    this.med,
    this.day, {
    this.undo,
    this.did,
    this.till = Till.closed,
    this.line,
    this.failed = false,
    this.isRemoval = false,
    this.isTaking = false,
  });
  final String said;
  final Med med;
  final String? day;
  final int? undo, line;

  /// null: nobody knows, or nothing.
  final Did? did;
  final Till till;

  /// Whether it's of something that wasn't done, or maybe not.
  final bool failed;

  /// Whether it says that the medication itself was removed.
  final bool isRemoval;

  /// Whether it says that the medication was marked as stopped, or as started again.
  final bool isTaking;

  /// Whether it was on the screen, with nothing over it.
  bool wasSeen = false;
  bool undoing = false;

  bool get _goesWithIt => !isRemoval && (did == Did.schedule || did == Did.itself);

  /// The day it's news on: the first that's heard of, as the one known when it was said can be over.
  late String? _since = day;
}
