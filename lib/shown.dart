/// What a screen shows of the engine's answers, and when it asks for them.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'engine/answer.dart';
import 'lock/lock.dart';

/// An answer, asked for [again] whenever it may have changed. Only the last question's answer counts, however late an
/// older one comes; one that comes while the app is locked is dropped, and asked for again once it's open.
class Shown<T> extends ChangeNotifier {
  Shown(this._lock, this._ask) {
    _lock.addListener(_opened);
  }
  final Lock _lock;
  final Future<T> Function() _ask;

  T? _now;
  Failure? _broken;
  int _asked = 0;
  Future<void> _last = Future.value();
  bool _dropped = false, _disposed = false;

  /// The answer; null: not there yet, or [broken].
  T? get now => _now;

  /// Why there's nothing to show.
  Failure? get broken => _broken;

  /// Until the answer is there, the last one stays. Ends as [settled] does.
  Future<void> again() {
    late final Future<void> mine;
    return mine = _last = _again().then((_) => identical(_last, mine) ? null : _last); // a newer one's then
  }

  /// How often it was asked: another number, and what was on its way before is no part of what's shown.
  @protected
  int get asked => _asked;

  /// Ends once no question is open.
  Future<void> get settled => _last;

  Future<void> _again() async {
    final mine = ++_asked;
    T? now;
    Failure? broken;
    try {
      now = await _ask();
    } catch (error) {
      broken = Failure(error);
    }
    if (mine == _asked && takes()) put(now, broken);
  }

  /// Nothing is shown any more, and no answer on its way counts.
  void clear() {
    _asked++;
    _dropped = false;
    put(null, null);
  }

  /// Whether an answer that comes now is shown.
  @protected
  bool takes() {
    if (_disposed) return false;
    _dropped = _lock.state != LockState.open;
    return !_dropped;
  }

  @protected
  void put(T? now, Failure? broken) {
    _now = now;
    _broken = broken;
    tell();
  }

  @protected
  void tell() {
    if (!_disposed) notifyListeners();
  }

  void _opened() {
    if (_dropped && _lock.state == LockState.open) unawaited(again());
  }

  @override
  void dispose() {
    _disposed = true;
    _asked++;
    _lock.removeListener(_opened);
    super.dispose();
  }
}
