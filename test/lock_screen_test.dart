import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/lock/lock_screen.dart';
import 'package:sanguity_app/look.dart';

import 'fake_asker.dart';

const resumed = AppLifecycleState.resumed, inactive = AppLifecycleState.inactive, paused = AppLifecycleState.paused;

void main() {
  late FakeAsker asker;
  late Lock lock;
  late Duration now;
  late int tapped;
  final name = TextEditingController(), focus = FocusNode();
  final toPhone = <MethodCall>[];

  /// Records with a field, on a small phone; the lock isn't started.
  Future<void> show(WidgetTester tester, {Brightness brightness = Brightness.light, double text = 1}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await appIs(resumed);
    asker = FakeAsker();
    now = const Duration(hours: 1);
    tapped = 0;
    name.clear();
    lock = Lock(asker, () async => now, File('/nowhere/lock.json'));
    addTearDown(lock.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.light.theme,
        darkTheme: Look.dark.theme,
        builder: (context, child) => LockCover(lock: lock, child: child!),
        home: Scaffold(
          body: Column(
            children: [
              const Text('Ferritin 12'),
              TextField(controller: name, focusNode: focus),
              FilledButton(onPressed: () => tapped++, child: const Text('Delete')),
            ],
          ),
        ),
      ),
    );
    toPhone.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      toPhone.add(call);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  }

  Future<void> open(WidgetTester tester) async {
    unawaited(lock.start(needed: true));
    await tester.pumpAndSettle();
    expect(find.text('Ferritin 12'), findsOneWidget);
  }

  /// Away for an hour, and not let in.
  Future<void> locks(WidgetTester tester) async {
    asker.answer = Asked.no;
    await appIs(paused);
    now += const Duration(hours: 1);
    await appIs(resumed);
    await tester.pumpAndSettle();
    expect(find.text('Sanguity is locked'), findsOneWidget);
  }

  Future<void> unlocks(WidgetTester tester) async {
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Sanguity is locked'), findsNothing);
  }

  int left() => toPhone.where((call) => call.method == 'SystemNavigator.pop').length;
  Object? phoneHandsOverBack() =>
      toPhone.lastWhere((call) => call.method == 'SystemNavigator.setFrameworkHandlesBack').arguments;

  testWidgets('blank before it starts and until it is decided', (tester) async {
    await show(tester);
    expect(find.byType(Text), findsNothing);
    asker.up = Completer();
    unawaited(lock.start(needed: true));
    await tester.pumpAndSettle();
    expect(find.text('Ferritin 12'), findsNothing);
    asker.up!.complete(Asked.yes);
    await tester.pumpAndSettle();
    expect(find.text('Ferritin 12'), findsOneWidget);
  });

  testWidgets('back from being away it is blank until decided, never the records', (tester) async {
    await show(tester);
    await open(tester);
    var clock = Completer<Duration>();
    void hidden(String when) {
      expect(find.text('Ferritin 12'), findsNothing, reason: when);
      expect(find.semantics.byLabel('Ferritin 12'), findsNothing, reason: when);
    }

    // Every frame there is, from leaving to the answer
    final slow = Lock(asker, () => clock.future, File('/nowhere/lock.json'));
    addTearDown(slow.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => LockCover(lock: slow, child: child!),
        home: const Text('Ferritin 12'),
      ),
    );
    unawaited(slow.start(needed: false));
    await tester.pump();
    expect(find.text('Ferritin 12'), findsOneWidget);
    await appIs(paused);
    clock.complete(now);
    await tester.idle();
    clock = Completer();
    await appIs(inactive);
    await tester.pump();
    hidden('seen, not in front');
    await appIs(resumed);
    await tester.pump();
    hidden('in front, the clock not read');
    expect(find.byType(Text), findsNothing);
    final up = asker.up = Completer();
    clock.complete(now + const Duration(minutes: 1));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      hidden('asked, frame $i');
    }
    up.complete(Asked.no);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      hidden('refused, frame $i');
    }
  });

  testWidgets('locked: nothing under it is read out, tapped or typed in', (tester) async {
    await show(tester);
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Zoë');
    final delete = tester.getCenter(find.text('Delete')), field = tester.getCenter(find.byType(TextField));
    expect((focus.hasFocus, tester.testTextInput.isVisible), (true, true));
    await locks(tester);

    expect(find.semantics.byLabel('Ferritin 12'), findsNothing);
    expect(find.semantics.byLabel('Delete'), findsNothing);
    expect(find.semantics.byValue('Zoë'), findsNothing);
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      await tester.tapAt(delete, kind: kind);
      await tester.tapAt(field, kind: kind);
      await tester.longPressAt(field);
    }
    await tester.pumpAndSettle();
    expect((tapped, focus.hasFocus, tester.testTextInput.isVisible), (0, false, false));
    focus.requestFocus(); // the page under it may still ask
    await tester.pumpAndSettle();
    expect((focus.hasFocus, tester.testTextInput.isVisible), (false, false));

    // A real keyboard reaches the one button, however often Tab is pressed
    final asked = asker.asked;
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect((tapped, name.text), (0, 'Zoë'));
    expect(asker.asked, asked + 1);

    await unlocks(tester);
    expect(find.text('Zoë'), findsOneWidget);
    await tester.tapAt(delete);
    expect(tapped, 1);
  });

  testWidgets('at a first opening a real keyboard reaches Unlock, and after it the page', (tester) async {
    await show(tester);
    asker.answer = Asked.no;
    unawaited(lock.start(needed: true));
    await tester.pumpAndSettle();
    expect(asker.asked, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(asker.asked, 2);
    asker.answer = Asked.yes;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(lock.state, LockState.open);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('a screen reader is told that it is locked, as of a new page', (tester) async {
    await show(tester);
    final page = find.semantics.byPredicate(
      (node) =>
          node.flagsCollection.namesRoute && node.flagsCollection.scopesRoute && node.label == 'Sanguity is locked',
    );
    expect(page, findsNothing);
    asker.answer = Asked.no;
    unawaited(lock.start(needed: true));
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(find.semantics.byLabel('Unlock'), findsOneWidget);
    await unlocks(tester);
    expect(page, findsNothing);
  });

  testWidgets('locked: Back leaves the app, and what was under it stays where it was', (tester) async {
    await show(tester);
    await open(tester);
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Results')))),
    );
    await tester.pumpAndSettle();
    expect(phoneHandsOverBack(), isTrue);
    await locks(tester);
    // From Android 13 on the phone goes back by itself, unless the app says that it does it. With a swipe it would
    // tell the page under the lock
    expect(phoneHandsOverBack(), isFalse);
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator, skipOffstage: false))
          .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Ferritin, by year')))),
    );
    await tester.pump();
    expect(phoneHandsOverBack(), isFalse); // still, when a page opens under it
    expect(left(), 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect((left(), lock.state), (1, LockState.locked));
    await appIs(paused);
    await tester.binding.handlePopRoute();
    expect(left(), 2);
    await appIs(resumed);
    await tester.pumpAndSettle();
    await unlocks(tester);
    expect(find.text('Ferritin, by year'), findsOneWidget);
    expect(phoneHandsOverBack(), isTrue);
    for (final under in ['Results', 'Ferritin 12']) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(under), findsOneWidget);
    }
    expect(left(), 2);
  });

  testWidgets('locked over a dialog: covered; after unlocking the dialog and its text are there', (tester) async {
    await show(tester);
    await open(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(find.text('Ferritin 12')),
        builder: (_) => const AlertDialog(
          title: Text('Note'),
          content: Material(child: TextField()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Tired');
    await tester.pump();
    await locks(tester);
    expect(find.text('Note'), findsNothing);
    expect(find.text('Tired'), findsNothing);
    expect(find.semantics.byLabel('Note'), findsNothing);
    await unlocks(tester);
    expect(find.text('Note'), findsOneWidget);
    expect(find.text('Tired'), findsOneWidget);
  });

  testWidgets("locked: a message for the page under it isn't shown on it", (tester) async {
    await show(tester);
    await open(tester);
    final messenger = ScaffoldMessenger.of(tester.element(find.text('Ferritin 12')));
    await locks(tester);
    messenger.showSnackBar(const SnackBar(content: Text('Ferritin is saved')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Ferritin is saved'), findsNothing);
    expect(find.semantics.byLabel('Ferritin is saved'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    for (final text in [1.0, 2.0]) {
      testWidgets('the lock screen holds: ${brightness.name}, text at $text', (tester) async {
        await show(tester, brightness: brightness, text: text);
        for (final (answer, said) in [(Asked.no, null), (null, couldntSaid), (Asked.tooMany, tooManySaid)]) {
          asker.answer = answer;
          if (lock.state == LockState.covered) {
            unawaited(lock.start(needed: true));
          } else {
            await tester.ensureVisible(find.text('Unlock'));
            await tester.tap(find.text('Unlock'));
          }
          await tester.pumpAndSettle();
          for (final words in ['Sanguity is locked', ?said, 'Unlock']) {
            await tester.ensureVisible(find.text(words));
            expect(find.text(words).hitTestable(), findsOneWidget);
          }
          expect(Theme.of(tester.element(find.text('Unlock'))).brightness, brightness);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
        expect(tester.getSemantics(find.text(tooManySaid)), isSemantics(isLiveRegion: true));
        expect(tester.getSemantics(find.text('Sanguity is locked')), isSemantics(isHeader: true));
      });
    }
  }
}
