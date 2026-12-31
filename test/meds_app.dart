import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart' show ReminderPhone;
import 'package:sanguity_app/screens/fold.dart' show Fold;
import 'package:sanguity_app/screens/frame.dart' show PersonButton;
import 'package:sanguity_app/screens/meds/dose_rows.dart' show todaysDosesSaid;

import 'fake_asker.dart';
import 'fake_meds.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'timeline_app.dart' show Taps, asker, lock, world;
import 'ways.dart';

export 'timeline_app.dart' show Taps, asker, lock, world;

// The whole app on its Medications tab, for the tests of what's there.

late Engine engine;

/// The app opened, with these people's records and [meds], on the Medications tab, with the day's doses there if it [unfolds].
Future<void> openMeds(
  WidgetTester tester,
  FakeMeds meds, {
  List<String> names = const ['Ben'],
  DateTime Function()? now,
  bool settles = true,
  ReminderPhone? reminders,
  bool unfolds = false,
}) async {
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  world = World()
    ..data = Kept(key, [...names])
    ..keys = KeyThere([key])
    ..meds = meds;
  asker = FakeAsker();
  lock = newLock(asker, world.sinceStart);
  await tester.pumpWidget(
    SanguityApp(
      open: () => engine = world.engine(),
      phone: world,
      lock: lock,
      folder: '/app',
      cache: '/nowhere',
      now: now ?? DateTime.now,
      reminders: reminders ?? FakeReminderPhone(),
    ),
  );
  if (meds.holds == null) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50)); // the Overview waits
    }
  }
  await tester.go('Medicines');
  settles ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 300));
  if (unfolds) await tester.unfold(todaysDosesSaid);
}

/// Whether a screen reader hears that the fold is open; null: it isn't one to be opened or closed now.
bool? isUnfolded(WidgetTester tester, String title) {
  final line = find.descendant(of: find.widgetWithText(Fold, title), matching: find.text(title));
  return tester.getSemantics(line).flagsCollection.isExpanded.toBoolOrNull();
}

/// From one person to another, while something is still on its way.
Future<void> showPerson(WidgetTester tester, String to) async {
  await tester.tap(find.byType(PersonButton));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.widgetWithText(ListTile, to));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// As the engine writes it, with nothing broken off a time.
String _written(String said) => said.replaceAllMapped(RegExp(r'(\d) (?=[AP]M)'), (it) => '${it[1]}\u00a0');

Finder saying(String said) => find.text(_written(said));

/// By what a screen reader calls it.
Finder called(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(_written(label))}'));

extension MedTaps on WidgetTester {
  /// Types a time into the phone's own way of asking for one.
  Future<void> pickTime(int hour, int minute, String half) async {
    await tapOn(find.byTooltip('Switch to text input mode'));
    final fields = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
    await enterText(fields.first, '$hour');
    await enterText(fields.last, '$minute');
    await tap(find.text(half));
    await tap(find.text('OK'));
    await pumpAndSettle();
  }
}

/// Whether a dose's box is ticked, for a screen reader.
Matcher isTicked(bool it) => isSemantics(isChecked: it, isButton: true, hasTapAction: true);

SemanticsNode node(WidgetTester tester, String label) => tester.getSemantics(called(label));
