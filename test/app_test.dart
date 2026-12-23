import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';

void main() {
  testWidgets('the app opens one engine, and closes it with the screen', (tester) async {
    final channel = FakeChannel();
    var opened = 0;
    Engine open() {
      opened++;
      return Engine(channel);
    }

    final lock = openLock();
    await tester.pumpWidget(SanguityApp(open: open, lock: lock));
    expect(find.text('Opening your records…'), findsOneWidget);
    await tester.pumpWidget(SanguityApp(open: open, lock: lock)); // drawn again
    expect((opened, channel.closed), (1, false));
    await tester.pumpWidget(const SizedBox());
    expect(channel.closed, isTrue);
  });

  for (final (news, logged) in [
    ({'event': 'ready', 'engine': 'abc'}, ['sanguity: ready']),
    ({'event': 'failed', 'said': 'Out of space.'}, <String>[]),
  ]) {
    test('${news['event']}: the log has $logged', () async {
      final log = <String?>[], before = debugPrint;
      debugPrint = (line, {wrapWidth}) => log.add(line);
      addTearDown(() => debugPrint = before);
      final channel = FakeChannel();
      final engine = saysReady(Engine(channel));
      addTearDown(engine.close);
      await pumpEventQueue();
      expect(log, isEmpty); // not before it's so
      channel.say(news);
      channel.say(news); // it can be said again
      await pumpEventQueue();
      expect(log, logged);
    });
  }
}
