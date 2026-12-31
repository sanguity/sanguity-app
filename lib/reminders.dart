/// The phone's own reminders: a dose that's due, a backup to be made. The engine says which there are, when, and in what
/// words; the phone brings them by itself, with the app closed.
///
///   - They're set again from each answer, all of them, as an id's words can change: once the records are open, whenever
///     the app is left or returned to, when something was changed ([Reminders.changed]), and when the phone's clock was. One
///     at a time; what comes meanwhile asks once more.
///   - An answer that's an error, or that the app doesn't know, says nothing: what's set stays set. An empty one takes them
///     all away. The answer isn't trusted to be sound: what's odd in it is left out.
///   - One whose moment has come isn't among those any more. The answer says which of them still stand, as a dose of that
///     moment isn't logged ("due"): those stay as they are, shown or still on their way, and any other goes, also from the
///     phone's list of notifications (PhoneReminders.kt, PhoneReminders.swift). Whose it can't tell ("unsure") stay.
///   - What's set keeps its moment, also in another time zone, until the app is opened there: by the clock there it could come
///     soon after a dose taken on the way, and only the engine knows which time that dose counts for. Android shows a notice
///     to open the app meanwhile; an iPhone doesn't wake a closed app for it.
///   - In another time zone a dose has another moment, and so another reminder. A flight east can pass over the 8:00 that was
///     set. So "due" comes whole, and the phone is told the zone: where that's another than the last time, it shows what's
///     due and never came. What's due there and came at that moment isn't shown again, also where it was swiped away or
///     tapped. If one of the same clock time came at another moment, it's shown without a sound. One that's still
///     ahead there comes at its moment, as any that isn't logged.
///   - A tap only says whose list to open, and the moment, for the dose there. It waits until the records are open and
///     unlocked (main.dart).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'engine/engine.dart';

class Reminder {
  const Reminder(this.id, this.at, this.said, this.profile);
  final String id;

  /// In UTC.
  final DateTime at;

  /// The engine's words.
  final String said;

  /// The number of whose dose it is; null for a backup's.
  final int? profile;
}

/// Whether the phone shows them.
enum Allowed {
  yes,
  no,

  /// Not yet, and the person can be asked, once.
  notAsked,
}

/// A reminder that was tapped, by whose it is, null for a backup's, and its moment; null: the phone doesn't say.
typedef Tap = ({int? profile, DateTime? at});

abstract interface class ReminderPhone {
  /// Who's told that a reminder was tapped, and that the phone's clock or time zone is another. Only the last one is.
  void listen({required void Function() tapped, required void Function() clock});

  /// Sets these in place of all that are still ahead. Of those whose moment has come the ones in [due] stay, and those of the
  /// profiles in [unsure]. [zone]: the time zone they were worked out for, by its name; null where it isn't known. If it's
  /// another than the last time, those of [due] that never came are shown now. With nothing at all, what came is forgotten.
  Future<void> set(List<Reminder> all, {List<Reminder> due = const [], Set<int> unsure = const {}, String? zone});

  Future<Allowed> allowed();

  /// Has the phone ask the person, where it still can, and says what came of it.
  Future<Allowed> ask();

  /// The phone's own page about the app's notifications.
  Future<void> openSettings();

  /// The last one tapped, once.
  Future<Tap?> takeTap();
}

/// The other side is PhoneReminders, in Kotlin and in Swift.
class RealReminderPhone implements ReminderPhone {
  const RealReminderPhone();
  static const _channel = MethodChannel('sanguity/reminders');

  @override
  void listen({required void Function() tapped, required void Function() clock}) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'tapped') tapped();
        if (call.method == 'clock') clock();
      });

  @override
  Future<void> set(List<Reminder> all, {List<Reminder> due = const [], Set<int> unsure = const {}, String? zone}) =>
      _channel.invokeMethod<void>('set', {
        'reminders': [...all.map(_written)],
        'due': [...due.map(_written)],
        'unsure': [...unsure],
        'zone': ?zone,
      });

  static Map<String, Object> _written(Reminder one) => {
    'id': one.id,
    'at': one.at.millisecondsSinceEpoch,
    'said': one.said,
    'profile': ?one.profile,
  };

  @override
  Future<Allowed> allowed() async => _read(await _channel.invokeMethod<String>('allowed'));

  /// [quietly], an iPhone gives leave without asking, for notifications that come without a banner or a sound: for the tests
  /// on a simulated one, whose question nobody can answer.
  @override
  Future<Allowed> ask({bool quietly = false}) async =>
      _read(await _channel.invokeMethod<String>('ask', {'quietly': quietly}));

  static Allowed _read(String? said) => Allowed.values.byName(said!);

  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('settings');

  @override
  Future<Tap?> takeTap() async => switch (await _channel.invokeMethod<Map<Object?, Object?>>('takeTap')) {
    {'profile': final int? profile, 'at': final int at} => (
      profile: profile,
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    ),
    {'profile': final int? profile} => (profile: profile, at: null),
    _ => null,
  };

  /// How many wait, and how many show: only for the tests on simulated phones.
  Future<({int waiting, int shown})> counts() async {
    final counts = (await _channel.invokeMethod<Map<Object?, Object?>>('counts'))!;
    return (waiting: counts['waiting']! as int, shown: counts['shown']! as int);
  }
}

/// The most that are set: an iPhone keeps no more.
const mostReminders = 64;

const _path = '/api/phone/reminders';

class Reminders extends ChangeNotifier with WidgetsBindingObserver {
  Reminders(this._phone, {this._now = DateTime.now}) {
    WidgetsBinding.instance.addObserver(this);
    _phone.listen(tapped: _takeTap, clock: _clockChanged);
    _takeTap(); // the one that opened the app
  }

  /// How long the phone may take for what it's asked here. Not set by then, they're set again at the next occasion.
  static const _within = Duration(seconds: 20);

  final ReminderPhone _phone;
  final DateTime Function() _now;

  Engine? _engine; // open, or null
  var _left = Completer<void>(); // ends the wait for its answer: closed, it may never give one
  Future<void>? _running;
  bool _again = false; // asked for while it ran
  bool _clears = false; // whatever is set goes first
  List<String> _notices = const [];
  Set<int> _withDoses = const {}; // whose doses are among the last ones set
  Allowed? _allowed;
  Tap? _tap;
  Timer? _limit; // of what the phone is asked now
  bool _disposed = false;

  /// What the engine couldn't work out, in its words, to stand on Medications and the Overview.
  List<String> get notices => _notices;

  /// "no" or "notAsked" where the phone doesn't show them; else null.
  Allowed? get blocked => _allowed == Allowed.yes ? null : _allowed;

  /// The same where [profile] has doses to be reminded of, among those that are set. Another person's are nothing to say
  /// there.
  Allowed? blockedFor(int profile) => _withDoses.contains(profile) ? blocked : null;

  /// Whether there's anything for those two to say. (A notice names whose it is.)
  bool saysSomethingFor(int profile) => _notices.isNotEmpty || blockedFor(profile) != null;

  /// The one that was tapped, until [dropTap].
  Tap? get tap => _tap;
  void dropTap() => _tap = null;

  /// The records are open, in [engine]; to be said again when their profiles change.
  void opened(Engine engine) {
    if (engine != _engine) closed();
    _engine = engine;
    unawaited(_look());
    unawaited(_setAgain());
  }

  /// They aren't. What's set stays.
  void closed() {
    _engine = null;
    _left.complete();
    _left = Completer();
  }

  /// There are none any more, or others took their place: nothing of theirs stays, not even a tap, as the number it has may
  /// be somebody else's now.
  Future<void> clear() {
    _clears = true;
    _tap = null;
    _notices = const [];
    _withDoses = const {};
    _tell();
    return _setAgain();
  }

  /// To be called after each change of a dose that's logged, of a schedule or its "Remind me", and of whatever else brings
  /// or takes away medications or people: they're set again.
  void changed() => unawaited(_setAgain());

  /// Whether the person can still be asked for leave to show them: not where nobody is reminded of anything.
  Future<bool> get canAsk async {
    if (_engine == null) return false;
    await _look();
    return _allowed == Allowed.notAsked;
  }

  Future<void> ask() => _look(_phone.ask);

  Future<void> openSettings() async {
    try {
      await _phone.openSettings();
    } catch (_) {} // a phone without that page
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.paused) unawaited(_setAgain());
  }

  void _clockChanged() {
    _engine?.checkZone();
    unawaited(_setAgain());
  }

  Future<void> _takeTap() async {
    try {
      final tap = await _phone.takeTap();
      if (tap == null || _disposed || _clears) return; // (one of what's about to go)
      _tap = tap;
      notifyListeners();
    } catch (_) {} // the app opens as usual
  }

  /// Whether the phone shows them, by [asked]. Given leave, they're set again: an iPhone without it takes none.
  Future<void> _look([Future<Allowed> Function()? asked]) async {
    final before = _allowed;
    try {
      _allowed = await (asked ?? _phone.allowed)();
    } catch (_) {
      return;
    }
    if (_allowed == before) return;
    if (_allowed == Allowed.yes && before != null) unawaited(_setAgain());
    _tell();
  }

  Future<void> _setAgain() {
    _again = true;
    return _running ??= _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    while (_again && !_disposed) {
      _again = false;
      try {
        await _once();
      } catch (_) {} // what's set stays, and the next occasion tries again
    }
  }

  Future<void> _once() async {
    if (_clears) {
      await _inTime(_phone.set(const []));
      // One tapped before that, and not asked for yet, goes with them
      try {
        await _inTime(_phone.takeTap());
      } catch (_) {}
      _clears = false;
    }
    final engine = _engine;
    if (engine == null) return;
    final left = _left.future;
    await Future.any([engine.ready, left]); // before that it has said no zone
    if (engine != _engine) return;
    final zone = engine.zone;
    final said = await Future.any<Object?>([engine.get(_path), left]);
    if (engine != _engine || _clears || _disposed) return; // of records that aren't there any more
    final answer = _read(said);
    if (engine.zone != zone) {
      _again = true; // nobody knows which of the two it goes by
      return;
    }
    _notices = answer.notices;
    _withDoses = {for (final one in answer.ahead) ?one.profile};
    _tell();
    await _inTime(_phone.set(answer.ahead, due: answer.due, unsure: answer.unsure, zone: zone));
  }

  Future<void> _inTime(Future<void> asked) async {
    final tooLong = Completer<Never>();
    _limit = Timer(_within, () => tooLong.completeError(TimeoutException(null)));
    try {
      await Future.any([asked, tooLong.future]);
    } finally {
      _limit?.cancel();
    }
  }

  /// Throws [FormatException] for one that's odd as a whole. One that can't be read in "due" or "unsure" is that too: left
  /// out, it would take a reminder away that still stands.
  ({List<Reminder> ahead, List<Reminder> due, Set<int> unsure, List<String> notices}) _read(Object? answer) {
    if (answer
        case {
          'reminders': final List<Object?> all,
          'due': final List<Object?> due,
          'unsure': final List<Object?> unsure,
          'notices': final List<Object?> notices,
        }
        when unsure.every((profile) => profile is int)) {
      final read = <String, Reminder>{};
      for (final one in all) {
        if (_one(one) case final one?) read.putIfAbsent(one.id, () => one);
      }
      if (all.isNotEmpty && read.isEmpty) throw const FormatException(); // none, and yet it isn't empty
      final now = _now();
      final ahead = [
        for (final one in read.values)
          if (one.at.isAfter(now)) one,
      ]..sort((a, b) => a.at.compareTo(b.at));
      return (
        ahead: [...ahead.take(mostReminders)],
        // And one that came while the answer was on its way
        due: [
          for (final one in due) _one(one) ?? (throw const FormatException()),
          for (final one in read.values)
            if (!one.at.isAfter(now)) one,
        ],
        unsure: {...unsure.cast()},
        notices: [...notices.whereType<String>()],
      );
    }
    throw const FormatException();
  }

  /// null: it can't be read.
  static Reminder? _one(Object? it) {
    if (it case {'id': final String id, 'at': final String at, 'said': final String said, 'profile': final int? profile}
        when _id.hasMatch(id) && said.trim().isNotEmpty) {
      final moment = _moment.hasMatch(at) ? DateTime.tryParse(at) : null;
      // 30 February would be read as a day in March
      if (moment == null || moment.toIso8601String() != at.replaceFirst('Z', '.000Z')) return null;
      return Reminder(id, moment, said.characters.take(200).string, profile);
    }
    return null;
  }

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _moment = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$');

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _limit?.cancel();
    closed();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
