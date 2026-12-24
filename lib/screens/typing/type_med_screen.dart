import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import '../../meds.dart';
import '../../opening.dart' show Profile;
import '../../typing.dart';
import '../../when.dart';
import '../choose.dart';
import '../frame.dart';
import '../meds/form.dart';
import '../page.dart';
import 'type_form.dart';

/// A medication of the person's own, typed in. It ends on the medication's page, where its schedule can be set.
class TypeMedScreen extends StatefulWidget {
  const TypeMedScreen({super.key, required this.profile, required this.kit});
  final Profile profile;
  final TypeKit kit;

  @override
  State<TypeMedScreen> createState() => _TypeMedScreenState();
}

class _TypeMedScreenState extends TypeState<TypeMedScreen> {
  static const title = 'Add a medication';
  final _texts = {
    for (final field in ['name', 'strength', 'dose', 'route', 'prescriber', 'note', 'reason'])
      field: TextEditingController(),
  };
  String? _start, _stop, _wrong;
  final _wrongAt = GlobalKey();
  String? _sent;
  String _once = '';
  Map<String, Med>? _before; // those there were before it was first sent

  @override
  TypeKit get kit => widget.kit;
  @override
  Profile get profile => widget.profile;
  @override
  bool get isUnsure => _wrong == unsureSaid;
  @override
  bool get differs => _start != null || _stop != null || _texts.values.any((it) => it.text.isNotEmpty);

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  Json get _now => {
    for (final MapEntry(:key, :value) in _texts.entries)
      // (a reason that was typed before the end was taken away again is none)
      key: key == 'reason' && _stop == null ? '' : value.text,
    'start': _start ?? '',
    'stop': _stop ?? '',
  };

  Future<void> _save() => save(() async {
    final who = profile, kit = this.kit, typing = Typing(kit.engine, who.id), form = _now, as = jsonEncode(form);
    if (as != _sent) {
      _sent = as;
      _once = Meds.newOnce();
      _before = null;
    }
    setState(() => _wrong = null);
    kit.note.holds(who.id, saving: true);
    try {
      _before ??= await typing.meds();
      if (isGivenUp) return kit.note.clear();
      await typing.addMed(form, once: _once);
    } catch (error) {
      final failure = Failure(error);
      final said = failure.refused || _before == null ? failure.said : unsureSaid;
      if (!isHere(this)) return tellLate(said);
      setState(() => _wrong = said);
      keepNote();
      return showAt(_wrongAt);
    }
    // The engine gives no name for it that its page goes by, so it's the one that wasn't there before
    Med? med;
    try {
      final now = await typing.meds();
      final added = now.keys.where((key) => !_before!.containsKey(key));
      if (added.length == 1) med = now[added.single];
    } catch (_) {} // the tab says it
    kit.intake.changed();
    if (!isHere(this)) return tellLate(savedLateSaid);
    kit.note.clear();
    leave();
    kit.openMed(who, med);
  });

  Future<DateTime?> _date(String? now) => chooseDay(
    context,
    now == null ? DateTime.now() : When(now).day,
    first: DateTime(1900),
    last: DateTime(2200, 12, 31), // as far as the calendar goes; the engine says what it takes
  );

  Future<void> _chooseStart() async {
    final day = await _date(_start);
    if (day != null && mounted) changed(() => _start = isoDay(day));
  }

  Future<void> _chooseStop() async {
    final day = await _date(_stop ?? _start);
    if (day != null && mounted) changed(() => _stop = isoDay(day));
  }

  Widget _field(String field, String label, {bool isLong = false}) =>
      TypeField(label: label, text: _texts[field]!, changed: () => changed(() {}), isLong: isLong);

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: profile,
    title: title,
    child: PageBody(
      children: [
        const Heading(title),
        const Text(emptySaid),
        AbsorbPointer(
          absorbing: saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Look.gap,
            children: [
              _field('name', 'Name'),
              _field('strength', 'Strength'),
              _field('dose', 'Dose and instructions'),
              Chosen(
                label: 'Started',
                value: _start == null ? 'Choose a date' : When(_start!).said(context),
                choose: () => unawaited(_chooseStart()),
              ),
              Chosen(
                label: 'Stopped',
                value: _stop == null ? 'No end date' : When(_stop!).said(context),
                choose: () => unawaited(_chooseStop()),
                clear: _stop == null ? null : () => changed(() => _stop = null),
                clears: 'No end date',
              ),
              if (_stop != null) _field('reason', 'Why it stopped'),
              _field('route', 'Route'),
              _field('prescriber', 'Prescribed by'),
              _field('note', 'Note', isLong: true),
              if (_wrong case final said?) Wrong(said, key: _wrongAt),
            ],
          ),
        ),
        buttons(() => unawaited(_save())),
      ],
    ),
  );
}
