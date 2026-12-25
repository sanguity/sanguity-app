/// The phone's own side, on a phone that holds no key yet: scripts/test_android.sh and scripts/test_iphone.sh run it on
/// simulated ones. It leaves its key behind, as the app has no way to remove one. On Android the key goes with the app.
/// An iPhone keeps it, so scripts/test_iphone.sh runs this again after the app was removed and installed, with
/// --dart-define=INSTALLED_AGAIN=true, and then empties the phone's keychain.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart';
import 'package:serious_python/serious_python.dart';

const installedAgain = bool.fromEnvironment('INSTALLED_AGAIN');

/// The folder of this repository, where a simulated iPhone's app can read it. Android's reader is tried by
/// scripts/test_android_reader.sh.
const repository = String.fromEnvironment('REPOSITORY');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();
  // The same in both runs, and nobody's
  final one = base64.encode(List.filled(32, 1)), two = base64.encode(List.filled(32, 2));

  /// An app's first question to the store of keys can take a slow Mac longer than the app waits. The app then says that the
  /// key can't be read and offers to try again, so it's tried again here too: three times.
  Future<KeyRead> readsKeys() async {
    var read = await phone.readKeys();
    for (var more = 3; read is KeyUnreadable && more > 0; more--) {
      read = await phone.readKeys();
    }
    return read;
  }

  Future<void> holds(List<String> keys) async =>
      expect(await readsKeys(), isA<KeyThere>().having((read) => read.keys, 'keys', keys));

  testWidgets('the key is still there after the app was removed and installed again', (tester) async {
    await holds([two]);
  }, skip: !installedAgain);

  testWidgets('no key at first, then the ones kept last', (tester) async {
    expect(await readsKeys(), isA<KeyNone>());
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

  testWidgets('reminders: set in place of the ones before, brought at their moment, and taken away', (tester) async {
    const reminders = RealReminderPhone();
    Reminder after(String id, Duration time) =>
        Reminder(id, DateTime.now().toUtc().add(time), 'Sanguity: a dose is due for Zoë', 1);
    const far = Duration(days: 2);
    Future<void> comesTo(({int waiting, int shown}) counts) async {
      for (var wait = 20; await reminders.counts() != counts && wait > 0; wait--) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      }
      expect(await reminders.counts(), counts);
    }

    // Android 13 and up gives no leave without its question, which nobody would answer here. So none shows there, and all wait
    if (Platform.isIOS) await reminders.ask(quietly: true);
    final shows = Platform.isIOS || await reminders.allowed() == Allowed.yes;
    await reminders.set([after('a', far), after('b', far)]);
    expect(await reminders.counts(), (waiting: 2, shown: 0));
    await reminders.set([after('b', far), after('c', Duration(seconds: Platform.isIOS ? 8 : 0))]);
    final come = shows ? (waiting: 1, shown: 1) : (waiting: 2, shown: 0);
    // An iPhone's has stopped waiting a moment before it's shown
    for (var wait = 60; Platform.isIOS && await reminders.counts() != come && wait > 0; wait--) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    }
    expect(await reminders.counts(), come);
    expect(await reminders.takeTap(), isNull);
    // It stays while the engine says that it stands, or can't tell; until its dose is logged
    await reminders.set([after('b', far)], due: [after('c', Duration.zero)]);
    expect(await reminders.counts(), come);
    await reminders.set([after('b', far)], unsure: {1});
    expect(await reminders.counts(), come);
    await reminders.set([after('b', far)], unsure: {2});
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    expect(await reminders.counts(), (waiting: 1, shown: 0));
    // Due, and never set here: shown once the phone is in another time zone, and not before. The one of the same hour there
    // isn't shown again, though its dose is another moment's
    final hour = DateTime.now().toUtc().subtract(const Duration(hours: 1));
    Reminder said(String id, DateTime at) => Reminder(id, at, 'Sanguity: a dose is due for Zoë', 1);
    await reminders.set([after('b', far)], due: [said('d', hour)], zone: 'Africa/Abidjan');
    expect(await reminders.counts(), (waiting: 1, shown: 0));
    await reminders.set([after('b', far)], due: [said('d', hour)], zone: 'Africa/Lagos');
    final there = shows ? (waiting: 1, shown: 1) : (waiting: 2, shown: 0);
    await comesTo(there);
    final same = said('e', hour.subtract(const Duration(hours: 1)));
    await reminders.set([after('b', far)], due: [same], zone: 'Africa/Johannesburg');
    await comesTo(there);
    // Gone, and due by the same clock at another moment: shown, as a dose may count for another time there. Gone, and due at the
    // moment it came: not again. (Where none may be shown, none ever came)
    await reminders.set([after('b', far)], zone: 'Africa/Johannesburg');
    await comesTo((waiting: 1, shown: 0));
    final third = said('f', hour.subtract(const Duration(hours: 2)));
    await reminders.set([after('b', far)], due: [third], zone: 'Africa/Nairobi');
    await comesTo(there);
    await reminders.set([after('b', far)], zone: 'Africa/Nairobi');
    await comesTo((waiting: 1, shown: 0));
    await reminders.set([after('b', far)], due: [said('g', third.at)], zone: 'Africa/Lagos');
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    expect(await reminders.counts(), (waiting: shows ? 1 : 2, shown: 0));
    await reminders.set(const []);
    await comesTo((waiting: 0, shown: 0));
  }, skip: installedAgain);

  testWidgets(
    'the iPhone reads the words in pictures and draws pages, for Python',
    (tester) async {
      await tester.runAsync(() async {
        const script = '$repository/scripts/reader_check/iphone_check.py';
        final folder = await Directory.systemTemp.createTemp('papers'), said = File('${folder.path}/said');
        final wrong = await SeriousPython.runProgram(
          '${await SeriousPython.prepareApp()}/start',
          script: File(script).readAsStringSync(),
          environmentVariables: {'REPOSITORY': repository, 'SAID': said.path},
        );
        expect(wrong, isNull);
        final waited = Stopwatch()..start();
        while (!said.existsSync() && waited.elapsed.inSeconds < 400) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        final lines = said.existsSync() ? said.readAsLinesSync() : ['it never ended'];
        for (final line in lines) {
          // ignore: avoid_print
          print('papers: $line');
        }
        expect(lines.last, 'all of it');
      });
    },
    skip: repository.isEmpty,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
