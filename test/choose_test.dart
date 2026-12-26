import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/choose.dart';

import 'small_phone.dart';

void main() {
  setUpAll(realLetters);

  for (final text in [1.0, 1.3, 2.0]) {
    testWidgets('the picked day is said with its year, and all of it, text at $text', (tester) async {
      smallPhone(tester, text: text);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        alone(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  chooseDay(context, DateTime(2025, 11, 20), first: DateTime(1900), last: DateTime(2200, 12, 31)),
              child: const Text('Ask'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      final said = find.text('Nov 20, 2025');
      expect(said, findsOneWidget);
      expect(
        tester
            .renderObject<RenderParagraph>(find.descendant(of: said, matching: find.byType(RichText)))
            .didExceedMaxLines,
        isFalse,
      );
      expect(find.bySemanticsLabel(RegExp('Nov 20, 2025')), findsOneWidget);
      semantics.dispose();
    });
  }
}
