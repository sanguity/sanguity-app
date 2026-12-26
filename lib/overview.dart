/// One person's Overview, as the engine tells of it. Every sentence, value and order here is the engine's
/// (server/phone_overview.py there), and so is what's on it at all: nothing is counted, compared or put into words on this side.
library;

import 'dart:convert';

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'labs.dart' show LabValue;
import 'meds.dart' show TodayInShort;

/// A lab outside its range.
class OutsideRow {
  OutsideRow(Json it)
    : id = it['id'] as String,
      key = it['key'] as String,
      name = it['name'] as String,
      value = LabValue((it['value'] as Map).cast()),
      said = it['said'] as String;

  /// This row's alone.
  final String id;

  /// Opens the lab's page. Two rows can have the same.
  final String key;
  final String name, said;
  final LabValue value;
}

/// What came with files that the person hasn't seen here yet. [import] is what [Overviews.saw] says was seen.
typedef News = ({String said, String under, int import});

class Overview {
  Overview(Json it)
    : notices = readAll(
        it['notices'],
        (one) => (id: one['id'] as String, said: one['said'] as String, doses: one['doses_said'] as String?),
      ),
      headline = it['headline'] as String,
      under = orNone(it, 'under'),
      isEmpty = it['empty'] as bool,
      outside = readAll(it['outside'], OutsideRow.new),
      outsideSaid = orNone(it, 'outside_said'),
      outsideNotes = [...(it['outside_notes'] as List).cast<String>()],
      allergiesSaid = wordsOrNone((it['allergies'] as Map?)?['said']),
      doses = readAnswer(it['doses'], TodayInShort.new),
      news = orNone(it, 'new') == null
          ? null
          : readAnswer(
              it['new'],
              (one) => (said: one['said'] as String, under: one['under'] as String, import: one['import'] as int),
            ),
      nextSaid = orNone<Map>(it, 'next') == null ? null : (it['next'] as Map)['said'] as String,
      backup = readAnswer(it['backup'], (one) => (said: one['said'] as String, asks: one['asks'] as bool)),
      _besideDoses = jsonEncode({...it}..remove('doses'));

  /// What the app has to tell, over the rest. One with the id [damagedNotice] is about records that can't be read.
  /// doses: a second sentence, after a flight, on what comes of the doses logged before it.
  final List<({String id, String said, String? doses})> notices;
  static const damagedNotice = 'damaged';
  final String headline;
  final String? under;

  /// Whether the profile holds nothing at all.
  final bool isEmpty;
  final List<OutsideRow> outside;

  /// The heading of [outside]; null where none is.
  final String? outsideSaid;

  /// What [outside] leaves out, or what can't be judged.
  final List<String> outsideNotes;

  /// The first of the allergies by name. null: none is recorded, which doesn't mean that they have none.
  final String? allergiesSaid;

  /// Today's doses as they were at this answer. Doses has them as they are.
  final TodayInShort doses;
  final News? news;

  /// The next appointment.
  final String? nextSaid;
  final ({String said, bool asks}) backup;
  final String _besideDoses;

  /// Whether all but the doses is as it was.
  bool sameBesideDoses(Overview other) => _besideDoses == other._besideDoses;
}

/// What's asked of the engine about one profile's Overview.
class Overviews {
  Overviews(this._engine, int profile) : _at = '/api/profiles/$profile';
  final Engine _engine;
  final String _at;
  Future<void> _telling = Future.value();

  /// Once what was seen before is told, so that it isn't new here.
  Future<Overview> now() async {
    await _telling;
    return readAnswer(await _engine.get('$_at/phone/overview'), Overview.new);
  }

  /// They were shown the [News] with this import. One that doesn't get through is new again, and told the next time.
  void saw(int import) {
    Future<void> tell() async {
      try {
        await _engine.put('$_at/news/seen', {'import': import});
      } catch (_) {}
    }

    _telling = tell();
  }
}
