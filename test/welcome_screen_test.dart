import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/screens/welcome_screen.dart';

import 'small_phone.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenbergerdorff of Lower Slaughter'; // 85 letters
const refusal = 'Profile names are 1 to 80 characters.';

void main() {
  late List<String> started;
  late Completer<String?> answer;
  late int backups;

  Future<void> show(WidgetTester tester) async {
    started = [];
    backups = 0;
    answer = Completer();
    await tester.pumpWidget(
      alone(
        WelcomeScreen(
          start: (name) {
            started.add(name);
            return answer.future;
          },
          useBackup: () => backups++,
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
  }

  TextField field(WidgetTester tester) => tester.widget(find.byType(TextField));
  bool on(WidgetTester tester, Type button) => (tester.widget(find.byType(button)) as ButtonStyleButton).enabled;

  testWidgets('what it says', (tester) async {
    await show(tester);
    for (final text in [
      'Welcome to Sanguity',
      'Everything you add stays on this phone.',
      "If you lose the phone or remove the app, your records are gone unless you've saved a backup.",
      "Sanguity helps you keep track. It doesn't replace your doctor.",
      'Who are these records for?',
      'Name',
      'Start',
      'I have a backup',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets("the keyboard is a name's: capitals, nothing corrected, suggested, filled in or learned", (tester) async {
    await show(tester);
    await tester.showKeyboard(find.byType(TextField));
    final keyboard = tester.testTextInput.setClientArgs!;
    expect(keyboard['textCapitalization'], 'TextCapitalization.words');
    expect(keyboard['autocorrect'], isFalse);
    expect(keyboard['enableSuggestions'], isFalse);
    expect(keyboard['enableIMEPersonalizedLearning'], isFalse);
    expect(keyboard['autofill'], isNull); // the phone's autofill service isn't told of the field
    expect(keyboard['inputAction'], 'TextInputAction.done');
  });

  testWidgets('with the keyboard up on a small phone, Start is above it', (tester) async {
    smallPhone(tester);
    await show(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(FilledButton)).dy, lessThanOrEqualTo(340));
  });

  for (final done in ['Start', 'the keyboard']) {
    testWidgets('$done hands over the name as typed, once, and everything is off until the answer', (tester) async {
      await show(tester);
      await tester.enterText(find.byType(TextField), 'Zoë 🌻');
      done == 'Start' ? await tap(tester, 'Start') : await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.text('Start')); // before the screen is drawn again
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(started, ['Zoë 🌻']);
      expect([on(tester, FilledButton), on(tester, OutlinedButton), field(tester).readOnly], [false, false, true]);
    });
  }

  testWidgets('a refusal is under the field, what was typed stays, and it can be tried again', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextField), long);
    await tap(tester, 'Start');
    answer.complete(refusal);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(TextField), matching: find.text(refusal)), findsOneWidget);
    expect(field(tester).controller!.text, long);
    answer = Completer();
    await tap(tester, 'Start');
    await tester.pump();
    expect(started, [long, long]);
    expect(find.text(refusal), findsNothing); // not beside a try that is still going on
  });

  testWidgets('"I have a backup" asks for it', (tester) async {
    await show(tester);
    await tap(tester, 'I have a backup');
    expect([backups, started], [1, isEmpty]);
  });

  testWidgets('a screen that is closed while it waits says nothing', (tester) async {
    await show(tester);
    await tap(tester, 'Start');
    await tester.pumpWidget(const SizedBox());
    answer.complete(refusal);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  everyoneCanUse('Welcome', last: 'I have a backup', show: show);
  everyoneCanUse(
    'a refused name',
    last: 'I have a backup',
    show: (tester) async {
      await show(tester);
      await tester.enterText(find.byType(TextField), long);
      await tap(tester, 'Start');
      answer.complete(brokeSaid); // the longest words there are
    },
  );
}
