/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, twice. One
/// person's records with all three ways in:
///   - on a phone without the app, results are typed in, a page is scanned (PAGE, scan_test.dart's letter) and its words are
///     read, and a whole export is added: the ten years that scripts/samples.py made (SAMPLES)
///   - the app is stopped, and with --dart-define=OPENED_AGAIN=true a search finds something of each, and Labs has the typed
///     result beside the export's. The export is undone: nothing of it is found any more, and the other two are
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/labs.dart' show Show;
import 'package:sanguity_app/screens/labs/chart.dart';
import 'package:sanguity_app/screens/page.dart' show Group;
import 'package:sanguity_app/screens/whole.dart';

import 'adds.dart' show samples;
import 'around.dart';

const openedAgain = bool.fromEnvironment('OPENED_AGAIN');

/// The scripts look for a word of each in the phone's log, where none may be.
const name = 'Zoë', lab = 'Quorvelin antibody', letter = 'Quorvelin letter', export = 'Quorvelin phone.zip';

/// A lab the export has too.
const shared = 'Hemoglobin';

/// What's searched for, and the record it finds: the typed results by the lab only they have, the scan by a word on its page
/// that no title has, and a procedure, a document and a scan of the export's.
const typed = ('quorvelin antibody', '2 lab results'), scanned = ('colleague', letter);
const exported = [
  ('biopsy', 'Lymph node biopsy, core needle'),
  ('requisition', 'Lab requisition, scanned (PDF)'),
  ('abdomen', 'CT chest abdomen pelvis with contrast'),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // (Their names go to a log that mustn't have a record's)
  testWidgets(
    'results are typed in, a page is scanned, and a whole export is added',
    (tester) async {
      await startApp(tester, SaysYes());
      await tester.shown(find.text('Who are these records for?'), seconds: 90);
      await tester.typeIn(find.byType(TextField), name);
      await tester.tapOn('Start');
      await tester.shownHome(name);

      await tester.tapOnIt(find.byTooltip('Add records'));
      await tester.tapOn('Type it in');
      await tester.tapOn('Lab results');
      await tester.tapOn('Day');
      await tester.tapOn('OK'); // today
      await tester.fillsIn(0, {
        'Test': shared,
        'Result': '11.4',
        'Unit': 'g/dL',
        'Low end': '11.7',
        'High end': '15.5',
      });
      await tester.tapOn('Add another result');
      await tester.fillsIn(1, {'Test': lab, 'Result': '3.2', 'Unit': 'mg/L', 'Low end': '1', 'High end': '3'});
      await tester.tapOnIt(find.widgetWithText(FilledButton, 'Save 2 results'));
      await tester.shown(find.text('Saved'));
      await tester.tapOn('Done');

      CopyingPhone.toScan = [await File(const String.fromEnvironment('PAGE')).readAsBytes()];
      await tester.tapOnIt(find.byTooltip('Add records'));
      await tester.tapOn('Scan a page');
      await tester.savesAs(letter);
      await tester.tapOn('Timeline');
      await tester.tapOnIt(find.byTooltip('Search'));
      final waited = Stopwatch()..start(); // the engine reads its words by itself
      while (!await tester.finds(scanned)) {
        if (waited.elapsed.inMinutes >= 5) fail("The page's words weren't read in 5 minutes, or they aren't right");
      }
      await tester.tapOnIt(find.byTooltip('Close search'));

      CopyingPhone.toAdd = (export, await File('$samples/Ten years.zip').readAsBytes());
      await tester.tapOnIt(find.byTooltip('Add records'));
      await tester.tapOn('A file');
      await tester.shown(find.text('Check before adding'), seconds: 600);
      await tester.picture('together-review');
      await tester.tapOnIt(find.textContaining(RegExp(r'^Add [\d,]+ records$')));
      await tester.shown(find.textContaining(RegExp(r'^[\d,]+ records added$')), seconds: 600);
      await tester.tapOn('Done');
    },
    skip: openedAgain,
    timeout: const Timeout(Duration(minutes: 20)),
  );

  testWidgets(
    'opened again after it was stopped, all three are found; the export is undone, and only the other two are',
    (tester) async {
      await startApp(tester, SaysYes());
      await tester.shownHome(name);

      // Labs before the Timeline, which has a "Labs" of its own
      final inChart = await tester.opensShared();
      expect(inChart, greaterThan(1), reason: "the export's results aren't in the typed one's chart");
      await tester.picture('together-lab');
      await tester.tapOnIt(find.byTooltip('Back'));

      await tester.tapOn('Timeline');
      await tester.tapOnIt(find.byTooltip('Search'));
      for (final (index, one) in [typed, scanned, ...exported].indexed) {
        expect(await tester.finds(one), isTrue, reason: 'number ${index + 1} is not found');
      }
      await tester.picture('together-found');
      await tester.tapOnIt(find.byTooltip('Close search'));

      await tester.tapOn('More');
      await tester.tapOn('What you added');
      await tester.tapOn(export);
      await tester.tapOn('Undo');
      await tester.tapOnIt(find.descendant(of: find.byType(AlertDialog), matching: find.text('Undo')));
      await tester.shown(find.text('Undone. What it brought is gone.'), seconds: 300);
      await tester.picture('together-undone');
      await tester.tapOnIt(find.byTooltip('Back'));

      await tester.tapOn('Labs');
      await tester.shown(find.text('${Show.all.said} 2')); // only the typed ones
      expect(await tester.opensShared(), 1, reason: 'the chart has more than the typed result');
      await tester.tapOnIt(find.byTooltip('Back'));

      await tester.tapOn('Timeline');
      await tester.tapOnIt(find.byTooltip('Search'));
      for (final (index, one) in exported.indexed) {
        expect(await tester.finds(one), isFalse, reason: "number ${index + 1} of the export's is still found");
      }
      expect(await tester.finds(typed), isTrue, reason: 'the typed results went with the export');
      expect(await tester.finds(scanned), isTrue, reason: 'the scan went with the export');
    },
    skip: !openedAgain,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}

extension on WidgetTester {
  /// The fields of the result at [index] on the form, by their labels.
  Future<void> fillsIn(int index, Map<String, String> result) async {
    final card = find.ancestor(of: find.text('Result ${index + 1}'), matching: find.byType(Group));
    await shown(card);
    for (final MapEntry(key: label, value: text) in result.entries) {
      final named = find.descendant(of: card, matching: find.text(label));
      await typeIn(find.ancestor(of: named, matching: find.byType(TextField)), text);
    }
  }

  /// Whether the Timeline's search for these words finds the record, once it has its answer. The field is there already.
  Future<bool> finds((String, String) one) async {
    final (words, record) = one;
    final nothing = find.text('Nothing found'), found = find.text(record);
    await typeIn(find.byType(TextField), '');
    await shown(find.textContaining('Search titles, people'));
    await typeIn(find.byType(TextField), words);
    final waited = Stopwatch()..start();
    while (nothing.evaluate().isEmpty && found.evaluate().isEmpty) {
      if (waited.elapsed.inSeconds >= 60) fail('The search has no answer after 60 s, or found something else');
      await pump(const Duration(milliseconds: 100));
    }
    return found.evaluate().isNotEmpty;
  }

  /// Opens the lab both have, under Labs, where the typed result is the latest; how many results its chart has.
  Future<int> opensShared() async {
    await tapOn('Labs');
    await tapOn(shared);
    await shown(find.byType(LabChart));
    await shown(find.textContaining('Typed in'));
    await shown(find.text(whole('11.4 g/dL'), findRichText: true));
    return widget<LabChart>(find.byType(LabChart)).chart.points.length;
  }
}
