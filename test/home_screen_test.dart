import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/home_screen.dart';

import 'fake_asker.dart';
import 'small_phone.dart';

void main() {
  late FakeAsker asker;

  Future<void> show(WidgetTester tester, {String name = 'Zoë', bool hasLock = true, bool kept = false}) async {
    await appIs(AppLifecycleState.resumed);
    asker = FakeAsker()..hasLock = hasLock;
    final lock = newLock(asker);
    await lock.start(needed: false);
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: HomeScreen(name: name, lock: lock, kept: kept),
        ),
      ),
    );
  }

  for (final name in ['Zoë 🌻', 'نور']) {
    testWidgets('whose records they are: $name', (tester) async {
      await show(tester, name: name);
      for (final text in ['Records kept on this phone', name]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text(noLockSaid), findsNothing);
    });
  }

  testWidgets('records a backup did not replace: said above the name, only then', (tester) async {
    await show(tester);
    expect(find.text(keptSaid), findsNothing);
    await show(tester, kept: true);
    expect(
      find.text(
        "This backup opened the records that were already on this phone, so it didn't replace them. To "
        'use the backup instead, remove Sanguity from this phone, install it again, and bring the backup back. '
        'That deletes the records on this phone, which may be newer than the backup.',
      ),
      findsOneWidget,
    );
    expect(tester.getBottomLeft(find.text(keptSaid)).dy, lessThan(tester.getTopLeft(find.text('Zoë')).dy));
  });

  testWidgets('a phone with no screen lock: it says so, until there is one', (tester) async {
    await show(tester, hasLock: false);
    expect(find.text(noLockSaid), findsOneWidget);
    asker.hasLock = true;
    await appIs(AppLifecycleState.paused);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(noLockSaid), findsNothing);
  });

  everyoneCanUse(
    'Home',
    last: noLockSaid,
    show: (tester) => show(
      tester,
      name: 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenbergerdorff of Lower Slaughter',
      hasLock: false,
      kept: true,
    ),
  );
}
