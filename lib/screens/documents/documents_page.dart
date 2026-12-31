import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../changes.dart';
import '../../documents.dart';
import '../../engine/answer.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../shown.dart';
import '../dated_row.dart';
import '../frame.dart';
import '../labs/parts.dart';
import '../page.dart';
import '../records_around.dart';
import '../search_field.dart';
import '../shape.dart';
import '../timeline/card.dart';
import 'reading_words.dart';

/// A person's documents, newest first, with a search and their kinds.
class DocumentsPage extends StatefulWidget {
  const DocumentsPage({
    super.key,
    required this.place,
    required this.documents,
    required this.lock,
    required this.changes,
    this.add,
  });
  final Place place;
  final Documents documents;
  final Lock lock;
  final Changes changes;

  /// Asks what to add, where there's nothing yet; null: there's no way to.
  final VoidCallback? add;

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  static const _all = ''; // among the kinds
  late final _list = _ShownDocuments(widget.lock, widget.documents);
  late final _reading = ReadingWords(widget.lock, widget.documents, isSeen: () => _isHere);
  late bool _isHere = widget.place.spot == RecordsPage.documents;
  final _words = TextEditingController(), _scroll = ScrollController();
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    widget.lock.addListener(_locks);
    widget.place.addListener(_moved);
    unawaited(_list.again());
    unawaited(_reading.again());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    widget.lock.removeListener(_locks);
    widget.place.removeListener(_moved);
    _soon?.cancel();
    _list.dispose();
    _reading.dispose();
    _words.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// As they come back to it: the words of a scan may have been read meanwhile.
  void _moved() {
    final isHere = widget.place.spot == RecordsPage.documents;
    if (isHere == _isHere) return;
    _isHere = isHere;
    if (isHere) _again();
  }

  void _again() {
    unawaited(_reading.again());
    if (_soon == null) unawaited(_list.again());
  }

  /// What was searched for isn't there for whoever unlocks it next.
  void _locks() {
    if (widget.lock.state == LockState.locked && (_words.text.isNotEmpty || _list.words.isNotEmpty)) _look();
  }

  /// All, or one [kind], with what's typed; with [clears] nothing is any more.
  void _look({String? kind, bool clears = true}) {
    _soon?.cancel();
    _soon = null;
    if (clears) _words.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_list.look(kind: kind, words: _words.text.trim()));
  }

  void _typed(String text) {
    final words = text.trim();
    if (words == _list.words && _soon == null) return setState(() {}); // (its button to clear it)
    _soon?.cancel();
    // What was found for other words isn't shown under these
    unawaited(_list.look(kind: _list.kind, words: _list.words, asks: false));
    setState(() => _soon = Timer(searchPause, () => _look(kind: _list.kind, clears: false)));
  }

  @override
  Widget build(BuildContext context) => Named(
    RecordsPage.documents.said,
    child: ListenableBuilder(
      listenable: Listenable.merge([_list, _reading]),
      builder: (context, _) {
        final now = _list.now, isWhole = _list.kind == null && _list.words.isEmpty && _soon == null;
        final hasNone = isWhole && now != null && now.rows.isEmpty;
        return AsksAsScrolled(
          _list,
          child: LongPage(
            key: const PageStorageKey('documents'),
            controller: _scroll,
            parts: [
              if (!hasNone)
                _one(
                  SearchField(
                    words: _words,
                    typed: _typed,
                    end: _words.text.isEmpty ? null : () => _look(kind: _list.kind),
                    endSaid: 'Clear search',
                  ),
                ),
              if (!hasNone && _list.kinds.isNotEmpty)
                _one(
                  Choices(
                    'kinds of documents',
                    of: {
                      _all: 'All',
                      for (final it in _list.kinds) it.kind: now == null ? it.said : '${it.said} ${it.n}',
                    },
                    chosen: _list.kind ?? _all,
                    choose: (kind) => _look(kind: kind == _all ? null : kind, clears: false),
                  ),
                ),
              if (_reading.now?.said case final said?) _one(Text(said, style: Theme.of(context).textTheme.bodySmall)),
              ...switch ((now, _list.broken)) {
                (final now?, _) => [
                  if (now.noneSaid case final said?) _one(Said(said)),
                  if (widget.add case final add? when hasNone)
                    _one(FilledButton(onPressed: add, child: const Text('Add records'))),
                  if (now.rows.isEmpty && !isWhole)
                    _one(OutlinedButton(onPressed: _look, child: const Text('Show all'))),
                  if (now.rows.isNotEmpty)
                    LongGroup(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      count: now.rows.length,
                      row: (context, index) => _row(now.rows[index], isFirst: index == 0),
                    ),
                  if (now.next != null) _one(RestOf(_list)),
                ],
                (_, final broken?) => [_one(Broken(broken, tryAgain: () => unawaited(_list.anew())))],
                _ => [_one(Comes(_list, lines: 5))],
              },
            ],
          ),
        );
      },
    ),
  );

  static Widget _one(Widget part) => SliverToBoxAdapter(child: part);

  Widget _row(DocumentRow row, {required bool isFirst}) => Lined(
    key: ValueKey(row.id),
    isFirst: isFirst,
    child: DatedRow(
      icon: row.icon,
      colour: Look.of(context).document,
      title: row.title,
      under: row.under,
      day: row.day,
      open: () => RecordsAround.of(context).openDocument(context, id: row.id, title: row.title),
    ),
  );
}

class _ShownDocuments extends ShownSearch<DocumentList, String> {
  _ShownDocuments(super.lock, this._documents);
  final Documents _documents;

  /// Those the person has, also while another list is on its way; how many of each is then the last one's.
  List<KindOfDocument> get kinds => _kinds;
  var _kinds = const <KindOfDocument>[];

  @override
  Future<DocumentList> first() => _documents.list(kind: kind, words: words);
  @override
  bool goesOn(DocumentList here) => here.next != null;
  @override
  Future<DocumentList> withNext(DocumentList here) async =>
      here.and(await _documents.list(kind: kind, words: words, after: here.next));

  @override
  void put(DocumentList? now, Failure? broken) {
    if (now != null) _kinds = now.kinds;
    super.put(now, broken);
  }
}
