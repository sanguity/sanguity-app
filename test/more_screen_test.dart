import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/more_screen.dart';

import 'fake_asker.dart';
import 'small_phone.dart';

const minute = Duration(minutes: 1), quarter = Duration(minutes: 15);

void main() {
  late FakeAsker asker;
  late Lock lock;
  late Place place;

  /// More, with [page] open; null is its list.
  Future<void> show(WidgetTester tester, {MorePage? page = MorePage.lock, File? settings, bool hasLock = true}) async {
    await appIs(AppLifecycleState.resumed);
    asker = FakeAsker()..hasLock = hasLock;
    lock = newLock(asker, null, settings);
    await lock.start(needed: false);
    place = Place();
    addTearDown(place.dispose);
    page == null ? place.show(FrameTab.more) : place.open(page);
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: MoreScreen(
            place: place,
            lock: lock,
            profile: const Profile(1, 'Ben'),
            also: const Text('What is also saved'),
            added: const Text('What was added'),
            backup: const Text('The part about backups'),
            about: const Text('The page about the app'),
          ),
        ),
      ),
    );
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

  testWidgets('the list: each opens its page', (tester) async {
    for (final (said, has) in [
      ('Added files', 'What was added'),
      ('Backups', 'The part about backups'),
      ('Lock', 'Lock again after'),
      ('About Sanguity', 'The page about the app'),
    ]) {
      await show(tester, page: null);
      expect([find.text('More').evaluate().length, find.text(has).evaluate()], [1, isEmpty]);
      await tester.tap(find.text(said));
      await tester.pumpAndSettle();
      expect([find.text(has).evaluate().length, find.text('More').evaluate()], [1, isEmpty], reason: said);
    }
  });

  testWidgets('the list, from the top', (tester) async {
    await show(tester, page: null);
    double top(String said) => tester.getTopLeft(find.text(said)).dy;
    const all = [
      'Documents', 'Added files', 'Ben', 'Changes you made', 'Export', 'Backups', 'Lock', 'About Sanguity', //
      'What is also saved',
    ];
    expect(find.byType(ListTile), findsNWidgets(all.length - 1));
    expect([...all]..sort((a, b) => top(a).compareTo(top(b))), all);
  });

  testWidgets('the lock: four choices, with the one there is, which the list says too', (tester) async {
    await show(tester);
    for (final text in ['Lock again after', ...lockAfterSaid.values]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect([find.text(noLockSaid).evaluate(), shown(tester)], [isEmpty, minute]);
    place.back();
    await tester.pumpAndSettle();
    expect(find.text('Lock again after: 1 minute'), findsOneWidget);
  });

  testWidgets('a phone with no screen lock: the page about the lock says so', (tester) async {
    await show(tester, hasLock: false);
    expect(find.text(noLockSaid), findsOneWidget);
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

  everyoneCanUse('More', last: 'What is also saved', show: (tester) => show(tester, page: null));
  everyoneCanUse('the lock', last: '15 minutes', show: (tester) => show(tester, hasLock: false));
  everyoneCanUse(
    'a choice that cannot be kept',
    last: keepAfterSaid,
    show: (tester) async {
      await show(tester);
      await choose(tester, Duration.zero);
    },
  );
}
