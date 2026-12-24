import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/look.dart';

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

/// Android's 48 by 48, which is more than an iPhone's 44. Flutter's own calls a button too small when it's half scrolled
/// away.
class _TapTargets extends MinimumTapTargetGuideline {
  const _TapTargets() : super(size: const Size.square(48), link: 'developer.android.com');

  @override
  bool shouldSkipNode(SemanticsNode node) {
    final seen = node.parentPaintClipRect, its = node.rect;
    return super.shouldSkipNode(node) || seen != null && (its.top <= seen.top || its.bottom >= seen.bottom);
  }
}

/// It fits, no text is cut short, everything can be scrolled to, and Flutter's guidelines hold all the way down. [cut] is a
/// field's name that may be cut short here: the tests' letters are twice as wide as a phone's.
Future<void> everyoneCanUseIt(WidgetTester tester, {required String last, String? cut}) async {
  final semantics = tester.ensureSemantics();
  Future<void> look() async {
    expect(tester.takeException(), isNull); // an overflow is one
    for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
      final said = text.text.toPlainText();
      if (said != cut) expect(text.didExceedMaxLines, isFalse, reason: said);
    }
    await expectLater(tester, meetsGuideline(const _TapTargets()));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  await look();
  await tester.ensureVisible(find.text(last));
  await tester.pumpAndSettle();
  expect(find.text(last).hitTestable(), findsOneWidget);
  await look();
  semantics.dispose();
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
  for (final name in ['Inter', 'InterExt']) {
    await (FontLoader(name)..addFont(rootBundle.load('assets/fonts/$name.ttf'))).load();
  }
}
