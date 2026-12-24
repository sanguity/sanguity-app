import 'package:material_ui/material_ui.dart';

/// A day, or a time of one, as the engine gives it: "2026-03-02" or "2026-03-02T08:30". It's the person's own clock
/// already, so it's only written the phone's way, never moved to another time zone.
class When {
  factory When(String iso) {
    if (!_iso.hasMatch(iso)) throw const FormatException('Not a day or a time');
    // As UTC, which has every time there is: the phone's own zone skips an hour each spring
    return When._(DateTime.parse(iso.contains('T') ? '${iso}Z' : '${iso}T00:00Z'), hasTime: iso.contains('T'));
  }
  const When._(this._at, {required this.hasTime});

  /// A day of the phone's own calendar, and a time of its own clock.
  When.onDay(DateTime day) : this._(DateTime.utc(day.year, day.month, day.day), hasTime: false);
  When.at(DateTime at) : this._(DateTime.utc(at.year, at.month, at.day, at.hour, at.minute), hasTime: true);
  static final _iso = RegExp(r'^\d{4}-\d\d-\d\d(T\d\d:\d\d)?$');

  /// null for null.
  static When? of(Object? iso) => iso == null ? null : When(iso as String);

  final DateTime _at;
  final bool hasTime;

  DateTime get day => DateTime(_at.year, _at.month, _at.day);
  TimeOfDay get time => TimeOfDay(hour: _at.hour, minute: _at.minute);

  /// The one way the app writes them: "Mar 2, 2026", and with a time "Mon, Mar 2, 2026, 8:30 AM".
  String said(BuildContext context) {
    final words = MaterialLocalizations.of(context), day = words.formatShortDate(_at);
    if (!hasTime) return day;
    return '${words.formatMediumDate(_at).split(',').first}, $day, ${time.format(context)}';
  }

  /// "Mar 2", below its month and year.
  String short(BuildContext context) => MaterialLocalizations.of(context).formatShortMonthDay(_at);

  /// "Monday, March 2, 2026", only to be read out.
  String full(BuildContext context) => MaterialLocalizations.of(context).formatFullDate(_at);

  /// "March 2026"
  String month(BuildContext context) => MaterialLocalizations.of(context).formatMonthYear(_at);
}

/// As the engine takes a day, and a time.
String isoDay(DateTime day) => '${'${day.year}'.padLeft(4, '0')}-${_two(day.month)}-${_two(day.day)}';
String isoTime(TimeOfDay time) => '${_two(time.hour)}:${_two(time.minute)}';
String _two(int n) => '$n'.padLeft(2, '0');
