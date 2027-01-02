/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones, twice.
///   - on a phone without the app, a made-up person's backup is brought back (medications_backup.dart, which
///     scripts/make_med_answers.py made: one medication, no schedule). A schedule is set, and its dose of today ticked,
///     undone, and ticked again. Tonight's is ticked hours ahead: it's asked about, and only a yes logs it
///   - the app is stopped, and with --dart-define=OPENED_AGAIN=true it has to show what was logged: once
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/reminders.dart' show Allowed, RealReminderPhone;
import 'package:sanguity_app/screens/meds/dose_rows.dart' show todaysDosesSaid;

import 'around.dart';
import 'medications_backup.dart';

const openedAgain = bool.fromEnvironment('OPENED_AGAIN');

const med = 'Fictionamide 10 mg';

/// By what a screen reader calls it. The day's doses are the first with these words.
Finder called(String label) => find.bySemanticsLabel(RegExp('^$label'));
final notTaken = called('Mark taken: $med, 1 tablet at 8:00'), taken = called('Undo: $med, 1 tablet at 8:00');
final notYet = called('Mark taken: $med, 1 tablet at 11:00'), early = called('Undo: $med, 1 tablet at 11:00');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a schedule is set, and a dose ticked, undone and ticked again', (tester) async {
    final semantics = tester.ensureSemantics();
    final documents = await getApplicationDocumentsDirectory();
    await documents.create(recursive: true);
    backupFile = openFile;
    final file = File('${documents.path}/$openFile');
    await file.writeAsBytes(base64.decode(medicationsBackup));
    await startApp(tester, SaysYes());
    await tester.bringsBack();
    await tester.shownHome('Ben');
    await file.delete();

    // Android asks from 13 on. An iPhone would too, but nothing answers it on a simulated one: that gives leave without asking
    const reminders = RealReminderPhone();
    if (Platform.isIOS) await reminders.ask(quietly: true);
    final asks = await reminders.allowed() == Allowed.notAsked;
    if (Platform.isIOS) expect(asks, isFalse);

    await tester.to('Medicines');
    await tester.shown(find.text(med));
    expect(notTaken, findsNothing); // it has no schedule yet
    await tester.tapOnIt(find.widgetWithText(ListTile, med).last);
    await tester.tapOn('Add a schedule');
    Future<void> picks(String hour, String half) async {
      await tester.tapOnIt(find.byTooltip('Switch to text input mode'));
      final fields = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
      await tester.typeIn(fields.at(0), hour);
      await tester.typeIn(fields.at(1), '00');
      await tester.tapOnIt(find.descendant(of: find.byType(Dialog), matching: find.text(half)));
      await tester.tapOnIt(find.descendant(of: find.byType(Dialog), matching: find.text('OK')));
    }

    await tester.tapOn('Choose a time');
    await picks('8', 'AM');
    await tester.shown(find.text('Time 1'));
    await tester.typeIn(find.byType(TextField).at(0), '1');
    await tester.typeIn(find.byType(TextField).at(1), 'tablet');
    await tester.tapOn('Add another time');
    await picks('11', 'PM');
    await tester.shown(find.text('Time 2'));
    // Its amount and its unit are the first one's
    expect(tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text, '1');
    await tester.tapOn('Save');
    await tester.shown(find.text('Schedule saved.'));
    if (asks) {
      // A new schedule reminds, so the app says what the phone asks next. The script answers that question
      await tester.shown(find.text('Reminders on this phone'));
      await tester.tapOn('Continue');
      debugPrint('Allow: reminders');
      final waited = Stopwatch()..start();
      while (await reminders.allowed() != Allowed.yes) {
        if (waited.elapsed.inSeconds >= 120) fail('The phone was never told that it may show reminders');
        await tester.pump(const Duration(milliseconds: 200));
      }
    }
    await tester.tapOn('OK');
    await tester.tapOnIt(find.byTooltip('Back'));

    await tester.tapOn(todaysDosesSaid);
    await tester.ticks(notTaken, done: taken);
    await tester.pump(justNow * 2); // until then a tap is taken for the first one's second
    await tester.tapOnIt(taken);
    await tester.shown(notTaken);
    await tester.pump(justNow * 2);
    await tester.ticks(notTaken, done: taken);
    await tester.pump(justNow * 2);

    // From 9 in the evening on, tonight's isn't hours ahead
    if (DateTime.now().hour < 20) {
      await tester.tapOnIt(notYet);
      await tester.shown(find.textContaining('This dose is for 11:00'));
      await tester.tapOn('No');
      await tester.pump(justNow * 2);
      await tester.shown(notYet);
      expect(early, findsNothing);
      await tester.tapOnIt(notYet);
      await tester.tapOn('Yes, I took it');
      await tester.shown(early);
      await tester.pump(justNow * 2);
      await tester.tapOnIt(early);
      await tester.shown(notYet);
    }
    semantics.dispose();
  }, skip: openedAgain);

  testWidgets('opened again after it was stopped, it shows the dose, once', (tester) async {
    final semantics = tester.ensureSemantics();
    await startApp(tester, SaysYes());
    await tester.shownHome('Ben');
    await tester.to('Medicines');
    await tester.tapOn(todaysDosesSaid);
    await tester.shown(taken);
    expect(notTaken, findsNothing);
    await tester.tapOnIt(find.widgetWithText(ListTile, med).last);
    await tester.shown(find.bySemanticsLabel(RegExp('^Change .*: 1 tablet at 8:00')));
    await tester.tapOn('Doses logged');
    await tester.alone(called('Undo: Taken'));
    semantics.dispose();
  }, skip: !openedAgain);
}
