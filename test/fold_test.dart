import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/motion.dart';
import 'package:sanguity_app/screens/fold.dart';

import 'small_phone.dart';

void main() {
  setUpAll(realLetters);
  const inIt = 'Hemoglobin carries oxygen.';

  Future<void> show(
    WidgetTester tester, {
    bool isOpen = false,
    bool staysOpen = false,
    String? under,
    double before = 0,
  }) => tester.pumpWidget(
    alone(
      Scaffold(
        body: ListView(
          children: [
            SizedBox(height: before),
            Fold(
              'What is this test?',
              isOpen: isOpen,
              staysOpen: staysOpen,
              under: under,
              child: (_) => const Text(inIt),
            ),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    ),
  );

  final title = find.text('What is this test?');
  double high(WidgetTester tester) => tester.getSize(find.byType(Fold)).height;

  testWidgets('a tap on its line opens it, and another closes it', (tester) async {
    smallPhone(tester);
    await show(tester, under: 'In general');
    expect(find.text('In general'), findsOneWidget);
    expect(find.text(inIt), findsNothing);
    final closed = high(tester);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text(inIt).hitTestable(), findsOneWidget);
    expect(high(tester), greaterThan(closed));
    await tester.tap(find.text('In general'));
    await tester.pumpAndSettle();
    expect(find.text(inIt), findsNothing);
    expect(high(tester), closed);
  });

  testWidgets('open to begin with where it has to be; a tap closes it all the same', (tester) async {
    smallPhone(tester);
    await show(tester, isOpen: true);
    expect(find.text(inIt).hitTestable(), findsOneWidget);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text(inIt), findsNothing);
  });

  testWidgets('opened from outside it is all there at once, for what is in it to be brought into sight; and it is not '
      'closed from there', (tester) async {
    smallPhone(tester);
    await show(tester);
    await show(tester, isOpen: true);
    final now = high(tester);
    expect(tester.getBottomLeft(find.text(inIt)).dy, lessThanOrEqualTo(tester.getBottomLeft(find.byType(Fold)).dy));
    await tester.pumpAndSettle();
    expect(high(tester), now);
    await show(tester);
    await tester.pumpAndSettle();
    expect(find.text(inIt), findsOneWidget);
  });

  testWidgets('while something in it has to be seen it is open, with nothing to close it by; then it can be closed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    smallPhone(tester);
    await show(tester);
    await show(tester, staysOpen: true);
    expect(tester.getSemantics(title), isSemantics(isHeader: true, isButton: false, hasExpandedState: false));
    expect(find.byType(LucideIcon), findsNothing);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text(inIt).hitTestable(), findsOneWidget);
    await show(tester);
    await tester.pumpAndSettle();
    expect(find.text(inIt), findsOneWidget);
    expect(tester.getSemantics(title), isSemantics(isButton: true, isExpanded: true));
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text(inIt), findsNothing);
    semantics.dispose();
  });

  testWidgets('stays as it was left while the page is scrolled far away', (tester) async {
    smallPhone(tester);
    await show(tester);
    await tester.tap(title);
    await tester.pumpAndSettle();
    final at = tester.state<ScrollableState>(find.byType(Scrollable)).position..jumpTo(2400);
    await tester.pumpAndSettle();
    expect(find.text(inIt), findsNothing); // (far off the screen)
    at.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text(inIt).hitTestable(), findsOneWidget);
  });

  testWidgets('it opens in a moment, and at once where nothing may move', (tester) async {
    smallPhone(tester);
    await show(tester);
    final closed = high(tester);
    await tester.tap(title);
    await tester.pump();
    await tester.pump(Motion.quick ~/ 4);
    final half = high(tester);
    await tester.pumpAndSettle();
    final open = high(tester);
    expect(half, allOf(greaterThan(closed), lessThan(open)));
    await tester.tap(title);
    await tester.pumpAndSettle();
    for (final less in const [
      FakeAccessibilityFeatures(disableAnimations: true),
      FakeAccessibilityFeatures(reduceMotion: true),
    ]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue = less;
      await tester.pumpAndSettle();
      await tester.tap(title);
      await tester.pump();
      expect(high(tester), open);
      await tester.tap(title);
      await tester.pump();
      expect(high(tester), closed);
    }
  });

  testWidgets('a screen reader hears one line, that it is a heading and a button, and whether it is open', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    smallPhone(tester);
    await show(tester, under: 'In general');
    final line = find.bySemanticsLabel('What is this test?\nIn general');
    for (final isOpen in [false, true]) {
      expect(
        tester.getSemantics(line),
        isSemantics(isHeader: true, isButton: true, hasExpandedState: true, isExpanded: isOpen, hasTapAction: true),
      );
      expect(find.bySemanticsLabel(inIt), isOpen ? findsOneWidget : findsNothing);
      tester.semantics.performAction(find.semantics.byLabel('What is this test?\nIn general'), SemanticsAction.tap);
      await tester.pumpAndSettle();
    }
    semantics.dispose();
  });

  everyoneCanUse(
    'A fold that is open',
    last: inIt,
    show: (tester) => show(tester, isOpen: true, under: 'About the test in general, and not about any result'),
  );

  testWidgets('made anew, it is as it was where the page keeps which are open', (tester) async {
    smallPhone(tester);
    final open = <String>{};
    Future<void> shows({bool isOpen = false, bool staysOpen = false}) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        alone(
          Scaffold(
            body: Fold(
              'What is this test?',
              open: open,
              isOpen: isOpen,
              staysOpen: staysOpen,
              child: (_) => const Text(inIt),
            ),
          ),
        ),
      );
    }

    final its = find.text(inIt);
    await shows();
    expect(its, findsNothing);
    await tester.tap(title);
    await tester.pumpAndSettle();
    await shows();
    expect(its, findsOneWidget);
    await tester.tap(title);
    await tester.pumpAndSettle();
    await shows();
    expect(its, findsNothing);
    // Opened for what's in it, it stays so too
    await shows(isOpen: true);
    await shows();
    expect(its, findsOneWidget);
  });
}
