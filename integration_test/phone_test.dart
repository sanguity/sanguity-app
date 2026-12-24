/// The phone's own side, on a phone that holds no key yet: scripts/test_android.sh and scripts/test_iphone.sh run it on
/// simulated ones. It leaves its key behind, as the app has no way to remove one. On Android the key goes with the app.
/// An iPhone keeps it, so scripts/test_iphone.sh runs this again after the app was removed and installed, with
/// --dart-define=INSTALLED_AGAIN=true, and then empties the phone's keychain.
library;

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart';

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

  testWidgets("the records' folder is kept out of backups, at every opening", (tester) async {
    await phone.keepOutOfBackups();
    await phone.keepOutOfBackups();
  });

  testWidgets('reminders: set in place of the ones before, brought at their moment, and taken away', (tester) async {
    const reminders = RealReminderPhone();
    Reminder after(String id, Duration time) =>
        Reminder(id, DateTime.now().toUtc().add(time), 'Sanguity: a dose is due for Zoë', 1);
    const far = Duration(days: 2);
    // Android gives no leave without its question, which nobody would answer here. So none shows there
    if (Platform.isIOS) await reminders.ask(quietly: true);
    await reminders.set([after('a', far), after('b', far)], everyones: true);
    expect(await reminders.counts(), (waiting: 2, shown: 0));
    await reminders.set([after('b', far), after('c', Duration(seconds: Platform.isIOS ? 8 : 0))]);
    // An iPhone brings it by itself. On Android its alarm may take ten minutes, but one that's due comes as they're set
    for (var wait = 60; (await reminders.counts()).waiting > 1 && wait > 0; wait--) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      if (Platform.isAndroid) await reminders.set([after('b', far)]);
    }
    expect(await reminders.counts(), (waiting: 1, shown: Platform.isIOS ? 1 : 0));
    expect(await reminders.takeTap(), isNull);
    // It has only just come, and stays; until its dose is logged
    await reminders.set([after('b', far)]);
    expect((await reminders.counts()).shown, Platform.isIOS ? 1 : 0);
    await reminders.set([after('b', far)], of: {1});
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    expect(await reminders.counts(), (waiting: 1, shown: 0));
    await reminders.set(const [], everyones: true);
    expect(await reminders.counts(), (waiting: 0, shown: 0));
  }, skip: installedAgain);
}
