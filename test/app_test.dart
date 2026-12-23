import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide LockState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_phone.dart';

void main() {
  testWidgets('the app opens one engine, and closes it with the screen', (tester) async {
    final channel = FakeChannel();
    var opened = 0;
    Engine open() {
      opened++;
      return Engine(channel);
    }

    final lock = openLock();
    await tester.pumpWidget(SanguityApp(open: open, phone: FakePhone(), lock: lock));
    expect(find.text('Opening your records…'), findsOneWidget);
    await tester.pumpWidget(SanguityApp(open: open, phone: FakePhone(), lock: lock)); // drawn again
    expect((opened, channel.closed), (1, false));
    await tester.pumpWidget(const SizedBox());
    expect(channel.closed, isTrue);
  });

  testWidgets('locked: the records are opened behind it, and nothing of them shows until it is unlocked', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final asker = FakeAsker()..answer = Asked.no;
    final lock = Lock(asker, () async => Duration.zero, File('/nowhere/lock.json'));
    final channel = FakeChannel(), phone = FakePhone()..keys = KeyThere([newKey()]);
    await tester.pumpWidget(SanguityApp(open: () => Engine(channel), phone: phone, lock: lock));
    unawaited(lock.start(needed: true));
    await tester.pumpAndSettle();
    expect((lock.state, find.text('Unlock').evaluate().length), (LockState.locked, 1));
    channel.loaded(records: true);
    await tester.pump();
    expect(channel.sent.single.$1['path'], '/host/open');
    channel.say({'event': 'ready', 'engine': 'abc'});
    channel.answer(channel.sent.single.$1['id'], 200, {});
    await tester.pump();
    channel.answer(channel.sent.last.$1['id'], 200, {
      'profiles': [
        {'name': 'Ben'},
      ],
    });
    await tester.pumpAndSettle();
    expect(find.text('Ben'), findsNothing);
    expect(find.text('Ben', skipOffstage: false), findsOneWidget);
    expect(find.semantics.byLabel('Ben'), findsNothing);

    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Ben'), findsOneWidget);
    expect(channel.sent, hasLength(2)); // opened once
    await tester.pumpWidget(const SizedBox());
    lock.dispose();
    semantics.dispose();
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
