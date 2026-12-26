import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/running.dart';

import 'small_phone.dart' show Stops;

void main() {
  const second = Duration(seconds: 1), stop = Duration(minutes: 10);

  testWidgets('it comes after the whole time, and once', (tester) async {
    for (final limit in [second * 60, second, const Duration(milliseconds: 2500)]) {
      var came = 0;
      RunningTimer(limit, () => came++);
      await tester.pump(limit - const Duration(milliseconds: 1));
      expect(came, 0, reason: '$limit');
      await tester.pump(const Duration(milliseconds: 1));
      expect(came, 1, reason: '$limit');
      await tester.pump(limit * 3);
      expect(came, 1, reason: '$limit');
    }
  });

  testWidgets('a stop of any length counts as a second at the most, each time', (tester) async {
    var came = 0;
    RunningTimer(second * 60, () => came++);
    for (var i = 0; i < 3; i++) {
      await tester.pump(second * 2);
      tester.stops(stop);
    }
    await tester.pump(second * 50); // with those: 6 of running, 3 for the stops, and 50
    expect(came, 0);
    await tester.pump(second);
    expect(came, 1);
  });

  testWidgets('cancelled, also after a stop: it never comes', (tester) async {
    var came = 0;
    final timer = RunningTimer(second * 5, () => came++);
    await tester.pump(second * 2);
    tester.stops(stop);
    timer.cancel();
    await tester.pump(stop);
    expect(came, 0);
  });

  testWidgets('a wait: what came, what went wrong, or too long, and nothing that comes after that', (tester) async {
    Future<Object?> outcome(Future<int> asked) =>
        asked.withinRunning(second * 5).then<Object?>((it) => it, onError: (Object e) => e);
    final right = Completer<int>(), wrong = Completer<int>(), late = Completer<int>(), broken = Completer<int>();
    final all = <Object?>[];
    for (final it in [right, wrong, late, broken]) {
      unawaited(outcome(it.future).then(all.add));
    }
    await tester.pump(second * 2);
    tester.stops(stop);
    await tester.pump(second);
    expect(all, isEmpty);
    right.complete(1);
    wrong.completeError('no');
    await tester.pump();
    expect(all, [1, 'no']);
    await tester.pump(second * 5);
    expect(all.skip(2), [isA<TimeoutException>(), isA<TimeoutException>()]);
    late.complete(2);
    broken.completeError('nobody hears of it');
    await tester.pump(second);
    expect(all, hasLength(4));
  });
}
