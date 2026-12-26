/// Limits that count only the time the app runs. A phone stops an app that isn't on the screen while its clock goes on, so a
/// plain timer that's due by then ends a wait the moment the app is back, before what it waited for had its time.
library;

import 'dart:async';

/// A timer of steps, each begun once the one before is over: a stop of any length counts as one of them at the most.
class RunningTimer {
  RunningTimer(this._left, this._done) {
    _next();
  }

  static const _step = Duration(seconds: 1);

  Duration _left;
  final void Function() _done;
  late Timer _timer;

  void _next() {
    final step = _left < _step ? _left : _step;
    _timer = Timer(step, () {
      _left -= step;
      _left > Duration.zero ? _next() : _done();
    });
  }

  void cancel() => _timer.cancel();
}

extension WithinRunning<T> on Future<T> {
  /// As [timeout], by a [RunningTimer]. The error's trace is of who waits, as that one's is.
  Future<T> withinRunning(Duration limit) {
    final came = Completer<T>(), from = StackTrace.current;
    final timer = RunningTimer(limit, () => came.completeError(TimeoutException(null, limit), from));
    then(
      (it) {
        timer.cancel();
        if (!came.isCompleted) came.complete(it);
      },
      onError: (Object error, StackTrace stack) {
        timer.cancel();
        if (!came.isCompleted) came.completeError(error, stack);
      },
    );
    return came.future;
  }
}
