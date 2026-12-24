/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, without the
/// app or its records. A made-up person's backup is brought back (labs_backup.dart, which scripts/make_lab_answers.py made).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/screens/whole.dart';

import 'around.dart';
import 'labs_backup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // (Its name goes to a log that mustn't have a lab's)
  testWidgets('labs are listed, one is opened and its chart touched; what was new is not once they were left', (
    tester,
  ) async {
    final documents = await getApplicationDocumentsDirectory();
    await documents.create(recursive: true);
    backupFile = openFile;
    final file = File('${documents.path}/$openFile');
    await file.writeAsBytes(base64.decode(labsBackup));
    await startApp(tester, SaysYes());
    await tester.shown(find.text('Welcome to Sanguity'), seconds: 90);
    await tester.tapOn('I have a backup');
    await tester.shownHome('Ben');
    await file.delete();

    await tester.tapOn('Labs');
    await tester.shown(find.text('Hemoglobin'));
    await tester.shown(find.text(whole('11.4 g/dL'), findRichText: true));
    expect(find.text('New'), findsWidgets);

    await tester.tapOn('Hemoglobin');
    const hint = 'Touch the chart to see a result.';
    await tester.shown(find.text(hint));
    await tester.tapOnIt(find.byKey(const ValueKey('chart')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(hint), findsNothing);
    await tester.tapOnIt(find.byTooltip('Back'));

    // Back from a lab's page they weren't left yet
    await tester.shown(find.text('Hemoglobin').hitTestable());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('New'), findsWidgets);
    await tester.tapOn('Overview');
    await tester.shownHome('Ben');
    await tester.tapOn('Labs');
    await tester.shown(find.text('Hemoglobin'));
    final waited = Stopwatch()..start(); // what was there is shown until the new answer comes
    while (find.text('New').evaluate().isNotEmpty && waited.elapsed.inSeconds < 30) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('New'), findsNothing);
    expect(find.text('Hemoglobin'), findsOneWidget);
  });
}
