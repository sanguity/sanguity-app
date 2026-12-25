import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sanguity_app/engine/engine.dart' show brokeSaid;

import 'may_be_saved.dart';

/// What the engine answered, by name (scripts/make_med_answers.py, make_overview_answers.py, make_type_answers.py).
final recorded = {
  for (final file in ['medications', 'overview', 'typing'])
    ...(jsonDecode(File('testdata/$file.json').readAsStringSync()) as Map).cast<String, Map>(),
};

/// One of those, whole.
Map<String, Object?> answered(String name) => (recorded[name]!['answer'] as Map).cast<String, Object?>();

/// What's asked of the engine's Medications.
typedef Ask = ({String profile, String what, Object? body, Object? once});

/// The engine's Medications and Overview, played with what it answered once. What's read is as [shows] has it; what's changed
/// is answered by [next], in turn, but for what was seen of the news.
class FakeMeds {
  FakeMeds(Map<String, String> shows) : shows = {...shows};

  /// The name of the answer, by what's asked: "GET medications". With "2 " before it only for
  /// the profile 2.
  final Map<String, String> shows;

  /// Each the name of an answer, [lost], or what to do first and then answer with.
  final next = <Object>[];

  /// The answer never came: whether it was done, nobody knows.
  static const lost = 'lost';

  /// Of the changes, one that was saved, or may be, and couldn't be shown.
  static const maybe = 'maybe';

  /// While it's set nothing is answered.
  Completer<void>? holds;

  /// Set to an empty list, each of these readings waits in it, for the test to let them come in any order.
  List<Completer<void>>? readings;
  String readingsOf = '';

  /// The same, of what's to be changed.
  Completer<void>? holdsChanges;

  /// How long each change takes besides.
  Duration? takes;
  final asked = <Ask>[];
  int times(String what) => asked.where((ask) => ask.what == what).length;

  /// The imports said to be seen, each with whose they are, as "1: 3".
  List<String> get seen => [
    for (final ask in asked)
      if (ask.what == seenNews) '${ask.profile}: ${(ask.body as Map)['import']}',
  ];
  static const seenNews = 'PUT seen';

  /// What comes of saying so, where it's an error.
  bool seenFails = false;

  /// What was asked to be changed.
  List<Ask> get changes => [
    for (final ask in asked)
      if (!ask.what.startsWith('GET ') && ask.what != seenNews) ask,
  ];

  /// The medication, its page and its schedule, by the names of a book of answers.
  void has({required String page, required String lines}) {
    final key = (recorded[page]!['asked'] as String).split('/')[1].split('?').first;
    shows['GET medications/$key'] = page;
    shows['GET medications/$key/schedule'] = lines;
  }

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final [_, _, _, profile, _, ...rest] = (head['path'] as String).split('/');
    final query = head['query'] as String;
    final what = '${head['method']} ${rest.join('/')}${query.isEmpty ? '' : '?${Uri.decodeQueryComponent(query)}'}';
    asked.add((profile: profile, what: what, body: body, once: head['once']));
    if (what == seenNews) {
      await holdsChanges?.future;
      return seenFails ? (500, {'detail': brokeSaid}) : (200, const <String, Object?>{});
    }
    Object name;
    if (what.startsWith('GET ')) {
      name = shows['$profile $what'] ?? shows[what] ?? lost; // as it is when it's asked, however late it comes
      await holds?.future;
      if (what == readingsOf && readings != null) {
        final its = Completer<void>();
        readings!.add(its);
        await its.future;
      }
    } else {
      await holds?.future;
      await holdsChanges?.future;
      if (takes case final takes?) await Future<void>.delayed(takes);
      final then = next.isEmpty ? throw StateError('Nobody said what comes of $what') : next.removeAt(0);
      name = then is String Function() ? then() : then;
    }
    if (name == maybe) return (500, {'detail': maybeSaid});
    if (name == lost) return (500, {'detail': brokeSaid});
    final it = recorded[name] ?? (throw StateError('No answer $name'));
    return (it['status'] as int, it['answer']);
  }
}

/// A profile's medications, all pages of a book of answers, as the design's pictures have them.
FakeMeds bensMeds() => FakeMeds({'GET medications': 'ben.list'})
  ..has(page: 'ben.metformin', lines: 'ben.metformin.schedule')
  ..has(page: 'ben.lisinopril', lines: 'ben.lisinopril.schedule')
  ..has(page: 'ben.albuterol', lines: 'ben.albuterol.schedule')
  ..has(page: 'ben.ended', lines: 'ben.ended.schedule');
