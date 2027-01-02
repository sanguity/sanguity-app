/// One person's documents, as the engine tells of them. Every sentence, count, order and way of showing one is the engine's
/// (server/phone_documents.py there): nothing is counted, looked for or put into words on this side.
library;

import 'dart:async';
import 'dart:typed_data';

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'lucide.dart';
import 'records.dart' show Line;
import 'when.dart';

class DocumentRow {
  DocumentRow(Json it)
    : id = it['id'] as String,
      title = it['title'] as String,
      under = it['under'] as String,
      day = When(it['day'] as String),
      icon = _iconNamed(it['icon'] as String);
  final String id, title, under;
  final When day;
  final Lucide icon;
}

/// By Lucide's own name for it: "test-tube-diagonal".
Lucide _iconNamed(String name) {
  final [first, ...rest] = name.split('-');
  return Lucide.values.byName([first, for (final part in rest) part[0].toUpperCase() + part.substring(1)].join());
}

typedef KindOfDocument = ({String kind, String said, int n});

/// The list as far as it was asked for.
class DocumentList {
  DocumentList(Json it)
    : this._(
        readAll(it['rows'], DocumentRow.new),
        it['next'] as String?,
        readAll(it['counts'], (one) => (kind: one['kind'] as String, said: one['said'] as String, n: one['n'] as int)),
        it['none'] as String?,
      );
  DocumentList._(this.rows, this.next, this.kinds, this.noneSaid);
  final List<DocumentRow> rows;

  /// Where the engine goes on; null: that was all.
  final String? next;

  /// Those the person has, each with how many are found of it.
  final List<KindOfDocument> kinds;

  /// Why there's nothing in it.
  final String? noneSaid;

  DocumentList and(DocumentList more) =>
      DocumentList._([...rows, ...more.rows], more.next, more.kinds, noneSaid ?? more.noneSaid);
}

enum ShownAs { pages, text, no }

/// One document in words.
class DocumentWords {
  DocumentWords(Json it)
    : title = it['title'] as String,
      day = When(it['day'] as String),
      lines = readAll(it['lines'], Line.new),
      records = readAll(
        it['records'],
        (one) => (id: one['event'] as int, title: one['title'] as String, day: When(one['day'] as String)),
      ),
      pages = it['pages'] as int?,
      shown = ShownAs.values.byName(it['show'] as String),
      text = it['text'] as String?,
      said = it['said'] as String?,
      size = (it['file'] as Map)['size_said'] as String?,
      isHtml = _html.hasMatch((it['file'] as Map)['name'] as String),
      saves = it['saves'] as bool,
      sharedSaid = (it['file'] as Map)['said'] as String,
      wordsSaid = it['words_said'] as String? {
    if ((shown == ShownAs.text) != (text != null)) throw const FormatException('Text without its words');
  }
  static final _html = RegExp(r'\.html?$');

  final String title;
  final When day;
  final List<Line> lines;

  /// Those it belongs to.
  final List<({int id, String title, When day})> records;

  /// How many it has; null: the engine hasn't counted them ([Documents.countPages]).
  final int? pages;
  final ShownAs shown;

  /// All of a text file, or as much as the engine gives; [said] then says that there's more.
  final String? text;

  /// Why it isn't shown.
  final String? said;

  /// Of its file; null where that isn't known.
  final String? size;

  final bool isHtml;

  /// Whether a copy of its file can be made.
  final bool saves;

  /// Who can read a copy of it.
  final String sharedSaid;

  /// Whether a search knows its words.
  final String? wordsSaid;
}

/// Asks the engine. Each throws what [Engine.get] does; [Failure] reads it.
class Documents {
  Documents(this._engine, int profile) : _phone = '/api/profiles/$profile/phone';
  final Engine _engine;
  final String _phone;
  String get _at => '$_phone/documents';

  /// For pages and counts, which the engine's reader does one at a time.
  final turns = Turns();

  /// For copies ([copy]), which the engine has one place for.
  final copies = Turns();

  /// A page of the list: of one kind or of all, with [words] in it, [after] the page before.
  Future<DocumentList> list({String? kind, String words = '', String? after}) async => readAnswer(
    await _engine.get(_at, query: {if (words.isNotEmpty) 'q': words, 'kind': ?kind, 'after': ?after}),
    DocumentList.new,
  );

  Future<DocumentWords> one(String id) async => readAnswer(await _engine.get(_of(id)), DocumentWords.new);

  /// Of how many documents the words are still being read, in a sentence; null: of none.
  Future<String?> reading() async => readAnswer(await _engine.get('$_phone/words'), (it) => it['said'] as String?);

  /// How many pages it has; null: that couldn't be told.
  Future<int?> countPages(String id) async =>
      readAnswer(await _engine.get('${_of(id)}/pages'), (it) => it['pages'] as int?);

  /// Page [n], from 1, as the engine sent it: to be looked at before it's decoded (page_picture.dart).
  Future<Uint8List> page(String id, int n, {required int width}) =>
      _engine.picture('${_of(id)}/pages/$n', query: {'width': '$width'});

  /// Has the engine put a copy of its file, which anyone can read, where the phone's save sheet takes it from: its name.
  Future<String> copy(String id) async =>
      readAnswer(await _engine.post('${_of(id)}/copy', const <String, Object?>{}), (it) {
        final name = it['name'] as String;
        return name.isEmpty || name.contains('/') ? throw const FormatException('Not a name') : name;
      });

  /// The copy isn't needed any more.
  Future<void> copied(String id) => _engine.post('${_of(id)}/copy/done', const <String, Object?>{});

  String _of(String id) => '$_at/$id';
}

/// One at a time, in the order they came; one that isn't wanted any more when its turn comes is left out.
class Turns {
  Future<void> _last = Future.value();

  /// null: it wasn't wanted any more.
  Future<T?> take<T>(bool Function() isWanted, Future<T> Function() what) async {
    final before = _last, mine = Completer<void>();
    _last = mine.future;
    await before;
    try {
      return isWanted() ? await what() : null;
    } finally {
      mine.complete();
    }
  }
}
