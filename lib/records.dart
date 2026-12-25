/// One person's records, as the engine tells of them. Every sentence, flag, count and order here is the engine's
/// (server/phone_timeline.py there): nothing is counted, compared or put into words on this side.
library;

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'labs.dart' show Flagged, flaggedOf;
import 'when.dart';

/// The kinds the Timeline has, by the engine's names for them (SHOWN there).
enum Kind { stay, visit, contact, lab, imaging, procedure, immunization, study, message, letter, med }

Kind _kind(Json it) => Kind.values.byName(it['kind'] as String);

class RecordRow {
  RecordRow(Json it)
    : id = it['id'] as int,
      kind = _kind(it),
      title = it['title'] as String,
      under = it['under'] as String,
      flagged = flaggedOf(it),
      day = When(it['day'] as String);
  final int id;
  final Kind kind;
  final String title, under;

  /// That results of it are outside their range, and how many; null for none, and from an engine that says it in [under].
  final Flagged? flagged;
  final When day;
}

class Month {
  Month(Json it) : this._(it['month'] as String, readAll(it['rows'], RecordRow.new));
  Month._(this.name, this.rows) : first = When('$name-01');

  /// "2026-12"
  final String name;
  final When first;
  final List<RecordRow> rows;
}

/// A test that a search found: what opens its page, and its latest value.
typedef FoundTest = ({String key, String name, String? under});

/// The import a list is of.
typedef AddedAs = ({String title, When? day, String? said});

/// The list as far as it was asked for.
class Listed {
  Listed(Json it)
    : months = readAll(it['groups'], Month.new),
      next = it['next'] as String?,
      kinds = readAll((it['counts'] as Map)['kinds'], (one) => (kind: _kind(one), label: one['label'] as String)),
      hasLater = (it['counts'] as Map)['later'] as int != 0,
      tests = it['tests'] == null
          ? const []
          : readAll(
              it['tests'],
              (one) => (key: one['key'] as String, name: one['name'] as String, under: wordsOrNone(one['under'])),
            ),
      none = wordsOrNone(it['none']),
      added = it['added'] == null
          ? null
          : readAnswer(
              it['added'],
              (one) => (title: one['title'] as String, day: When.of(one['day']), said: wordsOrNone(one['said'])),
            );
  Listed._(this.months, this.next, this.kinds, this.hasLater, {required this.tests, this.none, this.added});
  final List<Month> months;

  /// Where the engine goes on; null: that was all.
  final String? next;

  /// Those the person has, in their order.
  final List<({Kind kind, String label})> kinds;

  /// Whether there are records this version has no screen for.
  final bool hasLater;

  /// Of a search: the tests with these words, which stand over the records; and where nothing is found, that and where it
  /// looked. Only the first page has them.
  final List<FoundTest> tests;
  final String? none;

  /// Whose records and documents these are, where they're one import's.
  final AddedAs? added;

  String labelOf(Kind kind) => kinds.where((it) => it.kind == kind).firstOrNull?.label ?? '';

  /// With the next page: a month that goes on there is one with what's here of it.
  Listed and(Listed more) {
    final last = months.lastOrNull, goesOn = more.months.firstOrNull;
    return Listed._(
      last != null && last.name == goesOn?.name
          ? [
              ...months.take(months.length - 1),
              Month._(last.name, [...last.rows, ...goesOn!.rows]),
              ...more.months.skip(1),
            ]
          : [...months, ...more.months],
      more.next,
      more.kinds,
      more.hasLater,
      tests: tests,
      none: none,
      added: more.added,
    );
  }
}

/// A line of a record: what it says, and in a lab draw of which report.
class Line {
  Line(Json it)
    : label = it['label'] as String,
      said = it['said'] as String,
      date = it['date'] == true ? When(it['said'] as String) : null,
      at = When.of(it['at']),
      group = it['group'] as String?,
      result = it.containsKey('flag') ? Result(it) : null;
  final String label, said;

  /// [said], where that's a day or a time.
  final When? date;

  /// When a message was written.
  final When? at;
  final String? group;

  /// null for what's no lab result.
  final Result? result;
}

class Result {
  Result(Json it)
    : flagged = flaggedOf(it),
      rangeSaid = it['range_said'] as String?,
      place = (it['place'] as num?)?.toDouble();
  final Flagged? flagged;
  final String? rangeSaid;

  /// Where it lies on a strip whose middle half is the range, from 0 to 1; null without one.
  final double? place;
}

typedef Edit = ({int id, String said, int n, When? from, When? to});
typedef Match = ({String ref, String said, When? day});

/// One record in words.
class RecordWords {
  RecordWords(Json it)
    : id = it['id'] as int,
      kind = _kind(it),
      kindSaid = it['kind_said'] as String,
      title = it['title'] as String,
      under = it['under'] as String,
      flagged = flaggedOf(it),
      when = When.of(it['at']) ?? When(it['day'] as String),
      end = When.of(it['end']),
      lines = readAll(it['lines'], Line.new),
      docs = readAll(it['docs'], (one) => (id: one['id'] as String, title: one['title'] as String)),
      can = {...(it['can'] as List).cast<String>()},
      edits = readAll(
        it['edits'],
        (one) => (
          id: one['id'] as int,
          said: one['said'] as String,
          n: one['n'] as int,
          from: When.of(one['from']),
          to: When.of(one['to']),
        ),
      ),
      same = readAll(it['same'], (one) => (id: one['id'] as int, said: one['said'] as String)),
      possible = readAll(
        it['possible'],
        (one) => (ref: one['ref'] as String, said: one['said'] as String, day: When.of(one['day'])),
      );
  final int id;
  final Kind kind;
  final String kindSaid, title, under;

  /// As its row in the list has it.
  final Flagged? flagged;

  /// Its day, and its time if it has one.
  final When when;

  /// Its last day, where it has more than one.
  final When? end;
  final List<Line> lines;

  /// Its documents, each with the id that opens it (documents.dart).
  final List<({String id, String title})> docs;

  /// What may be put right: "rename", "date", "hide", and more this version may not know.
  final Set<String> can;

  /// What was, each with the id that undoes it and how many that takes back.
  final List<Edit> edits;

  /// Results that also came from elsewhere, each with the id that shows them apart again.
  final List<({int id, String said})> same;
  final List<Match> possible;
}

/// What came of a correction, or of taking one back: what takes it back, null where nothing does, and what became of the
/// schedules and doses set for a medication ([notesIn]).
typedef Corrected = ({int? undo, List<String> notes});

/// Asks the engine. Each throws what [Engine.get] does; [Failure] reads it.
class Records {
  Records(this._engine, int profile) : _at = '/api/profiles/$profile';
  final Engine _engine;
  final String _at;

  /// A page of the list: of one kind or of all, with [words] in it or in its documents, [after] the page before, and only what
  /// the import [added] brought.
  Future<Listed> list({Kind? kind, String words = '', String? after, int? added}) async => readAnswer(
    await _engine.get(
      '$_at/phone/timeline',
      query: {'kind': ?kind?.name, if (words.isNotEmpty) 'q': words, 'after': ?after, 'added': ?added?.toString()},
    ),
    Listed.new,
  );

  Future<RecordWords> one(int id) async => readAnswer(await _engine.get('$_at/phone/records/$id'), RecordWords.new);

  /// Each ends with the id that undoes it.
  Future<Corrected> rename(int id, String title) => _edit({'event': id, 'action': 'rename', 'title': title});

  /// [t] is a day, which leaves the time as it is, or a day with a time.
  Future<Corrected> move(int id, String t) => _edit({'event': id, 'action': 'date', 't': t});
  Future<Corrected> hide(int id) => _edit({'event': id, 'action': 'hide'});
  Future<Corrected> say(String ref, {required bool same}) async =>
      _did(await _engine.post('$_at/same', {'ref': ref, 'same': same}));

  Future<Corrected> undoEdit(int edit) async => _undone(await _engine.delete('$_at/edits/$edit'));
  Future<Corrected> undoSame(int link) async => _undone(await _engine.delete('$_at/same/$link'));

  Future<Corrected> _edit(Json edit) async => _did(await _engine.post('$_at/edits', edit));
  static Corrected _did(Object? answer) => readAnswer(answer, (it) => (undo: it['id'] as int, notes: notesIn(it)));
  static Corrected _undone(Object? answer) => readAnswer(answer, (it) => (undo: null, notes: notesIn(it)));
}
