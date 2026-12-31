/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, twice.
///   - on a phone without the app, a lab result is typed in, read back, saved, undone and saved again; then a medication,
///     which ends on its page. Another result is begun and not saved
///   - the app is stopped, and with --dart-define=OPENED_AGAIN=true it says that this one is gone, and has the others
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/meds/med_page.dart' show aboutSaid;

import 'around.dart';

const openedAgain = bool.fromEnvironment('OPENED_AGAIN');

/// The scripts look for a word of each in the phone's log, where none may be.
const name = 'Zoë', lab = 'Quorvelin antibody', med = 'Fictionamide';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Finder field(String label) => find.ancestor(of: find.text(label), matching: find.byType(TextField));

  /// The button, once it takes a tap: not in the moment after what's above it has changed.
  Finder takes(String said) => find.byWidgetPredicate(
    (it) =>
        it is FilledButton &&
        it.onPressed != null &&
        find.descendant(of: find.byWidget(it), matching: find.text(said)).evaluate().isNotEmpty,
  );

  Future<void> begin(WidgetTester tester, String kind) async {
    await tester.adds('Type it in');
    await tester.tapOn(kind);
  }

  testWidgets('a result is typed in, read back, saved, undone and saved again; and a medication, which is changed', (
    tester,
  ) async {
    await startApp(tester, SaysYes());
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.typeIn(find.byType(TextField), name);
    await tester.tapOn('Start');
    await tester.shownHome(name);

    await begin(tester, 'Lab results');
    await tester.tapOn('Day');
    await tester.tapOn('OK'); // today
    await tester.typeIn(field('Test'), lab);
    await tester.typeIn(field('Result'), '3.2');
    await tester.typeIn(field('Low end'), '1');
    await tester.typeIn(field('High end'), '3');
    await tester.tapOn('mg/L');
    await tester.shown(find.textContaining('$lab 3.2 mg/L, above 1–3'));
    await tester.picture('typing-read-back');
    await tester.tapOnIt(takes('Save 1 result'));
    await tester.shown(find.text('Saved'));
    await tester.tapOn('Undo');
    await tester.shown(find.text('Undone'));
    await tester.tapOn('Change it and save it again');
    await tester.tapOnIt(takes('Save 1 result'));
    await tester.shown(find.text('Saved'));
    await tester.tapOn('Done');

    await begin(tester, 'A medication');
    await tester.typeIn(field('Name'), med);
    await tester.tapOn('Started');
    await tester.tapOn('OK');
    await tester.tapOn('Save');
    await tester.shown(find.text(aboutSaid));
    expect(find.text('Add a schedule'), findsOneWidget);
    await tester.tapOn('Change');
    await tester.typeIn(field('Strength'), '5 mg');
    await tester.tapOn('Save');
    await tester.shown(find.text('$med 5 mg')); // its page is under the form with the old name
    await tester.shown(find.text(aboutSaid));
    await tester.picture('typing-medication');
    await tester.tapOnIt(find.byTooltip('Back'));

    await begin(tester, 'Lab results');
    await tester.typeIn(field('Test'), 'Quorvelin that is never saved');
  }, skip: openedAgain);

  testWidgets("opened again after it was stopped, it says what's gone and has the rest", (tester) async {
    await startApp(tester, SaysYes());
    await tester.shown(find.textContaining('Sanguity closed while you were typing something in.'), seconds: 120);
    await tester.tapOn('OK');
    await tester.to('Labs');
    await tester.shown(find.text(lab));
    await tester.to('Medicines');
    await tester.shown(find.textContaining(med)); // with its strength or without
  }, skip: !openedAgain);
}
