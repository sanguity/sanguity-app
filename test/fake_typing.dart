import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sanguity_app/engine/engine.dart' show brokeSaid;

/// What the engine answered to what was typed in, by name (scripts/make_type_answers.py).
final recordedTyping = (jsonDecode(File('testdata/typing.json').readAsStringSync()) as Map)
    .cast<String, Map<String, dynamic>>();

typedef TypingAsk = ({String profile, String what, Map<String, Object?> body, Object? once});

/// The engine's part in typing, played with what it answered to the very same body. A form that's still being typed has no
/// answer of its own there: it's told that there's no day yet.
class FakeTyping {
  FakeTyping([this.book = 'ben']);

  /// Whose answers.
  final String book;

  final asked = <TypingAsk>[];

  /// While one of these is set, what's asked so isn't answered: "read", "save", "undo", "med", "change", "remove" or "form".
  final holds = <String, Completer<void>>{};

  /// What the next one of a kind is answered instead: the name of an answer, or [lost], which it is once it was done.
  final next = <String, List<Object>>{};
  static const lost = 'lost';

  /// The answers that were given to a key, as the engine keeps them.
  final _done = <String, (int, Object?)>{};

  /// Told once something is saved, or the medication changed or removed.
  void Function()? saved;

  static final _its = RegExp(r'^/api/profiles/(\d+)/(phone/type|medications/own(?:/\d+)?|imports/\d+/undo)$');
  static bool has(String path) => _its.hasMatch(path);

  Iterable<TypingAsk> all(String kind) => asked.where((ask) => _kind(ask.what, ask.body) == kind);

  static String _kind(String what, Map<String, Object?> body) => switch (what) {
    'GET phone/type' => 'form',
    'POST medications/own' => 'med',
    'POST phone/type' => body['save'] == true ? 'save' : 'read',
    _ when what.startsWith('PUT ') => 'change',
    _ when what.startsWith('DELETE ') => 'remove',
    _ => 'undo',
  };

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? sent) async {
    final its = _its.firstMatch(head['path'] as String)!;
    final body = (sent as Map? ?? const {}).cast<String, Object?>();
    final what = '${head['method']} ${its[2]}', kind = _kind(what, body), once = head['once'] as String?;
    asked.add((profile: its[1]!, what: what, body: body, once: once));
    final then = next[kind]?.isNotEmpty ?? false ? next[kind]!.removeAt(0) : null;
    final (int, Object?) said =
        _done[once] ??
        switch (then) {
          final String name when name != lost => _of(name),
          lost when kind == 'undo' => (200, null), // it was done; nobody hears of it
          _ => _find(kind, what, body),
        };
    if (said.$1 == 201 && once != null) _done[once] = said;
    await holds[kind]?.future;
    if (said.$1 == 201 || said.$1 == 200 && (kind == 'change' || kind == 'remove')) saved?.call();
    return then == lost ? (500, {'detail': brokeSaid}) : said;
  }

  /// What it says where something was saved, or may be, and it can't answer.
  static const maybe = 'maybe', maybeSaid = 'It may be saved. Look before you save it again.';

  /// What the engine says on a phone that's full: nothing was saved.
  static const full = 'full', fullSaid = "There isn't enough space on this phone. Free some space and try again.";

  (int, Object?) _of(String name) {
    if (name == maybe) return (500, {'detail': maybeSaid});
    if (name == full) return (507, {'detail': fullSaid});
    final it = recordedTyping[name] ?? (throw StateError('No answer $name'));
    return (it['status'] as int, it['answer']);
  }

  (int, Object?) _find(String kind, String what, Map<String, Object?> body) {
    if (kind == 'form') return _of('$book.form');
    final as = jsonEncode(body);
    for (final MapEntry(:key, :value) in recordedTyping.entries) {
      if (!key.startsWith('$book.') || value['asked'] != what) continue;
      if (jsonEncode(value['body'] ?? const {}) == as) return _of(key);
    }
    if (kind == 'read') return _of('$book.empty');
    throw StateError('The engine was never asked $what $as');
  }
}
