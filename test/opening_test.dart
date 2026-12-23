import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_phone.dart';

/// Python's side, noting whether the key was kept by the time each request came.
class _Watching extends FakeChannel {
  _Watching(this.phone);
  final FakePhone phone;
  final keptFirst = <bool>[];

  @override
  bool send(bytes) {
    keptFirst.add(phone.keys is KeyThere);
    return super.send(bytes);
  }
}

void main() {
  late FakePhone phone;
  late _Watching channel;
  late Engine engine;
  final old = newKey();

  setUp(() {
    phone = FakePhone();
    channel = _Watching(phone);
    engine = Engine(channel);
  });
  tearDown(() => engine.close());

  List<Object?> handedOver() => [
    for (final (head, body) in channel.sent) [head['path'], (jsonDecode(utf8.decode(body)) as Map)['keys']],
  ];
  Matcher failed(String said) => throwsA(isA<EngineFailed>().having((e) => e.said, 'said', said));

  Future<void> opens() async {
    final opening = openRecords(engine, phone);
    await pumpEventQueue();
    channel.answer(channel.sent.single.$1['id'], 200, {});
    await opening;
  }

  test('a new phone: a key is made, and kept before it is handed over', () async {
    channel.loaded();
    await opens();
    final kept = (phone.keys as KeyThere).keys;
    expect(base64.decode(kept.single), hasLength(32));
    expect(handedOver(), [
      ['/host/open', kept],
    ]);
    expect(channel.keptFirst, [true]);
  });

  for (final records in [true, false]) {
    test('the keys the phone has are handed over, all of them, with records: $records', () async {
      final keys = [newKey(), old];
      phone.keys = KeyThere(keys);
      channel.loaded(records: records);
      await opens();
      expect(handedOver(), [
        ['/host/open', keys],
      ]);
      expect((phone.keys as KeyThere).keys, keys);
    });

    test('a key that cannot be read: it says so, and none is made, with records: $records', () async {
      phone.keys = KeyUnreadable();
      channel.loaded(records: records);
      await expectLater(openRecords(engine, phone), failed(failedSaid));
      expect([phone.keys, channel.sent], [isA<KeyUnreadable>(), isEmpty]);
    });
  }

  test('records and no key: it says so, and none is made', () async {
    channel.loaded(records: true);
    await expectLater(openRecords(engine, phone), failed(noKeySaid));
    expect([phone.keys, channel.sent], [isA<KeyNone>(), isEmpty]);
  });

  test('a first key the phone cannot keep opens nothing', () async {
    phone.keepFails = true;
    channel.loaded();
    await expectLater(openRecords(engine, phone), failed(keepSaid));
    expect(channel.sent, isEmpty);
  });

  test('open already, since an earlier screen: nothing is asked', () async {
    phone.keys = KeyUnreadable();
    channel.ready();
    await openRecords(engine, phone);
    expect(channel.sent, isEmpty);
  });

  testWidgets('the app shows why it did not open, and Try again tries the whole of it', (tester) async {
    engine.close(); // setUp's: no timer may be left
    final channels = <FakeChannel>[];
    Engine open() {
      channels.add(FakeChannel());
      return Engine(channels.last);
    }

    phone.keys = KeyThere([old]);
    await tester.pumpWidget(SanguityApp(open: open, phone: phone, lock: openLock()));
    channels.last.loaded(records: true);
    await tester.pump();
    channels.last.answer(channels.last.sent.single.$1['id'], 503, {'detail': newerRecordsSaid, 'why': 'newer'});
    await tester.pumpAndSettle();
    expect(find.text(newerRecordsSaid), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    channels.last.loaded(records: true);
    await tester.pump();
    channels.last.say({'event': 'ready', 'engine': 'abc'});
    channels.last.answer(channels.last.sent.single.$1['id'], 200, {});
    await tester.pump();
    expect(channels.last.sent.last.$1['path'], '/api/me');
    channels.last.answer(channels.last.sent.last.$1['id'], 200, {
      'profiles': [
        {'name': 'Ben'},
      ],
    });
    await tester.pumpAndSettle();
    expect(find.text('Ben'), findsOneWidget);
    expect((channels.length, channels.first.closed), (2, true));
    await tester.pumpWidget(const SizedBox());
  });
}
