/// On a simulated iPhone, with the real engine and key storage: a profile, and two backups of it, without a password and with
/// one. scripts/test_iphone.sh takes them out of the app's Documents folder, for backup_restore_test.dart.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/backup.dart';
import 'package:sanguity_app/lock/lock.dart';

import 'around.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a profile is made, and a backup saved, then one with a password', (tester) async {
    final documents = await startApp(tester, PhoneAsker()); // the phone's own: without a key it isn't asked
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.enterText(find.byType(TextField), 'Zoë 🌻');
    await tester.tapOn('Start');
    await tester.shownHome('Zoë 🌻');
    expect(find.text('Backup: none yet'), findsOneWidget);

    /// One tap, as the sheet is a copy here. Home [says] first who can open it: where it doesn't know, a tap only makes it
    /// say so.
    Future<void> makes(String file, {required String says}) async {
      backupFile = file;
      await tester.shown(find.text(says));
      await tester.tapOn('Make a backup');
      await tester.shown(find.textContaining(RegExp('^Saved on ')));
      expect(find.textContaining('Backup: saved on '), findsOneWidget);
      expect(File('$documents/$file').lengthSync(), greaterThan(0));
    }

    await makes(openFile, says: anyoneSaid);

    await tester.tapOn('Add a password');
    await tester.shown(find.text('The same again'));
    for (final label in ['Password', 'The same again']) {
      await tester.enterText(find.widgetWithText(TextField, label), password);
    }
    await tester.tapOn('Save');
    await makes(lockedFile, says: onlyWithSaid);
  });
}
