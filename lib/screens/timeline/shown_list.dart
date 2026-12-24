import '../../engine/answer.dart';
import '../../records.dart';
import '../../shown.dart';

/// The Timeline's list, page by page, of [kind] and with [words] in it.
class ShownList extends ShownPages<Listed> {
  ShownList(super.lock, this._records);
  final Records _records;

  Kind? get kind => _kind;
  Kind? _kind;
  String get words => _words;
  String _words = '';

  @override
  Future<Listed> first() => _records.list(kind: kind, words: words);
  @override
  bool goesOn(Listed here) => here.next != null;
  @override
  Future<Listed> withNext(Listed here) async =>
      here.and(await _records.list(kind: kind, words: words, after: here.next));

  /// The kinds the person has, also while another list of them is on its way.
  List<({Kind kind, String label})> get kinds => _kinds;
  var _kinds = const <({Kind kind, String label})>[];

  @override
  void put(Listed? now, Failure? broken) {
    if (now != null) _kinds = now.kinds;
    super.put(now, broken);
  }

  /// Another list than before. Without [asks] there's none for now.
  Future<void> look({Kind? kind, String words = '', bool asks = true}) async {
    _kind = kind;
    _words = words;
    asks ? await anew() : clear();
  }
}
