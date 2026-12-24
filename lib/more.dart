/// What More's pages show of one person, as the engine tells of it, and what they ask of it. Every sentence and order here is
/// the engine's (server/routes_phone_more.py there): nothing is counted, compared or judged on this side.
library;

import 'dart:async';

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'shown.dart';
import 'when.dart';

export 'engine/answer.dart' show Failure, Json;

/// One of a few, by the engine's name for it.
typedef Option = ({String value, String said});

List<Option> _options(Object? list) =>
    readAll(list, (one) => (value: one['value'] as String, said: one['said'] as String));

/// A field of the profile's form, by its kind.
sealed class ProfileField {
  ProfileField(Json it)
    : key = it['key'] as String,
      label = it['label'] as String,
      said = it['said'] as String,
      under = orNone(it, 'under');
  final String key, label;

  /// What it's set to, in words.
  final String said;
  final String? under;

  static const _known = {
    'name', 'birthDate', 'sex', 'units.lab', 'units.weight', 'units.temperature', 'units.height', 'ranges', //
  };

  /// null: one this version doesn't know, of an engine that has more. It's left out, and the rest stands.
  static ProfileField? of(Json it) => !_known.contains(it['key'])
      ? null
      : switch (it['kind']) {
          'text' => WordsField(it),
          'day' => DayField(it),
          'choice' => ChoiceField(it),
          'ranges' => RangesField(it),
          _ => null,
        };
}

class WordsField extends ProfileField {
  WordsField(super.it) : value = it['value'] as String;
  final String value;
}

class DayField extends ProfileField {
  DayField(super.it) : day = (it['value'] as String).isEmpty ? null : When(it['value'] as String).day;

  /// null: none is set.
  final DateTime? day;
}

class ChoiceField extends ProfileField {
  ChoiceField(super.it) : value = it['value'] as String, options = _options(it['options']);
  final String value;
  final List<Option> options;
}

/// The person's own ranges.
class RangesField extends ProfileField {
  RangesField(super.it)
    : ranges = readAll(it['value'], (one) => one),
      rows = [...(it['rows'] as List).cast<String>()],
      columns = readAll(
        it['columns'],
        (one) => (
          key: one['key'] as String,
          label: one['label'] as String,
          options: one['options'] == null ? null : _options(one['options']),
        ),
      ),
      labs = readAll(it['labs'], (one) => (name: one['name'] as String, unit: one['unit'] as String)) {
    if (rows.length != ranges.length) throw const FormatException('Not a row for each range');
  }

  /// As the engine has them, to be sent back whole; and each in words.
  final List<Json> ranges;
  final List<String> rows;

  /// What a range is made of.
  final List<({String key, String label, List<Option>? options})> columns;

  /// The labs there are, to choose from.
  final List<({String name, String unit})> labs;
}

class ProfilePage {
  ProfilePage(Json it)
    : fields = [...readAll(it['fields'], ProfileField.of).nonNulls],
      removing = readAnswer(
        it['removing'],
        (one) => (said: one['said'] as String, backup: one['backup'] as String, confirm: one['confirm'] as String),
      ),
      exportSaid = (it['export'] as Map)['said'] as String,
      unread = orNone(it, 'unread');
  final List<ProfileField> fields;

  /// What goes with them, when a backup was saved, and what the name is to be typed for.
  final ({String said, String backup, String confirm}) removing;
  final String exportSaid;

  /// That some of it can't be read.
  final String? unread;
}

/// Something the person changed, with what takes it back.
class ChangeRow {
  ChangeRow(Json it)
    : id = it['id'] as String,
      said = it['said'] as String,
      under = orNone(it, 'under'),
      day = When(it['day'] as String),
      again = it['again'] as String,
      _undo = _requestOf(it['undo'] as Map);
  final String id, said;
  final String? under;
  final When day;

  /// What taking it back does.
  final String again;
  final String? _undo;

  /// Whether this version knows how to.
  bool get canUndo => _undo != null;

  static String? _requestOf(Map<Object?, Object?> undo) => switch ((undo['kind'], undo['id'])) {
    ('edit', final int id) => 'edits/$id',
    ('same', final int id) => 'same/$id',
    _ => null,
  };
}

class ChangeRows {
  ChangeRows(Json it)
    : this._(
        readAll(it['rows'], ChangeRow.new),
        next: orNone(it, 'next'),
        said: orNone(it, 'said'),
        unread: orNone(it, 'unread'),
      );
  ChangeRows._(this.rows, {required this.next, required this.said, required this.unread});
  final List<ChangeRow> rows;

  /// Where the engine goes on; null: that was all.
  final String? next;

  /// That there are none.
  final String? said;
  final String? unread;

  ChangeRows and(ChangeRows more) =>
      ChangeRows._([...rows, ...more.rows], next: more.next, said: said, unread: unread ?? more.unread);
}

/// An allergy or a condition, and what's said of its day, if there's one.
typedef NamedOne = ({String name, String? daySaid});

/// What's kept of the person that the app has no page for.
class AlsoSaved {
  AlsoSaved(Json it)
    : said = orNone(it, 'said'),
      _kinds = readAll(it['kinds'], (one) => (kind: one['kind'] as String, said: one['said'] as String)),
      allergies = _named(it['allergies']),
      conditions = _named(it['conditions']),
      allergiesSaid = wordsOrNone(it['allergies_said']),
      conditionsSaid = wordsOrNone(it['conditions_said']),
      unread = orNone(it, 'unread');
  final String? said, unread;

  /// All of each, by name; null: the engine can't tell.
  final List<NamedOne>? allergies, conditions;

  /// What the records say of them beside the names, or without any: that none is known, those that are over.
  final String? allergiesSaid, conditionsSaid;
  final List<({String kind, String said})> _kinds;

  /// How many allergies and conditions there are, in words: where nothing else tells of them, or only of one of the two.
  /// An allergy is never left out in silence.
  String? get countSaid => tells && allergies != null && conditions != null
      ? null
      : _kinds.where((one) => one.kind == _both).map((one) => one.said).firstOrNull;

  /// How many there are of each kind, in words, but not of what's told of by name.
  List<String> get kinds => [
    ?countSaid,
    for (final one in _kinds)
      if (one.kind != _both) one.said,
  ];

  bool get tellsOfAllergies => (allergies ?? const []).isNotEmpty || allergiesSaid != null;
  bool get tellsOfConditions => (conditions ?? const []).isNotEmpty || conditionsSaid != null;
  bool get tells => tellsOfAllergies || tellsOfConditions;
  bool get isEmpty => _kinds.isEmpty && !tells;

  /// The kind the engine counts the two in.
  static const _both = 'problems';

  static List<NamedOne>? _named(Object? list) =>
      list == null ? null : readAll(list, (one) => (name: one['name'] as String, daySaid: orNone(one, 'day_said')));
}

/// The file an export made, under the app's folder for passing files; and what couldn't be read, so isn't in it.
typedef ExportFile = ({String path, String name, String? said});

/// Asks the engine about one person. Each throws what [Engine.get] does; [Failure] reads it.
class More {
  More(this._engine, int profile) : _at = '/api/profiles/$profile';
  final Engine _engine;
  final String _at;

  Future<ProfilePage> page() async => readAnswer(await _engine.get('$_at/phone/profile'), ProfilePage.new);

  /// Sets one field. The answer is how all of it is now.
  Future<ProfilePage> set(String key, Object? value) async =>
      readAnswer(await _engine.put('$_at/phone/profile', {'key': key, 'value': value}), ProfilePage.new);

  Future<ChangeRows> changes([String? after]) async =>
      readAnswer(await _engine.get('$_at/phone/changes', query: {'after': ?after}), ChangeRows.new);

  Future<void> undo(ChangeRow row) => _engine.delete('$_at/${row._undo!}');

  Future<AlsoSaved> also() async => readAnswer(await _engine.get('$_at/phone/also'), AlsoSaved.new);

  /// Has the file made: it takes as long as it takes, unless [exported] stops it.
  Future<ExportFile> export() async => readAnswer(await _engine.post('$_at/phone/export', const {}), (it) {
    final name = it['name'] as String, path = it['path'] as String;
    if (name.contains('/') || path != 'export/$name') throw const FormatException('Not where an export is');
    return (path: path, name: name, said: orNone<String>(it, 'said'));
  });

  /// Has it deleted, or stopped.
  Future<void> exported() => _engine.delete('$_at/phone/export');
}

/// The profile's form as it is now.
class ShownProfile extends Shown<ProfilePage> {
  ShownProfile(super.lock, this._more, this._changed);
  final More _more;

  /// Told once a field was set, or may have been, with its key: also where the person has left the page meanwhile.
  final void Function(String key) _changed;
  Future<void> _last = Future.value();

  @override
  Future<ProfilePage> ask() => _more.page();

  /// One at a time, in the order they were made: each answer is the whole form. null: it's set.
  Future<Failure?> set(String key, Object? value) async {
    final before = _last, mine = Completer<void>();
    _last = mine.future;
    await before;
    try {
      answered(await _more.set(key, value));
      _changed(key);
      return null;
    } catch (error) {
      final failure = Failure(error);
      if (!failure.refused) _changed(key); // nobody knows
      return failure;
    } finally {
      mine.complete();
    }
  }
}

/// Changes you made, page by page.
class ShownChanges extends ShownPages<ChangeRows> {
  ShownChanges(super.lock, this._more);
  final More _more;

  @override
  Future<ChangeRows> first() => _more.changes();
  @override
  bool goesOn(ChangeRows here) => here.next != null;
  @override
  Future<ChangeRows> withNext(ChangeRows here) async => here.and(await _more.changes(here.next));
}
