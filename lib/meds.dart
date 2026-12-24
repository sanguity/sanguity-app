/// One person's medications, as the engine tells of them. Every sentence, state and order here is the engine's
/// (server/phone_meds.py and phone_schedule.py there): nothing is counted, compared or put into words on this side.
library;

import 'dart:convert';
import 'dart:math';

import 'days.dart';
import 'engine/engine.dart';

typedef Json = Map<String, Object?>;

/// An answer that isn't as the app knows it is said as any other fault of the app's.
T _read<T>(Object? answer, T Function(Json) as) {
  try {
    return as((answer as Map).cast<String, Object?>());
  } on TypeError {
    throw EngineRefused(200, brokeSaid);
  } on FormatException {
    throw EngineRefused(200, brokeSaid);
  }
}

List<T> _all<T>(Object? list, T Function(Json) as) => [
  for (final one in list as List) as((one as Map).cast<String, Object?>()),
];
List<int> _ids(Object? list) => [...(list as List).cast<int>()];
List<String> _texts(Object? list) => [...(list as List).cast<String>()];

/// As it's written, once it's sure that it's a day.
String _day(Object? it) {
  final day = it as String;
  dateOf(day);
  return day;
}

/// What a request came to that didn't work.
class Failure {
  Failure(Object error)
    : said = switch (error) {
        EngineRefused(:final said) || EngineFailed(:final said) => said,
        _ => brokeSaid,
      },
      refused = error is EngineRefused && error.status >= 400 && error.status < 500,
      _answer = error is EngineRefused ? error.answer : const {};

  /// For the person to read.
  final String said;

  /// Whether the engine said no, so that nothing was done. Otherwise nobody knows: it may have been done.
  final bool refused;
  final Map<Object?, Object?> _answer;

  /// Whether it was refused for doses logged in between, which it then names.
  bool get isForOthers => _answer.containsKey('doses');

  /// Today as it is now, where the engine told.
  Today? get today => _there('any_time', Today.new);

  /// The schedule as it is now, where the engine told.
  Schedule? get schedule => _there('lines', Schedule.new);

  /// What of a form it's about, by the engine's name for it.
  String? get field => _answer['field'] is String ? _answer['field'] as String : null;

  T? _there<T>(String what, T Function(Json) as) {
    if (!_answer.containsKey(what)) return null;
    try {
      return _read(_answer, as);
    } on EngineRefused {
      return null;
    }
  }
}

/// What a dose is logged by: the engine's name for it, and the doses the person was shown beside it.
class Dose {
  Dose(Json it) : id = it['id'] as String, seen = _ids(it['seen']);
  final String id;
  final List<int> seen;
}

/// A medication: the engine's name for it, and its own.
typedef Med = ({String key, String name});

/// One of today's rows.
sealed class TodaysDose extends Dose {
  TodaysDose(super.it) : med = (key: it['key'] as String, name: it['name'] as String);
  final Med med;
  String get name => med.name;

  /// What's logged of it, so that two answers can be told apart.
  Object get _logged;

  /// Whether the same is logged of it as of [other], and beside the same doses of its medication.
  bool isLoggedAs(TodaysDose? other) => _logged == other?._logged;
  bool isShownAs(TodaysDose? other) => isLoggedAs(other) && '$seen' == '${other?.seen}';
}

/// One of today's with a time.
class TimedDose extends TodaysDose {
  TimedDose(super.it)
    : atSaid = it['at_said'] as String,
      amountSaid = it['amount_said'] as String?,
      state = it['state'] as String?,
      said = it['said'] as String?,
      loggedId = it['logged_id'] as int?,
      what = it['what'] as String;
  final String atSaid, what;
  final String? amountSaid;

  /// "taken", "late" or "skipped"; null while nothing is logged. [said] has it in words.
  final String? state, said;

  /// What takes it back; null also for one that came from another app.
  final int? loggedId;

  @override
  Object get _logged => (state, loggedId);
}

/// A medication that's taken today at no time of its own, with what's logged of it.
class UntimedDose extends TodaysDose {
  UntimedDose(super.it)
    : atSaid = it['at_said'] as String,
      amountSaid = it['amount_said'] as String?,
      doSaid = it['do_said'] as String,
      logged = _all(it['logged'], (one) => (id: one['id'] as int?, said: one['said'] as String));
  final String atSaid, doSaid;
  final String? amountSaid;
  final List<({int? id, String said})> logged;

  @override
  Object get _logged => logged.join();
}

class Today {
  Today(Json it)
    : day = _day(it['day']),
      timed = _all(it['today'], TimedDose.new),
      untimed = _all(it['any_time'], UntimedDose.new),
      weekSaid = it['week_said'] as String?,
      _asTold = jsonEncode([it['day'], it['today'], it['any_time']]);
  final String day;
  final List<TimedDose> timed;
  final List<UntimedDose> untimed;
  final String? weekSaid;
  final String _asTold;

  bool same(Today other) => _asTold == other._asTold;

  /// The row a dose was tapped on, as it is now.
  TodaysDose? row(String id) => [...timed, ...untimed].where((row) => row.id == id).firstOrNull;
}

/// A part of a long list, and where the engine goes on.
class Part<T> {
  const Part(this.rows, this.next);
  final List<T> rows;

  /// null: that was all.
  final Object? next;

  Part<T> and(Part<T> more) => Part([...rows, ...more.rows], more.next);
}

class MedNow {
  MedNow(Json it)
    : key = it['key'] as String,
      name = it['name'] as String,
      under = it['under'] as String,
      scheduleSaid = it['schedule_said'] as String?,
      supplySaid = it['supply_said'] as String?,
      lowSaid = it['low_said'] as String?;
  final String key, name, under;
  final String? scheduleSaid, supplySaid, lowSaid;
}

typedef MedEnded = ({String key, String name, String under});

class MedList {
  MedList(Json it)
    : this._(
        Today(it),
        Part(_all(it['now'], MedNow.new), it['now_next'] as int?),
        Part(
          _all(
            it['ended'],
            (one) => (key: one['key'] as String, name: one['name'] as String, under: one['under'] as String),
          ),
          it['ended_next'] as int?,
        ),
        it['ended_n'] as int,
      );
  const MedList._(this.today, this.now, this.ended, this.allEnded);
  final Today today;
  final Part<MedNow> now;
  final Part<MedEnded> ended;

  /// How many ended, with those that aren't here yet.
  final int allEnded;

  MedList copyWith({Today? today, Part<MedNow>? now, Part<MedEnded>? ended}) =>
      MedList._(today ?? this.today, now ?? this.now, ended ?? this.ended, allEnded);

  bool get isEmpty =>
      today.timed.isEmpty && today.untimed.isEmpty && now.rows.isEmpty && ended.rows.isEmpty && ended.next == null;
}

/// A row of a medication's lists: what it says, and below it more, if there's any.
typedef MedRow = ({int? id, String said, List<String> more});

/// The lists of a medication's page that come a part at a time, by the names the engine asks for the next part with.
enum MedRows {
  log('after'),
  changes('changes'),
  fills('fills'),
  listings('listings');

  const MedRows(this.query);
  final String query;
}

/// A dose of yesterday's schedule with nothing logged for it yet.
class OpenDose extends Dose {
  OpenDose(super.it) : atSaid = it['at_said'] as String, amountSaid = it['amount_said'] as String?;
  final String atSaid;
  final String? amountSaid;
}

/// What can be logged from a medication's page on one day.
class DayDoses extends Dose {
  DayDoses(super.it) : day = _day(it['day']), open = it['open'] == null ? const [] : _all(it['open'], OpenDose.new);
  final String day;
  final List<OpenDose> open;
}

class MedPage {
  MedPage(Json it)
    : kindSaid = it['kind_said'] as String,
      doseSaid = it['dose_said'] as String?,
      sinceSaid = it['since_said'] as String?,
      found = it['found'] as String,
      facts = _all(it['facts'], (one) => (label: one['label'] as String, said: one['said'] as String)),
      change = it['change'] == null
          ? const []
          : _all(
              it['change'],
              (one) => (label: one['label'] as String, said: one['said'] as String, listed: one['listed'] as String),
            ),
      again = _all(it['again'], (one) => one['said'] as String),
      supply = it['supply'] == null ? null : _read(it['supply'], Supply.new),
      weekSaid = _of(it['log'])['week_said'] as String?,
      today = _of(it['log'])['dose'] == null ? null : _read(_of(it['log'])['dose'], DayDoses.new),
      yesterday = _of(it['log'])['yesterday'] == null ? null : _read(_of(it['log'])['yesterday'], DayDoses.new),
      rows = {for (final kind in MedRows.values) kind: _part(kind, it)};
  final String kindSaid, found;
  final String? doseSaid, sinceSaid, weekSaid;
  final List<({String label, String said})> facts;

  /// What the person changed, beside what the records list.
  final List<({String label, String said, String listed})> change;
  final List<String> again;
  final Supply? supply;

  /// null where none can be logged.
  final DayDoses? today, yesterday;
  final Map<MedRows, Part<MedRow>> rows;

  static Json _of(Object? it) => (it as Map).cast<String, Object?>();

  static Part<MedRow> _part(MedRows kind, Json it) {
    final list = _of(it[kind.name]);
    MedRow row(Json one) => switch (kind) {
      MedRows.log => (
        id: one['id'] as int?,
        said: one['said'] as String,
        more: [?one['from_said'] as String?, ?one['note'] as String?],
      ),
      MedRows.changes => (id: null, said: one['said'] as String, more: [one['when'] as String]),
      MedRows.fills || MedRows.listings => (
        id: null,
        said: one['said'] as String,
        more: [one['when'] as String, ?one['under'] as String?],
      ),
    };
    return Part(_all(list['rows'], row), list['next']);
  }
}

class Supply {
  Supply(Json it) : lines = _texts(it['lines']), lowSaid = it['low_said'] as String?, counts = _texts(it['counts']);
  final List<String> lines, counts;
  final String? lowSaid;
}

/// The fields of a line of a schedule, as the form has them. An amount is the text typed: the engine reads it.
class LineFields {
  LineFields(Json it)
    : times = _all(it['times'], (one) => (at: one['at'] as String, amount: _amount(one), unit: one['unit'] as String)),
      days = {..._texts(it['days'])},
      from = it['from'] as String?,
      until = it['until'] as String?,
      asNeeded = it['asneeded'] as bool,
      usual = it['usual'] == null ? (amount: '', unit: '') : _read(it['usual'], _usual),
      reminds = it['on'] as bool,
      paused = it['paused'] as bool;
  final List<({String at, String amount, String unit})> times;
  final Set<String> days;
  final String? from, until;
  final bool asNeeded, reminds, paused;
  final ({String amount, String unit}) usual;

  static String _amount(Json one) => switch (one['amount']) {
    null => '',
    final num amount => '$amount',
    _ => throw const FormatException('Not an amount'),
  };
  static ({String amount, String unit}) _usual(Json one) => (amount: _amount(one), unit: one['unit'] as String);
}

class ScheduleLine extends LineFields {
  ScheduleLine(super.it)
    : id = it['id'] as int,
      said = it['said'] as String,
      stateSaid = it['state_said'] as String,
      can = {..._texts(it['can'])},
      was = it['was'] as String;
  final int id;
  final String said, stateSaid;

  /// Which of "edit", "remind", "pause" and "remove" may be done with it.
  final Set<String> can;

  /// Which version of the line this is, for the engine to tell whether it was changed since.
  final String was;
}

class Schedule {
  Schedule(Json it)
    : lines = _all(it['lines'], ScheduleLine.new),
      fresh = it['new'] == null ? null : _read(it['new'], LineFields.new),
      units = _texts(it['units']),
      days = _all(it['days'], (one) => (id: one['id'] as String, said: one['said'] as String));
  final List<ScheduleLine> lines;

  /// What a new line starts with; null where none can be set.
  final LineFields? fresh;
  final List<String> units;
  final List<({String id, String said})> days;
}

/// What the engine said of a change of a schedule, and its day then.
typedef Done = ({String said, String day});

/// Asks the engine. Each throws what [Engine.get] does; [Failure] reads it.
class Meds {
  Meds(this._engine, int profile) : _at = '/api/profiles/$profile/phone';
  final Engine _engine;
  final String _at;

  /// Another one for each thing that's to be done once.
  static String newOnce() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  Future<MedList> list([Map<String, String> from = const {}]) async =>
      _read(await _engine.get('$_at/medications', query: from), MedList.new);

  Future<MedPage> page(String key, [Map<String, String> from = const {}]) async =>
      _read(await _engine.get('$_at/medications/$key', query: from), MedPage.new);

  /// Logs [dose] as [state], at the time [at] ("HH:MM") if the person gave one. The same [once] for the same one sent again.
  Future<({Today today, int id, String said})> log(Json dose, {required String once}) async => _read(
    await _engine.post('$_at/doses', dose, once: once),
    (it) => (today: Today(it), id: it['logged_id'] as int, said: it['logged_said'] as String),
  );

  /// Takes a logged one back.
  Future<({Today today, String said})> undo(int id) async =>
      _read(await _engine.delete('$_at/doses/$id'), (it) => (today: Today(it), said: it['logged_said'] as String));

  Future<Schedule> schedule(String key) async => _read(await _engine.get(_schedule(key)), Schedule.new);

  Future<Done> add(String key, Json line, {required String once}) async =>
      _done(await _engine.post(_schedule(key), line, once: once));

  Future<Done> change(String key, int id, Json line) async => _done(await _engine.put(_schedule(key, id), line));

  Future<Done> remind(String key, int id, bool on) async => _done(await _engine.patch(_schedule(key, id), {'on': on}));

  Future<Done> pause(String key, int id, bool paused) async =>
      _done(await _engine.patch(_schedule(key, id), {'paused': paused}));

  Future<Done> remove(String key, int id) async => _done(await _engine.delete(_schedule(key, id)));

  String _schedule(String key, [int? id]) => '$_at/medications/$key/schedule${id == null ? '' : '/$id'}';
  static Done _done(Object? answer) => _read(answer, (it) => (said: it['done_said'] as String, day: _day(it['day'])));
}
