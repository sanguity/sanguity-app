/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, without the
/// app or its records. A made-up person's backup is brought back (overview_backup.dart, which
/// scripts/make_overview_answers.py made).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/screens/labs/lab_page.dart';
import 'package:sanguity_app/screens/meds/dose_rows.dart' show todaysDosesSaid;

import 'around.dart';
import 'overview_backup.dart';

/// By what a screen reader calls it.
Finder called(String label) => find.bySemanticsLabel(RegExp('^$label'));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // (Its name goes to a log that mustn't have a lab's or a medication's)
  testWidgets('the Overview: its headline, a lab opened and back, and a dose ticked there is ticked on Medications', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final documents = await getApplicationDocumentsDirectory();
    await documents.create(recursive: true);
    backupFile = openFile;
    final file = File('${documents.path}/$openFile');
    await file.writeAsBytes(base64.decode(overviewBackup));
    await startApp(tester, SaysYes());
    await tester.shown(find.text('Welcome to Sanguity'), seconds: 90);
    await tester.tapOn('I have a backup');
    await tester.shownHome('Ben');
    await file.delete();
    await tester.shown(find.textContaining('outside their reference range'));

    await tester.tapOn('Hemoglobin');
    await tester.shown(find.byType(LabPage));
    await tester.shown(find.text('Slide along the line to go back in time'));
    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.shown(find.text('Hemoglobin').hitTestable());

    const what = 'Metformin 500 mg, 1 tablet at 8:00';
    await tester.ticks(called('Mark taken: $what'), done: called('Undo: $what'));
    await tester.to('Medicines');
    await tester.shown(find.text('Taking now'));
    await tester.tapOn(todaysDosesSaid);
    await tester.shown(called('Undo: $what'));
    expect(called('Mark taken: $what'), findsNothing);
    semantics.dispose();
  });
}
