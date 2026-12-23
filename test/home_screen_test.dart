import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/home_screen.dart';

import 'fake_asker.dart';
import 'small_phone.dart';

const minute = Duration(minutes: 1), quarter = Duration(minutes: 15);

void main() {
  late FakeAsker asker;
  late Lock lock;

  Future<void> show(
    WidgetTester tester, {
    List<String> names = const ['Zoë'],
    File? settings,
    bool hasLock = true,
    bool kept = false,
  }) async {
    await appIs(AppLifecycleState.resumed);
    asker = FakeAsker()..hasLock = hasLock;
    lock = newLock(asker, null, settings);
    await lock.start(needed: false);
    await tester.pumpWidget(alone(HomeScreen(names: names, lock: lock, kept: kept)));
  }

  /// Where the choice can be kept.
  File settings() {
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    return File('${folder.path}/lock.json');
  }

  Future<void> choose(WidgetTester tester, Duration after) async {
    await tester.ensureVisible(find.text(lockAfterSaid[after]!));
    await tester.pump();
    await tester.tap(find.text(lockAfterSaid[after]!));
    await tester.pumpAndSettle();
  }

  Duration? shown(WidgetTester tester) =>
      tester.widget<RadioGroup<Duration>>(find.byType(RadioGroup<Duration>)).groupValue;

  testWidgets('the names, and the four choices with the one there is', (tester) async {
    await show(tester, names: ['Zoë 🌻', 'نور']);
    for (final text in ['Records kept on this phone', 'Zoë 🌻', 'نور', 'Lock again after', ...lockAfterSaid.values]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect([find.text(noLockSaid).evaluate(), shown(tester)], [isEmpty, minute]);
  });

  testWidgets('records a backup did not replace: said above the names, only then', (tester) async {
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

  testWidgets('sooner is not asked for; longer asks the phone first', (tester) async {
    await show(tester, settings: settings());
    await choose(tester, Duration.zero);
    expect([shown(tester), lock.after, asker.asked], [Duration.zero, Duration.zero, 0]);
    await choose(tester, quarter);
    expect([shown(tester), lock.after, asker.asked], [quarter, quarter, 1]);
  });

  for (final (what, answer) in [('no', Asked.no), ('an error', null)]) {
    testWidgets("longer, and the phone's answer is $what: nothing changes", (tester) async {
      await show(tester, settings: settings());
      asker.answer = answer;
      await choose(tester, quarter);
      expect([shown(tester), lock.after, asker.asked], [minute, minute, 1]);
    });
  }

  testWidgets('a second choice while the phone asks is not taken', (tester) async {
    await show(tester, settings: settings());
    final up = asker.up = Completer();
    await choose(tester, quarter);
    await choose(tester, Duration.zero);
    expect([shown(tester), asker.asked], [minute, 1]);
    up.complete(Asked.yes);
    await tester.pumpAndSettle();
    expect([shown(tester), lock.after], [quarter, quarter]);
  });

  testWidgets('a choice that cannot be kept: its words, and the old one stays shown', (tester) async {
    await show(tester);
    await choose(tester, Duration.zero);
    expect(find.text(keepAfterSaid), findsOneWidget);
    expect([shown(tester), lock.after], [minute, minute]);
  });

  everyoneCanUse(
    'Home',
    last: '15 minutes',
    show: (tester) => show(
      tester,
      names: [
        'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenbergerdorff of Lower Slaughter',
        for (var i = 0; i < 20; i++) 'Ben $i',
      ],
      hasLock: false,
      kept: true,
    ),
  );
  everyoneCanUse(
    'a choice that cannot be kept',
    last: keepAfterSaid,
    show: (tester) async {
      await show(tester);
      await choose(tester, Duration.zero);
    },
  );
}
