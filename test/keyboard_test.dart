import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import 'meds_app.dart' show called, openMeds;
import 'fake_meds.dart' show bensMeds;
import 'small_phone.dart';
import 'typing_app.dart' hide called;

/// The keyboard stays closed once a day or a time was picked, or wasn't, until a field is tapped again: it would be over Save.
void main() {
  Future<void> typesTheDay(WidgetTester tester) async {
    final types = find.byTooltip('Switch to input');
    if (types.evaluate().isNotEmpty) await tester.tapOn(types);
    await tester.enterText(
      find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)).first,
      '11/18/2026',
    );
  }

  for (final large in [false, true]) {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('a form that is typed in, with ${large ? 'large' : 'usual'} letters', (tester) async {
        smallPhone(tester, text: large ? 2 : 1);
        final keys = tester.testTextInput;
        Future<void> closes(String what, String label, {String then = 'OK', bool types = false}) async {
          await tester.tapOn(field(label));
          expect(keys.isVisible, isTrue);
          await tester.on(what);
          if (types) await typesTheDay(tester);
          await tester.on(then);
          await tester.pump(const Duration(seconds: 1));
          expect(keys.isVisible, isFalse, reason: '$what, $then');
        }

        await openTyping(tester);
        await tester.toType('A medication');
        await closes('Started', 'Name');
        await closes('Started', 'Name', then: 'Cancel');
        await closes('Started', 'Name', types: true);
        await closes('Stopped', 'Route', types: true);
      }, variant: TargetPlatformVariant.only(platform));

      testWidgets("a schedule's form, with ${large ? 'large' : 'usual'} letters", (tester) async {
        smallPhone(tester, text: large ? 2 : 1);
        final keys = tester.testTextInput;
        await openMeds(tester, bensMeds());
        await tester.tapOn(find.text('Metformin 500 mg').last);
        await tester.tapOn(find.text('Add another schedule'));
        await tester.tapOn(find.text('Choose a time'));
        await tester.tapOn(find.text('OK'));
        for (final (what, then) in [
          ('Time 1', 'OK'),
          ('Until (optional)', 'OK'),
          ('From', 'Cancel'),
          ('Add another time', 'OK'),
        ]) {
          await tester.tapOn(field('Amount'));
          expect(keys.isVisible, isTrue);
          await tester.on(what);
          if (what.startsWith('Until')) await typesTheDay(tester);
          await tester.on(then);
          await tester.pump(const Duration(seconds: 1));
          expect(keys.isVisible, isFalse, reason: '$what, $then');
        }
        expect(called('Amount'), findsNWidgets(2));
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}
