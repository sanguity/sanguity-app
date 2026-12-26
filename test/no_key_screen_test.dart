import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/no_key_screen.dart';

import 'small_phone.dart';

void main() {
  late int backups;
  final answers = <bool>[];

  Future<void> show(WidgetTester tester) async {
    backups = 0;
    await tester.pumpWidget(alone(NoKeyScreen(useBackup: () => backups++)));
  }

  /// The question, over the screen.
  Future<void> ask(WidgetTester tester) async {
    answers.clear();
    await tester.pumpWidget(
      alone(
        Builder(builder: (context) => NoKeyScreen(useBackup: () async => answers.add(await sureToUseBackup(context)))),
      ),
    );
    await tester.ensureVisible(find.text('I have a backup'));
    await tester.pump();
    await tester.tap(find.text('I have a backup'));
    await tester.pumpAndSettle();
  }

  testWidgets('what it says, and the way to a backup', (tester) async {
    await show(tester);
    for (final text in [
      "The key to your records isn't on this phone",
      "Your records are locked with a key that was kept on this phone, and it's gone. Nobody can open them without "
          'it. A backup brings your records back.',
      'If you have no backup, remove Sanguity from this phone and install it again to start over.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'I have a backup'));
    expect(backups, 1);
  });

  testWidgets('the question: only "Use the backup" is a yes', (tester) async {
    await ask(tester);
    expect(find.text('Use the backup instead?'), findsOneWidget);
    expect(
      find.text(
        "The records on this phone can't be opened. A backup of them opens them again. Any other backup takes their place, "
        "and they're deleted.",
      ),
      findsOneWidget,
    );
    expect(find.text('Schedules and their reminders come back as they were when the backup was made.'), findsOneWidget);
    await tester.reads(find.text('Use the backup'));
    await tester.tap(find.text('Use the backup'));
    await tester.pumpAndSettle();
    expect(answers, [true]);

    await ask(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answers, [false]);

    await ask(tester);
    await tester.tapAt(const Offset(5, 5)); // beside it
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  everyoneCanUse('No key', last: 'I have a backup', show: show);
  everyoneCanUse('the question', last: 'Use the backup', show: ask);
}
