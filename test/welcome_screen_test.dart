import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/logo.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/screens/page.dart' show Wrong;
import 'package:sanguity_app/screens/welcome_screen.dart';

import 'small_phone.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenbergerdorff of Lower Slaughter'; // 85 letters
const refusal = 'Type a name.';
const asks = "What's your first name?", foot = 'Not medical advice';

void main() {
  late List<String> started;
  late Completer<String?> answer;
  late int backups, looks;

  Future<void> show(WidgetTester tester) async {
    started = [];
    backups = looks = 0;
    answer = Completer();
    await tester.pumpWidget(
      alone(
        WelcomeScreen(
          start: (name) {
            started.add(name);
            return answer.future;
          },
          lookAround: () => looks++,
          useBackup: () => backups++,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
  }

  testWidgets('opens before the page has any height, as on an iPhone that is just starting it', (tester) async {
    tester.view.physicalSize = Size.zero;
    addTearDown(tester.view.reset);
    await show(tester);
    expect(tester.takeException(), isNull);
    tester.view.reset();
    await tester.pumpAndSettle();
    expect(find.byType(Logo), findsOneWidget);
  });

  /// The page for the name.
  Future<void> toName(WidgetTester tester) async {
    await show(tester);
    await tap(tester, 'Get started');
    await tester.pumpAndSettle();
  }

  bool there(String text) => find.text(text).evaluate().isNotEmpty;
  TextField field(WidgetTester tester) => tester.widget(find.byType(TextField));
  bool isOn(WidgetTester tester) => (tester.widget(find.byType(FilledButton)) as ButtonStyleButton).enabled;

  group('the first page', () {
    testWidgets('what it says, and nothing is asked yet', (tester) async {
      await show(tester);
      for (final text in [firstSaid, staysSaid, 'Get started', 'Look around first', 'I have a backup', foot]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(
        [firstSaid.replaceAll('\n', ' '), staysSaid],
        ['Your health, in one place.', 'It stays on this phone, and only there.'],
      );
      expect([find.byType(TextField).evaluate(), tester.testTextInput.isVisible], [isEmpty, false]);
    });

    testWidgets('a screen reader reads each thing once, in order', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester);
      expect(
        [for (final it in tester.semantics.simulatedAccessibilityTraversal()) it.label],
        [
          'Sanguity',
          'Your health, in one place.',
          staysSaid,
          'Get started',
          'Look around first',
          'I have a backup',
          foot,
        ],
      );
      semantics.dispose();
    });

    for (final policy in ['# Privacy policy\n\nYour records stay.\n', null]) {
      testWidgets('${policy == null ? 'no privacy policy' : 'a privacy policy'} in this app', (tester) async {
        await tester.pumpWidget(
          alone(
            DefaultAssetBundle(
              bundle: _Policy(policy),
              child: WelcomeScreen(start: (_) async => null, lookAround: () {}, useBackup: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect([there('Privacy'), there(foot)], [policy != null, true]);
        if (policy == null) return;
        await tap(tester, 'Privacy');
        await tester.pumpAndSettle();
        expect(there('Your records stay.'), isTrue);
      });
    }

    testWidgets('"I have a backup" asks for it', (tester) async {
      await show(tester);
      await tap(tester, 'I have a backup');
      expect([backups, started], [1, isEmpty]);
    });

    testWidgets('"Look around first" asks for those, and what came between is said over the buttons', (tester) async {
      await show(tester);
      await tap(tester, 'Look around first');
      expect([looks, backups, started], [1, 0, isEmpty]);
      await tester.pumpWidget(
        alone(WelcomeScreen(start: (_) async => null, lookAround: () {}, useBackup: () {}, said: 'It broke.')),
      );
      expect(tester.getBottomLeft(find.text('It broke.')).dy, lessThan(tester.getTopLeft(find.text('Get started')).dy));
    });

    testWidgets('two quick taps on "Get started" open one page, and one beside it opens nothing else', (tester) async {
      await show(tester);
      await tester.tap(find.text('Get started'));
      await tester.tap(find.text('Get started'));
      await tester.tap(find.text('Look around first'));
      await tester.tap(find.text('I have a backup'));
      await tester.pumpAndSettle();
      expect([there(asks), backups, looks], [true, 0, 0]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect([there(asks), there('Get started')], [false, true]);
    });

    testWidgets('with less motion the page for the name is there at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(tester);
      await tester.tap(find.text('Get started'));
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(find.byType(Scaffold).last), Offset.zero);
    });
  });

  group('the name', () {
    testWidgets('the keyboard is open, and it says that it can be a nickname', (tester) async {
      await toName(tester);
      expect([there(asks), there('It can be a nickname.'), there('First name'), there('Go on')], everyElement(isTrue));
      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets("the keyboard is a name's: capitals, nothing corrected, suggested, filled in or learned", (
      tester,
    ) async {
      await toName(tester);
      final keyboard = tester.testTextInput.setClientArgs!;
      expect(keyboard['textCapitalization'], 'TextCapitalization.words');
      expect(keyboard['autocorrect'], isFalse);
      expect(keyboard['enableSuggestions'], isFalse);
      expect(keyboard['enableIMEPersonalizedLearning'], isFalse);
      expect(keyboard['autofill'], isNull); // the phone's autofill service isn't told of the field
      expect(keyboard['inputAction'], 'TextInputAction.done');
    });

    for (final text in [1.0, 2.0]) {
      testWidgets('with the keyboard up on a small phone, text at ${text * 100}%, Go on is above it', (tester) async {
        smallPhone(tester, text: text);
        await toName(tester);
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Zoë');
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(find.byType(FilledButton)).dy, lessThanOrEqualTo(340));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Back returns, and what was typed is there the next time', (tester) async {
      await toName(tester);
      await tester.enterText(find.byType(TextField), 'Zo');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect([there(asks), there('Get started'), tester.testTextInput.isVisible], [false, true, false]);
      await tap(tester, 'Get started');
      await tester.pumpAndSettle();
      expect([field(tester).controller!.text, started], ['Zo', isEmpty]);
      final arrow = tester.getCenter(find.byTooltip('Back'));
      await tester.tapAt(arrow);
      await tester.tapAt(arrow); // twice is once: the first page is the last one there is
      await tester.pumpAndSettle();
      expect([there(asks), there('Get started')], [false, true]);
    });

    for (final done in ['Go on', 'the keyboard']) {
      testWidgets('$done hands over the name as typed, once, and everything is off until the answer', (tester) async {
        await toName(tester);
        await tester.enterText(find.byType(TextField), 'Zoë 🌻');
        await tester.pumpAndSettle();
        done == 'Go on' ? await tap(tester, 'Go on') : await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.tap(find.text('Go on')); // before the screen is drawn again
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(started, ['Zoë 🌻']);
        expect([isOn(tester), field(tester).readOnly], [false, true]);
        await tester.binding.handlePopRoute(); // Back does nothing meanwhile, nor does the arrow
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(there(asks), isTrue);
      });
    }

    testWidgets('a refusal is under the field, what was typed stays, and it can be tried again', (tester) async {
      await toName(tester);
      await tester.enterText(find.byType(TextField), long);
      await tap(tester, 'Go on');
      answer.complete(refusal);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(TextField), matching: find.text(refusal)), findsOneWidget);
      expect(field(tester).controller!.text, long);
      answer = Completer();
      await tap(tester, 'Go on');
      await tester.pump();
      expect(started, [long, long]);
      expect(find.text(refusal), findsNothing); // not beside a try that is still going on
    });

    for (final text in [1.0, 2.0]) {
      testWidgets('refused with the keyboard up, text at ${text * 100}%: why, and Go on, are above it', (tester) async {
        smallPhone(tester, text: text);
        await toName(tester);
        const keyboard = FakeViewPadding(bottom: 300);
        tester.view.viewInsets = keyboard;
        await tester.pumpAndSettle();
        void inSight() {
          expect(find.text(refusal).hitTestable(), findsOneWidget);
          expect(tester.getTopLeft(find.text(refusal)).dy, greaterThanOrEqualTo(kToolbarHeight));
          expect(tester.getBottomLeft(find.byType(FilledButton)).dy, lessThanOrEqualTo(340));
        }

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        answer.complete(refusal);
        await tester.pumpAndSettle();
        inSight();
        // It goes while the name is on its way, on a phone, and comes back after the answer
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        tester.view.viewInsets = keyboard;
        await tester.pumpAndSettle();
        inSight();
      });
    }

    testWidgets('a refusal is news to a screen reader as it comes', (tester) async {
      final semantics = tester.ensureSemantics();
      await toName(tester);
      await tap(tester, 'Go on');
      answer.complete(refusal);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(Wrong), matching: find.text(refusal)), findsOneWidget);
      expect(tester.getSemantics(find.text(refusal)), isSemantics(isLiveRegion: true, label: refusal));
      semantics.dispose();
    });

    testWidgets('refused, and Back: a backup can be picked instead', (tester) async {
      await toName(tester);
      await tap(tester, 'Go on');
      answer.complete(refusal);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tap(tester, 'I have a backup');
      expect(backups, 1);
    });

    testWidgets("it goes with the first page, whatever comes in that one's place", (tester) async {
      await toName(tester);
      await tester.pumpWidget(alone(const Text('Another')));
      await tester.pumpAndSettle();
      expect([there(asks), there('Another')], [false, true]);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('closed while it waits, it says nothing', (tester) async {
      await toName(tester);
      await tap(tester, 'Go on');
      await tester.pumpWidget(const SizedBox());
      answer.complete(refusal);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the logo', () {
    testWidgets('is the drop in its own colour, with its line and its dot', (tester) async {
      await show(tester);
      expect(tester.getTopLeft(find.byType(Logo)).dx, tester.getTopLeft(find.text(firstSaid)).dx);
      expect(
        find.byType(Logo),
        paints
          ..path(color: Look.light.brand)
          ..path(color: Look.onBrand, style: PaintingStyle.stroke)
          ..circle(color: Look.onBrand),
      );
    });

    test("is drawn by the numbers of assets/icons/drop.svg: if those change, so does lib/logo.dart", () {
      final its = File('assets/icons/drop.svg').readAsStringSync();
      expect(its, contains('d="M32 7C35.5 14 53 24.5 53 38.5a21 21 0 0 1-42 0C11 24.5 28.5 14 32 7Z"'));
      expect(its, contains('d="M19 43h5l4.5-9 5 15 4-9h6.5"'));
      expect(its, contains('stroke-width="3.6"'));
      expect(its, contains('<circle cx="44" cy="40" r="3.4"'));
    });
  });

  everyoneCanUse('the first page', last: foot, show: show);
  everyoneCanUse('the page for the name', last: 'Go on', show: toName);
  everyoneCanUse(
    'a refused name',
    last: 'Go on',
    show: (tester) async {
      await toName(tester);
      await tester.enterText(find.byType(TextField), long);
      await tap(tester, 'Go on');
      answer.complete(brokeSaid); // the longest words there are
    },
  );

  group("in the app's own letters", () {
    setUpAll(realLetters);

    for (final text in [1.0, 2.0]) {
      testWidgets('nothing on the two pages is torn, and the large words take two lines, text at ${text * 100}%', (
        tester,
      ) async {
        smallPhone(tester, text: text);
        await show(tester);
        expect(torn(tester), isEmpty);
        final words = tester.widget<Text>(find.text(firstSaid)).style!;
        final line = words.fontSize! * text * words.height!;
        expect((tester.getSize(find.text(firstSaid)).height / line).round(), 2);
        await tap(tester, 'Get started');
        await tester.pumpAndSettle();
        expect(torn(tester), isEmpty);
      });
    }
  });

  group('where a hospital can be found', () {
    late int finds;
    Future<void> shows(WidgetTester tester) async {
      finds = looks = backups = 0;
      await tester.pumpWidget(
        alone(
          WelcomeScreen(
            start: (_) async => null,
            lookAround: () => looks++,
            useBackup: () => backups++,
            findHospital: (_) => finds++,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('that comes first, and nothing says that the app never connects', (tester) async {
      final semantics = tester.ensureSemantics();
      await shows(tester);
      expect(
        [for (final it in tester.semantics.simulatedAccessibilityTraversal()) it.label],
        [
          ...['Sanguity', 'Your health, in one place.', 'Your records stay on this phone.', 'Find my hospital'],
          ...['Start another way', 'Look around first', 'I have a backup', foot],
        ],
      );
      await tap(tester, 'Find my hospital');
      await tap(tester, 'I have a backup');
      expect([finds, backups, looks], [1, 1, 0]);
      semantics.dispose();
    });

    testWidgets('"Start another way" asks for the name, as "Get started" does without it', (tester) async {
      await shows(tester);
      await tap(tester, 'Start another way');
      await tester.pumpAndSettle();
      expect(there(asks), isTrue);
    });

    everyoneCanUse('the first page with hospitals', last: foot, show: shows);
  });
}

/// The app's own files, with this policy among them, or none.
class _Policy extends CachingAssetBundle {
  _Policy(this.policy);
  final String? policy;

  @override
  Future<ByteData> load(String key) async => key == 'assets/privacy-policy.md'
      ? ByteData.sublistView(utf8.encode(policy ?? (throw FlutterError('There is no $key'))))
      : rootBundle.load(key);
}
