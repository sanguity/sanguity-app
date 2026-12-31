import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/screens/page.dart' show Late;
import 'package:sanguity_app/screens/question.dart';

/// A phone of 360×640, in light or dark, with text at [text] times its size.
void smallPhone(WidgetTester tester, {Brightness brightness = Brightness.light, double text = 1}) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(360, 640);
  tester.platformDispatcher
    ..platformBrightnessTestValue = brightness
    ..textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// [screen] by itself, as the app shows it.
Widget alone(Widget screen) => MaterialApp(theme: Look.light.theme, darkTheme: Look.dark.theme, home: screen);

/// What can be tapped and is under 48 by 48, Android's least; an iPhone's 44 is less. Each is scrolled into view and
/// measured there, so that none is taken for smaller than it is. Flutter's own check isn't used: it passes whatever
/// touches the screen's edge, and measures what's half scrolled away as it is then.
Future<List<String>> tooSmall(WidgetTester tester) async {
  final owner = tester.binding.renderViews.single.owner!.semanticsOwner!, seen = <int>{}, found = <String>[];
  List<SemanticsNode> targets() {
    final all = <SemanticsNode>[];
    bool look(SemanticsNode node) {
      final its = node.getSemanticsData();
      final taps = its.hasAction(SemanticsAction.tap) || its.hasAction(SemanticsAction.longPress);
      // (What a sheet leaves of the page isn't there to be tapped: each has its own Cancel or Close)
      final isTarget = !its.flagsCollection.isLink && its.label != 'Scrim';
      if (taps && !node.isMergedIntoParent && isTarget) all.add(node);
      node.visitChildren(look);
      return true;
    }

    look(owner.rootSemanticsNode!);
    return all;
  }

  // One at a time, as scrolling can bring new ones
  while (true) {
    final next = targets().where((node) => !seen.contains(node.id)).firstOrNull;
    if (next == null) return found;
    seen.add(next.id);
    owner.performAction(next.id, SemanticsAction.showOnScreen);
    await tester.pumpAndSettle();
    final shown = targets().where((node) => node.id == next.id).firstOrNull;
    if (shown == null) continue; // it went as others came
    var its = shown.rect;
    for (SemanticsNode? node = shown; node != null; node = node.parent) {
      if (node.transform case final transform?) its = MatrixUtils.transformRect(transform, its);
    }
    final size = its.size / tester.view.devicePixelRatio;
    if (size.width < 47.99 || size.height < 47.99) found.add('Too small to tap: $size, ${shown.label}${shown.tooltip}');
  }
}

extension Reads on WidgetTester {
  /// Reads a question as a person does, before [what] in it is tapped: what loses something takes no tap in its first second.
  Future<void> reads(Finder what) async {
    final late = find.descendant(of: find.byType(Question), matching: find.byType(Late));
    if (find.descendant(of: late, matching: what).evaluate().isEmpty) return;
    await pump(justNow);
    await pump();
  }
}

extension Stops on WidgetTester {
  /// The phone stops the app for that long: the clock goes on, and what was due meanwhile comes once it runs again.
  void stops(Duration time) => (binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(time);
}

/// It fits, no text is cut short, everything can be scrolled to, and Flutter's guidelines hold all the way down. [cut] is a
/// field's name that may be cut short here: the tests' letters are twice as wide as a phone's.
Future<void> everyoneCanUseIt(WidgetTester tester, {required String last, String? cut}) async {
  await tester.reads(find.text(last));
  final semantics = tester.ensureSemantics();
  Future<void> look() async {
    expect(tester.takeException(), isNull); // an overflow is one
    for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
      final said = text.text.toPlainText();
      // (the test's own letters are wider than any; today_card_test looks at the greeting in the app's)
      if (said != cut && !said.startsWith(RegExp('Good (morning|afternoon|evening), '))) {
        expect(text.didExceedMaxLines, isFalse, reason: said);
      }
    }
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  try {
    await look();
    await tester.ensureVisible(find.text(last));
    await tester.pumpAndSettle();
    expect(find.text(last).hitTestable(), findsOneWidget);
    await look();
    expect(await tooSmall(tester), isEmpty);
  } finally {
    semantics.dispose();
  }
}

/// One test for each of light and dark, and text at 100% and 200%. [show] puts the screen up.
void everyoneCanUse(
  String name, {
  required String last,
  String? cut,
  required Future<void> Function(WidgetTester) show,
}) {
  for (final brightness in Brightness.values) {
    for (final text in [1.0, 2.0]) {
      testWidgets('$name, ${brightness.name}, text at ${text * 100}%: it fits, and everyone can use it', (
        tester,
      ) async {
        smallPhone(tester, brightness: brightness, text: text);
        await show(tester);
        await tester.pumpAndSettle();
        expect(Theme.of(tester.element(find.text(last))).brightness, brightness);
        await everyoneCanUseIt(tester, last: last, cut: cut);
      });
    }
  }
}

/// The app's own letters, which a test has only once they're loaded, and then for the rest of its file.
Future<void> realLetters() async {
  for (final name in ['Inter', 'InterExt', 'SourceSerif4']) {
    await (FontLoader(name)..addFont(rootBundle.load('assets/fonts/$name.ttf'))).load();
  }
}

/// The words on the screen that go on on the next line in their middle, as one wider than the line does. (A word can break after
/// its hyphen or its slash.)
List<String> torn(WidgetTester tester) => [
  for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText)))
    for (final word in RegExp(r'[^\s\u00a0\u200b\u2060/–-]+').allMatches(text.text.toPlainText()))
      if (text
              .getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end))
              .map((it) => it.top.round())
              .toSet()
              .length >
          1)
        '${word[0]} in ${text.text.toPlainText()}',
];
