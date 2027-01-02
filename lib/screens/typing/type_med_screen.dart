import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../engine/as_written.dart';
import '../../engine/engine.dart' show brokeSaid;
import '../../look.dart';
import '../../meds.dart';
import '../../opening.dart' show Profile;
import '../../typing.dart';
import '../../when.dart';
import '../came_field.dart';
import '../choose.dart';
import '../frame.dart';
import '../meds/form.dart';
import '../page.dart';
import 'type_form.dart';

const _neededSaid = 'The name and the day it started are needed. The rest can stay empty.';

const routeHelp = 'How it\'s taken, like “by mouth”';

/// A medication of the person's own, typed in, or changed. It ends on the medication's page, where its schedule can be set.
class TypeMedScreen extends StatefulWidget {
  const TypeMedScreen({super.key, required this.profile, required this.kit, this.own, this.stops = false, this.saved});
  final Profile profile;
  final TypeKit kit;

  /// The one to change, whose page this was opened from; null: a new one.
  final OwnMed? own;

  /// Whether it was opened to say that it isn't taken any more: the day is asked for at once.
  final bool stops;

  /// Told what a changed one is now, and what that made of its schedule ([notesIn]), and whether it's
  /// over by today.
  final void Function(Med med, List<String> notes, {required bool isOver})? saved;

  @override
  State<TypeMedScreen> createState() => _TypeMedScreenState();
}

class _TypeMedScreenState extends TypeState<TypeMedScreen> {
  late final _before = widget.own?.fields ?? const <String, String>{};
  late final title = widget.own == null ? 'Add a medication' : 'Change this medication';
  late final _texts = {
    for (final field in ['name', 'strength', 'dose', 'route', 'prescriber', 'note', 'reason'])
      field: CameField(_before[field] ?? ''),
  };
  late String? _start = _dayOf('start'), _stop = _dayOf('stop');
  final _keys = {for (final field in OwnMed.names) field: GlobalKey()};
  final _wrongAt = GlobalKey();

  /// Why it wasn't saved, and the field that's about; null: all of it, or one that isn't here.
  ({String? field, String said})? _wrong;

  /// Whether that's as the person's records are damaged. Then nobody knows if it's saved, and no other page can tell.
  bool _isDamage = false;
  final _onces = <String, String>{}; // by the form: each is saved once, however often it's sent

  String? _dayOf(String field) => switch (_before[field]) {
    null || '' => null,
    final day => day,
  };

  @override
  TypeKit get kit => widget.kit;
  @override
  Profile get profile => widget.profile;
  @override
  bool get differs => _now.entries.any((it) => it.value != (_before[it.key] ?? ''));

  @override
  void initState() {
    super.initState();
    if (!widget.stops) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_keys['stop']!.currentContext case final at?) unawaited(Scrollable.ensureVisible(at, alignment: .3));
      unawaited(_chooseStop());
    });
  }

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  /// Whether why it stopped is asked: where it did, or where that was known without the day.
  bool get _hasReason => _stop != null || _dayOf('stop') == null && _dayOf('reason') != null;

  /// Whether the end is a day that hasn't come yet, so that nothing here calls it over.
  bool get _isAhead => (_stop ?? '').compareTo(_today) > 0;

  Map<String, String> get _now => {
    for (final MapEntry(:key, :value) in _texts.entries)
      // (a reason that was typed before the end was taken away again is none)
      key: key == 'reason' && !_hasReason ? '' : value.sends,
    'start': _start ?? '',
    'stop': _stop ?? '',
  };

  Future<void> _save() async {
    if (saving) return;
    // The engine knows each form again by its key, but not a medication that's there already
    final isAnother = widget.own == null && mayBe.isAnother(jsonEncode(_now));
    if (isAnother && !await asksToSaveAgain(context, 'in Medicines')) return;
    if (mounted) await _send();
  }

  Future<void> _send() => save(() async {
    final who = profile, kit = this.kit, typing = Typing(kit.engine, who.id), form = _now, as = jsonEncode(form);
    final once = _onces[as] ??= Meds.newOnce();
    setState(() {
      _wrong = null;
      _isDamage = false;
    });
    mayBe.sends();
    final own = widget.own, saved = widget.saved;
    final ({String page, List<String> notes}) done;
    try {
      done = await kit.note.during(
        who.id,
        () async => own == null
            ? (page: await typing.addMed(form, once: once), notes: const <String>[])
            : await typing.changeMed(own, form),
      );
    } catch (error) {
      final failure = Failure(error), own = widget.own;
      // (where the records are damaged the engine can't tell whether a new one is there)
      final isKnown = failure.notDone && !(failure.damaged && own == null);
      mayBe.ended(as, failure, said: failure.said == brokeSaid ? unsureMedSaid : null, isKnown: isKnown);
      // It can be there, or was changed since: what's behind this page is asked for anew
      if (!failure.refused || failure.isFinal) kit.intake.changed();
      if (!isHere(this)) {
        return tellLate([if (mayBe.said case final said?) lateSaid(said), if (isKnown) failure.said].join('\n'));
      }
      final field = failure.refused && _isShown(failure.field) ? failure.field : null;
      setState(() {
        _isDamage = failure.damaged;
        _wrong = isKnown ? (field: field, said: failure.said) : null;
      });
      keepNote();
      return showAt(_keys[field] ?? _wrongAt);
    }
    mayBe.ended(as, null);
    kit.intake.changed();
    if (!isHere(this)) return tellLate([savedSaid, ...done.notes].join('\n'));
    // One that's over by today has no schedule to add
    final ends = (_stop ?? '9999').compareTo(_today);
    final said = ends <= 0 ? savedSaid : savedMedSaid;
    kit.note.clear();
    leave();
    final med = (key: done.page, name: asWritten(form['name']!).trim());
    // (one that stops today still has today's doses on the list)
    own == null ? kit.openMed(who, med, said: said) : saved?.call(med, done.notes, isOver: ends < 0);
  });

  bool _isShown(String? field) => _keys.containsKey(field) && (field != 'reason' || _hasReason);

  /// What's wrong with a field is said until it's another.
  void _typed(String field, [VoidCallback? what]) => changed(() {
    what?.call();
    if (_wrong?.field == field) _wrong = null;
  });

  String? _wrongWith(String field) => _wrong?.field == field ? _wrong!.said : null;

  /// By the phone's clock.
  String get _today => kit.changes.day.split(' ').first;

  Future<DateTime?> _date(String? now) => chooseDay(
    context,
    When(now ?? _today).day,
    first: DateTime(1900),
    last: DateTime(2200, 12, 31), // as far as the calendar goes; the engine says what it takes
  );

  Future<void> _chooseStart() async {
    final day = await _date(_start);
    if (day != null && mounted) _typed('start', () => _start = isoDay(day));
  }

  Future<void> _chooseStop() async {
    final day = await _date(_stop);
    if (day != null && mounted) _typed('stop', () => _stop = isoDay(day));
  }

  Widget _field(String field, String label, {bool isLong = false, String? help}) => TypeField(
    key: _keys[field],
    label: label,
    help: help,
    text: _texts[field]!,
    changed: () => _typed(field),
    wrong: _wrongWith(field),
    isLong: isLong,
  );

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: profile,
    title: title,
    child: PageBody(
      children: [
        Heading(title),
        const Text(_neededSaid),
        AbsorbPointer(
          absorbing: saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Look.gap,
            children: [
              _field('name', 'Name'),
              _field('strength', 'Strength'),
              _field('dose', 'Dose and instructions'),
              WithWrong(
                key: _keys['start'],
                wrong: _wrongWith('start'),
                child: Chosen(
                  label: 'Started',
                  value: _start == null ? 'Choose a date' : When(_start!).said(context),
                  choose: () => unawaited(_chooseStart()),
                ),
              ),
              WithWrong(
                key: _keys['stop'],
                wrong: _wrongWith('stop'),
                child: Chosen(
                  label: _isAhead ? 'Stops' : 'Stopped',
                  value: _stop == null ? 'No end date' : When(_stop!).said(context),
                  choose: () => unawaited(_chooseStop()),
                  clear: _stop == null ? null : () => _typed('stop', () => _stop = null),
                  clears: 'No end date',
                ),
              ),
              if (_hasReason) _field('reason', _isAhead ? 'Why it stops' : 'Why it stopped'),
              _field('route', 'Route', help: routeHelp),
              _field('prescriber', 'Prescribed by'),
              _field('note', 'Note', isLong: true),
              if (mayBe.and(_wrong?.field == null ? _wrong?.said : null) case final all when all.isNotEmpty)
                KeyedSubtree(key: _wrongAt, child: _isDamage ? Damaged(all.join('\n')) : Wrongs(all)),
            ],
          ),
        ),
        buttons(() => unawaited(_save()), isFirst: !_isDamage),
      ],
    ),
  );
}
