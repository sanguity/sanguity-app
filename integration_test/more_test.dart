/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, without the
/// app or its records. A made-up person's backup is brought back (timeline_backup.dart, which
/// scripts/make_timeline_answers.py made), and then what More has is used.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/export.dart';
import 'package:sanguity_app/opening.dart' show removedSaid;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/whole.dart';

import 'around.dart';
import 'timeline_backup.dart';

/// The scripts look for these in the phone's log, where no such word may be.
const added = 'Quorvane Ada', record = 'Chest X-ray';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// From the tab [from] to the page of this row of More's.
  Future<void> toMore(WidgetTester tester, Finder row) async {
    await tester.tapOn('More');
    await tester.tapOnIt(row);
  }

  Finder row(String said) => find.widgetWithText(ListTile, said);

  Future<void> back(WidgetTester tester) async {
    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.shown(find.text(MoreRow.changes).hitTestable());
  }

  /// Longer than a tap is taken for the one before it.
  Future<void> waits(WidgetTester tester) => tester.pump(const Duration(seconds: 2));

  // (Its name goes to a log that mustn't have a record's)
  testWidgets(
    'another unit is seen in Labs, what was hidden comes back, all is exported, and somebody comes and goes',
    (tester) async {
      final documents = await getApplicationDocumentsDirectory();
      await documents.create(recursive: true);
      backupFile = openFile;
      final file = File('${documents.path}/$openFile');
      await file.writeAsBytes(base64.decode(timelineBackup));
      await startApp(tester, SaysYes());
      await tester.shown(find.text('Welcome to Sanguity'), seconds: 90);
      await tester.tapOn('I have a backup');
      await tester.shownHome('Ben');
      await file.delete();

      // Labs is there already, and shows the other unit all the same
      await tester.tapOn('Labs');
      await tester.shown(find.text(whole('11.4 g/dL'), findRichText: true));
      await toMore(tester, row("Ben's profile"));
      await tester.tapOn('Lab tests');
      await tester.tapOn('mmol/L, g/L (SI)');
      await waits(tester); // the list of them has gone
      await tester.shown(row('mmol/L, g/L (SI)').hitTestable());
      await tester.picture('profile');
      await back(tester);
      await tester.tapOn('Labs');
      await tester.shown(find.text(whole('114 g/L'), findRichText: true));

      await tester.tapOn('Timeline');
      await tester.tapOn(record);
      await tester.tapOnIt(find.byTooltip('Correct this record'));
      await tester.tapOn('Hide');
      await tester.shown(find.text('Hidden')); // the Timeline's note
      await waits(tester); // the record's own page, which has its name too, has gone
      expect(find.text(record), findsNothing);
      await toMore(tester, find.text(MoreRow.changes));
      await tester.shown(find.textContaining('Hid “$record”'));
      await tester.tapOn('Undo');
      await tester.shown(find.text('Undo this?'));
      await waits(tester);
      await tester.tapOnIt(find.descendant(of: find.byType(AlertDialog), matching: find.text('Undo')));
      await tester.shown(find.text("You haven't changed anything here."));
      await back(tester);
      await tester.tapOn('Timeline');
      await tester.shown(find.text(record));

      // (the phone's sheet is a copy to the app's Documents folder here)
      backupFile = 'export.zip';
      CopyingPhone.savedAs = null;
      final saved = File('${documents.path}/$backupFile');
      await toMore(tester, find.text(MoreRow.export));
      await tester.tapOn("Export Ben's records");
      await tester.shown(find.text(exportSavedSaid), seconds: 120);
      expect(CopyingPhone.savedAs?.endsWith('.zip'), isTrue);
      expect((await saved.readAsBytes()).take(2), utf8.encode('PK'));
      await saved.delete();
      final own = Directory('${(await getApplicationSupportDirectory()).path}/sanguity/tmp/export');
      expect(own.existsSync() && own.listSync().isNotEmpty, isFalse, reason: "the engine's own file is there still");
      await back(tester);

      await tester.tapOn('Overview');
      await tester.shownHome('Ben');
      await tester.tapOnIt(find.text('Ben').first); // in the bar
      await tester.tapOn(addPersonSaid);
      await tester.typeIn(find.byType(TextField), added);
      await tester.tapOn('Add');
      await tester.shownHome(added);
      expect(find.text('Add records'), findsOneWidget);

      await toMore(tester, row("$added's profile"));
      await tester.tapOn('Remove $added');
      await tester.shown(find.text('To Backups'));
      await tester.typeIn(find.byType(TextField), added);
      await tester.tapOn('Remove');
      await tester.shown(find.text(removedSaid(added)));
      await tester.tapOn('OK');
      await tester.shownHome('Ben');
      final me = await engine.get('/api/me') as Map;
      expect((me['profiles'] as List).length, 1);
      await tester.tapOnIt(find.text('Ben').first);
      await tester.shown(find.text(addPersonSaid));
      expect(find.text(added).evaluate().isEmpty, isTrue, reason: 'the one that was removed is listed');
    },
  );
}
