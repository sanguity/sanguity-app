/// One person's medications, as the engine tells of them. Every sentence, state and order here is the engine's
/// (server/phone_meds.py and phone_schedule.py there): nothing is counted, compared or put into words on this side.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'when.dart';

export 'engine/answer.dart' show Failure, Json;

List<int> _ids(Object? list) => [...(list as List).cast<int>()];
List<String> _texts(Object? list) => [...(list as List).cast<String>()];

/// As it's written, once it's sure that it's a day.
String _day(Object? it) {
  final day = it as String;
  When(day);
  return day;
}

/// What a refusal says besides its words.
extension OfMeds on Failure {
  /// Whether it was refused for doses logged in between, which it then names.
  bool get isForOthers => answer.containsKey('doses');

  /// Whether nothing was logged as the dose's time is some way ahead, and [said] asks if it was taken all the same.
  bool get asksEarly => status == 409 && answer['early'] == true;

  /// Today as it is now, where the engine told.
  Today? get today => _there('any_time', Today.new);

  /// The schedule as it is now, where the engine told.
  Schedule? get schedule => _there('lines', Schedule.new);

  /// What of a form it's about, by the engine's name for it.
  String? get field => answer['field'] is String ? answer['field'] as String : null;

  T? _there<T>(String what, T Function(Json) as) {
    if (!answer.containsKey(what)) return null;
    try {
      return readAnswer(answer, as);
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
  TodaysDose(super.it) : med = (key: it['key'] as String, name: it['name'] as String), _asTold = jsonEncode(it);
  final Med med;
  final String _asTold;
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
    : at = it['at'] as String,
      atSaid = it['at_said'] as String,
      amountSaid = it['amount_said'] as String?,
      state = it['state'] as String?,
      said = it['said'] as String?,
      beforeSaid = orNone(it, 'before_said'),
      thereSaid = orNone(it, 'there_said'),
      loggedId = it['logged_id'] as int?,
      what = it['what'] as String;
  final String atSaid, what;

  /// "08:00", by the phone's clock.
  final String at;
  final String? amountSaid;

  /// "taken", "late" or "skipped"; null while nothing is logged. [said] has it in words.
  final String? state, said;

  /// Of one that's open: that one was logged in another time zone since the dose before it, or after it.
  final String? beforeSaid;

  /// Of one that's logged: that this is the dose of a time in another time zone.
  final String? thereSaid;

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
      doSaid = orNone(it, 'do_said'),
      logged = readAll(it['logged'], (one) => (id: one['id'] as int?, said: one['said'] as String));
  final String atSaid;

  /// What logs one now; null where its schedule gives none today, and none can be logged from here.
  final String? doSaid;
  final String? amountSaid;
  final List<({int? id, String said})> logged;

  @override
  Object get _logged => logged.join();
}

class Today {
  Today(Json it)
    : day = _day(it['day']),
      timed = readAll(it['today'], TimedDose.new),
      untimed = readAll(it['any_time'], UntimedDose.new),
      weekSaid = orNone(it, 'week_said');
  Today._(this.day, this.timed, this.untimed, this.weekSaid);
  final String day;
  final List<TimedDose> timed;
  final List<UntimedDose> untimed;
  final String? weekSaid;

  Iterable<TodaysDose> get _rows => [...timed, ...untimed];

  /// Whether the rows are the same ones, each as it was.
  bool same(Today other) =>
      day == other.day &&
      listEquals([for (final row in _rows) row._asTold], [for (final row in other._rows) row._asTold]);

  /// The dose a reminder of this [moment] was of, by the phone's clock: the first of that time that's still open. Not
  /// [isExact], it's only when that was tapped: then the last open one whose time has come. null: there's none on this day.
  TimedDose? reminded(DateTime moment, {required bool isExact}) {
    final local = moment.toLocal(), time = isoTime(.fromDateTime(local));
    if (isoDay(local) != day) return null;
    if (!isExact) return timed.where((row) => row.state == null && row.at.compareTo(time) <= 0).lastOrNull;
    final its = timed.where((row) => row.at == time);
    return its.where((row) => row.state == null).firstOrNull ?? its.firstOrNull;
  }

  /// How many of those with a time are done with: taken, or skipped on purpose. The engine leaves both out of what's still
  /// open, and says in [weekSaid] which was which.
  int get done => timed.where((row) => row.state != null).length;

  /// Whether the time of [row] has gone by on the phone's clock and nothing is logged of it.
  bool isPast(TimedDose row, DateTime now) =>
      row.state == null && isoDay(now) == day && row.at.compareTo(isoTime(.fromDateTime(now))) < 0;

  /// When the next open one is [isPast]; null: none will be on this day.
  DateTime? nextPast(DateTime now) {
    if (isoDay(now) != day) return null;
    final time = isoTime(.fromDateTime(now));
    final next = timed.where((row) => row.state == null && row.at.compareTo(time) >= 0).firstOrNull;
    if (next == null) return null;
    final [hour, minute] = [...next.at.split(':').map(int.parse)];
    return DateTime(now.year, now.month, now.day, hour, minute + 1);
  }

  /// The row a dose was tapped on, as it is now.
  TodaysDose? row(String id) => _rows.where((row) => row.id == id).firstOrNull;

  /// Of this one only the rows that [other] has.
  Today _asFarAs(Today other) {
    bool has(TodaysDose row) => other.row(row.id) != null;
    return Today._(day, [...timed.where(has)], [...untimed.where(has)], weekSaid);
  }
}

/// What an answer says of the schedule lines that can't be read; null: it has none.
String? _damaged(Json it) => (orNone<Map<Object?, Object?>>(it, 'damaged')?['said']) as String?;

/// Today as the Overview has it: on a day of very many doses it's only open ones, as many as have room there.
class TodayInShort {
  TodayInShort(Json it)
    : this._(
        Today(it),
        isWhole: it['more'] as int == 0,
        moreSaid: orNone(it, 'more_said'),
        noneSaid: orNone(it, 'none_said'),
        damagedSaid: _damaged(it),
      );
  TodayInShort._(
    this.today, {
    required this.isWhole,
    required this.moreSaid,
    required this.noneSaid,
    required this.damagedSaid,
  });
  final Today today;

  /// Whether Medications has no more of them.
  final bool isWhole;

  /// That Medications has more; and why there are none.
  final String? moreSaid, noneSaid;

  /// That lines of a schedule can't be read, so that doses may be missing here.
  final String? damagedSaid;

  /// Whether nothing of the day is left to take: every dose with a time is done with. Never where doses may be missing here, and
  /// not where a medication without a time has nothing logged, unless it's one that's only taken when it's needed.
  bool get isAllDone =>
      isWhole &&
      damagedSaid == null &&
      today.timed.isNotEmpty &&
      today.done == today.timed.length &&
      !today.untimed.any((row) => row.doSaid != null && row.logged.isEmpty && row.atSaid != _asNeededSaid);

  /// The engine's words for one of those. (Should it ever say it otherwise, the day isn't said to be done.)
  static const _asNeededSaid = 'As needed';

  /// Whether what's taken today has no times at all, as after a hospital's came: no schedule says when. (As above: should the
  /// engine ever say it otherwise, none is offered.)
  bool get hasNoTimes => today.timed.isEmpty && today.untimed.any((row) => row.atSaid == 'Any time');

  /// Whether there's anything to show of it.
  bool get saysSomething =>
      today.timed.isNotEmpty || today.untimed.isNotEmpty || [today.weekSaid, moreSaid, noneSaid].nonNulls.isNotEmpty;

  /// The same rows as they are [now], of the whole day. Those of a day that's over stay until this is asked for again.
  TodayInShort asOf(Today now) => !isWhole && now.day != today.day
      ? this
      : TodayInShort._(
          isWhole ? now : now._asFarAs(today),
          isWhole: isWhole,
          moreSaid: moreSaid,
          noneSaid: noneSaid,
          damagedSaid: damagedSaid,
        );
}

/// A part of a long list, and where the engine goes on.
class Part<T> {
  const Part(this.rows, this.next) : _isLonger = false;
  const Part._longer(this.rows, this.next) : _isLonger = true;
  final List<T> rows;
  final bool _isLonger;

  /// null: that was all.
  final Object? next;

  /// Whether it's more than the engine gives at once, also where all of it is here by now.
  bool get goesOn => _isLonger || next != null;

  Part<T> and(Part<T> more) => Part._longer([...rows, ...more.rows], more.next);
}

class MedNow {
  MedNow(Json it)
    : key = it['key'] as String,
      name = it['name'] as String,
      under = it['under'] as String,
      scheduleSaid = it['schedule_said'] as String?,
      supplySaid = it['supply_said'] as String?,
      lowSaid = it['low_said'] as String?,
      pausedSaid = wordsOrNone(it['paused_said']);
  final String key, name, under;
  final String? scheduleSaid, supplySaid, lowSaid;

  /// That its schedule, or a line of it, is paused.
  final String? pausedSaid;
}

typedef MedEnded = ({String key, String name, String under});

class MedList {
  MedList(Json it)
    : this._(
        Today(it),
        Part(readAll(it['now'], MedNow.new), it['now_next'] as int?),
        Part(
          readAll(
            it['ended'],
            (one) => (key: one['key'] as String, name: one['name'] as String, under: one['under'] as String),
          ),
          it['ended_next'] as int?,
        ),
        it['ended_n'] as int,
        _damaged(it),
        _texts(it['unsure_said']),
        orNone(it, 'doses_said'),
      );
  const MedList._(this.today, this.now, this.ended, this.allEnded, this.damagedSaid, this.unsureSaid, this.dosesSaid);
  final Today today;
  final Part<MedNow> now;
  final Part<MedEnded> ended;

  /// How many ended, with those that aren't here yet.
  final int allEnded;

  /// As [TodayInShort.damagedSaid].
  final String? damagedSaid;

  /// What the records don't settle of what's taken now, each said once.
  final List<String> unsureSaid;

  /// After a flight: what comes of the doses logged before it, as the Overview says it.
  final String? dosesSaid;

  MedList copyWith({Today? today, Part<MedNow>? now, Part<MedEnded>? ended}) => MedList._(
    today ?? this.today,
    now ?? this.now,
    ended ?? this.ended,
    allEnded,
    damagedSaid,
    unsureSaid,
    dosesSaid,
  );

  bool get isEmpty =>
      today.timed.isEmpty &&
      today.untimed.isEmpty &&
      now.rows.isEmpty &&
      ended.rows.isEmpty &&
      ended.next == null &&
      damagedSaid == null;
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
  OpenDose(super.it)
    : atSaid = it['at_said'] as String,
      amountSaid = it['amount_said'] as String?,
      beforeSaid = orNone(it, 'before_said');
  final String atSaid;

  /// [beforeSaid]: as [TimedDose.beforeSaid].
  final String? amountSaid, beforeSaid;
}

/// What can be logged from a medication's page on one day.
class DayDoses extends Dose {
  DayDoses(super.it) : day = _day(it['day']), open = it['open'] == null ? const [] : readAll(it['open'], OpenDose.new);
  final String day;
  final List<OpenDose> open;
}

/// A medication of the person's own, as its form has it.
class OwnMed {
  OwnMed(Json it)
    : id = it['id'] as int,
      was = it['was'],
      fields = {
        for (final name in names)
          name: switch (it['fields']) {
            final Map<Object?, Object?> all => all[name] as String,
            _ => throw const FormatException('No fields'),
          },
      },
      asks = _remove(it, 'asks'),
      refused = _remove(it, 'refused') {
    if ((asks == null) == (refused == null)) throw const FormatException('Whether it can be removed');
  }
  static const names = ['name', 'strength', 'dose', 'route', 'prescriber', 'note', 'reason', 'start', 'stop'];
  static String? _remove(Json it, String what) => orNone((it['remove'] as Map).cast<String, Object?>(), what);
  final int id;

  /// By the engine's names; empty where nothing is known.
  final Map<String, String> fields;

  /// Which version of it that is: the engine's own, and only sent back.
  final Object? was;

  /// What removing it asks, or why it can't be removed. One of them.
  final String? asks, refused;
}

/// The form that says that a medication the records brought isn't taken any more, or is again: all of it is the engine's.
class Taking {
  Taking(Json it)
    : can = it['can'] as String,
      button = it['button'] as String,
      under = it['under'] as String,
      dayLabel = _dayOf(it)['label'] as String,
      day = _day(_dayOf(it)['value']),
      first = _dayOf(it)['first'] == null ? null : _day(_dayOf(it)['first']),
      last = _day(_dayOf(it)['last']),
      whyLabel = orNone<Map>(it, 'why')?['label'] as String?,
      save = it['save'] as String,
      was = it['was'];
  static Map _dayOf(Json it) => it['day'] as Map;

  /// Which of the two it is. Only sent back, as [was] is: which version of the medication that's for.
  final String can;
  final Object? was;

  /// The words of the button to it, which are its title too; what comes of it; and the words of the button that saves.
  final String button, under, save;

  /// The day it starts with, and the first and the last it can be; no [first]: any.
  final String dayLabel, day, last;
  final String? first;

  /// null: it doesn't ask why.
  final String? whyLabel;
}

/// What was said of that, and what it made of the schedule; [page] is the key of the medication's page now, and [day] the engine's.
typedef TakingDone = ({String page, String said, List<String> notes, String day});

/// What the person changed of a medication, and what the records list there.
typedef MedChange = ({String label, String said, String listed});

class MedPage {
  MedPage(Json it)
    : name = it['name'] as String,
      taking = orNone<Map>(it, 'taking') == null ? null : readAnswer(it['taking'], Taking.new),
      own = it['own'] == null ? null : readAnswer(it['own'], OwnMed.new),
      kindSaid = it['kind_said'] as String,
      doseSaid = it['dose_said'] as String?,
      unsureSaid = orNone(it, 'unsure_said'),
      sinceSaid = it['since_said'] as String?,
      found = it['found'] as String?,
      facts = readAll(it['facts'], (one) => (label: one['label'] as String, said: one['said'] as String)),
      change = it['change'] == null
          ? const []
          : readAll(
              it['change'],
              (one) => (label: one['label'] as String, said: one['said'] as String, listed: one['listed'] as String),
            ),
      again = readAll(it['again'], (one) => one['said'] as String),
      supply = it['supply'] == null ? null : readAnswer(it['supply'], Supply.new),
      weekSaid = _of(it['log'])['week_said'] as String?,
      today = _of(it['log'])['dose'] == null ? null : readAnswer(_of(it['log'])['dose'], DayDoses.new),
      yesterday = _of(it['log'])['yesterday'] == null ? null : readAnswer(_of(it['log'])['yesterday'], DayDoses.new),
      rows = {for (final kind in MedRows.values) kind: _part(kind, it)};
  final String name;

  /// What can be changed and removed: null for one the records brought.
  final OwnMed? own;

  /// null: it can neither be stopped nor started again here.
  final Taking? taking;
  final String kindSaid;

  /// [found] is what the records have of it, where the lines above don't say it already.
  final String? doseSaid, sinceSaid, found, weekSaid;

  /// What the records don't settle of its dose.
  final String? unsureSaid;
  final List<({String label, String said})> facts;

  /// What the person changed, beside what the records list.
  final List<MedChange> change;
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
    return Part(readAll(list['rows'], row), list['next']);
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
    : times = readAll(
        it['times'],
        (one) => (at: one['at'] as String, amount: _amount(one), unit: one['unit'] as String),
      ),
      days = {..._texts(it['days'])},
      from = it['from'] as String?,
      until = it['until'] as String?,
      asNeeded = it['asneeded'] as bool,
      usual = it['usual'] == null ? (amount: '', unit: '') : readAnswer(it['usual'], _usual),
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
    : lines = readAll(it['lines'], ScheduleLine.new),
      fresh = it['new'] == null ? null : readAnswer(it['new'], LineFields.new),
      units = _texts(it['units']),
      days = readAll(it['days'], (one) => (id: one['id'] as String, said: one['said'] as String));
  final List<ScheduleLine> lines;

  /// What a new line starts with; null where none can be set.
  final LineFields? fresh;
  final List<String> units;
  final List<({String id, String said})> days;
}

/// What the engine said of a change of a schedule, its day then, and the lines there are now.
typedef Done = ({String said, String day, Set<int> lines});

/// Asks the engine. Each throws what [Engine.get] does; [Failure] reads it.
class Meds {
  Meds(this._engine, int profile, {this._doseChanged})
    : _at = '/api/profiles/$profile/phone',
      _own = '/api/profiles/$profile/medications/own';
  final Engine _engine;

  /// Told each time a dose was logged or taken back, or may have been: whatever came of it, and also where the person has left
  /// the page meanwhile.
  final void Function()? _doseChanged;
  final String _at, _own;
  int _begun = 0, _ended = 0;
  final _waiting = <Completer<void>>[];

  /// Another number once anything began to be changed from here, or that ended: what was asked for at an earlier one may not
  /// be how it is now.
  int get changes => _begun + _ended;

  /// Whether something that's to be changed is still on its way.
  bool get isChanging => _begun != _ended;

  /// Ends once nothing is.
  Future<void> get isStill {
    if (!isChanging) return Future.value();
    _waiting.add(Completer());
    return _waiting.last.future;
  }

  /// All that changes something goes through this.
  Future<Object?> _change(Future<Object?> Function(Engine engine) how) async {
    _begun++;
    try {
      return await how(_engine);
    } finally {
      _ended++;
      if (!isChanging) {
        for (final one in _waiting) {
          one.complete();
        }
        _waiting.clear();
      }
    }
  }

  /// Another one for each thing that's to be done once.
  static String newOnce() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  Future<MedList> list([Map<String, String> from = const {}]) async =>
      readAnswer(await _engine.get('$_at/medications', query: from), MedList.new);

  /// Removes a medication of the person's own, and its schedule with it.
  Future<void> removeOwn(int id) async => await _engine.delete('$_own/$id');

  Future<TakingDone> taking(String key, Json form, {required String once}) async => readAnswer(
    await _change((engine) => engine.post('$_at/medications/$key/taking', form, once: once)),
    (it) => (page: it['page'] as String, said: it['done_said'] as String, notes: notesIn(it), day: _day(it['day'])),
  );

  Future<MedPage> page(String key, [Map<String, String> from = const {}]) async =>
      readAnswer(await _engine.get('$_at/medications/$key', query: from), MedPage.new);

  /// Logs [dose] as [state], at the time [at] ("HH:MM") if the person gave one. The same [once] for the same one sent again.
  Future<({Today today, int id, String said})> log(Json dose, {required String once}) async => readAnswer(
    await _change((engine) => engine.post('$_at/doses', dose, once: once)).whenComplete(_tell),
    (it) => (today: Today(it), id: it['logged_id'] as int, said: it['logged_said'] as String),
  );

  /// Takes a logged one back.
  Future<({Today today, String said})> undo(int id) async => readAnswer(
    await _change((engine) => engine.delete('$_at/doses/$id')).whenComplete(_tell),
    (it) => (today: Today(it), said: it['logged_said'] as String),
  );

  void _tell() => _doseChanged?.call();

  Future<Schedule> schedule(String key) async => readAnswer(await _engine.get(_schedule(key)), Schedule.new);

  Future<Done> add(String key, Json line, {required String once}) async =>
      _done(await _change((engine) => engine.post(_schedule(key), line, once: once)));

  Future<Done> change(String key, int id, Json line) async =>
      _done(await _change((engine) => engine.put(_schedule(key, id), line)));

  Future<Done> remind(String key, int id, bool on) async =>
      _done(await _change((engine) => engine.patch(_schedule(key, id), {'on': on})));

  Future<Done> pause(String key, int id, bool paused) async =>
      _done(await _change((engine) => engine.patch(_schedule(key, id), {'paused': paused})));

  Future<Done> remove(String key, int id) async => _done(await _change((engine) => engine.delete(_schedule(key, id))));

  String _schedule(String key, [int? id]) => '$_at/medications/$key/schedule${id == null ? '' : '/$id'}';
  static Done _done(Object? answer) => readAnswer(
    answer,
    (it) => (
      said: it['done_said'] as String,
      day: _day(it['day']),
      lines: {...readAll(it['lines'], (one) => one['id'] as int)},
    ),
  );
}
