import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/whole.dart';

import 'small_phone.dart';

void main() {
  setUpAll(realLetters);

  test('a number keeps its unit, and a unit its slash; the rest can break where it could', () {
    for (final (said, drawn) in [
      ('Lisinopril 10 mg', 'Lisinopril 10_mg'),
      ('1 tablet at 8:00 AM and 2.5 ml at night', '1_tablet at 8:00_AM and 2.5_ml at night'),
      ('Hemoglobin 11.4 g/dL', 'Hemoglobin 11.4_g/|dL'),
      ('25 µg, 6.1 %, ½ tablet', '25_µg, 6.1_%, ½_tablet'),
      ('Hydrocodone/acetaminophen 5/325 mg', 'Hydrocodone/acetaminophen 5/|325_mg'),
      ('CBC w/o diff and 2 more', 'CBC w/o diff and 2_more'),
      ('Dec 2, 2026 – no end', 'Dec 2, 2026 – no end'),
      ('From Nov 2, 2026 with 1 of 9 doses', 'From Nov 2, 2026 with 1 of 9_doses'),
      ('10 methylphenidatehydrochloride', '10 methylphenidatehydrochloride'),
    ]) {
      expect(whole(said), drawn.replaceAll('_', '\u00a0').replaceAll('|', '\u2060'));
    }
  });

  testWidgets('drawn on one line, and found and read out as it was said', (tester) async {
    final semantics = tester.ensureSemantics();
    const said = 'Lisinopril 10 mg';
    Future<List<String>> lines(Widget text) async {
      await tester.pumpWidget(alone(Scaffold(body: SizedBox(width: 115, child: text))));
      await tester.pumpAndSettle();
      final drawn = tester.renderObject<RenderParagraph>(find.byType(RichText)), all = drawn.text.toPlainText();
      final ends = [
        for (var at = 0; at < all.length; at++) drawn.getOffsetForCaret(TextPosition(offset: at), Rect.zero).dy,
      ];
      return [
        for (final y in {...ends})
          String.fromCharCodes([
            for (final (at, unit) in all.codeUnits.indexed)
              if (ends[at] == y) unit,
          ]).trim(),
      ];
    }

    expect(await lines(const Text(said)), ['Lisinopril 10', 'mg']); // as it was
    expect(await lines(const Whole(said)), ['Lisinopril', '10\u00a0mg']);
    expect([find.text(said).evaluate().length, find.bySemanticsLabel(said).evaluate().length], [1, 1]);
    semantics.dispose();
  });
}
