import 'package:material_ui/material_ui.dart';

import '../../doses.dart' show Held;
import '../../engine/engine.dart' show brokeSaid;
import '../../meds.dart';
import '../page.dart';
import 'dose_rows.dart' show hhmm;
import 'form.dart';
import 'told.dart';

/// Logs a dose from a medication's page: today's, one of yesterday's that's still open, or another of yesterday's.
class DoseForm extends StatefulWidget {
  const DoseForm({
    super.key,
    required this.meds,
    required this.med,
    required this.name,
    required this.page,
    required this.told,
  });
  final Meds meds;
  final String med, name;
  final MedPage page;
  final ToldList told;

  @override
  State<DoseForm> createState() => _DoseFormState();
}

class _DoseFormState extends FormOnPage<DoseForm> {
  late MedPage _page = widget.page;
  late String? _dose = _page.today?.id;
  String _state = 'taken';
  TimeOfDay? _at;
  String? _wrong;
  final _wrongAt = GlobalKey();
  final _held = Held();

  // One that was sent, and nobody knows whether it was logged: sent again, it has to be the very same
  Json? _sent;
  String _once = '';
  bool _lost = false;

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  @override
  bool get differs => _state != 'taken' || _at != null || _dose != _page.today?.id;

  /// Each with the day it's of.
  Iterable<(Dose, DateTime, String)> _doses(BuildContext context) sync* {
    if (_page.today case final today?) yield (today, today.day, 'Today');
    if (_page.yesterday case final yesterday?) {
      for (final open in yesterday.open) {
        yield (open, yesterday.day, ['Yesterday', open.atSaid, ?open.amountSaid].join(' · '));
      }
      yield (yesterday, yesterday.day, yesterday.open.isEmpty ? 'Yesterday' : 'Yesterday, another dose');
    }
  }

  Future<void> _choose() async {
    final at = await askTime(context, _at ?? TimeOfDay.now());
    if (at != null && mounted) changed(() => _at = at);
  }

  Future<void> _save() async {
    if (_held.holds('save')) return; // a second tap, which would answer what the first was refused with
    final chosen = _doses(context).map((it) => it.$1).where((dose) => dose.id == _dose).firstOrNull;
    if (chosen == null) return _say('Choose which dose it was.');
    setState(() => _wrong = null);
    final meds = widget.meds, told = widget.told;
    if (_lost && await _mayBeThere()) return;
    final body = {'dose': chosen.id, 'state': _state, 'seen': chosen.seen, 'at': ?(_at == null ? null : hhmm(_at!))};
    if (_sent == null || !_same(_sent!, body)) {
      _sent = body;
      _once = Meds.newOnce();
    }
    try {
      final done = await meds.log(body, once: _once);
      told.add(done.said, undo: done.id); // also where the person has left the page meanwhile
      leave();
    } catch (error) {
      final failure = Failure(error);
      if (!failure.refused) {
        _lost = true;
        if (await _mayBeThere()) return;
      } else {
        _sent = null;
        // It can be a new day, or others came in between: with what's there now, another try says that they were seen
        if (failure.today != null) await _again();
      }
      if (!mounted) return;
      _held.hold('save');
      _say(failure.said);
    }
  }

  static bool _same(Json one, Json other) => '$one' == '$other'; // each made here, in the same order

  void _say(String said) {
    if (!mounted) return;
    setState(() => _wrong = said);
    showAt(_wrongAt);
  }

  /// After an answer that got lost: false once it's known that nothing was logged, so that it may be sent again. Where there's
  /// a dose now that wasn't there before, its page shows it, and the person is told to look.
  Future<bool> _mayBeThere() async {
    final MedPage now;
    try {
      now = await widget.meds.page(widget.med);
    } catch (_) {
      _held.hold('save');
      _say(brokeSaid); // still not known: the next Save asks for it again
      return true;
    }
    final seen = _sent!['seen'] as List;
    final there = [
      now.today,
      now.yesterday,
    ].nonNulls.where((day) => _sameDay(day, _sent!['dose'] as String)).firstOrNull;
    if (there == null || there.seen.every(seen.contains)) {
      _lost = false;
      return false;
    }
    widget.told.add(brokeSaid);
    leave();
    return true;
  }

  bool _sameDay(DayDoses day, String dose) => [
    _page.today,
    _page.yesterday,
  ].nonNulls.any((was) => was.day == day.day && (was.id == dose || was.open.any((open) => open.id == dose)));

  Future<void> _again() async {
    try {
      final now = await widget.meds.page(widget.med);
      if (!mounted) return;
      changed(() {
        final sameDay = now.today?.day == _page.today?.day;
        _page = now;
        if (!sameDay) _dose = null; // "Today" is another day now
      });
    } catch (_) {} // the next try is refused with the same
  }

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Text(widget.name),
        const Heading('Which dose', small: true),
        Group(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: RadioGroup<String>(
            groupValue: _dose,
            onChanged: (dose) => saving ? null : changed(() => _dose = dose),
            child: Column(
              children: [
                for (final (dose, day, said) in _doses(context))
                  RadioListTile(value: dose.id, title: Text(said), subtitle: Text(words.formatShortDate(day))),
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
