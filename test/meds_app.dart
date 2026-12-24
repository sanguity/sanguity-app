import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_meds.dart';
import 'fake_world.dart';

// The whole app on its Medications tab, for the tests of what's there.

late World world;
late FakeAsker asker;
late Lock lock;
late Engine engine;

/// The app opened, with these people's records and [meds], on the Medications tab.
Future<void> openMeds(
  WidgetTester tester,
  FakeMeds meds, {
  List<String> names = const ['Ben'],
  DateTime Function()? now,
  bool settles = true,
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
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Meds'));
  settles ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 300));
}

/// As the engine writes it, with nothing broken off a time.
String _written(String said) => said.replaceAllMapped(RegExp(r'(\d) (?=[AP]M)'), (it) => '${it[1]}\u00a0');

Finder saying(String said) => find.text(_written(said));

/// By what a screen reader calls it.
Finder called(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(_written(label))}'));

extension Taps on WidgetTester {
  Future<void> tapOn(Finder what, {bool settles = true}) async {
    if (settles) await pumpAndSettle(); // a field just typed in scrolls to itself first
    await ensureVisible(what);
    await pumpAndSettle();
    await tap(what);
    settles ? await pumpAndSettle() : await pump(const Duration(milliseconds: 50));
  }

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

  /// Longer than a second tap may still belong to the first.
  Future<void> later() => pump(const Duration(seconds: 1, milliseconds: 1));
}

/// Whether a dose's box is ticked, for a screen reader.
Matcher isTicked(bool it) => isSemantics(isChecked: it, isButton: true, hasTapAction: true);

SemanticsNode node(WidgetTester tester, String label) => tester.getSemantics(called(label));
