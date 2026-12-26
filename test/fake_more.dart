import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sanguity_app/engine/engine.dart';

/// What the engine answered, by name (scripts/make_more_answers.py).
final recordedMore = (jsonDecode(File('testdata/more.json').readAsStringSync()) as Map)
    .cast<String, Map<String, dynamic>>();

Map<String, Object?> answeredMore(String name) => (recordedMore[name]!['answer'] as Map).cast();

/// The engine's pages of More, played with what it answered once: what's read is as [shows] has it, what's changed is
/// answered by [next], in turn.
class FakeMore {
  /// [book] is whose; a new profile's without.
  FakeMore([String book = 'none'])
    : shows = {
        for (final what in ['profile', 'also', 'changes'])
          'GET phone/$what': recordedMore.containsKey('$book.$what') ? '$book.$what' : 'none.$what',
      };

  /// The names of the answers, by what's asked: "GET phone/changes", or "2 GET phone/changes" of number 2 only.
  final Map<String, String> shows;

  /// The next answers to what changes something: a name, or a number and an answer.
  final next = <Object>[];

  /// While one of these is set, what's asked so isn't answered.
  final holds = <String, Completer<void>>{};

  /// What was asked, but for the reading; and all of it.
  final sent = <(String, Object?)>[];
  List<String> get sentSaid => [for (final (what, body) in sent) '$what ${jsonEncode(body)}'];
  final asked = <String>[];

  /// What a request that nobody answered comes to.
  static const lost = (500, {'detail': brokeSaid});

  static final _its = RegExp(
    r'^/api/profiles/(\d+)/((phone/(profile|changes|also|export))|phone/medications/taking/[^/]+|edits/\d+|same/\d+)$',
  );

  bool has(String method, String path) {
    final what = _its.firstMatch(path)?[2];
    return what != null &&
        (what.startsWith('phone/') && !what.startsWith('phone/medications/') || method == 'DELETE' && playsUndo);
  }

  /// Whether what takes a correction back is answered here, and not by the records.
  bool playsUndo = false;

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final its = _its.firstMatch(head['path'] as String)!;
    final query = Uri(query: head['query'] as String?).queryParameters;
    final what = '${head['method']} ${its[2]}${query.containsKey('after') ? '?after' : ''}';
    asked.add(what);
    if (head['method'] != 'GET') sent.add((what, body));
    // As it is when it's asked, however late the answer comes
    final Object said = head['method'] == 'GET'
        ? shows['${its[1]} $what'] ?? shows[what] ?? (404, {'detail': 'Not found.'})
        : what == 'DELETE phone/export'
        ? exportGoes
        : next.isEmpty
        ? lost
        : next.removeAt(0);
    await holds[what]?.future;
    return switch (said) {
      final String name => (recordedMore[name]!['status'] as int, recordedMore[name]!['answer']),
      final (int, Object?) it => it,
      _ => throw StateError('$said'),
    };
  }

  /// What deleting an export is answered.
  (int, Object?) exportGoes = (200, {'ok': true});
  int get exportsGone => asked.where((what) => what == 'DELETE phone/export').length;
}
