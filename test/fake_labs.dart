import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What the engine answered, by name (scripts/make_lab_answers.py).
final recorded = (jsonDecode(File('testdata/labs.json').readAsStringSync()) as Map).cast<String, Map>();

/// One of those, whole.
Map<String, Object?> answered(String name) => (recorded[name]!['answer'] as Map).cast<String, Object?>();

/// The rows of a list of those, as the engine has them.
List<Map<String, Object?>> rowsOf(String list) => [
  for (final group in answered(list)['groups'] as List)
    for (final row in (group as Map)['labs'] as List) (row as Map).cast<String, Object?>(),
];

/// The engine's Labs, played with what it answered once: each profile has a book of those.
class FakeLabs {
  FakeLabs(Map<int, String> books) : books = {...books};
  final Map<int, String> books;

  /// What isn't answered yet, and what's refused, by what's asked: "labs?show=all", "labs/" for any lab's page, "seen".
  final holds = <String, Completer<void>>{};
  final fails = <String, (int, Object)>{};

  /// All that was asked, with whose it is: "1 labs?show=all", and "1 seen 2".
  final asked = <String>[];
  Iterable<String> get seen => asked.where((ask) => ask.contains(' seen '));
  int times(String what) => asked.where((ask) => ask == what).length;

  /// Who has left Labs, as the engine knows it.
  final _left = <int>{};

  bool has(String path) => path.contains('/phone/labs') || path.endsWith('/latest/seen');

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final [_, _, _, id, ...rest] = (head['path'] as String).split('/');
    final query = Uri.splitQueryString(head['query'] as String), profile = int.parse(id);
    final isSeen = rest.last == 'seen', method = head['method'];
    if (method != (isSeen ? 'PUT' : 'GET')) throw StateError('$method ${rest.join('/')}');
    final path = rest.skip(1).join('/'), said = query.entries.map((it) => '${it.key}=${it.value}').join('&');
    final what = isSeen ? 'seen ${(body as Map)['import']}' : '$path${said.isEmpty ? '' : '?$said'}';
    asked.add('$id $what');
    bool isIt(String some) => what == some || (some == 'labs/' || some == 'seen') && what.startsWith(some);
    // As it is when it's asked, however late it comes
    final seen = _left.contains(profile), fail = fails.entries.where((it) => isIt(it.key)).firstOrNull?.value;
    for (final MapEntry(:key, :value) in [...holds.entries]) {
      if (isIt(key)) await value.future;
    }
    if (fail != null) return (fail.$1, fail.$2);
    if (isSeen) {
      _left.add(profile);
      return (200, <String, Object?>{});
    }
    final book = '${books[profile]}.';
    Map? find(Map<String, String> query) => recorded.entries
        .where((it) {
          final asked = Uri.parse((it.value['asked'] as String).substring('GET phone/'.length)),
              its = asked.queryParameters;
          return it.key.startsWith(book) &&
              (!recorded.containsKey('${it.key}.seen') || !seen) &&
              (!it.key.endsWith('.seen') || seen) &&
              asked.path == path &&
              its.length == query.length &&
              its.entries.every((one) => query[one.key] == one.value);
        })
        .firstOrNull
        ?.value;
    final it = find(query) ?? find({...query}..remove('span'));
    if (it == null) return (404, answered('ben.gone'));
    return (it['status'] as int, it['answer']);
  }
}
