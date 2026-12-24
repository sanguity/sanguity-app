import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_documents.dart';
import 'fake_world.dart';

// The whole app on its Documents, for the tests of what's there.

late World world;
late FakeDocuments documents;
late FakeAsker asker;
late Lock lock;

/// The app opened, for one person with each book's documents, on the first one's.
Future<void> openDocuments(
  WidgetTester tester,
  List<String> books, {
  bool settles = true,
  void Function()? as,
  World? on,
}) async {
  await tester.pumpWidget(const SizedBox()); // another one's app goes first
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  documents = FakeDocuments(books);
  world = (on ?? World())
    ..data = Kept(key, [
      ...const ['Ben', 'Ada', 'Cleo'].take(books.length),
    ])
    ..keys = KeyThere([key])
    ..documents = documents;
  asker = FakeAsker();
  lock = newLock(asker, world.sinceStart);
  as?.call();
  await tester.pumpWidget(SanguityApp(open: world.engine, phone: world, lock: lock, folder: '/app', cache: '/nowhere'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('More'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Documents'));
  settles ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 400));
}

bool there(String text) => find.text(text).evaluate().isNotEmpty;

/// The page on top scrolls in this.
Finder get thePage => find.byType(CustomScrollView).last;

/// The pages' pictures that are drawn.
Finder get pictures => find.byWidgetPredicate((it) => it is RawImage && it.image != null);

extension DocumentTaps on WidgetTester {
  /// A picture is decoded outside a test's own clock.
  Future<void> drawn([int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      await pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> tapThe(Finder what) async {
    await ensureVisible(what);
    await pump(const Duration(milliseconds: 400));
    await tap(what);
    await drawn();
  }

  /// One of the list, by its title.
  Future<void> openOne(String title) async {
    for (var i = 0; find.text(title).evaluate().isEmpty && i < 60; i++) {
      await drag(thePage, const Offset(0, -300));
      await pumpAndSettle();
    }
    await tapThe(find.text(title).first);
  }

  /// The page of one document, scrolled by [y].
  Future<void> down(double y) async {
    await drag(thePage, Offset(0, -y));
    await drawn();
  }

  Future<void> look(String words) async {
    await enterText(find.byType(TextField), words);
    await pump(const Duration(milliseconds: 301));
    await pumpAndSettle();
  }

  /// Hidden behind another app, for so long that it's locked, with the phone saying no.
  Future<void> locks() async {
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    world.now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await pump(const Duration(seconds: 1));
    expect(lock.state, LockState.locked);
  }

  Future<void> unlocks() async {
    asker.answer = Asked.yes;
    await tap(find.text('Unlock'));
    await drawn();
    expect(lock.state, LockState.open);
  }
}

/// Every picture in memory between here and the test's end, however it's held.
Set<ui.Image> picturesHeld() {
  final held = <ui.Image>{};
  ui.Image.onCreate = held.add;
  ui.Image.onDispose = held.remove;
  addTearDown(() => ui.Image.onCreate = ui.Image.onDispose = null);
  return held;
}
