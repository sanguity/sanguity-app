import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sanguity_app/engine/engine.dart' show brokeSaid;

/// What the engine answered, by name (scripts/make_add_answers.py).
final recorded = (jsonDecode(File('testdata/adding.json').readAsStringSync()) as Map).cast<String, Map>();

/// One of those, whole.
Map<String, Object?> answered(String name) => (recorded[name]!['answer'] as Map).cast<String, Object?>();

/// One of those with something else in it.
(int, Object?) but(String name, Map<String, Object?> other) =>
    (recorded[name]!['status'] as int, {...answered(name), ...other});

/// What stops a file at the check: a note of the app's own that's to be looked at.
const toLookAtSaid = 'Two of these files have the same name.';

/// That the files are another person's, as the engine says it.
const otherName = 'These files say their records are of “Robin Example”. This profile has another name: “Ben”.';

/// One of those reviews with that in it, so that it's checked and doesn't go in by itself.
(int, Object?) stops(String name, [Map<String, Object?> other = const {}]) {
  final notes = (other['notes'] ?? answered(name)['notes'])! as List;
  bool isUnread(Object? note) => (note! as Map)['unread'] == true;
  return but(name, {
    ...other,
    'notes': [
      ...notes.where(isUnread),
      {'open': true, 'read': false, 'said': toLookAtSaid},
      ...notes.where((note) => !isUnread(note)),
    ],
  });
}

/// What the notes of one of those reviews say.
List<String> notesOf(String name) => [
  for (final note in answered(name)['notes']! as List) (note as Map)['said'] as String,
];

/// The last group of one of those reviews, and what its first row is called.
(String, String) lastRow(String name) {
  final group = (answered(name)['groups']! as List).last as Map;
  return (group['name'] as String, ((group['rows'] as List).first as Map)['what'] as String);
}

/// What's asked of the engine's imports.
typedef Ask = ({String profile, String what, Object? body, Object? once});

/// The engine's imports, played with what it answered once.
class FakeAdding {
  FakeAdding([Map<String, Object> says = const {}])
    : says = {
        'GET jobs?state=preview': 'mychart.jobs.none',
        'GET imports': 'mychart.imports.none',
        'POST phone/add': (202, {'id': 1}),
        'GET jobs/1/review': 'mychart.reading',
        'POST stop': (200, {'stopped': true}),
        ...says,
      };

  /// By what's asked, with "2 " before it only for the profile 2: the name of an answer, one with its status, [lost], or
  /// what to do first and then answer with.
  final Map<String, Object> says;

  /// The answer never came: whether it was done, nobody knows.
  static const lost = 'lost';

  /// What isn't answered yet.
  final holds = <String, Completer<void>>{};
  final asked = <Ask>[];

  List<Ask> all(String what) => [
    for (final ask in asked)
      if (ask.what == what) ask,
  ];

  static final _its = RegExp(r'^/api/(profiles/\d+/(jobs|imports|phone/add)|phone/reading/stop)');
  static bool has(String path) => _its.hasMatch(path);

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final path = head['path'] as String, query = head['query'] as String? ?? '';
    final [_, _, _, profile, ...rest] = path.split('/');
    final what = '${head['method']} ${rest.join('/')}${query.isEmpty ? '' : '?$query'}';
    asked.add((profile: profile, what: what, body: body, once: head['once']));
    // As the engine has it when it's asked, however late it's heard
    var it = says['$profile $what'] ?? says[what] ?? (throw StateError('Nobody said what comes of $what'));
    while (it is Object Function()) {
      it = it();
    }
    await holds[what]?.future;
    return switch (it) {
      lost => (500, {'detail': brokeSaid}),
      final String name => (
        (recorded[name] ?? (throw StateError('No answer $name')))['status'] as int,
        recorded[name]!['answer'],
      ),
      _ => it as (int, Object?),
    };
  }

  /// From here on the engine keeps what the import 1 is answered, over its recorded review [name].
  void keepsAnswers(String name, {Map<String, Object?> also = const {}}) {
    final review = {...answered(name), ...also};
    final sure = {for (final ask in review['asks'] as List) (ask as Map)['id'] as String: ask['picked']};
    final now = {...sure};
    Object say() {
      final asks = [
        for (final ask in review['asks'] as List) {...(ask as Map).cast<String, Object?>(), 'picked': now[ask['id']]},
      ];
      return (
        200,
        {
          ...review,
          'asks': asks,
          'can_add': asks.every((ask) => ask['must'] == false || ask['picked'] != null),
          'mark': 'mark of ${jsonEncode(now)}',
        },
      );
    }

    says['GET jobs/1/review'] = say;
    says['POST jobs/1/review'] = () {
      final given = ((all('POST jobs/1/review').last.body as Map)['answers'] as Map).cast<String, Object?>();
      given.forEach((id, value) => now[id] = value ?? sure[id]);
      return say();
    };
  }
}
