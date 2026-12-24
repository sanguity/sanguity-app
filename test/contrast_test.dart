import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/look.dart';

import 'labs_app.dart' show expectContrast;
import 'small_phone.dart';

/// The check that [expectContrast] makes, on words that are hard to see.
void main() {
  Future<bool> passes(WidgetTester tester, {required double at}) async {
    final semantics = tester.ensureSemantics();
    smallPhone(tester);
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: ListView(
            controller: ScrollController(initialScrollOffset: at),
            children: [
              Text('Hard to see', style: TextStyle(color: Look.light.grid)),
              for (var n = 0; n < 60; n++) Text('Line $n'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    try {
      await expectContrast(tester);
      return true;
    } on TestFailure {
      return false;
    } finally {
      semantics.dispose();
    }
  }

  testWidgets("words near the top that are hard to see aren't scrolled away until it passes", (tester) async {
    expect(await passes(tester, at: 0), isFalse);
  });

  testWidgets("words the screen's edge cuts are left out: their letters may be out of sight", (tester) async {
    expect(await passes(tester, at: 16), isTrue);
  });
}
