/// The phone's own side, on a phone that holds no key yet: scripts/test_android.sh and scripts/test_iphone.sh run it on
/// simulated ones. It leaves its key behind, as the app has no way to remove one. On Android the key goes with the app.
/// An iPhone keeps it, so scripts/test_iphone.sh runs this again after the app was removed and installed, with
/// --dart-define=INSTALLED_AGAIN=true, and then empties the phone's keychain.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sanguity_app/phone/phone.dart';

const installedAgain = bool.fromEnvironment('INSTALLED_AGAIN');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();
  // The same in both runs, and nobody's
  final one = base64.encode(List.filled(32, 1)), two = base64.encode(List.filled(32, 2));

  Future<void> holds(List<String> keys) async =>
      expect(await phone.readKeys(), isA<KeyThere>().having((read) => read.keys, 'keys', keys));

  testWidgets('the key is still there after the app was removed and installed again', (tester) async {
    await holds([two]);
  }, skip: !installedAgain);

  testWidgets('no key at first, then the ones kept last', (tester) async {
    expect(await phone.readKeys(), isA<KeyNone>());
    await phone.keepKeys([one]);
    await holds([one]);
    await phone.keepKeys([one, two]);
    await holds([one, two]);
    await phone.keepKeys([two]);
    await holds([two]);
  }, skip: installedAgain);

  testWidgets('the time since the phone started goes up with the time', (tester) async {
    final before = await phone.sinceStart(), waited = Stopwatch()..start();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    final passed = await phone.sinceStart() - before;
    expect(before, greaterThan(Duration.zero));
    expect(passed, greaterThan(const Duration(milliseconds: 900)));
    expect(passed, lessThan(waited.elapsed + const Duration(milliseconds: 100)));
  });

  // Asked past the app's own check. One it takes isn't tried, as the browser would then be in front
  testWidgets("the phone's side opens no page but one about a test", (tester) async {
    for (final page in [
      'https://medlineplus.gov.evil.example/',
      'https://medlineplus.gov@evil.example/',
      r'https://medlineplus.gov\@evil.example/',
      'http://medlineplus.gov/',
      'https://medlineplus.gov',
    ]) {
      await expectLater(
        const MethodChannel('sanguity/phone').invokeMethod<void>('openPage', {'page': page}),
        throwsA(isA<PlatformException>()),
        reason: page,
      );
    }
  });

  testWidgets("the records' folder is kept out of backups, at every opening", (tester) async {
    await phone.keepOutOfBackups();
    await phone.keepOutOfBackups();
  });

  testWidgets('the phone says which app this is, and what it is itself', (tester) async {
    final about = await phone.about();
    expect(about.version, matches(r'^\d+\.\d+\.\d+$'));
    expect(about.phone, matches(r'^\S.*, (Android|iOS) \d'));
  });
}
