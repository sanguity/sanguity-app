import 'dart:async';

import 'package:flutter/widgets.dart';

import 'when.dart';

/// Tells its listeners when what they show of the records has to be asked for again: once a record was put right or the
/// engine's days are another time zone's (each [told]), at midnight on the phone's clock, and as the app comes back to the
/// front.
class Changes extends ChangeNotifier with WidgetsBindingObserver {
  /// [_now] is the phone's clock.
  Changes([this._now = DateTime.now]) {
    WidgetsBinding.instance.addObserver(this);
    _wait();
  }
  final DateTime Function() _now;
  Timer? _midnight;
  int _zones = 0;

  /// Another one on another day of the phone's, and once the engine's days are another time zone's: what was told on one
  /// isn't to be shown on the next.
  String get day => '${isoDay(_now())} $_zones';

  /// The engine's days have become another time zone's.
  void zoned() {
    _zones++;
    told();
  }

  void told() {
    _wait(); // the clock may be another's by now
    notifyListeners();
  }

  void _wait() {
    _midnight?.cancel();
    final now = _now(), next = DateTime(now.year, now.month, now.day + 1);
    // A second later, so that the engine's clock is past it too
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), told);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) told();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
