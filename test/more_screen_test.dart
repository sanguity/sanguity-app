import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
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
          body: MoreScreen(place: place, lock: lock, added: const Text('What was added'), backup: const Text('The part about backups')),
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
      ('About Sanguity', 'Licenses'),
    ]) {
      await show(tester, page: null);
      expect([find.text('More').evaluate().length, find.text(has).evaluate()], [1, isEmpty]);
      await tester.tap(find.text(said));
      await tester.pumpAndSettle();
      expect([find.text(has).evaluate().length, find.text('More').evaluate()], [1, isEmpty], reason: said);
    }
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

  testWidgets("About: the licenses, with the letters' and the icons'", (tester) async {
    /// They're read from files, and by another isolate, for which a test's own clock doesn't wait.
    Future<void> comes(Finder what) async {
      for (var i = 0; i < 100 && what.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(what, findsWidgets);
      await tester.pumpAndSettle();
    }

    for (final (what, says) in [('Inter (letters)', 'The Inter Project Authors'), ('Lucide (icons)', 'Cole Bemis')]) {
      await show(tester, page: MorePage.about);
      await tester.ensureVisible(find.text('Licenses'));
      await tester.tap(find.text('Licenses'));
      await tester.pump();
      await comes(find.descendant(of: find.byType(LicensePage), matching: find.byType(ListTile)));
      await tester.scrollUntilVisible(find.text(what), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text(what), findsOneWidget); // once, however often the page was opened
      await tester.tap(find.text(what));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining(says), 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpWidget(const SizedBox());
    }
  });

  everyoneCanUse('More', last: 'About Sanguity', show: (tester) => show(tester, page: null));
  everyoneCanUse(
    'About',
    last: 'Licenses',
    show: (tester) => show(tester, page: MorePage.about),
  );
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
