import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/phone_side.dart';
import 'package:sanguity_app/phone/phone.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('sanguity/hospital');
  const phone = RealHospitalPhone();
  final asked = <MethodCall>[];

  void answers(Object? Function(MethodCall call) answer) {
    asked.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return answer(call);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Never broken(MethodCall _) => throw PlatformException(code: 'failed', message: '/data/user/0');
  Matcher failsSaying(String said) => throwsA(isA<PhoneFailed>().having((e) => e.said, 'said', said));

  // Its first byte is 251 and its last 255, so that the letters differ in the two kinds of base64
  final number = Uint8List.fromList([251, ...List.filled(254, 7), 255]);

  test('a key is made for its id, and what comes back is its public half', () async {
    for (final modulus in [
      number,
      Uint8List.fromList([0, ...number]), // as Android writes a number whose first bit is set
    ]) {
      answers((_) => {'modulus': modulus, 'exponent': Uint8List.fromList([1, 0, 1])});
      final key = await phone.makeKey('https://a.example|é');
      expect(key.exponent, 'AQAB');
      expect(key.modulus, base64Url.encode(number).replaceAll('=', ''));
      expect(key.modulus, isNot(contains('=')));
    }
    expect(asked.first.method, 'makeKey');
    final name = (asked.first.arguments as Map)['id'] as String;
    expect(name, matches(r'^[A-Za-z0-9_-]+$'), reason: "it's a file's name on Android");
    expect(utf8.decode(base64Url.decode(base64Url.normalize(name))), 'https://a.example|é');
  });

  test('a key that is not 2048 bits is none', () async {
    for (final answer in <Object?>[
      null,
      {'modulus': number},
      {'modulus': Uint8List(256), 'exponent': Uint8List.fromList([1, 0, 1])},
      {'modulus': number.sublist(1), 'exponent': Uint8List.fromList([1, 0, 1])},
      {'modulus': number, 'exponent': Uint8List(0)},
    ]) {
      answers((_) => answer);
      await expectLater(phone.makeKey('a'), failsSaying(hospitalKeySaid));
    }
    answers(broken);
    await expectLater(phone.makeKey('a'), failsSaying(hospitalKeySaid));
  });

  test('a signature, or that the key is gone, or that it failed', () async {
    final what = Uint8List.fromList([1, 2, 3]);
    answers((_) => number);
    expect(await phone.sign('a', what), base64Url.encode(number).replaceAll('=', ''));
    expect(asked.single.method, 'sign');
    expect((asked.single.arguments as Map)['what'], what);
    answers((_) => throw PlatformException(code: 'gone'));
    await expectLater(phone.sign('a', what), throwsA(isA<KeyGone>()));
    for (final answer in <Object? Function(MethodCall)>[broken, (_) => null, (_) => Uint8List(3)]) {
      answers(answer);
      await expectLater(phone.sign('a', what), failsSaying(hospitalKeySaid));
    }
    messenger.setMockMethodCallHandler(channel, null); // nobody there at all
    await expectLater(phone.sign('a', what), failsSaying(hospitalKeySaid));
  });

  test('the ids come back as they were given', () async {
    final held = <String, String>{};
    answers((call) {
      final about = call.arguments as Map?, id = about?['id'] as String?;
      switch (call.method) {
        case 'keep':
          held[id!] = about!['text'] as String;
        case 'dropKept' || 'dropKey':
          held.remove(id);
        case 'keys':
          return held.keys.toList();
        case 'kept':
          return held;
      }
      return null;
    });
    await phone.keep('https://a.example|é', '{"a":1}');
    await phone.keep('b', '{}');
    expect(await phone.kept(), {'https://a.example|é': '{"a":1}', 'b': '{}'});
    expect(await phone.keys(), unorderedEquals(['https://a.example|é', 'b']));
    await phone.dropKept('b');
    await phone.dropKey('https://a.example|é');
    expect(await phone.kept(), isEmpty);
    expect(await phone.keys(), isEmpty);
  });

  test('"there are none" is only taken from the phone itself', () async {
    for (final answer in <Object? Function(MethodCall)>[broken, (_) => null, (_) => 'x']) {
      answers(answer);
      await expectLater(phone.keys(), failsSaying(hospitalKeptSaid));
      await expectLater(phone.kept(), failsSaying(hospitalKeptSaid));
    }
    answers((call) => call.method == 'keys' ? ['!'] : {'!': '{}'});
    await expectLater(phone.keys(), failsSaying(hospitalKeptSaid));
    await expectLater(phone.kept(), failsSaying(hospitalKeptSaid));
  });

  test('an id that is empty or too long is never handed over', () async {
    answers((_) => null);
    for (final id in ['', 'ä' * 51, 'x' * 101]) {
      await expectLater(phone.makeKey(id), throwsArgumentError);
      await expectLater(phone.sign(id, Uint8List(1)), throwsArgumentError);
      await expectLater(phone.keep(id, '{}'), throwsArgumentError);
      await expectLater(phone.dropKey(id), throwsArgumentError);
      await expectLater(phone.dropKept(id), throwsArgumentError);
    }
    expect(asked, isEmpty);
  });

  test('the page is opened as it is, and the address it came back with is handed on', () async {
    final page = Uri.parse('https://a.example/authorize?scope=a%20b&state=x%2By');
    answers((_) => 'com.sanguity.app://connected?code=a%2Bb&state=x%2By');
    final back = await phone.signIn(page);
    expect(asked.single.method, 'signIn');
    expect(asked.single.arguments, {'page': '$page'});
    expect(back!.scheme, 'com.sanguity.app');
    expect(back.host, 'connected');
    expect(back.queryParameters, {'code': 'a+b', 'state': 'x+y'});
  });

  test('a closed page is null, and any other end is a fault', () async {
    final page = Uri.parse('https://a.example/authorize');
    answers((_) => null);
    expect(await phone.signIn(page), isNull);
    answers(broken);
    await expectLater(phone.signIn(page), failsSaying(browserSaid));
    for (final strange in ['::', 'https://a.example/?code=x', 'com.sanguity.app://other?code=x']) {
      answers((_) => strange);
      await expectLater(phone.signIn(page), failsSaying(browserSaid), reason: strange);
    }
  });

  test('only a page over https is opened', () async {
    answers((_) => null);
    for (final page in ['http://a.example/', 'https:///x', 'file:///x', 'https://a.example@evil.example/', 'x']) {
      await expectLater(phone.signIn(Uri.parse(page)), throwsArgumentError, reason: page);
    }
    expect(asked, isEmpty);
  });

  test('nothing of an address, a value or an id is logged', () async {
    final lines = <String>[];
    await runZoned(
      () async {
        answers((_) => throw PlatformException(code: 'failed', message: 'quorvelin'));
        await expectLater(phone.signIn(Uri.parse('https://quorvelin.example/')), throwsA(anything));
        await expectLater(phone.keep('quorvelin', 'quorvelin'), throwsA(anything));
        answers((_) => 'com.sanguity.app://quorvelin?code=quorvelin');
        await expectLater(phone.signIn(Uri.parse('https://quorvelin.example/')), throwsA(anything));
      },
      zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)),
    );
    expect(lines, isNotEmpty);
    expect(lines.join(), isNot(contains('quorvelin')));
  });

  testWidgets('a store of keys that never answers does not hold the app up', (tester) async {
    messenger.setMockMethodCallHandler(channel, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final came = <Object?>[];
    for (final ask in <Future<Object?> Function()>[
      () => phone.sign('a', Uint8List(1)),
      phone.kept,
      phone.keys,
      () => phone.makeKey('a'),
      () => phone.signIn(Uri.parse('https://a.example/')),
    ]) {
      unawaited(ask().then(came.add, onError: came.add));
    }
    await tester.pump(const Duration(seconds: 20));
    expect(came, hasLength(3));
    await tester.pump(const Duration(seconds: 40));
    expect(came, hasLength(4), reason: 'a person may take as long as they like to sign in');
    expect(came, everyElement(isA<PhoneFailed>()));
  });

  // What other apps can send. scripts/check_apk.sh looks at which screens are open to them in the built app
  test('on Android one screen takes one address, and nothing else', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final screen = RegExp(
      r'<activity\s[^>]*"\.ConnectedActivity"[^>]*>.*?</activity>',
      dotAll: true,
    ).firstMatch(manifest)![0]!;
    expect(RegExp('<(action|category|data) [^>]*>').allMatches(screen).map((it) => it[0]), [
      '<action android:name="android.intent.action.VIEW"/>',
      '<category android:name="android.intent.category.DEFAULT"/>',
      '<category android:name="android.intent.category.BROWSABLE"/>',
      '<data android:scheme="https" android:host="sanguity.com" android:path="/app/connected"/>',
    ]);
    expect('BROWSABLE'.allMatches(manifest), hasLength(1));
    expect('android:scheme="com.'.allMatches(manifest), isEmpty);
    expect(screen, contains('<intent-filter android:autoVerify="true">')); // else Android asks nobody whose it is
    final back = backToOn(android: true);
    expect('$back', 'https://sanguity.com/app/connected');
    expect('${backToOn(android: false)}', 'com.sanguity.app://connected');
  });

  test('on an iPhone no app can send it an address: only the page that is open hands one over', () {
    expect(File('ios/Runner/Info.plist').readAsStringSync(), isNot(contains('CFBundleURL')));
  });
}
