/// The phone's own reminders: a dose that's due, a backup to be made. The engine says which there are, when, and in what
/// words; the phone brings them by itself, with the app closed.
///
///   - They're set again from each answer, all of them, as an id's words can change: once the records are open, whenever
///     the app is left or returned to, when something was changed ([Reminders.changed]), and when the phone's clock was. One
///     at a time; what comes meanwhile asks once more.
///   - An answer that's an error, or that the app doesn't know, says nothing: what's set stays set. An empty one takes them
///     all away. The answer isn't trusted to be sound: what's odd in it is left out.
///   - The engine never has one whose moment has passed. The phone keeps such a one until it has come, and for a little
///     while after (PhoneReminders.kt, PhoneReminders.swift), unless something was changed for whose dose it is.
///   - A tap only says whose list to open. It waits until the records are open and unlocked (main.dart).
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

/// A reminder that was tapped, by whose it is; null for a backup's.
typedef Tap = ({int? profile});

abstract interface class ReminderPhone {
  /// Who's told that a reminder was tapped, and that the phone's clock or time zone is another. Only the last one is.
  void listen({required void Function() tapped, required void Function() clock});

  /// Sets these in place of all there are. Something was changed for the profiles in [of], or for [everyones]: theirs that
  /// have come go too.
  Future<void> set(List<Reminder> all, {bool everyones = false, Set<int> of = const {}});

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
  Future<void> set(List<Reminder> all, {bool everyones = false, Set<int> of = const {}}) =>
      _channel.invokeMethod<void>('set', {
        'reminders': [
          for (final one in all)
            {'id': one.id, 'at': one.at.millisecondsSinceEpoch, 'said': one.said, 'profile': ?one.profile},
        ],
        'everyones': everyones,
        'of': [...of],
      });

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
    {'profile': final int? profile} => (profile: profile),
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
  /// Make it after the [Opening]: as the app comes back, that hands the phone's time zone to the engine first.
  Reminders(this._phone, {this._now = DateTime.now}) {
    WidgetsBinding.instance.addObserver(this);
    _phone.listen(tapped: _takeTap, clock: _clockChanged);
    _takeTap(); // the one that opened the app
  }

  /// How long the phone may take to set them. After it they're set again at the next occasion.
  static const _within = Duration(seconds: 20);

  final ReminderPhone _phone;
  final DateTime Function() _now;

  Engine? _engine; // open, or null
  var _left = Completer<Never>()..future.ignore(); // ends the wait for its answer: closed, it may never give one
  Future<void>? _running;
  bool _again = false; // asked for while it ran
  bool _clears = false; // whatever is set goes first
  bool _everyones = false; // something was changed, and the phone hasn't heard of it
  final _of = <int>{}; // for whom
  List<String> _notices = const [];
  bool _hasDoses = false; // among the last ones set
  Allowed? _allowed;
  Tap? _tap;
  Timer? _limit;
  bool _disposed = false;

  /// What the engine couldn't work out, in its words, to stand on Medications.
  List<String> get notices => _notices;

  /// "no" or "notAsked" where there are doses to remind of and the phone doesn't show them; else null.
  Allowed? get blocked => _hasDoses && _allowed != Allowed.yes ? _allowed : null;

  /// Whether there's anything for Medications to say.
  bool get saysSomething => _notices.isNotEmpty || blocked != null;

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
    _left.completeError(StateError('Closed'));
    _left = Completer()..future.ignore();
  }

  /// There are none any more, or others took their place: nothing of theirs stays.
  Future<void> clear() {
    _clears = true;
    _notices = const [];
    _hasDoses = false;
    _tell();
    return _setAgain();
  }

  /// To be called after each change of a dose that's logged, of a schedule or its "Remind me", and of whatever else brings
  /// or takes away medications or people. With [profile], whose it is: one of somebody else's that's due stays then.
  void changed({int? profile}) {
    profile == null ? _everyones = true : _of.add(profile);
    unawaited(_setAgain());
  }

  /// Whether the person can still be asked for leave to show them.
  Future<bool> get canAsk async {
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
      if (tap == null || _disposed) return;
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
      await _set(const [], everyones: true);
      _clears = false;
    }
    final engine = _engine;
    if (engine == null) return;
    final everyones = _everyones, of = {..._of};
    _everyones = false; // what's changed from here on is for the next time
    _of.clear();
    var heard = false;
    try {
      final (all, notices) = _read(await Future.any([engine.get(_path), _left.future]));
      if (engine != _engine || _clears || _disposed) return; // of records that aren't there any more
      _notices = notices;
      _hasDoses = all.any((one) => one.profile != null);
      _tell();
      await _set(all, everyones: everyones, of: of);
      heard = true;
    } finally {
      if (!heard) {
        _everyones |= everyones;
        _of.addAll(of);
      }
    }
  }

  Future<void> _set(List<Reminder> all, {bool everyones = false, Set<int> of = const {}}) async {
    final tooLong = Completer<Never>();
    _limit = Timer(_within, () => tooLong.completeError(TimeoutException(null)));
    try {
      await Future.any([_phone.set(all, everyones: everyones, of: of), tooLong.future]);
    } finally {
      _limit?.cancel();
    }
  }

  (List<Reminder>, List<String>) _read(Object? answer) {
    if (answer case {'reminders': final List<Object?> all, 'notices': final List<Object?> notices}) {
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
      return ([...ahead.take(mostReminders)], [...notices.whereType<String>()]);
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
