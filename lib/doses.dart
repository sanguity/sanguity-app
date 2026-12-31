/// Today's doses as a person logs them: one for the person's Overview and Medications together, so that one ticked on either
/// is ticked on the other, and every rule here holds for both.
///
///   - Nothing looks logged before the engine says that it is: until then the row says "Saving…".
///   - One tap logs one dose. It has a mark of its own, which goes with it if it has to be sent again, and says which doses the
///     person was shown. A second tap right after the first is let go of, as is one just as the rows have changed. One where
///     another row was just now never gets here (screens/steady.dart).
///   - One whose time is some way ahead is asked about first: the engine logs it only once the person says that they took it.
///     Two such questions come one after the other.
///   - They're sent one at a time, so that each tells the engine of the ones before it.
///   - What's said at a row goes once the row isn't as it was when that was said, or the row is tapped again. That something
///     was done goes with another dose of the medication too; that it wasn't done stays, as it still wasn't, and is a note
///     once the row itself is gone.
///   - An answer that got lost says nothing of whether the dose was logged. Today is then asked for again, and shows it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'changes.dart';
import 'meds.dart';
import 'told.dart';

/// Said where a dose for later wasn't logged, and nobody was there any more to be asked whether it was taken now.
const forLaterSaid = 'Nothing was logged. That dose is for later today.';

/// So long a second tap still belongs to the first.
const justNow = Duration(seconds: 1);

/// What takes no tap for a moment.
class Held {
  final _held = <Object, Timer>{};

  void hold(Object what) {
    _held.remove(what)?.cancel();
    _held[what] = Timer(justNow, () => _held.remove(what));
  }

  bool holds(Object what) => _held.containsKey(what);

  void dispose() {
    for (final timer in _held.values) {
      timer.cancel();
    }
    _held.clear();
  }
}

/// What's said at a row, the [row] as it was then and the [day]; whether it's of something that [failed], and whether it's
/// true [alone], whatever becomes of the medication's other doses.
typedef _Said = ({String said, TodaysDose row, String day, bool failed, bool alone});

class _Tap {
  _Tap(this.dose, this.state, this.at, {this.isSure = false});
  final String state;
  final TodaysDose dose;
  final String? at;

  /// Whether the person said that they took it, though its time is some way ahead.
  final bool isSure;
  final once = Meds.newOnce();

  /// As it was sent, the first time.
  Map<String, Object?>? sent;

  bool isAgain(_Tap last) => state == last.state && at == last.at && listEquals(dose.seen, last.dose.seen);
}

/// There's no answer, as nobody waits for one any more.
class NotNeeded implements Exception {
  const NotNeeded();
}

class Doses extends ChangeNotifier {
  /// [_told] is where that's said which has no row to be said at.
  Doses(this._meds, this._told, this._around) {
    _told.addListener(_heard);
    _around.addListener(_heard);
  }
  final Meds _meds;
  final ToldList _told;

  /// Tells of the records' other changes.
  final Changes _around;

  /// Asks the person whether they took the dose of [row] now, in the engine's words; null: nobody can be asked.
  Future<bool> Function(TodaysDose row, String said)? asks;

  /// null: not there yet, or [broken].
  MedList? get list => _list;
  MedList? _list;

  /// Today as the Overview has it; null: not there.
  TodayInShort? get short => _short;
  TodayInShort? _short;

  /// Those that show doses, to ask anew once all that was sent is answered: what's left of a supply goes by them, and an
  /// answer can have got lost.
  final shownBy = <VoidCallback>{};

  /// Told once the engine has said that a dose is logged, and as what: "taken", "late" or "skipped"; and whether that was
  /// all of the day, which it wasn't before.
  final loggedBy = <void Function(String state, {required bool completes})>{};

  Meds get meds => _meds;

  /// The row as it is now, on either tab, of the day last heard of.
  TodaysDose? _row(String id) => [
    for (final today in [_short?.today, _list?.today])
      if (today != null && today.day == _told.day) ?today.row(id),
  ].firstOrNull;

  /// Why there's nothing to show.
  Failure? get broken => _broken;
  Failure? _broken;

  final _saving = <String>{};
  final _said = <String, _Said>{};
  final _lost = <String, _Tap>{}; // whose answer never came, by row
  final _logged = <String, Set<int>>{}; // by medication, what was logged from here
  final _held = Held();
  Future<void> _last = Future.value(), _questions = Future.value();
  int _heardOf = 0;

  /// Another number after any change of the doses or of what they go by, so that an answer from before one isn't shown after
  /// it: all that [Meds] changed, on whichever screen, and all that was told of.
  int get _changes => _meds.changes + _heardOf;
  void _heard() => _heardOf++;
  int _onTheirWay = 0;
  bool _asking = false, _again = false, _disposed = false;
  var _asked = Completer<bool>();

  /// Whether the row's dose is on its way.
  bool saves(String row) => _saving.contains(row);

  /// What there's to say at the row.
  String? saidAt(String row) => _said[row]?.said;

  /// Whether that's of something that wasn't done, or maybe not.
  bool failedAt(String row) => _said[row]?.failed ?? false;

  /// Asks for it all again. It's done once the answer is there that comes after this: whether that's a list, and shown.
  Future<bool> ask() async {
    if (_asking) {
      _again = true;
      return _asked.future;
    }
    _asking = true;
    _asked = Completer();
    var isShown = false;
    try {
      do {
        _again = isShown = false;
        if (_onTheirWay == 0) await _meds.isStill;
        final before = _changes;
        MedList? now;
        Failure? failure;
        try {
          now = await _asLongAsNow();
        } catch (error) {
          failure = Failure(error);
        }
        if (_disposed) return false;
        if (_changes != before || _onTheirWay > 0) {
          _again = _onTheirWay == 0; // else it's asked for once those are answered
          continue;
        }
        final was = _list, shortWas = _short;
        if (now != null) _short = _short?.asOf(now.today);
        if (now != null &&
            (_broken != null ||
                was != null && !was.today.same(now.today) ||
                shortWas != null && !shortWas.today.same(_short!.today))) {
          _held.hold(_all);
        }
        _broken = failure;
        _list = now;
        isShown = now != null;
        if (now != null) {
          _told.day = now.today.day;
          _forget(now.today);
        }
        notifyListeners();
        if (now != null) unawaited(_lookForGone(now));
      } while (_again);
    } finally {
      _asking = false;
      _asked.complete(isShown);
    }
    return isShown;
  }

  /// What was said of a medication goes with it: a file it came from can have been taken back meanwhile.
  Future<void> _lookForGone(MedList now) async {
    final there = {for (final med in now.now.rows) med.key, for (final med in now.ended.rows) med.key};
    for (final key in _told.ofMeds.difference(there)) {
      try {
        await _meds.page(key); // the list comes a part at a time
      } catch (error) {
        if (Failure(error).isGone) _told.gone(key);
      }
    }
  }

  /// What the Overview has just been told of them; null: it shows none. [moved]: whether its rows may be elsewhere now.
  void putShort(TodayInShort? short, {required bool moved}) {
    if (_disposed) return;
    final were = [_short?.today, if (short?.isWhole ?? false) _list?.today].nonNulls;
    if (moved || short != null && were.any((it) => !it.same(short.today))) _held.hold(_all);
    _short = short;
    if (short != null) {
      _told.day = short.today.day;
      if (short.isWhole) _list = _list?.copyWith(today: short.today);
      _forget(short.today, isWhole: short.isWhole);
    }
    notifyListeners();
  }

  /// What [ask] comes to, asked for again where a dose was logged or taken back meanwhile: it can be from before that.
  /// Not once it isn't needed any more: throws [NotNeeded] then, or gives what came.
  Future<T> settled<T>(Future<T> Function() ask, {required bool Function() isNeeded}) async {
    while (true) {
      while (_onTheirWay > 0 || _meds.isChanging) {
        await _last;
        await _meds.isStill;
      }
      if (!isNeeded()) throw const NotNeeded(); // a newer question waited for the same
      final before = _changes;
      bool counts() => _disposed || !isNeeded() || _changes == before && _onTheirWay == 0;
      try {
        final now = await ask();
        if (counts()) return now;
      } catch (_) {
        if (counts()) rethrow;
      }
    }
  }

  static const _all = 'all';

  /// With as many of the medications as there were, so that a page scrolled down stays where it is.
  Future<MedList> _asLongAsNow() async {
    final was = _list;
    var all = await _meds.list();
    while (was != null && all.now.next != null && all.now.rows.length < was.now.rows.length) {
      all = all.copyWith(now: all.now.and((await _meds.list({'now': '${all.now.next}'})).now));
    }
    while (was != null && all.ended.next != null && all.ended.rows.length < was.ended.rows.length) {
      all = all.copyWith(ended: all.ended.and((await _meds.list({'ended': '${all.ended.next}'})).ended));
    }
    return all;
  }

  /// The medications that follow, of those taken now. Throws what the engine's answer does.
  Future<void> moreNow() =>
      _more('now', (all) => all.now.next, (all, more) => all.copyWith(now: all.now.and(more.now)));

  Future<void> moreEnded() =>
      _more('ended', (all) => all.ended.next, (all, more) => all.copyWith(ended: all.ended.and(more.ended)));

  Future<void> _more(String what, Object? Function(MedList) next, MedList Function(MedList, MedList) and) async {
    final from = _list == null ? null : next(_list!);
    if (from == null) return;
    final more = await _meds.list({what: '$from'});
    final now = _list;
    if (_disposed || now == null || next(now) != from) return;
    _list = and(now, more);
    notifyListeners();
  }

  /// The row's dose logged as [state], at the time [at] if one was given. [row] is as it was shown at the tap.
  /// [meant]: chosen from a list, so it's no second tap of one before.
  void log(TodaysDose row, String state, {String? at, bool meant = false}) {
    if (_letGo(row.id, meant)) return;
    var tap = _Tap(row, state, at);
    final lost = _lost[row.id];
    if (lost != null && tap.isAgain(lost)) tap = lost;
    _send(row, () => _log(tap));
  }

  /// The logged dose [id] of the row taken back.
  void undo(TodaysDose row, int id, {bool meant = false}) {
    if (_letGo(row.id, meant)) return;
    _send(row, () async {
      try {
        final done = await _meds.undo(id);
        _told
          ..done()
          ..forget(id);
        _take(done.today);
        _say(row, done.said);
      } catch (error) {
        if (Failure(error).refused) _told.forget(id); // it isn't there any more
        rethrow;
      }
    });
  }

  /// Whether what a person has just chosen for [row] is of a list that's gone: another day's, or with something else logged
  /// there. Then nothing is done, and they're told.
  bool isGone(TodaysDose row, {bool undoes = false}) {
    if (_disposed) return true;
    if (row.isLoggedAs(_row(row.id))) return false;
    _told.failed(undoes ? "Nothing was taken back. The day's list has changed." : nothingLogged, row.med);
    return true;
  }

  bool _letGo(String row, bool meant) =>
      _saving.contains(row) || !meant && (_held.holds(row) || _held.holds(_all)) || _disposed;

  void _send(TodaysDose dose, Future<void> Function() what) {
    final row = dose.id;
    _saving.add(row);
    _said.remove(row);
    _onTheirWay++;
    notifyListeners();
    _last = _last.then((_) async {
      String? asked;
      try {
        await what();
      } catch (error) {
        final failure = Failure(error);
        if (failure.refused) _lost.remove(row);
        asked = failure.asksEarly ? failure.said : null;
        if (failure.today case final today?) {
          final list = _list?.today, short = _short?.today;
          _take(today);
          // The rows say something else than the person saw
          final isSame = (list?.same(_list!.today) ?? true) && (short?.same(_short!.today) ?? true);
          if (!_disposed && !isSame) _held.hold(_all);
        }
        if (asked == null) _say(dose, failure.said, failed: true, alone: !failure.isForOthers);
      }
      _onTheirWay--;
      _saving.remove(row);
      if (asked case final said?) _questions = _questions.then((_) => _ask(dose, said));
      if (_disposed) {
        if (_onTheirWay == 0) _told.changed(); // the person's list may be on the screen again, read before this
        return;
      }
      _held.hold(row);
      notifyListeners();
      if (_onTheirWay > 0) return;
      for (final ask in [...shownBy]) {
        ask();
      }
    });
  }

  /// Whether [dose] was taken now, though it's for later. A yes sends it anew; a no leaves the row as it is. It can have waited for
  /// the question before: what's out of date by then isn't asked.
  Future<void> _ask(TodaysDose dose, String said) async {
    if (_disposed || asks == null) return _told.failed(forLaterSaid, dose.med);
    if (isGone(dose) || _saving.contains(dose.id)) return;
    if (!await asks!(dose, said) || isGone(dose) || _saving.contains(dose.id)) return;
    _send(dose, () => _log(_Tap(dose, 'taken', null, isSure: true)));
  }

  Future<void> _log(_Tap tap) async {
    final row = tap.dose.id, key = tap.dose.med.key;
    _lost[row] = tap;
    final body = tap.sent ??= {
      'dose': tap.dose.id,
      'state': tap.state,
      'seen': {...tap.dose.seen, ...?_logged[key]}.toList(),
      'at': ?tap.at,
      if (tap.isSure) 'early': true,
    };
    final done = await _meds.log(jsonDecode(jsonEncode(body)) as Map<String, Object?>, once: tap.once);
    _lost.remove(row);
    (_logged[key] ??= {}).add(done.id);
    _told.done();
    final wasAll = _short?.isAllDone ?? false;
    _take(done.today);
    if (tap.at != null) _say(tap.dose, done.said); // else the row itself says all of it
    if (_disposed) return;
    final completes = !wasAll && (_short?.isAllDone ?? false);
    for (final tell in [...loggedBy]) {
      tell(tap.state, completes: completes);
    }
  }

  void _take(Today today) {
    if (_disposed) return;
    _told.day = today.day;
    _list = _list?.copyWith(today: today);
    _short = _short?.asOf(today);
    _unsay(today);
  }

  void _say(TodaysDose dose, String said, {bool failed = false, bool alone = false}) {
    final row = _disposed ? null : _row(dose.id);
    if (row != null) {
      _said[dose.id] = (said: said, row: row, day: _told.day!, failed: failed, alone: alone);
    } else if (failed) {
      _told.failed(said, dose.med);
    }
  }

  /// Not [isWhole]: a row that isn't there may be all the same, as it was.
  void _unsay(Today today, {bool isWhole = true}) {
    final homeless = <_Said>[];
    _said.removeWhere((id, it) {
      final row = today.row(id);
      if (row == null && !isWhole && it.day == today.day) return false;
      if (row == null && it.failed) homeless.add(it);
      return row == null || !(it.alone ? it.row.isLoggedAs(row) : it.row.isShownAs(row));
    });
    for (final it in homeless) {
      _told.failed(it.said, it.row.med, on: it.day);
    }
  }

  /// What was said of rows that aren't as they were, and the taps that may have come through.
  void _forget(Today today, {bool isWhole = true}) {
    _unsay(today, isWhole: isWhole);
    _lost.removeWhere((id, tap) {
      final row = today.row(id);
      if (row == null) return isWhole;
      return !row.seen.every((tap.sent!['seen'] as List).contains);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _told.removeListener(_heard);
    _around.removeListener(_heard);
    _held.dispose();
    super.dispose();
  }
}
