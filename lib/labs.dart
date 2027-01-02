/// One person's labs, as the engine tells of them. Every value, flag, range, change, count and sentence here is the engine's
/// (server/phone_labs.py there): nothing is judged, compared, counted or put into words on this side.
library;

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'when.dart';

/// Outside its range, or marked by its report without saying which way. [said] is the engine's word for it (FLAG_SAID there),
/// for a chart's points, which come without one.
enum Flag {
  low('Low'),
  high('High'),
  flagged('Flagged');

  const Flag(this.said);
  final String said;
}

/// A flag and its word, as an answer has them; null without one. It's never shown by its colour alone.
typedef Flagged = ({Flag flag, String said});
Flagged? flaggedOf(Json it) => switch ((_flag(it), it['flag_said'] as String?)) {
  (final flag?, final said?) => (flag: flag, said: said),
  (null, null) => null,
  _ => throw const FormatException('A flag and its word go together'),
};

Flag? _flag(Json it) => it['flag'] == null ? null : Flag.values.byName(it['flag'] as String);
double _number(Object? it) => (it as num).toDouble();
double? _numberOrNone(Object? it) => it == null ? null : _number(it);

/// Whether it's written as a number alone (_SHAPED in server/series.py).
bool _isPlain(String said) => _shaped.hasMatch(said.replaceAll(RegExp("[\u00a0\u202f']"), '').trim());
final _shaped = RegExp(r'^[-+]?(?:[\d.,]*\d(?:e[-+]?\d+)?|[\d.,]*[.,]\d+)$', caseSensitive: false);

/// A result, in numbers or in words.
class LabValue {
  LabValue(Json it)
    : said = it['said'] as String,
      unit = it['unit'] as String,
      flag = _flag(it),
      flagSaid = it['flag_said'] as String?,
      rangeSaid = it['range_said'] as String?,
      place = _isPlain(it['said'] as String) ? _numberOrNone(it['place']) : null,
      day = When(it['day'] as String),
      reportedSaid = it['reported_said'] as String?,
      note = it['note'] as String?,
      aheadSaid = it['ahead_said'] as String?,
      isoDay = it['day'] as String {
    if ((flag == null) != (flagSaid == null)) throw const FormatException('A flag and its word go together');
  }
  final String said, unit;
  final Flag? flag;
  final String? flagSaid, rangeSaid;

  /// Between 0 and 1 on a strip whose middle half is the range. null too for one that's only a bound, as "<60": the engine
  /// places it by its number, though it may be in the range or out of it.
  final double? place;
  final When day;

  /// What its report printed, where that's in another unit.
  final String? reportedSaid;

  /// That there's nothing to judge it by.
  final String? note;

  /// That it's dated after today.
  final String? aheadSaid;

  /// As the engine writes it, for the order of days.
  final String isoDay;

  String get withUnit => unit.isEmpty ? said : '$said $unit';
}

/// The result that leads, how it changed and how old it is.
class Latest {
  Latest(Json it)
    : value = LabValue((it['value'] as Map).cast()),
      also = readAll(it['also'], LabValue.new),
      changeSaid = it['change_said'] as String?,
      changeSince = When.of(it['change_since']),
      ageSaid = it['age_said'] as String,
      isOld = it['old'] as bool,
      fromSaid = it['from_said'] as String?;
  final LabValue value;

  /// The others at the same time.
  final List<LabValue> also;
  final String? changeSaid;

  /// The day of the result it changed from.
  final When? changeSince;
  final String ageSaid;
  final bool isOld;

  /// Who measured it; not in a list.
  final String? fromSaid;
}

class LabRow {
  LabRow(Json it)
    : id = it['id'] as String,
      key = it['key'] as String,
      name = it['name'] as String,
      isNew = it['new'] as bool,
      latest = Latest(it),
      beforeSaid = orNone(it, 'before_said');

  /// This row's alone.
  final String id;

  /// Opens its page. Two rows can have the same.
  final String key;
  final String name;
  final bool isNew;
  final Latest latest;

  /// The number before a latest result that's in words.
  final String? beforeSaid;
}

class LabGroup {
  LabGroup(Json it) : this._(it['name'] as String?, readAll(it['labs'], LabRow.new));
  LabGroup._(this.name, this.rows);

  /// null: the one group there is needs none.
  final String? name;
  final List<LabRow> rows;
}

/// Which labs are listed.
enum Show {
  all('All'),
  outside('Outside range'),
  since('New');

  const Show(this.said);
  final String said;
}

/// The list as far as it was asked for.
class LabList {
  LabList(Json it)
    : counts = {for (final show in Show.values) show: (it['counts'] as Map)[show.name] as int},
      said = it['said'] as String?,
      noneSaid = it['none_said'] as String?,
      newest = it['newest'] as int,
      groups = readAll(it['groups'], LabGroup.new),
      next = it['next'] as int?;
  LabList._(LabList first, this.groups, this.next)
    : counts = first.counts,
      said = first.said,
      noneSaid = first.noneSaid,
      newest = first.newest;
  final Map<Show, int> counts;
  final String? said;

  /// Why nothing is listed.
  final String? noneSaid;

  /// What [Labs.leave] says was seen.
  final int newest;
  final List<LabGroup> groups;
  final int? next;
  bool get goesOn => next != null;

  /// With what follows: a group that goes on there is one with what's here of it.
  LabList and(LabList more) {
    final last = groups.lastOrNull, goesOn = more.groups.firstOrNull;
    return LabList._(
      this,
      last != null && goesOn != null && last.name == goesOn.name
          ? [
              ...groups.take(groups.length - 1),
              LabGroup._(last.name, [...last.rows, ...goesOn.rows]),
              ...more.groups.skip(1),
            ]
          : [...groups, ...more.groups],
      more.next,
    );
  }
}

/// A result in a lab's list of all.
class LabResult {
  LabResult(Json it)
    : value = LabValue((it['value'] as Map).cast()),
      fromSaid = it['from_said'] as String?,
      isNew = it['new'] as bool;
  final LabValue value;
  final String? fromSaid;
  final bool isNew;
}

/// How far back a chart goes.
enum Span {
  year('1y', '1 year'),
  twoYears('2y', '2 years'),
  all('all', 'All');

  const Span(this.name, this.said);

  /// The engine's.
  final String name, said;
}

/// A result on a chart: [t] and [y] are its place on the chart's axes.
class ChartPoint {
  ChartPoint(Json it)
    : t = _number(it['t']),
      y = _number(it['y']),
      flag = _flag(it),
      said = it['said'] as String,
      day = When(it['day'] as String),
      aheadSaid = it['ahead_said'] as String?;
  final double t, y;
  final Flag? flag;
  final String said;
  final When day;
  final String? aheadSaid;

  /// Of one that's only a bound, as "<6": which side of [y] its value is on.
  late final Bound? bound = switch (_bounds.firstMatch(said)?[1]) {
    null => null,
    '<' || '≤' => Bound.below,
    _ => Bound.above,
  };
  static final _bounds = RegExp(r'^\s*(?:=\s*)?([<≤>≥])');
}

enum Bound { below, above }

/// A range, for as long as it was the results'. Without [low] or [high] it's open on that side.
class ChartBand {
  ChartBand(Json it)
    : from = _number(it['from']),
      to = _number(it['to']),
      low = _numberOrNone(it['low']),
      high = _numberOrNone(it['high']),
      said = it['said'] as String;
  final double from, to;
  final double? low, high;
  final String said;
}

enum TickBy { day, month, year }

class Chart {
  Chart(Json it)
    : said = it['said'] as String,
      drawnSaid = it['drawn_said'] as String?,
      from = _number(it['from']),
      to = _number(it['to']),
      points = readAll(it['points'], ChartPoint.new),
      bands = readAll(it['bands'], ChartBand.new),
      low = _numberOrNone(it['low']) ?? 0,
      high = _numberOrNone(it['high']) ?? 0,
      levels = readAll(it['levels'], (it) => (y: _number(it['y']), said: it['said'] as String)),
      ticks = readAll(
        it['ticks'],
        (it) => (t: _number(it['t']), day: When(it['day'] as String), by: TickBy.values.byName(it['by'] as String)),
      ),
      marks = readAll(
        it['marks'],
        (it) => (t: _number(it['t']), day: When(it['day'] as String), label: it['label'] as String),
      );

  /// All of it in words.
  final String said;

  /// That not every result is drawn.
  final String? drawnSaid;

  /// The ends of the axes: of time, and of values.
  final double from, to, low, high;
  final List<ChartPoint> points;
  final List<ChartBand> bands;
  final List<({double y, String said})> levels;
  final List<({double t, When day, TickBy by})> ticks;
  final List<({double t, When day, String label})> marks;
}

/// What a test is, in general.
class About {
  About(Json it)
    : said = it['said'] as String,
      why = it['why'] as String,
      general = it['general'] as String,
      source = it['source'] as String;
  final String said, why, general, source;
}

/// A page on the internet about a test.
class TestPage {
  TestPage(Json it) : url = it['url'] as String, title = it['title'] as String, site = it['site'] as String;
  final String url, title, site;
}

/// One lab, with its results as far as they were asked for.
class Lab {
  Lab(Json it)
    : this._(
        it,
        numbers: readAll(it['results'], LabResult.new),
        next: it['next'] as int?,
        texts: readAll(it['texts'], LabResult.new),
        textsNext: it['texts_next'] as int?,
      );
  Lab._(this._it, {required this.numbers, required this.next, required this.texts, required this.textsNext})
    : name = _it['name'] as String,
      recordedSaid = _it['recorded_said'] as String?,
      latest = Latest(_it),
      beside = _it['beside'] == null ? null : Latest((_it['beside'] as Map).cast()),
      span = Span.values.firstWhere(
        (span) => span.name == _it['span'],
        orElse: () => throw const FormatException('No such span'),
      ),
      chart = _it['chart'] == null ? null : Chart((_it['chart'] as Map).cast()),
      about = _it['about'] == null ? null : About((_it['about'] as Map).cast()),
      page = _it['page'] == null ? null : TestPage((_it['page'] as Map).cast());
  final Json _it;
  final String name;

  /// Its name in the records, where that's another.
  final String? recordedSaid;
  final Latest latest;

  /// Another to be shown with it: of that day, or, where that day has only words, the last number.
  final Latest? beside;

  /// The one drawn.
  final Span span;

  /// null: it has no result in numbers.
  final Chart? chart;
  final About? about;
  final TestPage? page;

  /// Results in numbers and in words, each newest first, and where the engine goes on with each.
  final List<LabResult> numbers, texts;
  final int? next, textsNext;

  /// Both as one list by their days, newest first, a number before words of its day. Where one of the two goes on, this ends
  /// with what's here of it: what follows may come before the rest of the other.
  late final results = _together();

  List<LabResult> _together() {
    final all = <LabResult>[];
    var n = 0, t = 0;
    while (n < numbers.length || t < texts.length) {
      if (n == numbers.length && next != null || t == texts.length && textsNext != null) break;
      final number = numbers.elementAtOrNull(n), text = texts.elementAtOrNull(t);
      final isText = number == null || text != null && text.value.isoDay.compareTo(number.value.isoDay) > 0;
      all.add(isText ? texts[t++] : numbers[n++]);
    }
    return all;
  }

  bool get goesOn => next != null || textsNext != null;

  /// With what [more] has of those that go on.
  Lab and(Lab more) => Lab._(
    _it,
    numbers: next == null ? numbers : [...numbers, ...more.numbers],
    next: next == null ? null : more.next,
    texts: textsNext == null ? texts : [...texts, ...more.texts],
    textsNext: textsNext == null ? null : more.textsNext,
  );
}

/// What's asked of the engine about one profile's labs.
class Labs {
  Labs(this._engine, int profile) : _path = '/api/profiles/$profile';
  final Engine _engine;
  final String _path;
  Future<void> _leaving = Future.value();

  /// Once what was seen before is told, so that it isn't new here.
  Future<LabList> list(Show show, {int? after}) async {
    await _leaving;
    return readAnswer(
      await _engine.get('$_path/phone/labs', query: {'show': show.name, 'after': ?after?.toString()}),
      LabList.new,
    );
  }

  Future<LabList> listAnd(Show show, LabList until) => list(show, after: until.next).then(until.and);

  /// Without a [span] the engine picks one.
  Future<Lab> lab(String key, Span? span, {int? after, int? textsAfter}) async => readAnswer(
    await _engine.get(
      '$_path/phone/labs/$key',
      query: {'span': ?span?.name, 'after': ?after?.toString(), 'texts_after': ?textsAfter?.toString()},
    ),
    Lab.new,
  );

  Future<Lab> labAnd(String key, Span? span, Lab until) =>
      lab(key, span, after: until.next, textsAfter: until.textsNext).then(until.and);

  /// They left Labs, having been shown a list with this [LabList.newest]. One that doesn't get through is told the next time.
  void leave(int newest) {
    Future<void> tell() async {
      try {
        await _engine.put('$_path/latest/seen', {'import': newest});
      } catch (_) {}
    }

    _leaving = tell();
  }
}
