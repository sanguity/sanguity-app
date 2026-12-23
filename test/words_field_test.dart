import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/words_field.dart';

void main() {
  final both = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});

  /// Everything a person may try to get the text out of the field, a screen reader's own actions too; what the clipboard
  /// got, and what was offered.
  Future<(List<Object?>, Set<String>)> copying(
    WidgetTester tester,
    Widget Function(TextEditingController) field,
  ) async {
    final clipboard = <Object?>[], menu = <String>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
      if (call.method == 'Clipboard.hasStrings') return {'value': true};
      return null;
    });
    final text = TextEditingController(text: 'apple');
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(100), child: field(text)),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    text.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await tester.pumpAndSettle();
    for (final said in ['Copy', 'Cut', 'Paste', 'Share...', 'Look Up', 'Search Web']) {
      if (find.text(said).evaluate().isNotEmpty) menu.add(said);
    }
    final semantics = tester.ensureSemantics();
    for (final action in [SemanticsAction.copy, SemanticsAction.cut]) {
      text.value = const TextEditingValue(text: 'apple', selection: TextSelection(baseOffset: 0, extentOffset: 5));
      await tester.pumpAndSettle();
      final node = tester.getSemantics(find.byType(EditableText));
      if (!node.getSemanticsData().hasAction(action)) continue;
      menu.add('$action');
      node.owner!.performAction(node.id, action);
      await tester.pumpAndSettle();
    }
    semantics.dispose();
    text.text = 'apple';
    final command = defaultTargetPlatform == TargetPlatform.iOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    for (final key in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyX]) {
      text.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
      await tester.sendKeyDownEvent(command);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(command);
      await tester.pump();
    }
    return (clipboard, menu);
  }

  testWidgets('the words can be pasted, never copied, cut or shared', (tester) async {
    final (clipboard, menu) = await copying(tester, (text) => WordsField(label: 'Words', controller: text));
    expect(
      [clipboard, menu],
      [
        isEmpty,
        {'Paste'},
      ],
    );
    expect(find.text('apple'), findsOneWidget);
  }, variant: both);

  testWidgets('(from any other field they can be copied, so the test above would see it)', (tester) async {
    final (clipboard, menu) = await copying(tester, (text) => TextField(controller: text));
    expect(clipboard, isNotEmpty);
    expect(menu, containsAll(['Copy', 'Cut', 'Paste', '${SemanticsAction.copy}', '${SemanticsAction.cut}']));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
