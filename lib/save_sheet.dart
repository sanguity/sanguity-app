import 'dart:async';

import 'package:flutter/widgets.dart' hide LockState;

import 'lock/lock.dart';
import 'phone/phone.dart';

/// The phone's save sheet, for the files the app makes: it opens only in front and unlocked, one at a time. A save that takes
/// long, in front, gets a way out: nobody waits for it then, whatever the phone says after that.
class SaveSheet with WidgetsBindingObserver {
  /// [answered] is told once the phone has, also where nobody waits for it any more; [tookLong] when there's to be a way out.
  SaveSheet(this._phone, this._lock, {required this._tookLong, this._answered}) {
    final binding = WidgetsBinding.instance..addObserver(this);
    final state = binding.lifecycleState ?? AppLifecycleState.resumed;
    _inFront = state == AppLifecycleState.resumed;
    _away = _isAway(state);
    _lock.addListener(_changed);
  }

  /// How long a save may take, in front, before there's a way out.
  static const _patience = Duration(seconds: 20);

  final Phone _phone;
  final Lock _lock;
  final void Function() _tookLong;
  final void Function()? _answered;

  bool _isUp = false;
  Completer<(bool, String?)>? _stopped; // ends the wait for it
  Timer? _waited;
  late bool _inFront, _away; // [_away]: hidden, and not back in front since
  Completer<void>? _change;
  bool _disposed = false;

  /// Until the phone has answered, also after nobody waits for it any more.
  bool get isUp => _isUp;

  /// Whether the app is in front and unlocked. Behind another app or the lock Android shows no sheet, and never answers.
  bool get isOpen => _inFront && _lock.state == LockState.open;

  /// Also ends once this is disposed.
  Future<void> untilOpen() async {
    while (!_disposed && !isOpen) {
      await (_change ??= Completer()).future;
    }
  }

  /// Whether the file at [path] was saved under the [name], or why not. From here on nothing writes to the file; the engine
  /// may delete it.
  Future<(bool, String?)> save(String path, String name) async {
    _isUp = true;
    final stopped = _stopped = Completer();
    _wait();
    final came = await Future.any([_answer(path, name), stopped.future]);
    _stopped = null;
    _waited?.cancel();
    return came;
  }

  /// It counts as not saved, whatever the phone says after this.
  void stopWaiting() {
    if (_stopped case final stopped? when !stopped.isCompleted) stopped.complete((false, null));
  }

  Future<(bool, String?)> _answer(String path, String name) async {
    (bool, String?) came;
    try {
      came = (await _phone.saveFile(path, name), null);
    } catch (e) {
      came = (false, e is PhoneFailed ? e.said : saveSaid);
    }
    _isUp = false;
    if (!_disposed) _answered?.call();
    return came;
  }

  void _wait() {
    _waited?.cancel();
    if (_away) return; // from the return on
    _waited = Timer(_patience, _tookLong);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasAway = _away;
    _inFront = state == AppLifecycleState.resumed;
    if (_isAway(state)) {
      _away = true;
      _waited?.cancel(); // the sheet may be in front
    } else if (_inFront) {
      _away = false;
      if (wasAway && _stopped != null) _wait();
    }
    _changed();
  }

  static bool _isAway(AppLifecycleState state) =>
      state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;

  /// The app or its lock isn't as it was.
  void _changed() {
    _change?.complete();
    _change = null;
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _lock.removeListener(_changed);
    _waited?.cancel();
    _changed();
  }
}
