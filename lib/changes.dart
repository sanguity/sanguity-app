import 'dart:async';

import 'package:flutter/widgets.dart';

/// Tells its listeners when what they show of a day has to be asked for again: at midnight on the phone's clock, as the app
/// comes back to the front, and when the engine's days are another time zone's ([changed]).
class DayWatch extends ChangeNotifier with WidgetsBindingObserver {
  /// [_now] is the phone's clock.
  DayWatch([this._now = DateTime.now]) {
    WidgetsBinding.instance.addObserver(this);
    _wait();
  }
  final DateTime Function() _now;
  Timer? _midnight;

  void changed() {
    _wait(); // the clock may be another's by now
    notifyListeners();
  }

  void _wait() {
    _midnight?.cancel();
    final now = _now(), next = DateTime(now.year, now.month, now.day + 1);
    // A second later, so that the engine's clock is past it too
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), changed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) changed();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
