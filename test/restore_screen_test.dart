import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/restore_screen.dart';

import 'small_phone.dart';

void main() {
  late List<String> used;
  late Completer<void> answer;
  late Future<bool> Function() pick;

  /// Over another page, as the app shows it.
  Future<void> show(WidgetTester tester) async {
    used = [];
    answer = Completer();
    pick = () async => true;
    await tester.pumpWidget(alone(const Scaffold(body: Text('Under it'))));
    unawaited(
      Navigator.of(tester.element(find.text('Under it'))).push(
        MaterialPageRoute<void>(
          builder: (_) => RestoreScreen(
            pickFile: () => pick(),
            useBackup: (words) {
              used.add(words);
              return answer.future;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> picked(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Choose the file'));
    await tester.pump();
    await tester.tap(find.text('Choose the file'));
    await tester.pumpAndSettle();
  }

  Future<void> bring(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(TextField), words);
    await tester.ensureVisible(find.text('Bring them back'));
    await tester.pump();
    await tester.tap(find.text('Bring them back'));
    await tester.pump();
  }

  testWidgets('the file first, then the words as typed, once; when it is done the screen goes', (tester) async {
    await show(tester);
    expect(find.byType(TextField), findsNothing);
    await picked(tester);
    await bring(tester, '1. Apple, pear');
    await tester.tap(find.text('Bring them back'));
    await tester.binding.handlePopRoute(); // Back does nothing meanwhile
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bringing back your records…'), findsOneWidget);
    expect(used, ['1. Apple, pear']);
    answer.complete();
    await tester.pumpAndSettle();
    expect([find.text('Under it').evaluate().length, find.byType(RestoreScreen).evaluate()], [1, isEmpty]);
  });

  testWidgets('cancelled, or not read: no field yet, and the words why', (tester) async {
    await show(tester);
    pick = () async => false;
    await picked(tester);
    expect(find.byType(TextField), findsNothing);
    pick = () async => throw PhoneFailed(pickSaid);
    await picked(tester);
    expect([find.text(pickSaid).evaluate().length, find.byType(TextField).evaluate()], [1, isEmpty]);
  });

  for (final (what, error, stays) in [
    ('words', EngineRefused(400, 'Said.', 'words'), true),
    ('busy', EngineRefused(409, 'Said.', 'busy'), true),
    ('too little room', EngineRefused(507, 'Said.'), true),
    ('file', EngineRefused(400, 'Said.', 'file'), false),
    ('newer', EngineRefused(400, 'Said.', 'newer'), false),
    ('something broke', EngineRefused(500, 'Said.'), false),
    ('its keys were not kept', PhoneFailed('Said.'), false),
  ]) {
    testWidgets('refused ($what): said, the words stay, and the file ${stays ? 'too' : 'is chosen again'}', (tester) async {
      await show(tester);
      await picked(tester);
      await bring(tester, 'apple pear');
      answer.completeError(error);
      await tester.pumpAndSettle();
      expect(find.text('Said.'), findsOneWidget);
      expect(find.byType(TextField), stays ? findsOneWidget : findsNothing);
      if (!stays) await picked(tester);
      expect(find.text('apple pear'), findsOneWidget);
      expect(find.text('Said.'), stays ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('the keyboard learns, corrects and suggests nothing', (tester) async {
    await show(tester);
    await picked(tester);
    await tester.showKeyboard(find.byType(TextField));
    final keyboard = tester.testTextInput.setClientArgs!;
    for (final what in ['autocorrect', 'enableSuggestions', 'enableIMEPersonalizedLearning']) {
      expect(keyboard[what], isFalse, reason: what);
    }
    expect(keyboard['autofill'], isNull);
  });

  everyoneCanUse(
    'the restore',
    last: 'Bring them back',
    cut: 'Recovery phrase',
    show: (tester) async {
      await show(tester);
      await picked(tester);
      await bring(tester, 'apple pear');
      answer.completeError(EngineRefused(400, brokeSaid, 'words'));
    },
  );
}
