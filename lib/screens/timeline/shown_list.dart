import '../../engine/answer.dart';
import '../../engine/engine.dart' show EngineRefused, brokeSaid;
import '../../records.dart';
import '../../shown.dart';

/// The Timeline's list, page by page, of [kind] and with [words] in it; or only what the import [_import] brought.
class ShownList extends ShownSearch<Listed, Kind> {
  ShownList(super.lock, this._records, {int? added}) : _import = added;
  final Records _records;
  final int? _import;

  Future<Listed> _page([String? after]) async {
    final page = await _records.list(kind: kind, words: words, after: after, added: _import);
    // Else all of the Timeline would be said to be new
    return _import == null || page.added != null ? page : throw EngineRefused(200, brokeSaid);
  }

  /// The import, also while another list of it is on its way.
  AddedAs? get added => _added;
  AddedAs? _added;

  @override
  Future<Listed> first() => _page();
  @override
  bool goesOn(Listed here) => here.next != null;
  @override
  Future<Listed> withNext(Listed here) async => here.and(await _page(here.next));

  /// The kinds the person has, also while another list of them is on its way.
  List<({Kind kind, String label})> get kinds => _kinds;
  var _kinds = const <({Kind kind, String label})>[];

  @override
  void put(Listed? now, Failure? broken) {
    if (now != null) {
      _kinds = now.kinds;
      _added = now.added;
    }
    super.put(now, broken);
  }
}
