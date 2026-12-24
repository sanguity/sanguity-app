/// typeIn, which the tests on simulated phones type with (integration_test/around.dart).
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../integration_test/around.dart';

void main() {
  testWidgets('what is typed lands also where the phone took the keyboard away', (tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TextField(controller: text))));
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
