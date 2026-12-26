/// No check: the pictures for the stores, of the app as it is, with the real engine and made-up records
/// (scripts/store_records.py). scripts/store_pictures.sh runs it on a simulated phone and takes the pictures.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/reminders.dart';
import 'package:sanguity_app/screens/labs/lab_page.dart';
import 'package:sanguity_app/screens/overview_screen.dart';

import 'adds.dart' show ask;
import 'around.dart';

/// A folder that the script and the app both read: the records, and an empty file for each thing the script has done.
const store = String.fromEnvironment('STORE');
const person = 'Maya', lab = 'Hemoglobin';

/// What's taken when.
const schedules = {
  'Lisinopril 10 mg': ('08:00', 'tablet'),
  'Vitamin D3 1,000 IU': ('08:00', 'capsule'),
  'Ferrous sulfate 325 mg': ('12:30', 'tablet'),
};
const whenNeeded = 'Cetirizine 10 mg';

extension on WidgetTester {
  /// Asks the script for something, and goes on once it's done.
  Future<void> asks(String what) async {
    debugPrint('Store: $what');
    final done = File('$store/$what.done'), waited = Stopwatch()..start();
    while (!done.existsSync()) {
      if (waited.elapsed.inSeconds >= 120) fail('The script never said that it did this: $what');
      await pump(const Duration(milliseconds: 100));
    }
  }

  /// A picture, once nothing on the screen has been awaited for two seconds.
  Future<void> take(String name) async {
    final waited = Stopwatch()..start();
    for (var still = 0; still < 20;) {
      if (waited.elapsed.inSeconds >= 60) fail('The screen never comes to rest');
      await pump(const Duration(milliseconds: 100));
      still = find.byWidgetPredicate((it) => it is ProgressIndicator).evaluate().isEmpty ? still + 1 : 0;
    }
    await asks(name);
  }

  /// From one of the tabs to the review of that file.
  Future<void> picks(String file, String name) async {
    CopyingPhone.toAdd = (name, await File('$store/$file').readAsBytes());
    await tapOnIt(find.byTooltip('Add records'));
    await tapOn('A file');
    await shown(find.text('Check before adding'), seconds: 180);
    await shown(find.textContaining(RegExp(r'^\d+ new records$')), seconds: 180);
  }

  Future<void> back() => tapOnIt(find.byTooltip('Back'));

  /// The six pictures, from the Overview and back to it.
  Future<void> all(String look) async {
    await shownHome(person);
    await take('overview-$look');
    await tapOn('Timeline');
    await shown(find.text('Dental cleaning'));
    await take('timeline-$look');
    // (one of the Timeline's filters says the same)
    await tapOnIt(find.descendant(of: find.byType(NavigationBar), matching: find.text('Labs')));
    await tapOn(lab);
    await shown(find.byType(LabPage));
    await shown(find.byKey(const ValueKey('chart')));
    await take('lab-$look');
    await back();
    await tapOn('Meds');
    await shown(find.text('Taking now'));
    await take('medications-$look');
    await tapOn('More');
    await tapOn('Documents');
    await shown(find.text('Glasses prescription'));
    await take('documents-$look');
    await back();
    await tapOn('Overview');
    await picks('second.zip', 'Allergy clinic.zip');
    await take('adding-$look');
    await tapOn("Don't add");
    await tapOn('Stop adding');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the pictures for the stores', (tester) async {
    WidgetsApp.debugAllowBannerOverride =
        false; // Flutter's own mark of a debug build, which the app a person gets isn't
    addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
    // Leave for reminders without the phone's question: on Android the script gave it, an iPhone gives it for quiet ones
    const reminders = RealReminderPhone();
    if (Platform.isIOS) await reminders.ask(quietly: true);
    expect(await reminders.allowed(), Allowed.yes);
    final documents = await startApp(tester, SaysYes());
    await tester.shown(find.text('Who are these records for?'), seconds: 180);
    await tester.typeIn(find.byType(TextField), person);
    await tester.tapOn('Start');
    await tester.shownHome(person);

    await tester.picks('first.zip', 'Family practice.zip');
    await tester.tapOnIt(find.textContaining(RegExp(r'^Add \d+ records$')));
    await tester.shown(find.text('Done'), seconds: 300);
    await tester.tapOn('Done');

    final profile = tester.widget<OverviewScreen>(onOverview(person)).profile.id;
    final medications = '/api/profiles/$profile/phone/medications';
    final now = ((await ask(engine.get(medications)))['now']! as List<Object?>).cast<Map<String, Object?>>();
    for (final medication in now) {
      final name = medication['name']! as String, schedule = '$medications/${medication['key']}/schedule';
      final line = {...(await ask(engine.get(schedule)))['new']! as Map<String, Object?>, 'on': false};
      final Map<String, Object?> its;
      if (name == whenNeeded) {
        its = {
          ...line,
          'times': <Object?>[],
          'asneeded': true,
          'usual': {'amount': 1, 'unit': 'tablet'},
        };
      } else {
        final (at, unit) = schedules[name]!;
        its = {
          ...line,
          'times': [
            {'at': at, 'amount': 1, 'unit': unit},
          ],
        };
      }
      await engine.post(schedule, its);
    }
    final today = (await ask(engine.get(medications)))['today']! as List<Object?>;
    for (final dose in today.cast<Map<String, Object?>>().where((dose) => dose['at'] == '08:00')) {
      await engine.post('/api/profiles/$profile/phone/doses', {'dose': dose['id'], 'state': 'taken', 'at': '08:04'});
    }

    // Only now, so that none comes for a dose that was taken
    for (final medication in now.where((medication) => medication['name'] != whenNeeded)) {
      final schedule = '$medications/${medication['key']}/schedule';
      final line = ((await ask(engine.get(schedule)))['lines']! as List<Object?>).single! as Map<String, Object?>;
      await engine.patch('$schedule/${line['id']}', {'on': true});
    }

    // Or the Overview says that there's none, as it should
    await tester.toBackups();
    await tester.tapOn('Make a backup');
    await tester.shown(find.textContaining(RegExp('^Saved on ')), seconds: 120);
    await File('$documents/$backupFile').delete();
    await tester.back();
    await tester.tapOn('Overview');

    for (final look in Brightness.values.reversed) {
      await tester.asks('look-${look.name}');
      final waited = Stopwatch()..start();
      while (tester.platformDispatcher.platformBrightness != look) {
        if (waited.elapsed.inSeconds >= 60) fail("the phone isn't ${look.name}");
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.all(look.name);
    }
    debugPrint('Store: over');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
