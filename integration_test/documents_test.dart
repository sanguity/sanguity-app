/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, without the
/// app or its records. A made-up person's backup is brought back (documents_backup.dart, which
/// scripts/make_document_answers.py made). A text is found by a word, opened, and a copy of it saved, of which the app keeps
/// none. Then a note that came as html is opened, which the app itself reads from such a copy: of that none is left either.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/document_copy.dart';
import 'package:sanguity_app/plain_note.dart';

import 'around.dart';
import 'documents_backup.dart';

/// The scripts look for this in the phone's log, where no such word may be.
const searched = 'quorvane';

const notes = 'Quorvane visit notes', letter = 'After-visit letter', html = "Clinic's web page";

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // (Its name goes to a log that mustn't have a document's)
  testWidgets('a text is found by a word and opened; a copy of it is saved, and the app keeps none', (tester) async {
    final documents = await getApplicationDocumentsDirectory();
    await documents.create(recursive: true);
    backupFile = openFile;
    final file = File('${documents.path}/$openFile');
    await file.writeAsBytes(base64.decode(documentsBackup));
    await startApp(tester, SaysYes());
    await tester.bringsBack();
    await tester.shownHome('Ben');
    await file.delete();

    await tester.to('Papers');
    await tester.shown(find.text(letter));
    await tester.typeIn(find.byType(TextField), searched);
    final waited = Stopwatch()..start(); // until it's typed the list is still there
    while (find.text(letter).evaluate().isNotEmpty && waited.elapsed.inSeconds < 30) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.shown(find.text(notes));
    expect(find.text(letter), findsNothing);
    await tester.tapOn(notes);

    final save = find.textContaining('Save a copy (');
    await tester.shown(save);
    await tester.scrollUntilVisible(find.textContaining('Iron tablets'), 100, scrollable: find.byType(Scrollable).last);

    backupFile = 'copy.txt'; // where the test's phone puts what's saved next
    final copy = File('${documents.path}/$backupFile');
    await tester.tapOnIt(save);
    await tester.shown(find.text(copySavedSaid));
    expect(CopyingPhone.savedAs, endsWith('.txt'));
    expect(await copy.readAsString(), contains('Iron tablets'));
    await copy.delete();

    final own = Directory('${(await getApplicationSupportDirectory()).path}/sanguity/tmp/document');
    expect(own.existsSync() ? own.listSync() : const <Object>[], isEmpty);

    await tester.tapOnIt(find.byTooltip('Back'));
    await tester.typeIn(find.byType(TextField), 'web page');
    await tester.tapOn(html);
    await tester.shown(save);
    final words = find.textContaining('≥ ≤ μ →');
    await tester.scrollUntilVisible(words, 100, scrollable: find.byType(Scrollable).last, maxScrolls: 600);
    expect(find.text(plainSaid), findsOneWidget);
    await tester.picture('note-signs'); // the app's own letters have none of these: the phone's do
    expect(own.existsSync() ? own.listSync() : const <Object>[], isEmpty);
  });
}
