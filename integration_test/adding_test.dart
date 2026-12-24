/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, twice.
///   - on a phone without the app, a made-up MyChart export (files_to_add.dart) is picked, read, checked and added
///   - the app is stopped, and with --dart-define=OPENED_AGAIN=true the records have to be there; the export is undone, and
///     they have to be gone
/// Only the picker is a stand-in, as nothing can tap the phone's own on an iPhone.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'around.dart';
import 'files_to_add.dart';

const openedAgain = bool.fromEnvironment('OPENED_AGAIN');

/// The scripts look for the first and a word of the second in the phone's log, where neither may be.
const file = 'Quorvelin chart.zip', record = 'Bone marrow biopsy';

const name = 'Zoë';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> gone(WidgetTester tester, Finder what) async {
    final waited = Stopwatch()..start();
    while (what.evaluate().isNotEmpty) {
      if (waited.elapsed.inSeconds >= 60) fail('Still there: ${what.describeMatch(Plurality.one)}');
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a file is picked, read, checked and added', (tester) async {
    await startApp(tester, SaysYes());
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.typeIn(find.byType(TextField), name);
    await tester.tapOn('Start');
    await tester.shownHome(name);

    CopyingPhone.toAdd = (file, base64.decode(myChart));
    await tester.tapOnIt(find.byTooltip('Add records'));
    await tester.tapOn('A file');
    await tester.shown(find.text('Check before adding'), seconds: 180);
    expect(find.text('20 new records'), findsOneWidget);
    await tester.picture('adding-review');
    await tester.tapOn('Add 20 records');
    await tester.shown(find.text('20 records added'));
    expect(find.text('Make a backup now?'), findsOneWidget);
    await tester.picture('adding-added');
    await tester.tapOn('Done');
    await tester.tapOn('Timeline');
    await tester.shown(find.text(record));
    await tester.picture('adding-timeline');
  }, skip: openedAgain);

  testWidgets('opened again after it was stopped, the records are there, and gone once undone', (tester) async {
    await startApp(tester, SaysYes());
    await tester.shownHome(name);
    expect(find.textContaining('Sanguity stopped while'), findsNothing); // it wasn't reading
    await tester.tapOn('Timeline');
    await tester.shown(find.text(record));

    await tester.tapOn('More');
    await tester.tapOn('Added files');
    await tester.tapOn('Epic MyChart export');
    await tester.shown(find.text('20 records added'));
    await tester.picture('adding-undo');
    await tester.tapOn('Undo');
    await tester.tapOnIt(find.descendant(of: find.byType(AlertDialog), matching: find.text('Undo')));
    await tester.shown(find.text('Undone. What it brought is gone.'));
    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.tapOn('Timeline');
    await gone(tester, find.text(record));
    await tester.shown(find.text('No records yet'));
  }, skip: !openedAgain);
}
