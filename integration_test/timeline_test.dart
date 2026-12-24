/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, twice.
///   - on a phone without the app, a made-up person's backup is brought back (timeline_backup.dart, which
///     scripts/make_timeline_answers.py made). A record is searched for, opened, renamed, given its own name back, and
///     renamed again
///   - the app is stopped, and with --dart-define=OPENED_AGAIN=true the record has to have the name it was left with
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'around.dart';
import 'timeline_backup.dart';

const openedAgain = bool.fromEnvironment('OPENED_AGAIN');

/// The scripts look for these in the phone's log, where no such word may be.
const searched = 'avery', first = 'Quorvane one', second = 'Quorvane two';

const record = 'Office visit';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> rename(WidgetTester tester, String to) async {
    await tester.tapOnIt(find.byTooltip('Correct this record'));
    await tester.tapOn('Rename');
    await tester.shown(find.text('Save'));
    await tester.enterText(find.byType(TextField), to);
    await tester.tapOn('Save');
    await tester.shown(find.text('Renamed “$record” to “$to”'));
    await tester.pump(const Duration(seconds: 2)); // until then a tap is taken for the first one's second
  }

  testWidgets('a record is searched for, renamed, given its name back, and renamed again', (tester) async {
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

    await tester.tapOn('Timeline');
    await tester.shown(find.text('Chest X-ray'));
    await tester.tapOnIt(find.byTooltip('Search'));
    await tester.enterText(find.byType(TextField), searched);
    await tester.shown(find.text(record));
    expect(find.text('Chest X-ray'), findsNothing);
    await tester.tapOn(record);

    await rename(tester, first);
    await tester.tapOn('Undo');
    await tester.shown(find.text(record));
    expect(find.text(first), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await rename(tester, second);

    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.tapOnIt(find.byTooltip('Close search'));
    await tester.shown(find.text('Chest X-ray'));
    await tester.shown(find.text(second));
    expect(find.text(record), findsNothing);
  }, skip: openedAgain);

  testWidgets('opened again after it was stopped, the record has the name it was left with', (tester) async {
    await startApp(tester, SaysYes());
    await tester.shownHome('Ben');
    await tester.tapOn('Timeline');
    await tester.shown(find.text(second));
    expect(find.text(record), findsNothing);
    await tester.tapOn(second);
    await tester.shown(find.text('Renamed “$record” to “$second”'));
    expect(find.text('Undo'), findsOneWidget);
  }, skip: !openedAgain);
}
