/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, twice.
///   - on a phone without the app, a made-up MyChart export (files_to_add.dart) is picked, read and added by itself, and
///     what was left out of it is said. It's taken out again from its page, and picked once more. Then a spreadsheet whose
///     columns have to be picked, that's read again with them; one that nothing is said of, which is checked all the same
///     before it's added; a file that can't be read; a photo of a letter, which is kept as a document; and a backup, which
///     leads to the page about that and replaces nothing
///   - the app is stopped, and with --dart-define=OPENED_AGAIN=true the records have to be there; both files and the
///     letter are undone, and they have to be gone
/// Only the picker is a stand-in, as nothing can tap the phone's own on an iPhone.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/adding/asks.dart';

import 'around.dart';
import 'files_to_add.dart';
import 'labs_backup.dart';
import 'letter.dart';

const openedAgain = bool.fromEnvironment('OPENED_AGAIN');

/// The scripts look for the first and a word of the second in the phone's log, where neither may be.
const file = 'Quorvelin chart.zip', record = 'Bone marrow biopsy';

const name = 'Zoë';

/// The engine's own made-up one with columns it can't tell.
const sheetFile = 'Quorvelin sheet.csv';
const sheet = 'When,What,How much,Of\n2025-04-01,Ferritin,41,ng/mL\n2025-05-02,Ferritin,43,ng/mL\n';

/// One with nothing to pick, and nothing to say of it.
const plainFile = 'Quorvelin plain.csv';
const plain = 'Date,Test,Value,Unit\n2025-06-03,Ferritin,47,ng/mL\n';

/// Not what its name says.
const photoFile = 'Quorvelin photo.heic';

const letterFile = 'Quorvelin letter.jpg', letterTitle = 'Quorvelin letter';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> gone(WidgetTester tester, Finder what) async {
    final waited = Stopwatch()..start();
    while (what.evaluate().isNotEmpty) {
      if (waited.elapsed.inSeconds >= 60) fail('Still there: ${what.describeMatch(Plurality.one)}');
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('files are picked, read and added, and checked first unless they are an export', (tester) async {
    await startApp(tester, SaysYes());
    await tester.startsAs(name);
    await tester.shownHome(name);

    Future<void> takeOut() async {
      await tester.tapOn('Undo');
      await tester.shown(find.text('Taken out again'));
      await tester.picture('adding-taken-out');
      await tester.tapOn('Done');
      await gone(tester, find.text('Taken out again'));
    }

    Future<void> addsExport() async {
      CopyingPhone.toAdd = (file, base64.decode(myChart));
      await tester.adds('A file');
      await tester.shown(find.text('18 records added'), seconds: 180);
    }

    await addsExport();
    await takeOut();
    await addsExport();
    expect(find.text("3 things can't be added. See below."), findsOneWidget);
    expect(find.textContaining('“Undated order” has no date'), findsOneWidget);
    await tester.picture('adding-added');
    await tester.tapOn('Done');
    await tester.toToday();
    await tester.shown(find.text('Make a backup')); // asked for once there are records
    await tester.toTimeline();
    await tester.shown(find.text(record));
    await tester.picture('adding-timeline');

    CopyingPhone.toAdd = (sheetFile, utf8.encode(sheet));
    await tester.adds('A file');
    await tester.shown(find.text('4 questions first'), seconds: 180);
    await tester.picture('adding-questions');
    for (final (asks, said) in [
      ('Which column has the day of each result?', '“When” (2025-04-01, 2025-05-02)'),
      ('Which column has the name of each test?', '“What” (Ferritin, Ferritin)'),
      ('Which column has the result itself?', '“How much” (41, 43)'),
      ('Which column has the unit?', '“Of” (ng/mL, ng/mL)'),
    ]) {
      final card = find.ancestor(of: find.text(asks), matching: find.byType(AskCard));
      await tester.tapOnIt(find.descendant(of: card, matching: find.text(said)));
    }
    final on = find.byWidgetPredicate((it) => it is FilledButton && it.onPressed != null);
    await tester.shown(on);
    await tester.tapOn('Read the spreadsheet');
    await tester.shown(find.text('2 new records'), seconds: 180);
    expect(find.text('43 ng/mL'), findsOneWidget);
    await tester.picture('adding-answered');
    await tester.shown(on);
    await tester.tapOn('Add 2 records');
    await tester.shown(find.text('2 records added'));
    await tester.tapOn('Done');
    await gone(tester, find.text('2 records added'));

    CopyingPhone.toAdd = (plainFile, utf8.encode(plain));
    await tester.adds('A file');
    await tester.shown(find.text('Check before adding'), seconds: 180);
    expect(find.text('1 new record'), findsOneWidget);
    await tester.picture('adding-review');
    await tester.shown(on);
    await tester.tapOn('Add 1 record');
    await tester.shown(find.text('1 record added'));
    await takeOut();

    // A TIFF that's only named as a photo of Apple's: an iPhone hands it over as it came, and it's said that it can't be read
    CopyingPhone.toAdd = (photoFile, [0x49, 0x49, 0x2A, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    await tester.adds('A file');
    await tester.shown(find.textContaining("Sanguity couldn't tell what"), seconds: 180);
    await tester.tapOn('Close');
    await gone(tester, find.text('Close'));

    CopyingPhone.toAdd = (letterFile, base64.decode(letter));
    await tester.adds('A file');
    await tester.shown(find.text('Keep it in Papers?'), seconds: 180);
    expect(find.text("Sanguity can't read results out of this file. You can keep it as a document."), findsOneWidget);
    expect(find.widgetWithText(TextField, letterTitle), findsOneWidget);
    await tester.picture('adding-keep');
    await tester.pump(const Duration(seconds: 1)); // it takes no tap at once
    await tester.tapOn('Save');
    await tester.tapOn("I don't know"); // what date is on it
    await tester.shown(find.text('See it'), seconds: 180);
    await tester.tapOn('Done');
    await gone(tester, find.text('See it'));

    CopyingPhone.toAdd = ('Quorvelin.sanguity', base64.decode(labsBackup));
    await tester.adds('A file');
    await tester.shown(
      find.text('This is a Sanguity backup. Bringing it back replaces everything on this phone.'),
      seconds: 180,
    );
    await tester.tapOn('Bring back a backup');
    await tester.shown(find.text("Replace what's on this phone"));
    await tester.picture('adding-backup');
    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.shown(find.text(record)); // nothing was replaced
  }, skip: openedAgain);

  testWidgets('opened again after it was stopped, the records are there, and gone once undone', (tester) async {
    await startApp(tester, SaysYes());
    await tester.shownHome(name);
    expect(find.textContaining('Sanguity stopped while'), findsNothing); // it wasn't reading
    await tester.toTimeline();
    await tester.shown(find.text(record));

    await tester.behindInitial('What you added');
    await tester.tapOnIt(find.textContaining(letterTitle));
    await tester.tapOn('Undo');
    await tester.shown(find.textContaining("Sanguity's copy goes. You can add the file again if you still have it."));
    await tester.tapOnIt(find.descendant(of: find.byType(AlertDialog), matching: find.text('Undo')));
    await tester.shown(find.text('Undone. What it brought is gone.'));
    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.toTimeline();

    Future<void> undo(String name, String added) async {
      await tester.behindInitial('What you added');
      await tester.tapOn(name);
      await tester.shown(find.text(added));
      await tester.picture('adding-undo');
      await tester.tapOn('Undo');
      await tester.tapOnIt(find.descendant(of: find.byType(AlertDialog), matching: find.text('Undo')));
      await tester.shown(find.text('Undone. What it brought is gone.'));
      await tester.tapOnIt(find.byTooltip('Back'));
      await tester.toRecords();
    }

    await undo(file, '18 records added');
    await tester.tapOn('See all');
    await gone(tester, find.text(record));
    expect(find.text('No records yet'), findsNothing);
    await undo(sheetFile, '2 records added');
    await tester.shown(find.text('No records yet'));
  }, skip: !openedAgain);
}
