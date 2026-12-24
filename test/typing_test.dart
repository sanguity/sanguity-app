import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../integration_test/around.dart';
import 'small_phone.dart';

/// The tests on simulated phones type by this, and there what's typed doesn't always land.
void main() {
  testWidgets("what didn't land, or was taken out again, is typed again", (tester) async {
    final field = TextEditingController();
    addTearDown(field.dispose);
    var lost = 0;
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: TextField(
            controller: field,
            onChanged: (text) {
              if (text.isEmpty || ++lost > 2) return;
              Future.delayed(const Duration(milliseconds: 300), field.clear); // the phone's own word comes later
            },
          ),
        ),
      ),
    );
    final said = <String?>[], prints = debugPrint;
    debugPrint = (line, {wrapWidth}) => said.add(line);
    try {
      await tester.typeIn(find.byType(TextField), 'some words');
    } finally {
      debugPrint = prints;
    }
    expect([field.text, lost], ['some words', 3]);
    expect(said, ['typed again, try 2', 'typed again, try 3']); // not what
  });

  testWidgets('one that never lands fails, without what was typed', (tester) async {
    final field = TextEditingController();
    addTearDown(field.dispose);
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: TextField(controller: field, onChanged: (_) => field.clear()),
        ),
      ),
    );
    Object? failed;
    try {
      await tester.typeIn(find.byType(TextField), password);
    } on TestFailure catch (failure) {
      failed = failure;
    }
    expect('$failed'.contains('never landed') && !'$failed'.contains(password), isTrue);
  });

  testWidgets('what is typed lands also where the phone took the keyboard away', (tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TextField(controller: text)),
      ),
    );
    final field = find.byType(TextField);
    await tester.showKeyboard(field);
    // What Flutter hears from an iPhone then
    final client = tester.testTextInput.log.lastWhere((call) => call.method == 'TextInput.setClient').arguments[0];
    final closed = SystemChannels.textInput.codec.encodeMethodCall(
      MethodCall('TextInputClient.onConnectionClosed', [client]),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(SystemChannels.textInput.name, closed, (_) {});
    await tester.pump();

    await tester.enterText(field, 'words');
    expect(text.text, ''); // so it's as on the phone: typed, and lost without a word
    await tester.typeIn(field, 'words');
    expect(text.text, 'words');
  });
}
