import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/screens/pages_screen.dart';
import 'package:sanguity_app/screens/scan_screen.dart';

import 'adding_app.dart';
import 'fake_asker.dart';
import 'fake_scans.dart';

// The whole app, for the tests of scanning a page.

/// What's in the engine's temporary folder, a page's own files too.
List<String> kept() {
  final tmp = Directory('${folder.path}/sanguity/tmp');
  if (!tmp.existsSync()) return [];
  return [
    for (final it in tmp.listSync(recursive: true))
      if (it is File) it.path,
  ];
}

/// A button of a page, by all that a screen reader has for it.
Finder saying(String label) =>
    find.byWidgetPredicate((it) => it is Text && it.semanticsLabel == label, description: label, skipOffstage: false);

extension ScanTaps on WidgetTester {
  /// "+", "Scan a page".
  Future<void> scans() async {
    await tap(find.byTooltip('Add records'));
    await pumpAndSettle();
    await ensureVisible(find.text('Scan a page'));
    await pumpAndSettle();
    await tap(find.text('Scan a page'));
    await moves();
  }

  Future<void> takes([int pages = 1]) async {
    for (var n = 0; n < pages; n++) {
      await tap(find.descendant(of: find.byType(ScanScreen), matching: find.byType(FilledButton)));
      await moves();
    }
  }

  /// As far as [pages] taken pages.
  Future<void> hasPages(int pages) async {
    await scans();
    await takes(pages);
    await tap(find.text('Done'));
    await pumpAndSettle();
  }

  /// To the end of the pages, however many there are.
  Future<void> toTheEnd() async {
    for (var n = 0; find.text('Add a page').hitTestable().evaluate().isEmpty && n < 40; n++) {
      await drag(find.byType(CustomScrollView).last, const Offset(0, -200));
      await pumpAndSettle();
    }
  }

  /// "Add a page"
  Future<void> addsPage() async {
    await toTheEnd();
    await tap(find.text('Add a page'));
    await moves();
  }

  /// The button with this for a screen reader.
  Future<void> pressed(String said) async {
    final view = find.byType(CustomScrollView).last;
    state<ScrollableState>(find.descendant(of: view, matching: find.byType(Scrollable)).first).position.jumpTo(0);
    await pumpAndSettle();
    for (var n = 0; saying(said).evaluate().isEmpty && n < 40; n++) {
      await drag(view, const Offset(0, -200));
      await pumpAndSettle();
    }
    await tapOn(saying(said));
    await moves();
  }

  Future<void> goesAway(Duration time) async {
    await appIs(AppLifecycleState.paused);
    await pump();
    world.now += time;
    await appIs(AppLifecycleState.resumed);
    await moves();
  }
}

List<int> numbers(WidgetTester tester) => [
  for (final page in tester.widget<PagesScreen>(find.byType(PagesScreen, skipOffstage: false)).scan.pages)
    numberOf(page.read()),
];
