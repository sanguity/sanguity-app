import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart' show failedSaid;
import 'package:sanguity_app/phone/phone.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('sanguity/phone');
  const phone = RealPhone();
  final asked = <MethodCall>[];

  /// The phone's side answers every call with [answer]'s result.
  void answers(Object? Function() answer) {
    asked.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return answer();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Never broken() => throw PlatformException(code: 'failed', message: '/data/user/0');
  Matcher failsSaying(String said) => throwsA(isA<PhoneFailed>().having((e) => e.said, 'said', said));

  final one = newKey(), two = newKey();

  test('a new key is 32 bytes, and never the same', () {
    expect(base64.decode(one), hasLength(32));
    expect(one, isNot(two));
  });

  test('the keys are read in their order', () async {
    answers(() => '$one\n$two');
    expect(await phone.readKeys(), isA<KeyThere>().having((read) => read.keys, 'keys', [one, two]));
  });

  test("only the phone's own word is taken for no key", () async {
    answers(() => null);
    expect(await phone.readKeys(), isA<KeyNone>());
    for (final odd in [
      '',
      'not a key',
      '$one\n',
      base64.encode([1, 2, 3]),
    ]) {
      answers(() => odd);
      expect(await phone.readKeys(), isA<KeyUnreadable>());
    }
    answers(broken);
    expect(await phone.readKeys(), isA<KeyUnreadable>());
    messenger.setMockMethodCallHandler(channel, null); // nobody there at all
    expect(await phone.readKeys(), isA<KeyUnreadable>());
  });

  test("the phone's time zone, or none, and never an error", () async {
    answers(() => 'America/New_York');
    expect(await phone.timeZone(), 'America/New_York');
    expect(asked.single.method, 'timeZone');
    answers(() => null);
    expect(await phone.timeZone(), isNull);
    answers(broken);
    expect(await phone.timeZone(), isNull);
    messenger.setMockMethodCallHandler(channel, null);
    expect(await phone.timeZone(), isNull);
  });

  testWidgets('a phone that never says its time zone does not hold the opening up', (tester) async {
    messenger.setMockMethodCallHandler(channel, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var done = false;
    unawaited(phone.timeZone().then((zone) => done = zone == null));
    await tester.pump(const Duration(seconds: 6));
    expect(done, isTrue);
  });

  test('keys are handed over whole, and what is no key never is', () async {
    answers(() => null);
    await phone.keepKeys([one, two]);
    expect(asked.single.arguments, {'text': '$one\n$two'});
    for (final odd in [
      <String>[],
      [''],
      [one, 'not a key'],
      ['$one\n$two'],
    ]) {
      await expectLater(phone.keepKeys(odd), throwsArgumentError);
    }
    expect(asked, hasLength(1));
  });

  /// What [asked] came to after [wait], while the phone doesn't answer; null is nothing yet.
  Future<List<Object?>> silent(WidgetTester tester, Future<Object?> Function() ask, Duration limit) async {
    messenger.setMockMethodCallHandler(channel, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final came = <Object?>[];
    unawaited(ask().then(came.add, onError: came.add));
    await tester.pump(limit - const Duration(milliseconds: 1));
    expect(came, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    return came;
  }

  testWidgets("a phone that doesn't answer: after 10 seconds the key can't be read, and that isn't none", (
    tester,
  ) async {
    expect(await silent(tester, phone.readKeys, const Duration(seconds: 10)), [isA<KeyUnreadable>()]);
  });

  testWidgets("a phone that doesn't answer: after 20 seconds the keys weren't kept", (tester) async {
    expect(await silent(tester, () => phone.keepKeys([one]), const Duration(seconds: 20)), [
      isA<PhoneFailed>().having((e) => e.said, 'said', keepSaid),
    ]);
  });

  testWidgets("a phone that doesn't answer: after 10 seconds the folder isn't out of its backups", (tester) async {
    expect(await silent(tester, () => phone.keepOutOfBackups().then((_) => 'done'), const Duration(seconds: 10)), [
      isA<PhoneFailed>().having((e) => e.said, 'said', failedSaid),
    ]);
  });

  test('a sheet: done, or cancelled', () async {
    for (final done in [true, false]) {
      answers(() => done);
      expect(await phone.saveFile('/a/b', 'c'), done);
      expect(await phone.pickFile('/a/b'), done);
    }
  });

  test("a page about a test opens in the phone's browser, and nothing else does, by the letters", () async {
    answers(() => null);
    const page = 'https://medlineplus.gov/lab-tests/a-test/?b=c';
    await phone.openPage(page);
    expect(
      [asked.single.method, asked.single.arguments],
      [
        'openPage',
        {'page': page},
      ],
    );
    for (final other in [
      'https://medlineplus.gov.evil.example/',
      'https://medlineplus.gov@evil.example/',
      r'https://medlineplus.gov\@evil.example/',
      r'https:\\medlineplus.gov/',
      'http://medlineplus.gov/',
      'https://medlineplus.gov',
      'https://medlineplus.gov:81/',
      ' https://medlineplus.gov/',
      'HTTPS://medlineplus.gov/',
      'https://evil.example/https://medlineplus.gov/',
      'intent://medlineplus.gov/#Intent;end',
      '',
    ]) {
      await expectLater(phone.openPage(other), failsSaying(browserSaid), reason: other);
    }
    expect(asked, hasLength(1));
    answers(broken);
    await expectLater(phone.openPage(page), failsSaying(browserSaid));
  });

  test("a failure has words for a person, never the phone's own", () async {
    answers(broken);
    await expectLater(phone.keepKeys([one]), failsSaying(keepSaid));
    await expectLater(phone.saveFile('/a/b', 'c'), failsSaying(saveSaid));
    await expectLater(phone.pickFile('/a/b'), failsSaying(pickSaid));
    await expectLater(phone.keepOutOfBackups(), failsSaying(failedSaid));
    answers(() => null); // an answer that says neither
    await expectLater(phone.saveFile('/a/b', 'c'), failsSaying(saveSaid));
    await expectLater(phone.pickFile('/a/b'), failsSaying(pickSaid));
  });
}
