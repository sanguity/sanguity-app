import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sanguity_app/engine/engine.dart' show brokeSaid;

/// What the engine answered, by name (scripts/make_document_answers.py).
final recordedDocuments = (jsonDecode(File('testdata/documents.json').readAsStringSync()) as Map).cast<String, Map>();

Map<String, Object?> answeredDocument(String name) =>
    (recordedDocuments[name]!['answer'] as Map).cast<String, Object?>();

/// The id of the document with this title in a book's list.
String documentOf(String book, String title) => [
  for (final row in answeredDocument('$book.list')['rows'] as List)
    if ((row as Map)['title'] == title) row['id'] as String,
].first;

/// The engine's Documents, played with what it answered once, for the people [books] are of: the first is profile 1's.
class FakeDocuments {
  FakeDocuments(List<String> books) {
    for (final (index, book) in books.indexed) {
      for (final MapEntry(key: name, value: it) in recordedDocuments.entries) {
        if (!name.startsWith('$book.') || it['status'] != 200) continue;
        shows.putIfAbsent('${index + 1} ${it['asked']}', () => name); // the first of each is how it is
      }
    }
  }

  /// The name of the answer, by who's asked for and what: "1 GET documents?q=form".
  final shows = <String, String>{};

  /// Other answers, by the same.
  final more = <String, (int, Object?)>{};

  /// Answers given once, before any other, by the same.
  final once = <String, (int, Object?)>{};

  /// What a page comes to: its PNG, or a refusal. null: a page of the width asked for.
  FutureOr<(int, Object?)> Function(String id, int n, int width)? page;

  /// What isn't answered yet, by what's asked.
  final holds = <String, Completer<void>>{};

  /// All that was asked, as "GET documents?q=form"; the pages are in [pages] too.
  final asked = <String>[];
  final pages = <({String id, int n, int width})>[];

  /// How many pages are being made, and the most there ever were at once.
  int making = 0, most = 0;

  /// The app's folder, where a copy goes, and the file of a document by its id. Without both none is written.
  String? folder;
  final files = <String, List<int>>{};
  Directory get copied => Directory('$folder/sanguity/tmp/document');

  /// How many times clearing a copy still fails.
  int doneFails = 0;

  int times(String what) => asked.where((ask) => ask == what).length;

  /// What the profile 1 is answered from now on.
  void now(String what, String name) => shows['1 $what'] = name;

  bool has(String path, {required bool alone}) =>
      RegExp('^/api/profiles/\\d+/phone/(documents${alone ? '|records/' : ''})').hasMatch(path);

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final [_, _, _, profile, _, ...rest] = (head['path'] as String).split('/');
    final query = Uri.decodeQueryComponent(head['query'] as String), path = rest.join('/');
    final what = '${head['method']} $path${query.isEmpty ? '' : '?$query'}';
    asked.add(what);
    if (rest case ['documents', final id, 'pages', final n]) {
      final it = (id: id, n: int.parse(n), width: int.parse(Uri.splitQueryString(query)['width']!));
      pages.add(it);
      most = math.max(most, ++making);
      try {
        await holds[what]?.future;
        return await page?.call(id, it.n, it.width) ?? (200, pagePng(it.width));
      } finally {
        making--;
      }
    }
    final name = shows['$profile $what'];
    await holds[what]?.future;
    if (once.remove('$profile $what') case final it?) return it;
    if (what.endsWith('/copy/done')) {
      if (doneFails-- > 0) return (500, {'detail': brokeSaid});
      if (folder != null && copied.existsSync()) copied.deleteSync(recursive: true);
      return (200, const <String, Object?>{});
    }
    if (rest case ['documents', final id, 'copy']
        when folder != null && files[id] != null && !more.containsKey('$profile $what')) {
      final name = ((recordedDocuments[shows['$profile GET documents/$id']]!['answer'] as Map)['file'] as Map)['name'];
      if (copied.existsSync()) copied.deleteSync(recursive: true);
      copied.createSync(recursive: true);
      File('${copied.path}/$name').writeAsBytesSync(files[id]!);
      return (200, {'name': name});
    }
    if (more['$profile $what'] case final it?) return it;
    final it = recordedDocuments[name];
    return it == null ? (500, {'detail': brokeSaid}) : (it['status'] as int, it['answer']);
  }
}

/// A refusal as recorded.
(int, Object?) refusedAs(String name) =>
    (recordedDocuments[name]!['status'] as int, recordedDocuments[name]!['answer']);

final _made = <(int, int), Uint8List>{};

/// A made-up page: grey lines on white, [width] wide and as high as a sheet of paper, or [height].
Uint8List pagePng(int width, [int? height]) => _made.putIfAbsent((width, height ?? 0), () {
  final high = height ?? (width * 1.414).round(), row = (width + 7) ~/ 8, unit = math.max(1, high ~/ 90);
  final raw = BytesBuilder();
  final blank = Uint8List(row + 1)..fillRange(1, row + 1, 0xFF), line = Uint8List.fromList(blank);
  line.fillRange(1 + row ~/ 10, 1 + row - row ~/ 10, 0);
  final short = Uint8List.fromList(blank)..fillRange(1 + row ~/ 10, 1 + row ~/ 2, 0);
  for (var y = 0; y < high; y++) {
    final at = y ~/ unit;
    final isLine = at > 6 && at < 82 && at.isEven && at % 14 != 0;
    raw.add(
      !isLine
          ? blank
          : at % 14 == 12
          ? short
          : line,
    );
  }
  return pngOf(width, high, zlib.encode(raw.takeBytes()));
});

/// A PNG whose head says this size, of one bit to a pixel, with [data] in it.
Uint8List pngOf(int width, int height, List<int> data) {
  final png = BytesBuilder()..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String name, List<int> its) {
    final body = [...ascii.encode(name), ...its];
    png
      ..add(_word(its.length))
      ..add(body)
      ..add(_word(_crc(body)));
  }

  chunk('IHDR', [..._word(width), ..._word(height), 1, 0, 0, 0, 0]);
  chunk('IDAT', data);
  chunk('IEND', const []);
  return png.takeBytes();
}

Uint8List _word(int it) => Uint8List(4)..buffer.asByteData().setUint32(0, it);

int _crc(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
