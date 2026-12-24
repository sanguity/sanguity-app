import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/shown.dart';

import 'fake_asker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('closed with an answer on its way, or two: each question still ends, and nothing is told', () async {
    final answers = <Completer<int>>[];
    final shown = Shown(newLock(), () => (answers..add(Completer())).last.future);
    var told = 0;
    shown.addListener(() => told++);
    final one = shown.again(), two = shown.again();
    shown.dispose();
    for (final answer in answers.reversed) {
      answer.complete(1);
    }
    await [one, two, shown.settled].wait.timeout(const Duration(seconds: 5));
    expect([told, shown.now], [0, null]);
  });
}
