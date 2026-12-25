import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../doses.dart' show Held;
import '../../engine/engine.dart' show brokeSaid;
import '../../meds.dart';
import '../../told.dart';
import '../../when.dart';
import '../choose.dart';
import '../page.dart';
import '../whole.dart';
import 'form.dart';

/// Logs a dose from a medication's page: today's, one of yesterday's that's still open, or another of yesterday's.
///
/// The engine takes a dose of the day before as yesterday's, so a "Today" that has become yesterday would be logged a day
/// early. Once the day is another, no dose is chosen any more, and the engine is asked for its day before each is sent. Each is
/// sent only on the day that showed when Save was tapped.
class DoseForm extends StatefulWidget {
  const DoseForm({
    super.key,
    required this.meds,
    required this.med,
    required this.page,
    required this.told,
    required this.changes,
  });
  final Meds meds;
  final Med med;
  final MedPage page;
  final ToldList told;
  final Changes changes;

  @override
  State<DoseForm> createState() => _DoseFormState();
}

class _DoseFormState extends FormOnPage<DoseForm> {
  late MedPage _page = widget.page;
  late String? _dose = _page.today?.id;
  late String? _first = _dose; // what the form itself chose
  String _state = 'taken';
  TimeOfDay? _at;
  String? _wrong, _newDay; // why it wasn't logged; that the day is another now, until a dose is chosen
  final _wrongAt = GlobalKey(), _newDayAt = GlobalKey();
  final _held = Held();

  // One that was sent, and nobody knows whether it was logged: sent again, it has to be the very same
  Json? _sent;
  String _once = '';
  String? _sentDay;
  bool _lost = false;
  String _lostSaid = brokeSaid; // what came in place of the answer

  @override
  bool get mayBeSaved => _lost;

  // The last page that was asked for, of those that came: one asked for before it says nothing any more
  late MedPage _newest = widget.page;
  int _asked = 0, _newestAsked = 0;

  Future<MedPage> _read() async {
    final mine = ++_asked;
    final now = await widget.meds.page(widget.med.key);
    if (mine > _newestAsked) {
      _newestAsked = mine;
      _newest = now;
    }
    return _newest;
  }

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_look);
  }

  @override
  void dispose() {
    widget.changes.removeListener(_look);
    _held.dispose();
    super.dispose();
  }

  @override
  bool get differs => _state != 'taken' || _at != null || _dose != _first;

  /// Each with the day it's of, and what's said of one that was logged in another time zone.
  Iterable<(Dose, String, String, String?)> _doses(BuildContext context) sync* {
    if (_page.today case final today?) yield (today, today.day, 'Today', null);
    if (_page.yesterday case final yesterday?) {
      for (final open in yesterday.open) {
        yield (open, yesterday.day, ['Yesterday', open.atSaid, ?open.amountSaid].join(' · '), open.beforeSaid);
      }
      yield (yesterday, yesterday.day, yesterday.open.isEmpty ? 'Yesterday' : 'Yesterday, another dose', null);
    }
  }

  Future<void> _choose() async {
    final at = await chooseTime(context, _at ?? TimeOfDay.now());
    if (at != null && mounted) changed(() => _at = at);
  }

  Future<void> _save() async {
    if (_held.holds('save')) return; // a second tap, which would answer what the first was refused with
    final chosen = _doses(context).where((it) => it.$1.id == _dose).firstOrNull;
    if (chosen == null) return _newDay == null ? _say('Choose which dose it was.') : showAt(_newDayAt);
    setState(() => _wrong = null);
    final meds = widget.meds, told = widget.told, med = widget.med;
    final (dose, day, _, _) = chosen;
    final shown = _page.today?.day; // _look can change it while this waits
    final body = {'dose': dose.id, 'state': _state, 'seen': dose.seen, 'at': ?(_at == null ? null : isoTime(_at!))};
    final MedPage now;
    try {
      now = await _read();
    } catch (error) {
      if (isGivenUp && !_lost) return;
      return _notDone(Failure(error).said); // neither the day is known, nor what came of the last one
    }
    if (_lost) {
      if (_mayBeIn(now)) return leaveUnsure(told, med, _lostSaid);
      _lost = false;
    }
    if (isGivenUp || _isAnotherDay(now, shown)) return;
    if (_sent == null || !_same(_sent!, body)) {
      _sent = body;
      _once = Meds.newOnce();
    }
    _sentDay = day;
    try {
      final done = await meds.log(body, once: _once);
      told.add(done.said, med, day: done.today.day, undo: done.id); // also where the person has left the page meanwhile
      leave();
    } catch (error) {
      final failure = Failure(error);
      MedPage? now;
      try {
        now = await _read();
      } catch (_) {} // the next try looks again
      if (!failure.refused) {
        _lost = true;
        _lostSaid = failure.said;
        if (now != null) {
          if (_mayBeIn(now)) return leaveUnsure(told, med, _lostSaid);
          _lost = false;
        }
      } else {
        _sent = null;
      }
      if ((now != null || failure.refused) && _isAnotherDay(now ?? _newest, shown)) return;
      // Others came in between: with what's there now, another try says that they were seen
      if (now != null && failure.today != null && isHere(this)) changed(() => _page = now!);
      // The refusal of a day that's over says that today's doses show again: not while the page can't be read
      final isUnread = now == null && failure.today != null && failure.today!.day != shown;
      _notDone(isUnread ? nothingLogged : failure.said);
    }
  }

  static bool _same(Json one, Json other) => '$one' == '$other'; // each made here, in the same order

  void _say(String said) {
    setState(() => _wrong = said);
    showAt(_wrongAt);
  }

  void _notDone(String said) {
    if (!isHere(this)) return widget.told.failed(said, widget.med);
    _held.hold('save');
    _say(said);
  }

  /// Whether what was sent last, whose answer got lost, can be among what [now] has: there's a dose on that day that wasn't
  /// there before, or it doesn't have that day any more.
  bool _mayBeIn(MedPage now) {
    final seen = _sent!['seen'] as List;
    final there = [now.today, now.yesterday].nonNulls.where((it) => it.day == _sentDay).firstOrNull;
    return there == null || !there.seen.every(seen.contains);
  }

  /// The day may be another.
  Future<void> _look() async {
    try {
      final now = await _read();
      if (isHere(this)) _isAnotherDay(now, _page.today?.day);
    } catch (_) {} // Save looks again
  }

  /// Whether the day isn't [shown] any more. The doses are the new day's then, and none is chosen; what happened and when stay
  /// as they were.
  bool _isAnotherDay(MedPage now, String? shown) {
    if (now.today?.day == shown) return false;
    if (!isHere(this)) {
      widget.told.failed(nothingLogged, widget.med);
      return true;
    }
    final day = now.today?.day;
    if (day != _page.today?.day) {
      changed(() {
        _page = now;
        _dose = _first = _wrong = null;
        _newDay = day == null
            ? 'Nothing can be logged for this now.'
            : "It's ${When(day).short(context)} now. Choose which dose it was.";
      });
    } // else _look was first
    showAt(_newDayAt);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Whole(widget.med.name),
        const Heading('Which dose', small: true),
        if (_newDay case final said?) Wrong(said, key: _newDayAt),
        Group(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: RadioGroup<String>(
            groupValue: _dose,
            onChanged: (dose) => saving
                ? null
                : changed(() {
                    _dose = dose;
                    _newDay = null;
                  }),
            child: Column(
              children: [
                for (final (dose, day, said, before) in _doses(context))
                  RadioListTile(
                    value: dose.id,
                    title: Whole(said),
                    subtitle: Whole([When(day).said(context), ?before].join('\n')),
                  ),
              ],
            ),
          ),
        ),
        const Heading('What happened', small: true),
        Group(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: RadioGroup<String>(
            groupValue: _state,
            onChanged: (state) => saving ? null : changed(() => _state = state!),
            child: const Column(
              children: [
                RadioListTile(value: 'taken', title: Text('Taken')),
                RadioListTile(value: 'late', title: Text('Taken late')),
                RadioListTile(value: 'skipped', title: Text('Skipped')),
              ],
            ),
          ),
        ),
        Chosen(
          label: 'Time',
          value: _at?.format(context) ?? 'None given',
          choose: saving ? null : _choose,
          clear: _at == null || saving ? null : () => changed(() => _at = null),
          clears: 'No time',
        ),
        if (_wrong case final said?) Wrong(said, key: _wrongAt),
        buttons(() => save(_save)),
      ],
    );
  }
}
