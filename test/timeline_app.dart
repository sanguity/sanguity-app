import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_records.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'small_phone.dart';
import 'ways.dart';

// The whole app on its Timeline, for the tests of what's there.

late World world;
late FakeAsker asker;
late Lock lock;

/// The app opened, with these people's [records], on the Timeline; without [goes] where it opened.
Future<void> openTimeline(
  WidgetTester tester,
  FakeRecords records, {
  List<String> names = const ['Ben'],
  bool settles = true,
  bool goes = true,
}) async {
  await tester.pumpWidget(const SizedBox()); // another one's app goes first
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  world = World()
    ..data = Kept(key, [...names])
    ..keys = KeyThere([key])
    ..records = records;
  asker = FakeAsker();
  lock = newLock(asker, world.sinceStart);
  await tester.pumpWidget(
    SanguityApp(
      open: world.engine,
      phone: world,
      lock: lock,
      folder: '/app',
      cache: '/nowhere',
      reminders: FakeReminderPhone(),
    ),
  );
  await tester.pumpAndSettle();
  if (!goes) return;
  tester.place.openTimeline();
  settles ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 300));
}

/// By what a screen reader calls it.
Finder called(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}'));

/// What's drawn on the Timeline's list, whose rows a screen reader hears as one.
Finder row(String title) => find.text(title);

extension Taps on WidgetTester {
  Future<void> tapOn(Finder what, {bool settles = true}) async {
    if (settles) await pumpAndSettle(); // a field just typed in scrolls to itself first
    await ensureVisible(what);
    await pumpAndSettle();
    await reads(what);
    await tap(what);
    settles ? await pumpAndSettle() : await pump(const Duration(milliseconds: 50));
  }

  /// Longer than a second tap may still belong to the first.
  Future<void> later() async {
    await pump(const Duration(seconds: 1, milliseconds: 1));
    await pumpAndSettle();
  }

  /// The first of the list with this title, once it's scrolled to.
  Future<void> open(String title) async {
    if (row(title).evaluate().isEmpty) {
      final list = find.descendant(of: find.byType(CustomScrollView).last, matching: find.byType(Scrollable));
      state<ScrollableState>(list.first).position.jumpTo(0);
      await pumpAndSettle();
    }
    for (var i = 0; row(title).evaluate().isEmpty && i < 100; i++) {
      await drag(find.byType(CustomScrollView).last, const Offset(0, -200));
      await pumpAndSettle();
    }
    await tapOn(row(title).first);
  }

  /// The record's page, and what's chosen from its "...".
  Future<void> correct(String what) async {
    await tapOn(find.byTooltip('Correct this record'));
    await tapOn(find.text(what).last);
  }

  /// While something is waited for, which never settles.
  Future<void> moves() async {
    for (var i = 0; i < 10; i++) {
      await pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> back() async {
    await binding.handlePopRoute();
    await pumpAndSettle();
  }

  Future<void> search(String words, {bool waits = true}) async {
    if (find.byType(TextField).evaluate().isEmpty) await tapOn(find.byTooltip('Search'));
    await enterText(find.byType(TextField), words);
    if (!waits) return;
    await pump(const Duration(milliseconds: 301));
    await pumpAndSettle();
  }

  /// Away behind another app, and back [after] so long.
  Future<void> awayFor(Duration after) async {
    await appIs(AppLifecycleState.paused);
    world.now += after;
    await appIs(AppLifecycleState.resumed);
    await pumpAndSettle();
  }
}
