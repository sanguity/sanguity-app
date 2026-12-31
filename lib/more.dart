/// What's behind a person's initial, and what else is kept of them, as the engine tells of it. Every sentence and order here is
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

  /// The name the engine has by now; null: it isn't among the [fields].
  String? get name => fields.whereType<WordsField>().where((it) => it.key == 'name').firstOrNull?.value;
}

/// What Python's strip takes off, which isn't quite what Dart's trim does.
const _space = r'[\t-\r\x1c-\x20\x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';
final _around = RegExp('^$_space+|$_space+\$');

/// Whether the engine takes what was [typed] for the [name] of whom to remove: exactly, but for spaces around it
/// (delete_profile in its main.py). It judges it once more all the same.
bool isNameOf(String name, String typed) => typed.replaceAll(_around, '') == name;

/// Something the person changed, with what takes it back.
class ChangeRow {
  ChangeRow(Json it)
    : id = it['id'] as String,
      said = it['said'] as String,
      under = orNone(it, 'under'),
      day = When(it['day'] as String),
      again = it['again'] as String,
      isTaking = (it['undo'] as Map)['kind'] == 'taking',
      _undo = _requestOf(it['undo'] as Map);
  final String id, said;
  final String? under;
  final When day;

  /// What taking it back does.
  final String again;
  final String? _undo;

  /// Whether it's that a medication was marked as stopped, or as started again.
  final bool isTaking;

  /// Whether it's the last such mark of the medication whose page has [was] (Taking.was): the engine's name for what's undone
  /// ends with that version, which no other medication has.
  bool isOf(Object? was) => isTaking && was is String && was.isNotEmpty && (_undo?.endsWith('.$was') ?? false);

  /// Whether this version knows how to.
  bool get canUndo => _undo != null;

  static final _isId = RegExp(r'^[\w.-]*\w$');
  static String? _requestOf(Map<Object?, Object?> undo) => switch ((undo['kind'], undo['id'])) {
    ('edit', final int id) => 'edits/$id',
    ('same', final int id) => 'same/$id',
    ('taking', final String id) when _isId.hasMatch(id) => 'phone/medications/taking/$id',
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

/// An allergy or a condition, and what's said of it, as far as the records do: the reaction to it, how bad it is, its day.
typedef NamedOne = ({String name, List<String> under});

/// What's kept of the person that the app has no page for. The names of the engine's fields are only here.
class AlsoSaved {
  AlsoSaved(Json it)
    : said = orNone(it, 'said'),
      kinds = readAll(it['kinds'], (one) => one['said'] as String),
      allergies = _named(it['allergies']),
      conditions = _named(it['conditions']),
      allergiesSaid = wordsOrNone(it['allergies_said']),
      conditionsSaid = wordsOrNone(it['conditions_said']),
      _noneKnown = it['allergies_none'] == true,
      unread = orNone(it, 'unread');
  final String? said, unread;

  /// All of each, by name; null: the engine can't tell, and has how many there are among the [kinds].
  final List<NamedOne>? allergies, conditions;

  /// What the records say of them beside the names, or without any: that none is known, those that are over.
  final String? allergiesSaid, conditionsSaid;

  /// Whether [allergiesSaid] says that none are known, and nothing else.
  final bool _noneKnown;

  /// How many there are of each other kind, in words.
  final List<String> kinds;

  bool get tellsOfAllergies => (allergies ?? const []).isNotEmpty || allergiesSaid != null;

  /// Whether that's something to look out for.
  bool get warnsOfAllergies => (allergies ?? const []).isNotEmpty || allergiesSaid != null && !_noneKnown;
  bool get tellsOfConditions => (conditions ?? const []).isNotEmpty || conditionsSaid != null;
  bool get tells => tellsOfAllergies || tellsOfConditions;
  bool get isEmpty => kinds.isEmpty && !tells;

  static List<NamedOne>? _named(Object? list) =>
      list == null
      ? null
      : readAll(
          list,
          (one) => (
            name: one['name'] as String,
            under: [
              ?wordsOrNone(one['reactions_said']),
              ?wordsOrNone(one['severity_said']),
              ?orNone<String>(one, 'day_said'),
            ],
          ),
        );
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

  /// Ends with what it made of what's set for a medication ([notesIn]).
  Future<List<String>> undo(ChangeRow row) async => readAnswer(await _engine.delete('$_at/${row._undo!}'), notesIn);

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
