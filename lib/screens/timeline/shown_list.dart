import '../../engine/answer.dart';
import '../../records.dart';
import '../../shown.dart';

/// The Timeline's list, page by page, of [kind] and with [words] in it.
class ShownList extends ShownSearch<Listed, Kind> {
  ShownList(super.lock, this._records);
  final Records _records;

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
}
