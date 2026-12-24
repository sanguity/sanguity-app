/// Today's doses as a person logs them, on one person's Medications.
///
///   - Nothing looks logged before the engine says that it is: until then the row says "Saving…".
///   - One tap logs one dose. It has a mark of its own, which goes with it if it has to be sent again, and says which doses the
///     person was shown. A second tap right after the first is let go of, as is one just as the rows have changed.
///   - They're sent one at a time, so that each tells the engine of the ones before it.
///   - An answer that got lost says nothing of whether the dose was logged. Today is then asked for again, and shows it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'meds.dart';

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

class _Tap {
  _Tap(this.row, this.key, this.dose, this.state, this.at);
  final String row, key, state;
  final Dose dose;
  final String? at;
  final once = Meds.newOnce();

  /// As it was sent, the first time.
  Map<String, Object?>? sent;

  bool isAgain(_Tap last) => state == last.state && at == last.at && listEquals(dose.seen, last.dose.seen);
}

class Doses extends ChangeNotifier {
  /// [_tell] says something that has no row to be said at.
  Doses(this._meds, this._tell);
  final Meds _meds;
  final void Function(String said) _tell;

  /// null: not there yet, or [broken].
  MedList? get list => _list;
  MedList? _list;

  /// Why there's nothing to show.
  String? get broken => _broken;
  String? _broken;

  final _saving = <String>{};
  final _said = <String, String>{};
  final _lost = <String, _Tap>{}; // whose answer never came, by row
  final _logged = <String, Set<int>>{}; // by medication, what was logged from here
  final _held = Held();
  Future<void> _last = Future.value();
  int _changes = 0; // begun and ended, so that an answer from before one isn't shown after it
  int _onTheirWay = 0;
  bool _asking = false, _again = false, _disposed = false;

  /// Whether the row's dose is on its way.
  bool saves(String row) => _saving.contains(row);

  /// What there's to say at the row.
  String? saidAt(String row) => _said[row];

  /// Asks for it all again.
  Future<void> ask() async {
    if (_asking) {
      _again = true;
      return;
    }
    _asking = true;
    try {
      do {
        _again = false;
        final before = _changes;
        MedList? now;
        Failure? failure;
        try {
          now = await _asLongAsNow();
        } catch (error) {
          failure = Failure(error);
        }
        if (_disposed) return;
        if (_changes != before || _onTheirWay > 0) {
          _again = _onTheirWay == 0; // else it's asked for once those are answered
          continue;
        }
        final was = _list;
        if (now != null && (_broken != null || was != null && !was.today.same(now.today))) _held.hold(_all);
        _broken = failure?.said;
        _list = now;
        if (now != null) {
          _forget(now.today);
        }
        notifyListeners();
      } while (_again);
    } finally {
      _asking = false;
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
  void log(Dose row, String key, String state, {String? at}) {
    if (_letGo(row.id, key)) return;
    var tap = _Tap(row.id, key, row, state, at);
    final lost = _lost[row.id];
    if (lost != null && tap.isAgain(lost)) tap = lost;
    _send(row.id, key, () => _log(tap));
  }

  /// The logged dose [id] of the row taken back.
  void undo(Dose row, String key, int id) {
    if (_letGo(row.id, key)) return;
    _send(row.id, key, () async {
      final done = await _meds.undo(id);
      _take(done.today);
      _say(row.id, done.said);
    });
  }

  bool _letGo(String row, String key) => _saving.contains(row) || _held.holds(row) || _held.holds(_all) || _disposed;

  void _send(String row, String key, Future<void> Function() what) {
    _saving.add(row);
    _said.remove(row);
    _onTheirWay++;
    notifyListeners();
    _last = _last.then((_) async {
      _changes++;
      try {
        await what();
      } catch (error) {
        final failure = Failure(error);
        if (failure.refused) _lost.remove(row);
        if (failure.today case final today?) {
          _take(today);
          if (!_disposed) _held.hold(_all); // the rows aren't where they were
        }
        _say(row, failure.said, orTell: failure.refused);
      }
      _changes++;
      _onTheirWay--;
      _saving.remove(row);
      if (_disposed) return;
      _held.hold(row);
      notifyListeners();
      if (_onTheirWay == 0) unawaited(ask()); // what's left of a supply goes by the doses; and a lost answer
    });
  }

  Future<void> _log(_Tap tap) async {
    _lost[tap.row] = tap;
    final body = tap.sent ??= {
      'dose': tap.dose.id,
      'state': tap.state,
      'seen': {...tap.dose.seen, ...?_logged[tap.key]}.toList(),
      'at': ?tap.at,
    };
    final done = await _meds.log(jsonDecode(jsonEncode(body)) as Map<String, Object?>, once: tap.once);
    _lost.remove(tap.row);
    (_logged[tap.key] ??= {}).add(done.id);
    _take(done.today);
    if (tap.at != null) _say(tap.row, done.said); // else the row itself says all of it
  }

  void _take(Today today) {
    if (_list case final list?) _list = list.copyWith(today: today);
  }

  void _say(String row, String said, {bool orTell = false}) {
    if (_disposed) return;
    if (_list?.today.row(row) == null) {
      if (orTell) _tell(said);
      return;
    }
    _said[row] = said;
  }

  /// What was said of rows that aren't there any more, and of taps that did come through.
  void _forget(Today today) {
    _said.removeWhere((row, _) => today.row(row) == null);
    _lost.removeWhere((id, tap) {
      final row = today.row(id);
      if (row == null) return true;
      if (row.seen.every((tap.sent!['seen'] as List).contains)) return false;
      _said.remove(id);
      return true;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _held.dispose();
    super.dispose();
  }
}
