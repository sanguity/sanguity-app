/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a first opening: the engine opens, and a profile is made and shown', (tester) async {
    /// Waits until the screen has [text], or says what it has instead.
    Future<void> shown(String text, Duration within) async {
      final waited = Stopwatch()..start();
      while (find.text(text).evaluate().isEmpty) {
        if (waited.elapsed > within) {
          final has = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data);
          fail('No "$text" after ${within.inSeconds} s. On the screen: ${has.join(' | ')}');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    app.main();
    await shown('Who are these records for?', const Duration(seconds: 90));
    expect(find.text('Welcome to Sanguity'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Zoë 🌻');
    await tester.ensureVisible(find.text('Start'));
    await tester.pump(const Duration(seconds: 1)); // the keyboard may come up, and the page with it
    await tester.tap(find.text('Start'));
    await shown('Records kept on this phone', const Duration(seconds: 30));
    expect(find.byType(TextField), findsNothing); // so the name is the list's, not the field's
    expect(
      tester.getTopLeft(find.text('Zoë 🌻')).dy,
      greaterThan(tester.getBottomLeft(find.text('Records kept on this phone')).dy),
    );
  });
}
