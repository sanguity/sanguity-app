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
    for (final odd in ['', 'not a key', '$one\n', base64.encode([1, 2, 3])]) {
      answers(() => odd);
      expect(await phone.readKeys(), isA<KeyUnreadable>());
    }
    answers(broken);
    expect(await phone.readKeys(), isA<KeyUnreadable>());
    messenger.setMockMethodCallHandler(channel, null); // nobody there at all
    expect(await phone.readKeys(), isA<KeyUnreadable>());
  });

  test('keys are handed over whole, and what is no key never is', () async {
    answers(() => null);
    await phone.keepKeys([one, two]);
    expect(asked.single.arguments, {'text': '$one\n$two'});
    for (final odd in [<String>[], [''], [one, 'not a key'], ['$one\n$two']]) {
      await expectLater(phone.keepKeys(odd), throwsArgumentError);
    }
    expect(asked, hasLength(1));
  });

  test('a sheet: done, or cancelled', () async {
    for (final done in [true, false]) {
      answers(() => done);
      expect(await phone.saveFile('/a/b', 'c'), done);
      expect(await phone.pickFile('/a/b'), done);
    }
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
