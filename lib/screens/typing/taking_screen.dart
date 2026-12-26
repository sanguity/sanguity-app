import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../engine/engine.dart' show brokeSaid;
import '../../look.dart';
import '../../meds.dart';
import '../../opening.dart' show Profile;
import '../../typing.dart' show lateSaid;
import '../../when.dart';
import '../choose.dart';
import '../frame.dart';
import '../meds/form.dart';
import '../page.dart';
import '../whole.dart';
import 'type_form.dart';

/// Sends the form; the same [once] for the same one sent again.
typedef SendTaking = Future<TakingDone> Function(Json form, {required String once});

/// That a medication the records brought isn't taken any more, or is again. What may be in it is the engine's to say, and all but
/// what went wrong with the sending is in its words.
class TakingScreen extends StatefulWidget {
  const TakingScreen({
    super.key,
    required this.profile,
    required this.kit,
    required this.med,
    required this.taking,
    required this.send,
    required this.saved,
  });
  final Profile profile;
  final TypeKit kit;
  final Med med;
  final Taking taking;
  final SendTaking send;

  /// Told what was done, and whether the medication is over by today, unless the page was left before.
  final void Function(TakingDone done, {required bool isOver}) saved;

  @override
  State<TakingScreen> createState() => _TakingScreenState();
}

class _TakingScreenState extends TypeState<TakingScreen> {
  Taking get _taking => widget.taking;
  late String _day = _taking.day;
  final _why = TextEditingController();
  final _dayAt = GlobalKey(), _whyAt = GlobalKey(), _wrongAt = GlobalKey();

  /// Why it wasn't saved, and the field that's about; null: all of it, or one that isn't here.
  ({String? field, String said})? _wrong;

  /// Whether that stands, whatever may be saved: the same sent again would find out no more.
  bool _isFinal = false;

  /// Whether that's as the person's records are damaged.
  bool _isDamage = false;
  final _onces = <String, String>{}; // by the form: each is saved once, however often it's sent

  /// The same sent again is saved once, so that's the way to find out.
  late final _unsure = "That didn't work, and it may be saved already. Tap “${_taking.save}” again to find out.";

  @override
  TypeKit get kit => widget.kit;
  @override
  Profile get profile => widget.profile;
  @override
  bool get differs => _day != _taking.day || _why.text.isNotEmpty;

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  Future<void> _save() => save(() async {
    final TakingScreen(:kit, :send, :saved, :profile) = widget;
    final form = <String, Object?>{
      'can': _taking.can,
      'day': _day,
      'why': _taking.whyLabel == null ? null : _why.text,
      'was': _taking.was,
    };
    final as = jsonEncode(form), once = _onces[as] ??= Meds.newOnce();
    setState(() {
      _wrong = null;
      _isDamage = _isFinal = false;
    });
    mayBe.sends();
    final TakingDone done;
    try {
      done = await kit.note.during(profile.id, () => send(form, once: once));
    } catch (error) {
      final failure = Failure(error);
      mayBe.ended(as, failure, said: failure.said == brokeSaid ? _unsure : null);
      // Were this very form saved, it would have been answered so. An earlier one that was another can be
      if (failure.isFinal && !failure.damaged) mayBe.known(as);
      // It can be there, or was changed since: what's behind this page is asked for anew
      if (!failure.refused || failure.isFinal) kit.intake.changed();
      if (!isHere(this)) {
        return tellLate(
          [
            if (mayBe.said case final said? when !failure.isFinal) lateSaid(said == _unsure ? brokeSaid : said),
            if (failure.notDone) failure.said,
          ].join('\n'),
        );
      }
      final field = failure.refused && _places.containsKey(failure.field) ? failure.field : null;
      setState(() {
        _isDamage = failure.damaged;
        _isFinal = failure.isFinal;
        _wrong = failure.notDone ? (field: field, said: failure.said) : null;
      });
      keepNote();
      return showAt(_places[field] ?? _wrongAt);
    }
    mayBe.ended(as, null);
    kit.intake.changed();
    if (!isHere(this)) return tellLate([done.said, ...done.notes].join('\n'));
    kit.note.clear();
    leave();
    saved(done, isOver: _taking.can == 'stop' && _day.compareTo(done.day) < 0);
  });

  Map<String?, GlobalKey> get _places => {'day': _dayAt, if (_taking.whyLabel != null) 'why': _whyAt};

  /// What stands below the fields.
  Set<String> get _all {
    final said = _wrong?.field == null ? _wrong?.said : null;
    return _isFinal ? {?said} : mayBe.and(said);
  }

  /// What's wrong with a field is said until it's another.
  void _typed(String field, [VoidCallback? what]) => changed(() {
    what?.call();
    if (_wrong?.field == field) _wrong = null;
  });

  String? _wrongWith(String field) => _wrong?.field == field ? _wrong!.said : null;

  Future<void> _choose() async {
    final day = await chooseDay(
      context,
      When(_day).day,
      first: _taking.first == null ? DateTime(1900) : When(_taking.first!).day,
      last: When(_taking.last).day,
    );
    if (day != null && mounted) _typed('day', () => _day = isoDay(day));
  }

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: profile,
    title: _taking.button,
    child: PageBody(
      children: [
        Heading(_taking.button),
        Whole(widget.med.name),
        Text(_taking.under),
        AbsorbPointer(
          absorbing: saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Look.gap,
            children: [
              WithWrong(
                key: _dayAt,
                wrong: _wrongWith('day'),
                child: Chosen(
                  label: _taking.dayLabel,
                  value: When(_day).said(context),
                  choose: () => unawaited(_choose()),
                ),
              ),
              if (_taking.whyLabel case final label?)
                TypeField(
                  key: _whyAt,
                  label: label,
                  text: _why,
                  changed: () => _typed('why'),
                  wrong: _wrongWith('why'),
                  isLong: true,
                ),
              if (_all case final all when all.isNotEmpty)
                KeyedSubtree(key: _wrongAt, child: _isDamage ? Damaged(all.join('\n')) : Wrongs(all)),
            ],
          ),
        ),
        buttons(() => unawaited(_save()), does: _taking.save, isFirst: !_isDamage),
      ],
    ),
  );
}
