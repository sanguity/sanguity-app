/// What a screen shows of the engine's answers, and when it asks for them.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'engine/answer.dart';
import 'lock/lock.dart';
import 'records.dart';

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
    if (mine == _asked && _takes()) _put(now, broken);
  }

  /// Nothing is shown any more, and no answer on its way counts.
  void clear() {
    _asked++;
    _dropped = false;
    _put(null, null);
  }

  /// Whether an answer that comes now is shown.
  bool _takes() {
    if (_disposed) return false;
    _dropped = _lock.state != LockState.open;
    return !_dropped;
  }

  void _put(T? now, Failure? broken) {
    _now = now;
    _broken = broken;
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

/// The list, page by page, of [kind] and with [words] in it.
class ShownList extends Shown<Listed> {
  ShownList(Lock lock, Records records) : this._(lock, records, _What());
  ShownList._(Lock lock, this._records, this._what) : super(lock, () => _whole(_records, _what));
  final Records _records;
  final _What _what;
  bool _asksMore = false;
  Failure? _moreBroken;

  Kind? get kind => _what.kind;
  String get words => _what.words;

  /// Whether the next page is on its way.
  bool get asksMore => _asksMore;

  /// Why the next page isn't there.
  Failure? get moreBroken => _moreBroken;

  /// As many pages as there were, so that it stays as long as it was.
  static Future<Listed> _whole(Records records, _What what) async {
    final (kind, words, pages) = (what.kind, what.words, what.pages);
    var list = await records.list(kind: kind, words: words);
    for (var page = 1; page < pages && list.next != null; page++) {
      list = list.and(await records.list(kind: kind, words: words, after: list.next));
    }
    return list;
  }

  /// The kinds the person has, also while another list of them is on its way.
  List<({Kind kind, String label})> get kinds => _kinds;
  var _kinds = const <({Kind kind, String label})>[];

  @override
  void _put(Listed? now, Failure? broken) {
    if (now != null) _kinds = now.kinds;
    super._put(now, broken);
  }

  /// Another list than before. Without [ask] there's none for now.
  Future<void> look({Kind? kind, String words = '', bool ask = true}) async {
    _what
      ..kind = kind
      ..words = words;
    clear();
    if (ask) return again();
  }

  /// After it was [broken].
  Future<void> retry() {
    clear();
    return again();
  }

  @override
  void clear() {
    _what.pages = 1;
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
    final list = now;
    if (list?.next == null || _asksMore || _moreBroken != null && !again) return;
    _asksMore = true;
    _moreBroken = null;
    notifyListeners();
    // What's asked for anew meanwhile has its own pages, and this one is no part of them
    await settled;
    final from = now, mine = _asked;
    Listed? page;
    Failure? broken;
    try {
      if (from?.next != null) {
        page = await _records.list(kind: kind, words: words, after: from!.next);
      }
    } catch (error) {
      broken = Failure(error);
    }
    _asksMore = false;
    if (mine != _asked || from?.next == null || !_takes()) return;
    if (page != null) _what.pages++;
    _moreBroken = broken;
    _put(page == null ? from : from!.and(page), null);
  }
}

class _What {
  Kind? kind;
  String words = '';
  int pages = 1;
}
