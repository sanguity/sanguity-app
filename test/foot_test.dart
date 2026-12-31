import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/adding/asks.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'small_phone.dart';

// In a file of its own, as it's about what fits: with the app's letters, which stay for all that's tested after them.

void main() {
  setUpAll(realLetters);

  for (final review in ['columns.review', 'columns.twice', 'columns.answered', 'unit.review', 'payments.review']) {
    testWidgets('at 360×640 and twice the size, all that can be done with $review is in sight', (tester) async {
      smallPhone(tester, text: 2);
      await openAdding(tester);
      await tester.toReview(review);
      final it = answered(review);
      final next = it['can_add'] == true
          ? it['button'] as String
          : it['said'] == null
          ? 'Pick an answer to go on'
          : 'See what to change';
      for (final said in [next, "Don't add"]) {
        expect(tester.getRect(find.text(said)).bottom, lessThan(640 - 8), reason: said);
      }
    });
  }

  testWidgets("where the engine's words don't fit there, they stand over the questions, and a tap leads to them", (
    tester,
  ) async {
    smallPhone(tester, text: 2);
    tester.view.physicalSize = const Size(360, 560); // (on a higher one they're in sight as it is)
    await openAdding(tester);
    await tester.toReview('columns.twice');
    final said = find.text(answered('columns.twice')['said'] as String);
    expect(tester.getTopLeft(said).dy, lessThan(tester.getTopLeft(find.byType(AskCard).first).dy));
    expect(said.hitTestable(), findsNothing);
    await tester.tap(find.text('See what to change'));
    await tester.pumpAndSettle();
    expect(said.hitTestable(), findsOneWidget);
  });
}
