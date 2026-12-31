import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../engine/engine.dart' show brokeSaid;
import '../../doses.dart' show Held;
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
///
/// The day is the engine's today until another is chosen. Once today is another, that one is taken and said, and it's sent only
/// by a tap after that. So the engine is asked for its day before a day that nobody chose is sent.
class TakingScreen extends StatefulWidget {
  const TakingScreen({
    super.key,
    required this.profile,
    required this.kit,
    required this.med,
    required this.taking,
    required this.read,
    required this.send,
    required this.saved,
  });
  final Profile profile;
  final TypeKit kit;
  final Med med;
  final Taking taking;

  /// Its page, as it is by then.
  final Future<MedPage> Function() read;
  final SendTaking send;

  /// Told what was done, and whether the medication is over by today, unless the page was left before.
  final void Function(TakingDone done, {required bool isOver}) saved;

  @override
  State<TakingScreen> createState() => _TakingScreenState();
}

class _TakingScreenState extends TypeState<TakingScreen> {
  late Taking _taking = widget.taking;
  late String _day = _taking.day;
  bool _isChosen = false; // the day, by the person
  String? _newDay; // that it's another now, until one is chosen or it's sent

  // The last page that was asked for, of those that came: one asked for before it says nothing any more
  late Taking? _newest = _taking;
  int _asked = 0, _newestAsked = 0;
  final _held = Held(), _newDayAt = GlobalKey();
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

  /// The same once the form was left; null where nothing is unsure.
  String? get _lateUnsure => switch (mayBe.said) {
    null => null,
    final said => lateSaid(said == _unsure ? brokeSaid : said),
  };

  @override
  TypeKit get kit => widget.kit;
  @override
  Profile get profile => widget.profile;
  @override
  bool get differs => _day != _taking.day || _why.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    kit.changes.addListener(_look);
  }

  @override
  void dispose() {
    kit.changes.removeListener(_look);
    _held.dispose();
    _why.dispose();
    super.dispose();
  }

  /// Today may be another.
  Future<void> _look() async {
    try {
      final now = await _read();
      if (now != null && isHere(this) && !saving) _take(now);
    } catch (_) {} // the next tap that sends looks again
  }

  /// The form as the engine has it now; null: the medication was changed since. That isn't taken: with what was on the screen
  /// sent, the engine refuses it, or finds that it was saved.
  Future<Taking?> _read() async {
    final mine = ++_asked, now = (await widget.read()).taking;
    if (mine > _newestAsked) {
      _newestAsked = mine;
      _newest = now;
    }
    return switch (_newest) {
      final it? when it.can == _taking.can && it.was == _taking.was => it,
      _ => null,
    };
  }

  /// Whether the day here became another by it.
  bool _take(Taking now) {
    final moves = !_isChosen && now.day != _day;
    changed(() {
      _taking = now;
      if (!moves) return;
      _day = now.day;
      _newDay = "It's ${When(_day).short(context)} now, so the day here was changed to that. Check it before you save.";
      _wrong = null;
      mayBe.known(); // what was sent before isn't there: the medication is as it was
    });
    if (moves) {
      _held.hold('save'); // the second of two quick taps
      showAt(_newDayAt);
    }
    return moves;
  }

  /// Whether a day that nobody chose is still today, so that it can be sent. Otherwise it's said why not.
  Future<bool> _isToday() async {
    final shown = _day;
    final Taking? now;
    try {
      now = await _read();
    } catch (error) {
      final failure = Failure(error);
      // Where an earlier one may be saved that's said still, with how to find out: "nothing was sent" would deny it
      final said = failure.refused
          ? failure.said
          : mayBe.isUnknown
          ? null
          : "The day couldn't be checked, so nothing was sent. Tap “${_taking.save}” to try again.";
      if (!isHere(this)) {
        if (!isGivenUp) tellLate([if (!failure.isFinal) ?_lateUnsure, ?said].join('\n'));
        return false;
      }
      setState(() {
        _isDamage = failure.damaged;
        _isFinal = failure.isFinal;
        _wrong = said == null ? null : (field: null, said: said);
      });
      showAt(_wrongAt);
      return false;
    }
    if (isHere(this)) return now == null || !_take(now);
    if (isGivenUp) return false;
    if (now == null || now.day == shown) return true; // Back asked nothing, and what the tap began goes on
    tellLate('The day changed before that was sent, so nothing was saved.');
    return false;
  }

  Future<void> _save() => save(() async {
    if (_held.holds('save')) return;
    final TakingScreen(:kit, :send, :saved, :profile) = widget;
    if (!_isChosen && !await _isToday()) return;
    final form = <String, Object?>{
      'can': _taking.can,
      'day': _day,
      'why': _taking.whyLabel == null ? null : _why.text,
      'was': _taking.was,
    };
    final as = jsonEncode(form), once = _onces[as] ??= Meds.newOnce();
    if (mounted) {
      setState(() {
        _wrong = _newDay = null;
        _isDamage = _isFinal = false;
      });
    }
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
        return tellLate([if (!failure.isFinal) ?_lateUnsure, if (failure.notDone) failure.said].join('\n'));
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
    if (!isHere(this)) return kit.intake.tell(profile, [done.said, ...done.notes].join('\n'), taking: done.page);
    kit.note.clear();
    leave();
    saved(done, isOver: form['can'] == 'stop' && '${form['day']}'.compareTo(done.day) < 0);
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
    if (day != null && mounted) {
      _typed('day', () {
        _day = isoDay(day);
        _isChosen = true;
        _newDay = null;
      });
    }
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
              if (_newDay case final said?) Wrong(said, key: _newDayAt),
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
