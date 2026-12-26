/// On a simulated iPhone, with the real engine and key storage: a profile, and two backups of it, without a password and with
/// one. scripts/test_iphone.sh takes them out of the app's Documents folder, for backup_restore_test.dart.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/backup.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'around.dart';

/// Minutes the phone's time zone is ahead of UTC, and, where scripts/test_iphone.sh changes it once it reads [askForAnother],
/// the next one's.
const ahead = int.fromEnvironment('AHEAD'), aheadThen = int.fromEnvironment('AHEAD_THEN');
const changes = bool.hasEnvironment('AHEAD_THEN');
const askForAnother = 'Now another time zone';

/// Backups are named after the engine's day, so that has to be the phone's.
void expectDay(int ahead) {
  final day = DateTime.now().toUtc().add(Duration(minutes: ahead)).toIso8601String().substring(0, 10);
  expect(CopyingPhone.savedAs, 'Sanguity-backup-$day.sanguity');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a profile is made, and a backup saved, then one with a password', (tester) async {
    final asker = SaysYes();
    final documents = await startApp(tester, asker);
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.typeIn(find.byType(TextField), 'Zoë 🌻');
    await tester.tapOn('Start');
    await tester.shownHome('Zoë 🌻');
    expect(find.text('Backup: none yet'), findsOneWidget);
    expect(asker.asked, 0); // there was no key
    await tester.toBackups();

    /// One tap, as the sheet is a copy here. The page [says] first who can open it: where it doesn't know, a tap only makes it
    /// say so.
    Future<void> makes(String file, {required String says}) async {
      backupFile = file;
      await tester.shown(find.text(says));
      CopyingPhone.savedAs = null;
      await tester.tapOn('Make a backup');
      for (var n = 0; CopyingPhone.savedAs == null && n < 600; n++) {
        await tester.pump(const Duration(milliseconds: 100)); // "Saved on" may be the last one's
      }
      await tester.shown(find.textContaining(RegExp('^Saved on ')));
      expect(find.textContaining('Backup: saved on '), findsOneWidget);
      expect(File('$documents/$file').lengthSync(), greaterThan(0));
    }

    await makes(openFile, says: anyoneSaid);
    expectDay(ahead);

    if (changes) {
      const phone = RealPhone();
      final before = await phone.timeZone(), waited = Stopwatch()..start();
      debugPrint(askForAnother);
      while (await phone.timeZone() == before) {
        if (waited.elapsed.inSeconds > 60) fail("the phone's time zone is still the same");
        await tester.pump(const Duration(milliseconds: 500));
      }
      for (final state in ['inactive', 'hidden', 'paused', 'hidden', 'inactive', 'resumed']) {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.values.byName(state));
      }
      await tester.pump(const Duration(seconds: 1));
      await makes(openFile, says: anyoneSaid);
      expectDay(aheadThen);
    }

    /// What was tapped asked the phone, which said no: once it's all over, the page is as it was.
    Future<void> refused(int asked, {required bool password}) async {
      await tester.shown(find.text('Make a backup'));
      final waited = Stopwatch()..start();
      while (asker.asked < asked) {
        if (waited.elapsed.inSeconds >= 60) fail("the phone's lock wasn't asked");
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TextField), findsNothing);
      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, password);
      expect(find.text(password ? onlyWithSaid : anyoneSaid), findsOneWidget);
    }

    asker.refusesOnce = true;
    await tester.tapOn('Add a password');
    await refused(1, password: false);
    await tester.tapOn('Add a password');
    await tester.shown(find.text('The same again'));
    for (final label in ['Password', 'The same again']) {
      await tester.typeIn(find.widgetWithText(TextField, label), password);
    }
    // Both still: the second one's typing may have reached the first
    for (final label in ['Password', 'The same again']) {
      final typed = tester.widget<TextField>(find.widgetWithText(TextField, label)).controller!.text;
      expect(typed == password, isTrue, reason: 'what was typed is in the field still'); // never said here
    }
    await tester.tapOn('Save');
    await makes(lockedFile, says: onlyWithSaid);
    await tester.tapOn('Show my password');
    await tester.shown(find.text(password));
    expect(asker.asked, 3); // to add one, twice, and to show it
    await tester.tapOnIt(find.byTooltip('Back'));
    asker.refusesOnce = true;
    await tester.tapOn('Add a password');
    await tester.shown(find.text('Turn off the password?'));
    await tester.pump(const Duration(seconds: 2)); // until then a tap could be the switch's, once more
    await tester.tapOn('Turn it off');
    await refused(4, password: true);
  });
}
