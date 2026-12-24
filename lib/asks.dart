/// What a screen shows of the engine's answers, and when it asks for them.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'engine/answer.dart';
import 'engine/engine.dart' show EngineRefused;
import 'lock/lock.dart';

/// An answer, page by page, asked for [again] whenever it may have changed. Only the last question's answer counts, however
/// late an older one comes; one that comes while the app is locked is dropped, and asked for again once it's open.
class Asks<T extends Object> extends ChangeNotifier {
  /// [_first] asks for the beginning; [_and] for what follows an answer that [_goesOn], and gives both as one.
  Asks(this._lock, this._first, this._goesOn, this._and) {
    _lock.addListener(_opened);
  }
  final Lock _lock;
  final Future<T> Function() _first;
  final bool Function(T until) _goesOn;
  final Future<T> Function(T until) _and;

  T? _now;
  Failure? _broken, _moreBroken;
  bool _isGone = false, _dropped = false, _asksMore = false, _disposed = false;
  int _asked = 0, _pages = 1;
  Future<void> _last = Future.value();

  /// As far as it was asked for; null: not there yet, or [broken].
  T? get now => _now;

  /// Why there's nothing to show, and why what follows isn't there.
  Failure? get broken => _broken;
  Failure? get moreBroken => _moreBroken;

  /// Whether what follows is on its way.
  bool get asksMore => _asksMore;

  static bool saysGone(Object wrong) => wrong is EngineRefused && wrong.status == 404;

  /// It's [broken] as what was asked for isn't there any more.
  bool get isGone => _isGone;

  /// As many pages as there were. Until they're there, the last answer stays.
  Future<void> again() => _last = _again();

  /// Another question than before: nothing is shown until its answer is there.
  Future<void> anew() {
    _asked++;
    _pages = 1;
    put(null);
    return again();
  }

  Future<void> _again() async {
    final mine = ++_asked, pages = _pages;
    T? now;
    Object? wrong;
    try {
      now = await _first();
      for (var page = 1; page < pages && _goesOn(now!); page++) {
        now = await _and(now);
      }
    } catch (error) {
      wrong = error;
      now = null;
    }
    if (_disposed) return;
    if (mine != _asked) return _last;
    if (_takes()) put(now, wrong);
  }

  /// What follows, once however often it's asked for. [again] says whether it's tried once more after it failed.
  Future<void> more({bool again = false}) async {
    final until = _now;
    if (_disposed || until == null || !_goesOn(until)) return;
    if (_asksMore || _moreBroken != null && !again) return;
    _asksMore = true;
    _moreBroken = null;
    notifyListeners();
    // What's asked for anew meanwhile has its own pages, and this one is no part of them
    await _last;
    final from = _now, mine = _asked;
    T? now;
    Failure? wrong;
    try {
      if (from != null && _goesOn(from)) now = await _and(from);
    } catch (error) {
      wrong = Failure(error);
    }
    _asksMore = false;
    if (_disposed) return;
    if (mine == _asked && (now != null || wrong != null) && _takes()) {
      if (now != null) _pages++;
      _now = now ?? from;
      _moreBroken = wrong;
    }
    notifyListeners();
  }

  /// Whether an answer that comes now is shown.
  bool _takes() {
    if (_disposed) return false;
    _dropped = _lock.state != LockState.open;
    return !_dropped;
  }

  @protected
  void put(T? now, [Object? wrong]) {
    _now = now;
    _broken = wrong == null ? null : Failure(wrong);
    _isGone = wrong != null && saysGone(wrong);
    _moreBroken = null;
    notifyListeners();
  }

  void _opened() {
    if (_dropped && _lock.state == LockState.open) {
      _dropped = false;
      unawaited(again());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _asked++;
    _lock.removeListener(_opened);
    super.dispose();
  }
}
