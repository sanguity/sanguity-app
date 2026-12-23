/// On a simulated iPhone, with the real engine and key storage: a profile, and a backup of it. scripts/test_iphone.sh takes
/// the file and its ten words out of the app's Documents folder, for backup_restore_test.dart.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/lock/lock.dart';

import 'around.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a profile is made, and a backup saved', (tester) async {
    final documents = await startApp(tester, PhoneAsker()); // the phone's own: without a key it isn't asked
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.enterText(find.byType(TextField), 'Zoë 🌻');
    await tester.tapOn('Start');
    await tester.shownHome('Zoë 🌻');
    expect(find.text('Backup: none yet'), findsOneWidget);

    await tester.tapOn('Make a backup');
    final words = await tester.tenWords();
    expect(words.length, 10);
    await tester.tapOn("I've written them down");
    await tester.shown(find.textContaining('Type words '));
    for (final field in find.byType(TextField).evaluate().toList()) {
      final label = (field.widget as TextField).decoration!.labelText!; // "Word 3"
      await tester.enterText(find.widgetWithText(TextField, label), words[int.parse(label.split(' ').last) - 1]);
    }
    await tester.tapOn('Check');
    await tester.shown(find.textContaining('Backup: saved on '));
    expect(find.textContaining(RegExp('^Saved on ')), findsOneWidget);

    expect(File('$documents/$backupFile').lengthSync(), greaterThan(0));
    File('$documents/$wordsFile').writeAsStringSync(words.join(' '), flush: true);
  });
}
