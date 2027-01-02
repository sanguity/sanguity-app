import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../meds.dart';
import '../../reminders.dart';
import '../../told.dart';
import '../../typed_number.dart' show numberKeyboard;
import '../../when.dart';
import '../came_field.dart';
import '../choose.dart';
import '../page.dart';
import '../whole.dart';
import 'form.dart';

/// A line of a medication's schedule, a new one or one that's there. What may be in it is the engine's to say: it refuses
/// what may not, with words that are shown at that field.
///
/// An answer that got lost: the same line sent again as a change is answered as saved. A new one would be there twice, so
/// the schedule is read first, and nothing is sent where it has a line that wasn't there before.
class ScheduleForm extends StatefulWidget {
  const ScheduleForm({
    super.key,
    required this.meds,
    required this.med,
    required this.schedule,
    required this.line,
    this.directions,
    required this.told,
    required this.reminders,
    this.willRemind,
    this.instead,
  });
  final Meds meds;
  final Med med;
  final Schedule schedule;

  /// null: a new one.
  final ScheduleLine? line;

  /// How it's taken, as far as that's known: what the times are chosen by.
  final String? directions;
  final ToldList told;
  final Reminders reminders;

  /// Told once a line was saved that the phone is to remind of.
  final VoidCallback? willRemind;

  /// What "Remind me" leads to where nobody is reminded; it's off then. null: they are.
  final VoidCallback? instead;

  @override
  State<ScheduleForm> createState() => _ScheduleFormState();
}

/// The amount and the unit at one time, or as needed.
class _Amount {
  _Amount(String amount, String unit) : amount = TextEditingController(text: amount), unit = CameField(unit);
  final TextEditingController amount;
  final CameField unit;

  /// The unit that the amount was taken over with from another time; null once the amount is the person's own.
  String? _takenWith;

  /// The amount was typed.
  void typed() => _takenWith = null;

  /// The unit may be another. An amount that nobody typed isn't meant for that one: "500 mg" never becomes "500 tablets".
  void hasUnit() {
    if (_takenWith == null || unit.text == _takenWith) return;
    _takenWith = null;
    amount.clear();
  }

  Json get now => {'amount': amount.text, 'unit': unit.sends};

  void dispose() {
    amount.dispose();
    unit.dispose();
  }
}

class _Time extends _Amount {
  _Time(this.at, super.amount, super.unit);

  /// It starts as [above] is now, and is its own from then on.
  _Time.after(_Time above, this.at) : super(above.amount.text, above.unit.sends) {
    _takenWith = unit.text;
  }
  String at;

  /// Where it is on the page.
  final place = GlobalKey();

  @override
  Json get now => {'at': at, ...super.now};
}

class _ScheduleFormState extends FormOnPage<ScheduleForm> {
  late final LineFields _start = widget.line ?? widget.schedule.fresh!;

  /// None in a new one: an hour that nobody chose would pass for the right one, and for the only one.
  late final _times = [
    if (widget.line != null)
      for (final time in _start.times) _Time(time.at, time.amount, time.unit),
  ];
  late final _usual = _Amount(_start.usual.amount, _start.usual.unit);
  late final _days = {..._start.days};
  late String? _from = _start.from, _until = _start.until;
  late bool _asNeeded = _start.asNeeded;

  late bool _reminds = _start.reminds && widget.instead == null;
  late String? _was = widget.line?.was;
  late final String _atFirst;

  static const _fields = ['times', 'amount', 'days', 'from', 'until', ''];
  final _at = {for (final field in _fields) field: GlobalKey()};
  final _wrong = <String, String>{}; // by field; '' is for the whole of it
  ScheduleLine? _asSaved; // changed meanwhile: as it is now

  String? _sent;
  String _once = '';

  @override
  void initState() {
    super.initState();
    _atFirst = jsonEncode(_now);
  }

  @override
  void dispose() {
    for (final amount in [..._times, _usual]) {
      amount.dispose();
    }
    super.dispose();
  }

  Json get _now => {
    'times': [for (final time in _times) time.now],
    'days': [
      for (final day in widget.schedule.days)
        if (_days.contains(day.id)) day.id,
    ],
    'from': _from,
    'until': _until,
    'asneeded': _asNeeded,
    'usual': _usual.now,
    'on': _reminds,
  };

  @override
  bool get differs => jsonEncode(_now) != _atFirst;

  Future<void> _save() async {
    setState(_wrong.clear);
    final meds = widget.meds,
        med = widget.med.key,
        line = widget.line,
        told = widget.told,
        reminders = widget.reminders;
    if (line == null && mayBe.isUnknown && await _mayBeThere()) return;
    if (isGivenUp) return;
    final body = _now, as = jsonEncode(body);
    if (as != _sent) {
      _sent = as;
      _once = Meds.newOnce();
    }
    mayBe.sends();
    try {
      final done = line == null
          ? await meds.add(med, body, once: _once)
          : await meds.change(med, line.id, {...body, 'was': _was});
      // Also where the person has left the page meanwhile
      reminders.changed();
      told.add(
        done.said,
        widget.med,
        day: done.day,
        did: Did.schedule,
        till: done.said == scheduleSavedSaid ? Till.next : Till.closed,
        line: line?.id ?? _newOf(done.lines),
      );
      if (body case {'on': true, 'asneeded': false}) widget.willRemind?.call();
      leave();
    } catch (error) {
      final failure = Failure(error);
      mayBe.ended(as, failure);
      if (!failure.notDone) {
        reminders.changed(); // it may have been saved
        if (line == null && await _mayBeThere()) return;
      }
      if (!isHere(this)) return told.failed(mayBe.and(failure.said).join('\n'), widget.med);
      final now = failure.schedule?.lines.where((it) => it.id == line?.id).firstOrNull;
      final field = _fields.contains(failure.field) ? failure.field! : '';
      setState(() {
        _wrong[field] = failure.said;
        if (now != null) {
          _asSaved = now;
          _was = now.was; // it's shown, so the next Save is meant to replace it
        }
      });
      showAt(_at[field]!);
    }
  }

  /// The one line of [now] that wasn't there before; null: there are more of them.
  int? _newOf(Set<int> now) {
    final more = now.difference({for (final line in widget.schedule.lines) line.id});
    return more.length == 1 ? more.single : null;
  }

  /// After an answer to a new line that got lost: false once it's known that it isn't there, so that it may be sent again.
  /// Where the schedule has a line now that it hadn't, the medication's page shows it, and the person is told to look.
  Future<bool> _mayBeThere() async {
    final Schedule now;
    try {
      now = await widget.meds.schedule(widget.med.key);
    } catch (_) {
      if (!isHere(this)) {
        widget.told.failed(mayBe.said!, widget.med);
        return true;
      }
      setState(() {}); // still not known: the next Save reads it again
      showAt(_at['']!);
      return true;
    }
    final before = {for (final line in widget.schedule.lines) line.id};
    if (now.lines.every((line) => before.contains(line.id))) {
      mayBe.known(); // it isn't
      return false;
    }
    widget.reminders.changed();
    leaveUnsure(widget.told, widget.med);
    return true;
  }

  static TimeOfDay _time(String at) =>
      TimeOfDay(hour: int.parse(at.substring(0, 2)), minute: int.parse(at.substring(3)));

  Future<void> _addTime() async {
    final at = await chooseTime(context, nextHour(DateTime.now()));
    if (at == null || !mounted) return;
    final usual = _start.times.firstOrNull;
    final time = switch (_times.lastOrNull) {
      final above? => _Time.after(above, isoTime(at)),
      _ => _Time(isoTime(at), usual?.amount ?? '', usual?.unit ?? ''),
    };
    changed(() => _times.add(time));
    showAt(time.place); // an amount that nobody typed has to be seen
  }

  Future<void> _changeTime(_Time time) async {
    final at = await chooseTime(context, _time(time.at));
    if (at != null && mounted) changed(() => time.at = isoTime(at));
  }

  void _removeTime(_Time time) {
    changed(() {
      _times.remove(time);
      _wrong.remove('amount'); // "time 2" in it would be another one by now
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => time.dispose()); // its fields are gone by then
  }

  Future<DateTime?> _date(String? now) {
    final first = DateTime(1900),
        last = DateTime(2200, 12, 31); // as far as the calendar goes; the engine says what it takes
    final day = now ?? widget.told.day; // none yet: today
    return chooseDay(context, day == null ? DateTime.now() : When(day).day, first: first, last: last);
  }

  Future<void> _chooseFrom() async {
    final day = await _date(_from);
    if (day != null && mounted) changed(() => _from = isoDay(day));
  }

  Future<void> _chooseUntil() async {
    final day = await _date(_until);
    if (day != null && mounted) changed(() => _until = isoDay(day));
  }

  @override
  Widget build(BuildContext context) {
    String said(String? day, String none) => day == null ? none : When(day).said(context);
    Widget? wrong(String field) => switch (_wrong[field]) {
      null => null,
      final said => Wrong(said, key: _at[field]),
    };
    // An amount that's refused is said at its time, where the words name one as this page does
    final refused = _wrong['amount'];
    bool isOf(int index) => refused != null && RegExp('\\btime ${index + 1}\\b').hasMatch(refused);
    final hasPlace = [for (final (index, _) in _times.indexed) index].any(isOf);
    return AbsorbPointer(
      absorbing: saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Look.gap,
        children: [
          Whole(widget.med.name),
          if (widget.directions case final said?) Whole(said, style: Theme.of(context).textTheme.bodySmall),
          _switch('As needed', _asNeeded, (on) {
            _asNeeded = on;
            _wrong.remove('amount'); // the other kind's
          }),
          if (_asNeeded) ...[
            const Heading('Usual amount (optional)', small: true),
            _AmountFields(_usual, widget.schedule.units, of: 'usual', changed: () => changed(() {})),
            ?wrong('amount'),
          ] else ...[
            const Heading('Times of day, each with its amount', small: true),
            for (final (index, time) in _times.indexed)
              Column(
                key: time.place,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Chosen(
                    label: 'Time ${index + 1}',
                    value: _time(time.at).format(context),
                    choose: () => _changeTime(time),
                  ),
                  _AmountFields(time, widget.schedule.units, of: 'at time ${index + 1}', changed: () => changed(() {})),
                  if (isOf(index)) ?wrong('amount'),
                  if (_times.length > 1)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: () => _removeTime(time),
                        child: Text('Remove', semanticsLabel: 'Remove time ${index + 1}'),
                      ),
                    ),
                ],
              ),
            ?wrong('times'),
            if (!hasPlace) ?wrong('amount'),
            OutlinedButton(onPressed: _addTime, child: Text(_times.isEmpty ? 'Choose a time' : 'Add another time')),
            _switch('Remind me', _reminds, (on) => _reminds = on, instead: widget.instead),
          ],
          const Heading('Days', small: true),
          Wrap(
            spacing: 8,
            children: [
              for (final day in widget.schedule.days)
                FilterChip(
                  label: Text(day.said),
                  selected: _days.contains(day.id),
                  onSelected: (on) => changed(() => on ? _days.add(day.id) : _days.remove(day.id)),
                ),
            ],
          ),
          ?wrong('days'),
          Chosen(label: 'From', value: said(_from, 'No start date'), choose: _chooseFrom),
          ?wrong('from'),
          Chosen(
            label: 'Until (optional)',
            value: said(_until, 'No end date'),
            choose: _chooseUntil,
            clear: _until == null ? null : () => changed(() => _until = null),
            clears: 'No end date',
          ),
          ?wrong('until'),
          if (mayBe.and(_wrong['']) case final all when all.isNotEmpty) Wrongs(all, key: _at['']),
          if (_asSaved case final line?)
            Group(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Whole(line.said),
                  Text(line.stateSaid, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          buttons(() => save(_save)),
        ],
      ),
    );
  }

  Widget _switch(String title, bool on, void Function(bool) then, {VoidCallback? instead}) => Group(
    padding: EdgeInsets.zero,
    child: SwitchListTile(
      title: Text(title),
      value: on,
      onChanged: (on) => instead != null ? instead() : changed(() => then(on)),
    ),
  );
}

class _AmountFields extends StatelessWidget {
  const _AmountFields(this.amount, this.units, {required this.of, required this.changed});
  final _Amount amount;
  final List<String> units;

  /// Which one it is, for a screen reader.
  final String of;
  final VoidCallback changed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      TextField(
        controller: amount.amount,
        onChanged: (_) {
          amount.typed();
          changed();
        },
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null,
        keyboardType: numberKeyboard,
        decoration: InputDecoration(label: Text('Amount', semanticsLabel: 'Amount, $of')),
      ),
      TextField(
        controller: amount.unit,
        onChanged: (_) {
          amount.hasUnit();
          changed();
        },
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null,
        decoration: InputDecoration(
          label: Text('Unit', semanticsLabel: 'Unit, $of'),
          suffixIcon: PopupMenuButton<String>(
            tooltip: 'Choose a unit, $of',
            icon: const LucideIcon(Lucide.chevronDown),
            onSelected: (unit) {
              amount.unit.put(unit);
              amount.hasUnit();
              changed();
            },
            itemBuilder: (_) => [for (final unit in units) PopupMenuItem(value: unit, child: Text(unit))],
          ),
        ),
      ),
    ],
  );
}
