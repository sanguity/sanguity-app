/// Adding files to one person's records, as the engine tells of it. Every sentence, count and order here is the engine's
/// (server/phone_review.py, routes_phone_add.py and history.py there): nothing is counted, compared or put into words on this
/// side. A text can come out of the file itself, so it's only ever shown as plain text.
library;

import 'package:flutter/foundation.dart' show Listenable;

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'when.dart';

/// Of a review with a question that isn't as this version knows them: what's saved would depend on what nobody saw.
const cantAskSaid = "Something has to be asked about this file, and this version can't ask it. It can't be added.";

/// How far one is, by the engine's names for it. In [nothing] there's nothing to add, or it was turned down.
enum ReviewState { reading, review, nothing, saving, saved, failed }

typedef ReviewRow = ({String what, String? value, When? day, bool ahead});
typedef ReviewGroup = ({String name, int n, List<ReviewRow> rows, int more});

/// [open]: to be looked at first. [read]: noticed while the files were read, in the reader's words; else the app's own.
/// [unread]: that a whole file wasn't read. Those come before all others.
typedef ReviewNote = ({bool open, String said, bool read, bool unread});

/// The kinds of records there are, by the engine's names for their groups: one of them, and more than one.
const recordKinds = {
  'Lab results': ('lab result', 'lab results'),
  'Vital signs': ('vital sign', 'vital signs'),
  'Medications': ('medication', 'medications'),
  'Pharmacy fills': ('pharmacy fill', 'pharmacy fills'),
  'Visits': ('visit', 'visits'),
  'Conditions': ('condition', 'conditions'),
  'Allergies': ('allergy', 'allergies'),
  'Vaccines': ('vaccine', 'vaccines'),
  'Procedures': ('procedure', 'procedures'),
  'Imaging and other reports': ('report', 'imaging and other reports'),
  'Letters and notes': ('letter or note', 'letters and notes'),
  'Messages': ('message', 'messages'),
  'Calls and chart activity': ('call or chart entry', 'calls and chart entries'),
  'Appointments': ('appointment', 'appointments'),
  'Family history': ('entry of family history', 'entries of family history'),
};

/// The engine's titles of the files that are one person's export as a portal, a phone or Sanguity makes it: the only ones that
/// are added without a look. Of any other kind, as a spreadsheet, whose they are may stand where the engine can't tell, so the
/// person looks each time. python/tests/test_titles.py holds them to the engine's.
const exportTitles = {
  'MyChart export',
  'Health summary',
  'Health records file',
  'Apple Health export',
  'CareSpace export',
  'Sanguity export',
};

/// Files that nothing can be read out of, but that can be documents: [n] of them, [pictures] of which can be pages of one,
/// and what one would be called.
typedef Keep = ({int n, int pictures, String title});

/// [own]: the app's words; else a name out of the file or the records, in quotes.
typedef AskOption = ({String value, String said, bool own});

/// What has to be said about a file, or can be.
class Ask {
  Ask._(Json it)
    : id = it['id'] as String,
      said = it['said'] as String,
      why = it['why'] as String?,
      must = it['must'] as bool,
      many = it['many'] as bool,
      options = readAll(
        it['options'],
        (one) => (value: one['value'] as String, said: one['said'] as String, own: one['own'] as bool),
      ),
      picked = switch ((it['many'], it['picked'])) {
        (_, null) => null,
        (true, final List<Object?> values) => [for (final value in values) value as String],
        (false, final String value) => value,
        _ => throw const FormatException('Not an answer to it'),
      };

  static const _known = {'id', 'said', 'why', 'must', 'many', 'options', 'picked'};

  /// null: it isn't a question as this version knows them, so nobody could see all that an answer to it does.
  static Ask? of(Json it) {
    if (!it.keys.every(_known.contains)) return null;
    final Ask ask;
    try {
      ask = Ask._(it);
    } on TypeError {
      return null;
    } on FormatException {
      return null;
    }
    final values = {for (final option in ask.options) option.value};
    final isPickThere = switch (ask.picked) {
      null => true,
      final List<String> all => values.containsAll(all),
      final one => values.contains(one),
    };
    return values.isNotEmpty && isPickThere ? ask : null;
  }

  final String id, said;
  final String? why;

  /// Whether nothing is added before it's answered.
  final bool must;

  /// Whether several can be picked: then [picked] is a list of values, else it's one.
  final bool many;
  final List<AskOption> options;

  /// null: nothing yet.
  final Object? picked;
}

/// What a file would bring, or brought.
class Review {
  Review(Json it)
    : state = ReviewState.values.byName(it['state'] as String),
      title = it['title'] as String,
      from = When.of(it['from']),
      to = When.of(it['to']),
      headline = it['headline'] as String?,
      left = wordsOrNone(it['left']),
      already = it['already'] as String?,
      groups = readAll(
        it['groups'],
        (one) => (
          name: one['name'] as String,
          n: one['n'] as int,
          rows: readAll(
            one['rows'],
            (row) => (
              what: row['what'] as String,
              value: row['value'] as String?,
              day: When.of(row['day']),
              ahead: row['ahead'] as bool,
            ),
          ),
          more: one['more'] as int,
        ),
      ),
      later = it['later'] as String?,
      notes = readAll(
        it['notes'],
        (one) => (
          open: one['open'] as bool,
          said: one['said'] as String,
          read: one['read'] as bool,
          unread: one['unread'] as bool? ?? false,
        ),
      ),
      asks = [...readAll(it['asks'], Ask.of).nonNulls],
      hasUnknown = readAll(it['asks'], Ask.of).contains(null),
      button = it['button'] as String?,
      canAdd = it['can_add'] as bool,
      said = it['said'] as String?,
      stays = it['stays'] as String?,
      keep = switch (it['keep']) {
        null => null,
        final Object? one => readAnswer(
          one,
          (its) => (n: its['n'] as int, pictures: its['pictures'] as int, title: its['title'] as String),
        ),
      },
      import = it['import'] as int?,
      mark = it['mark'] as String;
  final ReviewState state;

  /// What kind of file it is, in words.
  final String title;
  final When? from, to;
  final String? headline, already, later, button, said;

  /// That some of it can't be added, and how much: for the top, as what's said of each is under the records.
  final String? left;

  /// What undoing it leaves, once it's saved.
  final String? stays;
  final List<ReviewGroup> groups;
  final List<ReviewNote> notes;

  /// What the engine says where the files name another than the person they're added to, or more than one; null: they don't.
  /// It has no sign of its own for that, so it's told by its words (engine/server/importers/_people.py).
  late final String? othersSaid = notes
      .where((note) => note.open && !note.read && !note.unread && _ofOthers.hasMatch(note.said))
      .firstOrNull
      ?.said;
  static final _ofOthers = RegExp(
    "This profile has another name|This profile's birth date is another|more than one name|hold records of",
  );

  final List<Ask> asks;

  /// Whether something is asked that this version can't show: then nothing may be added.
  final bool hasUnknown;

  /// Whether adding it has the file read again with the answers: so far the engine can tell nothing of its records.
  bool get isReadAgain => asks.isNotEmpty && groups.isEmpty && later == null && from == null && to == null;
  final bool canAdd;

  /// Whether it's one of [exportTitles].
  bool get isExport => exportTitles.contains(title);

  /// Whether something in it is dated after today: a slip in the file, for all anybody knows. Of each group that has any, the
  /// engine shows one, however many there are.
  bool get hasAhead => groups.any((group) => group.rows.any((row) => row.ahead));

  /// Whether it brings something else than records, as an export does with what's set of a person, or a kind this version
  /// doesn't know.
  bool get hasMore => groups.any(isMore);
  static bool isMore(ReviewGroup group) => !recordKinds.containsKey(group.name);

  /// Whether it's added without a tap: an export of which nobody has to answer anything, say whose it is, or look at what it
  /// does besides adding records, and every file of it was read. What was [left] out, and what the reader noticed, stops
  /// nothing: the page after says it.
  bool get goesStraightIn =>
      isExport &&
      state == ReviewState.review &&
      canAdd &&
      !hasUnknown &&
      asks.isEmpty &&
      said == null &&
      !isReadAgain &&
      !notes.any((note) => note.unread || note.open && !note.read) &&
      !hasAhead &&
      !hasMore;

  /// Whether it waits to be checked with nothing in it, to add or to answer.
  bool get isEmpty =>
      state == ReviewState.review &&
      !canAdd &&
      button == null &&
      asks.isEmpty &&
      !hasUnknown &&
      groups.isEmpty &&
      later == null;

  /// That these files can be kept as documents; null: they can't, or needn't.
  final Keep? keep;

  /// The number of what was added, once it's saved.
  final int? import;

  /// Stands for all that's said and asked here: only what has this one is added.
  final String mark;
}

/// The documents that files became, and what the engine says of that.
typedef KeptAs = ({List<({String id, String title})> docs, String? said});

/// One that waits, or went on without the app.
class Job {
  Job(Json it)
    : id = it['id'] as int,
      state = it['state'] as String,
      title = it['title'] as String? ?? it['label'] as String?,
      created = it['created'] as int;
  final int id;

  /// "queued", "running", "preview", "done", "failed" or "discarded".
  final String state;

  /// The file's name.
  final String? title;

  /// In seconds since 1970.
  final int created;
}

/// How something came into the records, as far as this version knows: what can be done about it once it's undone.
enum CameFrom { file, keptFile, scan, typed, unknown }

/// Something that was added before.
class Added {
  Added(Json it)
    : id = it['id'] as int,
      at = it['at'] as int,
      file = wordsOrNone(it['file']),
      _name = wordsOrNone(it['name']),
      _label = it['label'] as String,
      from = switch ((it['origin'], it['format'], it['file'])) {
        _ when it['kept'] is String => CameFrom.keptFile,
        ('manual', 'documents', null) || ('upload', 'documents', null) => CameFrom.scan,
        (_, _, final String _) => CameFrom.file,
        ('manual', _, null) => CameFrom.typed,
        _ => CameFrom.unknown,
      },
      job = it['job'] as int?,
      canUndo = it['can_undo'] as bool,
      notes = it['notes'] == null ? [?wordsOrNone(it['note'])] : notesIn(it),
      undoneAt = switch (it['state']) {
        'active' => null,
        'undone' => it['undone_at'] as int,
        _ => throw const FormatException('Not a state of an import'),
      };
  final int id;

  /// In seconds since 1970, as [undoneAt]. With the [id] it says which one is meant.
  final int at;

  /// The file's own name; null where it was no file, and from an engine that doesn't tell.
  final String? file;
  final String? _name;
  final String _label;
  String get title => file ?? _name ?? _label;

  /// Whether that's a name of its own, and not only what kind of thing it was.
  bool get isNamed => file != null || _name != null;

  /// What kind of thing it was, where the [title] doesn't say.
  String? get kind => file != null
      ? _name ?? _label
      : _name != null
      ? _label
      : null;
  final CameFrom from;
  final int? job;
  final bool canUndo;

  /// What its undo does to what was set for the medications it brought, or did, a sentence each; or why it can't be undone.
  final List<String> notes;

  /// null: it's there.
  final int? undoneAt;
}

/// Where questions are answered.
abstract interface class Answering implements Listenable {
  /// The question of that [Ask.id] as it's asked by now; null: it isn't any more.
  Ask? askOf(String id);

  /// What's picked there, whether or not the engine has it yet.
  Object? pickOf(Ask ask);

  /// Whether they take an answer.
  bool get canAnswer;

  /// null takes it back.
  void answer(Ask ask, Object? value);

  /// Why the last answer there wasn't taken, or isn't there any more.
  String? wrongWith(Ask ask);
}

/// Asks the engine. Each throws what [Engine.get] does; [Failure] reads it.
class Imports {
  Imports(this.engine, int profile) : _at = '/api/profiles/$profile';
  final Engine engine;
  final String _at;

  /// The files at sanguity/tmp/adding, called [names], as one import: its number. It can take minutes. [once] names it to
  /// [stop] until then.
  Future<int> add(List<String> names, {required String once}) async =>
      readAnswer(await engine.post('$_at/phone/add', {'names': names}, once: once), (it) => it['id'] as int);

  Future<Review> review(int job) async => readAnswer(await engine.get('$_at/jobs/$job/review'), Review.new);

  /// Keeps an answer: one of the options' values, a list of them where many can be picked, or null to take it back.
  Future<Review> answer(int job, String ask, Object? value) async => readAnswer(
    await engine.post('$_at/jobs/$job/review', {
      'answers': {ask: value},
    }),
    Review.new,
  );

  /// Saves it, or has it read again with the answers, where the engine still says what [mark] stands for. A refusal of status 409 has the review as it is now.
  Future<Review> save(int job, String mark) async =>
      readAnswer(await engine.post('$_at/jobs/$job/add', {'mark': mark}), Review.new);

  /// Its files become documents, or the pictures among them pages of [one]: called [title], where it's one document, and of
  /// the paper's [day], "YYYY-MM-DD".
  Future<KeptAs> keep(int job, {required String? title, required String? day, required bool one}) async => readAnswer(
    await engine.post('$_at/jobs/$job/keep', {'title': title, 'day': day, 'one': one}),
    (it) => (
      docs: readAll(it['docs'], (doc) => (id: doc['doc'] as String, title: doc['title'] as String)),
      said: it['said'] as String?,
    ),
  );

  Future<void> discard(int job) => engine.post('$_at/jobs/$job/discard', const <String, Object?>{});

  /// Ends the one import that's named: by its number, or by the word it was sent with until it has one. false: there's
  /// nothing of that name to end just now, or it's being saved.
  Future<bool> stop({int? job, String? once}) async => readAnswer(
    await engine.post('/api/phone/reading/stop', job != null ? {'job': job} : {'once': once}),
    (it) => it['stopped'] as bool,
  );

  Future<Job> job(int id) async => readAnswer(await engine.get('$_at/jobs/$id'), Job.new);

  /// The latest, or all that wait to be checked, the newest first.
  Future<List<Job>> jobs({bool waiting = false}) async =>
      _each(await engine.get('$_at/jobs', query: {if (waiting) 'state': 'preview'}), Job.new);

  /// The newest first.
  Future<List<Added>> added() async =>
      readAnswer(await engine.get('$_at/imports'), (it) => readAll(it['imports'], Added.new));

  /// As it is once it's undone.
  Future<Added> undo(Added it) async => readAnswer(
    await engine.post('$_at/imports/${it.id}/undo', const <String, Object?>{}, query: {'at': '${it.at}'}),
    Added.new,
  );

  static List<T> _each<T>(Object? list, T Function(Json) as) =>
      readAnswer({'all': list}, (it) => readAll(it['all'], as));
}

/// What a refusal of a save says besides its words.
extension OfReviews on Failure {
  /// The review as it is now, where the engine told.
  Review? get review {
    if (!answer.containsKey('review')) return null;
    try {
      return readAnswer(answer['review'], Review.new);
    } on EngineRefused {
      return null;
    }
  }
}
