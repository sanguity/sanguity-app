import 'dart:async';

import '../../engine/answer.dart';
import '../../lock/lock.dart';
import '../../records.dart';
import '../../shown.dart';

/// The Timeline's list, page by page, of [kind] and with [words] in it.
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
  void put(Listed? now, Failure? broken) {
    if (now != null) _kinds = now.kinds;
    super.put(now, broken);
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
    if (!takes()) return; // behind the lock it would be dropped, and asked for again and again
    _asksMore = true;
    _moreBroken = null;
    notifyListeners();
    // What's asked for anew meanwhile has its own pages, and this one is no part of them
    await settled;
    final from = now, mine = asked;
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
    if (mine != asked || from?.next == null || !takes()) {
      return tell(); // it isn't on its way any more, and whoever still needs it asks again
    }
    if (page != null) _what.pages++;
    _moreBroken = broken;
    put(page == null ? from : from!.and(page), null);
  }
}

class _What {
  Kind? kind;
  String words = '';
  int pages = 1;
}
