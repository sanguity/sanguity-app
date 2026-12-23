import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/screens/first_screen.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_phone.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenbergerdorff of Lower Slaughter'; // 85 letters
const refusal = 'Profile names are 1 to 80 characters.';

void main() {
  final channels = <FakeChannel>[]; // one for each engine the app opened
  late FakeChannel channel; // the last one's

  /// The app on a small phone, still opening.
  Future<void> open(WidgetTester tester, {Brightness brightness = Brightness.light, double text = 1}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    channels.clear();
    await tester.pumpWidget(
      SanguityApp(
        lock: openLock(),
        open: () {
          channels.add(channel = FakeChannel());
          return Engine(channel);
        },
        phone: FakePhone(),
      ),
    );
    expect(Theme.of(tester.element(find.byType(FirstScreen))).brightness, brightness);
  }

  /// Answers the last request sent, and lets the screen show it.
  Future<void> answer(WidgetTester tester, int status, Object? json) async {
    channel.answer(channel.sent.last.$1['id'], status, json);
    await tester.pumpAndSettle();
  }

  Map<String, Object?> kept(List<String> names) => {
    'profiles': [
      for (final (i, name) in names.indexed) {'id': i + 1, 'name': name},
    ],
  };

  /// The engine is ready, with these profiles.
  Future<void> opened(WidgetTester tester, List<String> names) async {
    channel.ready();
    await tester.pump();
    await answer(tester, 200, kept(names));
  }

  List<Object?> posted() => [
    for (final (head, body) in channel.sent)
      if (head['method'] == 'POST') (head['path'], String.fromCharCodes(body)),
  ];
  TextField field(WidgetTester tester) => tester.widget(find.byType(TextField));
  FilledButton button(WidgetTester tester) => tester.widget(find.byType(FilledButton));

  // Each state the screen can be in, by how to get there.
  final states = <String, Future<void> Function(WidgetTester)>{
    'opening': (tester) async {},
    'failed': (tester) async {
      channel.say({'event': 'failed', 'said': failedSaid});
      await tester.pumpAndSettle();
    },
    'no profile': (tester) => opened(tester, []),
    'refused': (tester) async {
      await opened(tester, []);
      await tester.enterText(find.byType(TextField), long);
      await tester.tap(find.text('Start'));
      await tester.pump();
      await answer(tester, 500, {'detail': brokeSaid}); // the longest words there are
    },
    'profiles': (tester) => opened(tester, ['Zoë 🌻', long, for (var i = 0; i < 20; i++) 'Ben $i']),
  };

  testWidgets('opening: it says so, with a spinner', (tester) async {
    await open(tester);
    expect(find.text('Opening your records…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    channel.ready();
    await tester.pump(); // open, but the profiles aren't there yet
    expect(channel.sent.single.$1, containsPair('path', '/api/me'));
    expect(find.text('Opening your records…'), findsOneWidget);
  });

  testWidgets("failed: it couldn't open, and what the engine said", (tester) async {
    await open(tester);
    channel.say({'event': 'failed', 'said': 'This phone is out of space.'});
    await tester.pumpAndSettle();
    expect(find.text("Sanguity couldn't open"), findsOneWidget);
    expect(find.text('This phone is out of space.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('failed: an engine that says nothing for a minute', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(find.text("Sanguity couldn't open"), findsOneWidget);
    expect(find.text(tooSlowSaid), findsOneWidget);
  });

  testWidgets("failed: the profiles can't be read", (tester) async {
    for (final (status, answered, said) in [
      (500, {'detail': brokeSaid}, brokeSaid),
      (200, {'profiles': 'none'}, brokeSaid),
      (200, null, brokeSaid),
      (
        200,
        {
          'profiles': [
            {'id': 1},
          ],
        },
        brokeSaid,
      ),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      channel.ready();
      await tester.pump();
      await answer(tester, status, answered);
      expect(find.text("Sanguity couldn't open"), findsOneWidget, reason: '$answered');
      expect(find.text(said), findsOneWidget, reason: '$answered');
    }
  });

  // Each way the opening can fail, by how to get there.
  final failures = <String, Future<void> Function(WidgetTester)>{
    tooSlowSaid: (tester) => tester.pump(const Duration(seconds: 60)),
    failedSaid: (tester) async => channel.say({'event': 'failed', 'said': failedSaid}),
    noSpaceSaid: (tester) async => channel.say({'event': 'failed', 'said': noSpaceSaid}),
    brokeSaid: (tester) async {
      channel.ready();
      await tester.pump();
      await answer(tester, 500, {'detail': brokeSaid});
    },
  };
  for (final MapEntry(key: said, value: fail) in failures.entries) {
    testWidgets('Try again after "$said"', (tester) async {
      await open(tester);
      await fail(tester);
      await tester.pumpAndSettle();
      expect(find.text(said), findsOneWidget);
      final old = channel;
      await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
      await tester.tap(find.text('Try again')); // before the screen is drawn again
      expect((channels.length, old.closed, channel.closed), (2, true, false));
      await tester.pump();
      expect(find.text('Opening your records…'), findsOneWidget);
      expect(find.text("Sanguity couldn't open"), findsNothing);

      old.ready(); // late words of the engine that was given up
      old.say({'event': 'failed', 'said': 'Too late.'});
      await tester.pump();
      expect(find.text('Opening your records…'), findsOneWidget);
      expect(channel.sent, isEmpty);

      await opened(tester, ['Zoë']);
      expect(find.text('Records kept on this phone'), findsOneWidget);
      expect(find.text('Zoë'), findsOneWidget);
      expect(channels, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      expect(channel.closed, isTrue);
    });

    for (final brightness in Brightness.values) {
      testWidgets('"$said", ${brightness.name}, text at 200%: Try again can be reached, and everyone can use it', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await open(tester, brightness: brightness, text: 2);
        await fail(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull); // an overflow is one
        // The tests' letters are twice as wide as a phone's, so here it's below the words' end: scrolled to
        await tester.ensureVisible(find.text('Try again'));
        await tester.pump();
        expect(find.widgetWithText(FilledButton, 'Try again').hitTestable(), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      });
    }
  }

  testWidgets('no profile: it asks for a name', (tester) async {
    await open(tester);
    await opened(tester, []);
    expect(find.text('Who are these records for?'), findsOneWidget);
    expect(field(tester).decoration!.labelText, 'Name');
    expect(find.widgetWithText(FilledButton, 'Start'), findsOneWidget);
    expect(find.text('Records kept on this phone'), findsNothing);
  });

  testWidgets("the keyboard is a name's: capitals, nothing corrected, suggested, filled in or learned", (tester) async {
    await open(tester);
    await opened(tester, []);
    await tester.showKeyboard(find.byType(TextField));
    final keyboard = tester.testTextInput.setClientArgs!;
    expect(keyboard['textCapitalization'], 'TextCapitalization.words');
    expect(keyboard['autocorrect'], isFalse);
    expect(keyboard['enableSuggestions'], isFalse);
    expect(keyboard['enableIMEPersonalizedLearning'], isFalse);
    expect(keyboard['autofill'], isNull); // the phone's autofill service isn't told of the field
    expect(keyboard['inputAction'], 'TextInputAction.done');
  });

  testWidgets("profiles: each one's name", (tester) async {
    await open(tester);
    await opened(tester, ['Zoë 🌻', 'نور']);
    expect(find.text('Records kept on this phone'), findsOneWidget);
    expect(find.text('Zoë 🌻'), findsOneWidget);
    expect(find.text('نور'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  for (final done in ['Start', 'the keyboard']) {
    testWidgets('$done makes the profile with the name as typed, and shows it', (tester) async {
      await open(tester);
      await opened(tester, []);
      await tester.enterText(find.byType(TextField), 'Zoë');
      done == 'Start'
          ? await tester.tap(find.text('Start'))
          : await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(posted(), [('/api/profiles', '{"name":"ZoÃ«"}')]); // UTF-8, byte by byte
      await answer(tester, 200, {'id': 1});
      await answer(tester, 200, kept(['Zoë']));
      expect(find.text('Records kept on this phone'), findsOneWidget);
      expect(find.text('Zoë'), findsOneWidget);
    });
  }

  testWidgets('a refusal is under the field, what was typed stays, and it can be tried again', (tester) async {
    await open(tester);
    await opened(tester, []);
    await tester.enterText(find.byType(TextField), long);
    await tester.tap(find.text('Start'));
    await tester.pump();
    await answer(tester, 400, {'detail': refusal});
    expect(find.descendant(of: find.byType(TextField), matching: find.text(refusal)), findsOneWidget);
    expect(field(tester).controller!.text, long);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(posted(), hasLength(2));
    expect(find.text(refusal), findsNothing); // not beside a try that is still going on
  });

  testWidgets('two quick taps on Start make one profile, and it stays off until the answer', (tester) async {
    await open(tester);
    await opened(tester, []);
    await tester.enterText(find.byType(TextField), 'Ben');
    await tester.tap(find.text('Start'));
    await tester.tap(find.text('Start')); // before the screen is drawn again
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(posted(), hasLength(1));
    expect(button(tester).enabled, isFalse);
    expect(field(tester).readOnly, isTrue);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(posted(), hasLength(1));
    await answer(tester, 200, {'id': 1}); // made, but the names are still being asked for
    expect(button(tester).enabled, isFalse);
  });

  testWidgets('a screen that is closed while it waits says nothing', (tester) async {
    await open(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    for (final text in [1.0, 2.0]) {
      for (final MapEntry(key: name, value: reach) in states.entries) {
        testWidgets('$name, ${brightness.name}, text at ${text * 100}%: it fits, and everyone can use it', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await open(tester, brightness: brightness, text: text);
          await reach(tester);
          expect(tester.takeException(), isNull); // an overflow is one
          for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
            expect(text.didExceedMaxLines, isFalse, reason: text.text.toPlainText()); // nor is any text cut short
          }
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
    }
  }
}
