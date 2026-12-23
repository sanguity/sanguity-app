import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/screens/couldnt_open_screen.dart';

import 'small_phone.dart';

void main() {
  late int tries, backups;

  Future<void> show(WidgetTester tester, {List<String> said = const [failedSaid], bool backup = false}) async {
    tries = backups = 0;
    await tester.pumpWidget(
      alone(CouldntOpenScreen(said: said, tryAgain: () => tries++, useBackup: backup ? () => backups++ : null)),
    );
  }

  testWidgets('why, and Try again', (tester) async {
    await show(tester);
    expect(find.text("Sanguity couldn't open"), findsOneWidget);
    expect(find.text(failedSaid), findsOneWidget);
    expect(find.text('I have a backup'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    expect(tries, 1);
  });

  testWidgets('with a way to a backup, where there is one', (tester) async {
    await show(tester, backup: true);
    await tester.tap(find.text('I have a backup'));
    expect([tries, backups], [0, 1]);
  });

  testWidgets('a key that cannot be read: its words', (tester) async {
    await show(tester, said: keyUnreadSaid);
    expect(
      find.text(
        "Your phone didn't give Sanguity the key to your records. The records haven't been changed. Try again, and if "
        "that doesn't help, restart your phone.",
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "If it still doesn't open after that and you have a backup, you can remove Sanguity from this phone, install it "
        'again and bring the backup back. Removing it deletes the records on this phone.',
      ),
      findsOneWidget,
    );
  });

  everyoneCanUse(
    "it couldn't open",
    last: 'I have a backup',
    show: (tester) => show(tester, said: [tooSlowSaid], backup: true),
  );
  everyoneCanUse(
    "the key can't be read",
    last: 'Try again',
    show: (tester) => show(tester, said: keyUnreadSaid),
  );
}
