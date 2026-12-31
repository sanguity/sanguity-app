/// What a screen shows of the engine's answers, and when it asks for them.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'engine/answer.dart';
import 'lock/lock.dart';

/// An answer, asked for [again] whenever it may have changed. Only the last question's answer counts, however late an
/// older one comes; one that comes while the app is locked is dropped, and asked for again once it's open.
class Shown<T> extends ChangeNotifier {
  /// Without [_ask], [ask] is the class's own.
  Shown(this._lock, [this._ask]) {
    _lock.addListener(_opened);
  }
  final Lock _lock;
  final Future<T> Function()? _ask;

  @protected
  Future<T> ask() => _ask!();

  T? _now;
  Failure? _broken;
  int _asked = 0;
  bool _hasCome = false;
  Future<void> _last = Future.value();
  bool _dropped = false, _disposed = false;

  /// The answer; null: not there yet, or [broken].
  T? get now => _now;

  /// Why there's nothing to show.
  Failure? get broken => _broken;

  /// Whether there ever was one, or why not: from then on there's only a wait after a tap.
  bool get hasCome => _hasCome;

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
      now = await ask();
    } catch (error) {
      broken = Failure(error);
    }
    if (mine == _asked && takes()) put(now, broken);
  }

  /// What a change answered, which is how it is now: nothing asked before it counts any more.
  @protected
  void answered(T now) {
    _asked++;
    if (takes()) put(now, null);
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
    _hasCome |= now != null || broken != null;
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

/// A list, or what has one, page by page.
abstract class ShownPages<T> extends Shown<T> {
  ShownPages(super.lock);
  int _pages = 1;
  bool _asksMore = false;
  Failure? _moreBroken;

  /// The first page; whether there's a next one; and all that's here with that.
  @protected
  Future<T> first();
  bool goesOn(T here);
  @protected
  Future<T> withNext(T here);

  /// Whether the next page is on its way.
  bool get asksMore => _asksMore;

  /// Why the next page isn't there.
  Failure? get moreBroken => _moreBroken;

  /// As many pages as there were, so that it stays as long as it was.
  @override
  Future<T> ask() async {
    final mine = asked, pages = _pages;
    var here = await first();
    for (var page = 1; page < pages && goesOn(here) && mine == asked; page++) {
      here = await withNext(here);
    }
    return here;
  }

  /// Another one than before, or after it was [broken].
  Future<void> anew() {
    clear();
    return again();
  }

  @override
  void clear() {
    _pages = 1;
    _moreBroken = null;
    super.clear();
  }

  @override
  Future<void> again() {
    _moreBroken = null;
    return super.again();
  }

  /// The next page, once however often it's asked for. [again] says whether it's tried once more after it failed.
  Future<void> more({bool again = false}) async {
    final here = now;
    if (here == null || !goesOn(here) || _asksMore || _moreBroken != null && !again) return;
    if (!takes()) return; // behind the lock it would be dropped, and asked for again and again
    _asksMore = true;
    _moreBroken = null;
    tell();
    // What's asked for anew meanwhile has its own pages, and this one is no part of them
    await settled;
    final from = now, mine = asked, hasNext = from != null && goesOn(from);
    T? longer;
    Failure? broken;
    try {
      if (hasNext) longer = await withNext(from);
    } catch (error) {
      broken = Failure(error);
    }
    _asksMore = false;
    if (mine != asked || !hasNext || !takes()) {
      return tell(); // it isn't on its way any more, and whoever still needs it asks again
    }
    if (longer != null) _pages++;
    _moreBroken = broken;
    put(longer ?? from, null);
  }
}

/// A list with a search: of one [kind] or of all, and with [words] in it.
abstract class ShownSearch<T, K extends Object> extends ShownPages<T> {
  ShownSearch(super.lock);

  K? get kind => _kind;
  K? _kind;
  String get words => _words;
  String _words = '';

  /// Another list than before. Without [asks] there's none for now.
  Future<void> look({K? kind, String words = '', bool asks = true}) async {
    _kind = kind;
    _words = words;
    asks ? await anew() : clear();
  }
}
