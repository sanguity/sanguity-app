import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/page.dart' show Wrong;
import 'package:sanguity_app/typing.dart';

import 'adding_app.dart' show folder, newCameras, openAgain, world;
import 'fake_asker.dart';
import 'fake_meds.dart';
import 'fake_typing.dart';
import 'fake_world.dart';
import 'small_phone.dart';
import 'timeline_app.dart' as app;
import 'timeline_app.dart' show Taps;

export 'adding_app.dart' show folder, openAgain, world;
export 'timeline_app.dart' show Taps, asker, called, lock;

// The whole app, for the tests of what's typed in.

FakeTyping get typing => world.typing!;
FakeMeds get meds => world.meds!;

/// The app opened with these people's records, and [book]'s answers to what's typed.
Future<void> openTyping(WidgetTester tester, {String book = 'ben', List<String> names = const ['Ben']}) async {
  await tester.pumpWidget(const SizedBox()); // another one's app goes first
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  final its = folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
  addTearDown(() => its.deleteSync(recursive: true));
  world = World()
    ..home = folder.path
    ..data = Kept(key, [...names])
    ..keys = KeyThere([key])
    ..meds = FakeMeds({'GET medications': 'meds.list', 'GET overview': 'none.overview'})
    ..typing = FakeTyping(book);
  app.asker = FakeAsker();
  newCameras();
  await openAgain(tester, restarts: false);
}

/// The field with this label, in the [n]th result, from 1.
Finder field(String label, [int n = 1]) =>
    find.ancestor(of: find.text(label), matching: find.byType(TextField)).at(n - 1);

String textOf(WidgetTester tester, String label, [int n = 1]) =>
    tester.widget<TextField>(field(label, n)).controller!.text;

/// What's wrong at that field, as it's shown.
String? wrongAt(WidgetTester tester, String label, [int n = 1]) =>
    (tester.widget<TextField>(field(label, n)).decoration!.error as Wrong?)?.said;

bool there(String said) => find.text(said).evaluate().isNotEmpty;

extension TypingTaps on WidgetTester {
  /// "+", "Type it in", and which.
  Future<void> toType(String kind) async {
    await tapOn(find.byTooltip('Add records'));
    await tapOn(find.text('Type it in'));
    await tapOn(find.text(kind));
  }

  Future<void> on(String said) => tapOn(find.text(said).last);

  Future<void> type(String label, String text, [int n = 1]) async {
    await ensureVisible(field(label, n));
    await enterText(field(label, n), text);
    await pump();
  }

  /// Types a day of November, 2026 into the phone's own way of asking for one.
  Future<void> chooseDay(String label, int day) async {
    await on(label);
    final types = find.byTooltip('Switch to input'); // with large letters it's typed anyway
    if (types.evaluate().isNotEmpty) await tapOn(types);
    await enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), '11/$day/2026');
    await tap(find.text('OK'));
    await pumpAndSettle();
  }

  Future<void> result(
    String test,
    String value, {
    String unit = '',
    String low = '',
    String high = '',
    int n = 1,
  }) async {
    for (final (label, text) in [
      ('Test', test),
      ('Result', value),
      ('Unit', unit),
      ('Low end', low),
      ('High end', high),
    ]) {
      if (text.isNotEmpty) await type(label, text, n);
    }
  }

  /// Hemoglobin of Nov 18, as on the paper.
  Future<void> hemoglobin({String value = '11.4'}) async {
    await chooseDay('Day', 18);
    await result('Hemoglobin', value, unit: 'g/dL', low: '11.7', high: '15.5');
  }

  /// Back and Leave, without waiting for what Save began.
  Future<void> leaveWhileSaving() async {
    await tap(find.byTooltip('Back'));
    await pump(const Duration(milliseconds: 300));
    await reads(find.text('Leave'));
    await tap(find.text('Leave'));
    await pump(const Duration(milliseconds: 300));
  }

  /// Until the engine has read it, and the button takes a tap.
  Future<void> readBack() async {
    await pump(readsAfter);
    await pump(justNow);
    await pumpAndSettle();
  }

  bool takes(String said) => _button(said).enabled;
  ButtonStyleButton _button(String said) => widget<ButtonStyleButton>(
    find.ancestor(of: find.text(said).first, matching: find.byWidgetPredicate((it) => it is ButtonStyleButton)),
  );
}

/// What a screen reader is told of by itself, as it comes.
List<String> readOut(WidgetTester tester) {
  final all = <String>[];
  bool look(SemanticsNode node) {
    final its = node.getSemanticsData();
    if (its.flagsCollection.isLiveRegion) all.add(its.label);
    node.visitChildren(look);
    return true;
  }

  look(tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
  return all;
}
