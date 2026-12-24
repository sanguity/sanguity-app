import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;

/// What the engine answered, by name (scripts/make_timeline_answers.py).
final recorded = (jsonDecode(File('testdata/timeline.json').readAsStringSync()) as Map).cast<String, Map>();

/// One of those, whole.
Map<String, Object?> answered(String name) => (recorded[name]!['answer'] as Map).cast<String, Object?>();

/// The number of the record with this title in a list of those.
int idOf(String list, String title) => [
  for (final group in answered(list)['groups'] as List)
    for (final row in (group as Map)['rows'] as List)
      if ((row as Map)['title'] == title) row['id'] as int,
].first;

/// The engine's Timeline and corrections, played with what it answered once. What's read is as [shows] has it; what's
/// changed is answered by [next], in turn.
class FakeRecords {
  FakeRecords(Map<String, String> shows) : shows = {...shows};

  /// The name of the answer, by what's asked: "timeline?q=iron", "records/6". With "2 " before it only for the profile 2.
  final Map<String, String> shows;

  /// Each the name of an answer, [lost], or what to do first and then answer with.
  final next = <Object>[];

  /// The answer never came: whether it was done, nobody knows.
  static const lost = 'lost';

  /// What isn't answered yet: by what's asked, or by "POST edits" and so on.
  final holds = <String, Completer<void>>{};

  /// All that was asked, as "GET timeline?q=iron", and what was sent with it.
  final asked = <(String, Object?)>[];

  /// What was asked to be changed.
  List<(String, Object?)> get changes => [
    for (final ask in asked)
      if (!ask.$1.startsWith('GET ')) ask,
  ];

  /// That one change was asked for, and what was sent with it.
  static Matcher just(String what, Object? sent) => isA<List<(String, Object?)>>()
      .having((all) => all.map((ask) => ask.$1), 'asked', [what])
      .having((all) => all.single.$2, 'sent', sent);
  int times(String what) => asked.where((ask) => ask.$1 == what).length;

  /// The next change is answered with [answer], and from then on what's read is as [now] has it.
  void then(String answer, [Map<String, String> now = const {}]) => next.add(() {
    shows.addAll(now);
    return answer;
  });

  bool has(String path) => RegExp(r'^/api/profiles/\d+/(phone/(timeline|records/)|edits|same)').hasMatch(path);

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final [_, _, _, profile, ...rest] = (head['path'] as String).split('/');
    final query = Uri.decodeQueryComponent(head['query'] as String);
    final path = rest.join('/').replaceFirst('phone/', '') + (query.isEmpty ? '' : '?$query');
    final what = '${head['method']} $path';
    asked.add((what, body));
    // As the engine has it when it's asked, however late it's heard
    final Object name;
    if (what.startsWith('GET ')) {
      name = shows['$profile $path'] ?? shows[path] ?? lost;
    } else {
      final then = next.isEmpty ? throw StateError('Nobody said what comes of $what') : next.removeAt(0);
      name = then is String Function() ? then() : then;
    }
    await (holds[what] ?? holds[path])?.future;
    if (name == lost) return (500, {'detail': brokeSaid});
    final it = recorded[name] ?? (throw StateError('No answer $name'));
    return (it['status'] as int, it['answer']);
  }
}

/// A book of answers: its list, and each record the way it's named there.
FakeRecords clinic() => FakeRecords({
  'timeline': 'clinic.list',
  for (final kind in ['stay', 'visit', 'lab', 'immunization', 'message', 'letter', 'med'])
    'timeline?kind=$kind': 'clinic.list.$kind',
  'timeline?q=iron': 'clinic.found.iron',
  'timeline?q=ir': 'clinic.found.ir',
  'timeline?q=nothing has this': 'clinic.found.nothing',
  for (final name in recorded.keys)
    if (name.startsWith('clinic.record.') && !name.endsWith('hidden'))
      name.replaceFirst('clinic.record.', 'records/'): name,
});

/// As in the design's pictures.
FakeRecords bens() => FakeRecords({
  'timeline': 'ben.list',
  'timeline?q=avery': 'ben.found',
  for (final name in recorded.keys)
    if (name.startsWith('ben.record.')) recorded[name]!['asked'].toString().replaceFirst('GET phone/', ''): name,
});

/// Long names, and a long record.
FakeRecords longs() => FakeRecords({
  'timeline': 'long.list',
  for (final name in recorded.keys)
    if (name.startsWith('long.record.')) recorded[name]!['asked'].toString().replaceFirst('GET phone/', ''): name,
});

/// Three pages.
FakeRecords many() => FakeRecords({
  for (final name in recorded.keys)
    if (name.startsWith('many.'))
      Uri.decodeFull(recorded[name]!['asked'] as String).replaceFirst('GET phone/', ''): name,
});
