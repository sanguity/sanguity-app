/// When the app is locked: at each opening and after it was away for a while, until the phone says that it's its owner.
/// Whatever is unclear leaves it locked. The one way in without being asked is a phone that says it has no screen lock.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide LockState; // of a keyboard's Caps Lock
import 'package:local_auth/local_auth.dart';

import '../phone/phone.dart' show PhoneFailed;

const couldntSaid = "Your phone couldn't check that it's you. Try again.";
const tooManySaid = 'Too many tries. Lock your phone, unlock it with its passcode, then try again.';
const noLockSaid =
    'This phone has no screen lock, so anyone holding it can open these records. You can set one up in the '
    "phone's settings.";
const keepAfterSaid = "Sanguity couldn't keep that choice, so nothing has changed. Try again.";

/// The setting's name, and its choices.
const afterSaid = 'Lock again after';
final lockAfterSaid = {
  Duration.zero: 'Right away',
  const Duration(minutes: 1): '1 minute',
  const Duration(minutes: 5): '5 minutes',
  const Duration(minutes: 15): '15 minutes',
};

enum LockState {
  /// Blank, while it's being decided.
  covered,
  locked,
  open,
}

enum Asked {
  yes,

  /// Cancelled, by the person or the phone.
  no,
  tooMany,
  noLock,
}

/// The phone's own lock: a finger, a face or the passcode.
abstract interface class Asker {
  Future<bool> get phoneHasLock;

  /// Shows the phone's prompt. An error is thrown, and is a no that the person is told of.
  Future<Asked> ask();
}

class PhoneAsker implements Asker {
  PhoneAsker([LocalAuthentication? phone]) : _phone = phone ?? LocalAuthentication();
  final LocalAuthentication _phone;

  /// An iPhone's false can be an error too, so it's no proof: [ask] is, and shows nothing when there's no lock.
  @override
  Future<bool> get phoneHasLock => _phone.isDeviceSupported();

  @override
  Future<Asked> ask() async {
    try {
      final yes = await _phone.authenticate(
        localizedReason: 'Unlock Sanguity',
        biometricOnly: false,
        persistAcrossBackgrounding: false,
      );
      return yes ? Asked.yes : throw StateError('Not recognised');
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet => Asked.noLock,
        LocalAuthExceptionCode.temporaryLockout => Asked.tooMany,
        LocalAuthExceptionCode.userCanceled || LocalAuthExceptionCode.systemCanceled => Asked.no,
        _ => throw StateError(e.code.name), // without the phone's own words
      };
    }
  }
}

/// Make it before the app's screens: it's told of Back in the order of making, and must be first.
class Lock extends ChangeNotifier with WidgetsBindingObserver {
  /// [sinceStart] is the phone's clock that runs in its sleep; [settings] is where [after] is kept.
  Lock(this._asker, this._sinceStart, this._settings) {
    final binding = WidgetsBinding.instance..addObserver(this);
    didChangeAppLifecycleState(binding.lifecycleState ?? AppLifecycleState.resumed);
  }

  /// How long the way back from the phone's prompt may take. Until Android 11 it's a screen of its own, so the app was
  /// away behind it, and with "Right away" would lock again at every yes.
  static const _backFromPrompt = Duration(seconds: 5);

  final Asker _asker;
  final Future<Duration> Function() _sinceStart;
  final File _settings;

  LockState _state = LockState.covered;
  String? _said;
  bool _phoneHasLock = true;
  late Duration _after = _readAfter();

  bool _unlocked = false; // the phone said yes, and it wasn't locked since; it may be covered all the same
  bool _due = false; // it's to be decided whether to ask: at the start, and once the app was hidden
  Future<Duration?>? _left; // when it was hidden, or answered while it was; null in it: the clock couldn't be read
  bool _answeredAway = false; // [_left] is the time of an answer
  int _hides = 0;

  bool _started = false, _inFront = false, _deciding = false, _asking = false, _disposed = false;

  LockState get state => _state;

  /// Why it's still locked, for the person to read. Null when they cancelled.
  String? get said => _said;

  /// For telling the person, not for deciding anything: true until the phone says otherwise.
  bool get phoneHasLock => _phoneHasLock;

  /// How long it may be away and still be open.
  Duration get after => _after;

  /// One of [lockAfterSaid]. [PhoneFailed] when it can't be kept: the old one still goes then.
  Future<void> setAfter(Duration after) async {
    if (!lockAfterSaid.containsKey(after)) throw ArgumentError.value(after, 'after');
    try {
      // Whole or not at all. At once: it's a few bytes
      File('${_settings.path}.new')
        ..writeAsStringSync(jsonEncode({'after': after.inSeconds}), flush: true)
        ..renameSync(_settings.path);
    } on FileSystemException {
      throw PhoneFailed(keepAfterSaid); // its own words hold a path
    }
    _after = after;
    _tell();
  }

  Duration _readAfter() {
    try {
      if (jsonDecode(_settings.readAsStringSync()) case {'after': final int seconds}) {
        final after = Duration(seconds: seconds);
        if (lockAfterSaid.containsKey(after)) return after;
      }
    } catch (_) {} // none yet, or damaged
    return const Duration(minutes: 1);
  }

  /// Once. [needed]: there's a key to the records, or it can't be read; without one there's nothing yet to ask for.
  Future<void> start({required bool needed}) async {
    if (_started) throw StateError('Started twice');
    _started = true;
    _unlocked = !needed;
    if (needed) _due = true;
    if (_due) return _decide();
    _show(LockState.open);
    await _look();
  }

  /// Shows the phone's prompt again, unless it's up.
  Future<void> unlock() async {
    if (_state != LockState.locked || _asking) return;
    _due = true;
    await _decide();
  }

  /// Whether the phone says yes once more, or has no lock: before showing the recovery phrase. A no leaves it open.
  Future<bool> askAgain() async {
    if (_state != LockState.open || !_inFront || _asking || _deciding) return false;
    return _ask();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inFront = state == AppLifecycleState.resumed;
    if (_inFront) {
      _decide();
    } else if (state != AppLifecycleState.inactive) {
      _hides++;
      _due = true;
      if (_left == null) {
        _left = _clock();
        _answeredAway = false;
      }
      if (_state == LockState.open) _show(LockState.covered); // so the first frame on the return is blank
    }
  }

  /// Back leaves the app. Nothing under the lock hears of it.
  @override
  Future<bool> didPopRoute() async {
    if (_state == LockState.open) return false;
    await SystemNavigator.pop();
    return true;
  }

  /// Opens it, or asks, if that's due. Only in front: a prompt begun as Android closes the screen would never answer,
  /// and none could be shown after it.
  Future<void> _decide() async {
    if (!_started || _deciding || _asking) return;
    _deciding = true;
    var ask = false;
    while (!ask && _due && _inFront) {
      final hides = _hides, away = await _away();
      if (hides != _hides) continue; // left again meanwhile, so that time is an old one
      final back = _answeredAway && away != null && away < _backFromPrompt;
      if (_unlocked && away != null && (away < _after || back)) {
        _decided(LockState.open);
        unawaited(_look());
      } else if (!_unlocked && back) {
        _decided(LockState.locked); // they've just said no
      } else {
        _unlocked = false;
        final hasLock = await _look();
        if (hides != _hides || !_inFront) continue;
        ask = true;
        _said = null;
        _decided(hasLock ? LockState.locked : LockState.covered); // without a lock the answer comes at once
      }
    }
    _deciding = false;
    if (ask) await _ask();
  }

  void _decided(LockState state) {
    _due = false;
    _left = null;
    _show(state);
  }

  /// Whether that opens it.
  Future<bool> _ask() async {
    final again = _unlocked;
    Asked? asked; // null: it went wrong
    _asking = true;
    try {
      asked = await _asker.ask();
    } catch (_) {
      // Its words may be anything, so they go nowhere
    }
    _asking = false;
    if (_disposed) return false;
    _phoneHasLock = asked != Asked.noLock;
    final opens = asked == Asked.yes || asked == Asked.noLock;
    if (again && !opens) {
      _tell();
      unawaited(_decide()); // it may have been away meanwhile
      return false;
    }
    _unlocked = opens;
    _said = switch (asked) {
      null => couldntSaid,
      Asked.tooMany => tooManySaid,
      _ => null,
    };
    if (_inFront || !_due) {
      _decided(opens ? LockState.open : LockState.locked);
    } else {
      // Hidden, or not quite back: that's decided in front, by how long after this answer it is
      _left = _clock();
      _answeredAway = true;
      if (!opens) _show(LockState.locked);
    }
    return opens;
  }

  /// Since it was hidden; null when that can't be told.
  Future<Duration?> _away() async {
    final left = await _left;
    if (left == null) return null;
    final now = await _clock();
    return now == null || now < left ? null : now - left;
  }

  /// The phone's clock, or null. Also when it took over a second: the phone may have stopped the app meanwhile, and the
  /// time would be that of the return. Only for this is the time of day good enough.
  Future<Duration?> _clock() async {
    final asked = DateTime.now();
    try {
      final time = await _sinceStart().timeout(const Duration(seconds: 2));
      return DateTime.now().difference(asked).abs() > const Duration(seconds: 1) ? null : time;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _look() async {
    bool has;
    try {
      has = await _asker.phoneHasLock.timeout(const Duration(seconds: 2));
    } catch (_) {
      has = true;
    }
    _phoneHasLock = has;
    _tell();
    return has;
  }

  void _show(LockState state) {
    _state = state;
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _inFront = false;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
