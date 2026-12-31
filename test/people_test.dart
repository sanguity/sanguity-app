import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/more/remove_page.dart';
import 'package:sanguity_app/screens/welcome_screen.dart';

import 'fake_meds.dart' show bensMeds;
import 'fake_more.dart';
import 'may_be_saved.dart';
import 'more_app.dart';
import 'small_phone.dart';

/// Another person, and one that goes.
void main() {
  final field = find.byType(TextField);
  final removing = (answeredMore('ben.profile')['removing'] as Map).cast<String, String>();

  int made() => askedOf('/api/profiles');
  int removed([int id = 1]) => askedOf('/api/profiles/$id?');
  Finder bar(String name) => find.descendant(of: find.byType(Row), matching: find.text(name)).first;

  group('another person', () {
    Future<void> asks(WidgetTester tester, String name) async {
      await tester.on(addPersonSaid);
      await tester.enterText(field.last, name);
      await tester.pumpAndSettle();
    }

    for (final (where, go) in [
      ('from the name in the bar', (WidgetTester tester) => tester.tapOn(find.text('Ben').first)),
      ('from the profile', (WidgetTester tester) => tester.openProfile()),
    ]) {
      testWidgets('$where: a name, then their empty Overview, with the way to add records', (tester) async {
        await openMore(tester);
        await go(tester);
        await asks(tester, 'Ada');
        await tester.on('Add');
        expect([made(), world.data!.names.last], [1, 'Ada']);
        expect([there('Ada'), there('Add records'), there('Ben')], [true, true, false]);
        expect(find.byType(RecordPage), findsNothing);
      });
    }

    testWidgets('tapped twice it is sent once', (tester) async {
      await openMore(tester);
      await tester.openProfile();
      await asks(tester, 'Ada');
      await tester.tap(find.text('Add'));
      await tester.tap(find.text('Add'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect([made(), world.data!.names.length], [1, 2]);
    });

    testWidgets('a name that somebody here has is said where it is typed, and stays', (tester) async {
      final taken = answeredMore('same.new')['detail']! as String;
      await openMore(tester);
      await tester.openProfile();
      world.noProfile = (409, {'detail': taken});
      await asks(tester, 'Ben');
      await tester.on('Add');
      expect([there(taken), world.data!.names.length], [true, 1]);
      expect(tester.widget<TextField>(field.last).controller!.text, 'Ben');
      await tester.enterText(field.last, 'Ben B.');
      await tester.on('Add');
      expect(world.data!.names, ['Ben', 'Ben B.']);
    });

    testWidgets("where nobody knows if they were saved: that's said, and whoever is there now is shown", (
      tester,
    ) async {
      const said = 'They may be saved. Look before you save them again.';
      await openMore(tester);
      await tester.tapOn(find.text('Ben').first);
      await asks(tester, 'Ada');
      world.noProfile = (500, {'detail': said});
      world.data!.names.add('Ada'); // it was done
      await tester.on('Add');
      expect([there(said), tester.widget<TextField>(field.last).controller!.text], [true, 'Ada']);
      await tester.on('Cancel');
      expect([there(mayBeTyped), there("What you typed here isn't saved.")], [true, false]);
      await tester.on('Leave');
      await tester.tapOn(find.text('Ben').first);
      expect(find.text('Ada'), findsOneWidget);
    });
  });

  testWidgets('one who may be added, and then another name: it asks, and a refusal is said with it', (tester) async {
    await openMore(tester);
    await tester.tapOn(find.text('Ben').first);
    await tester.on(addPersonSaid);
    Future<void> adds(String name) async {
      await tester.enterText(field.last, name);
      await tester.pumpAndSettle();
      await tester.on('Add');
    }

    world.noProfile = (500, {'detail': maybeSaid});
    await adds('Ada');
    await adds('Zoë');
    expect([there('Add another person?'), made()], [true, 1]);
    await tester.on('Cancel');
    expect(made(), 1);
    world.noProfile = (400, {'detail': 'There is one of that name.'});
    await tester.on('Add');
    await tester.on('Add another');
    expect([made(), there('There is one of that name.\n$maybeSaid')], [2, true]);
    await tester.on('Cancel');
    expect([there(mayBeTyped), there(notTyped)], [true, false]);
  });

  testWidgets('a question with a field has the keyboard for it, also over a page where one was typed in', (
    tester,
  ) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.tapOn(field.first);
    tester.testTextInput.hide();
    await tester.on(addPersonSaid);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.on('Cancel');
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('one on the way: leaving says that they may be saved', (tester) async {
    await openMore(tester);
    await tester.tapOn(find.text('Ben').first);
    await tester.on(addPersonSaid);
    await tester.enterText(field.last, 'Ada');
    await tester.pumpAndSettle();
    final slow = world.saying = Completer();
    await tester.tapOn(find.text('Add'), settles: false);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect([there(mayBeTyped), there(notTyped)], [true, false]);
    slow.complete();
    await tester.pumpAndSettle();
  });

  group('made, and the list with them fails', () {
    /// Tapped twice, and it failed both times.
    Future<void> fails(WidgetTester tester) async {
      await openMore(tester);
      await tester.tapOn(find.text('Ben').first);
      await tester.on(addPersonSaid);
      await tester.enterText(field.last, 'Ada');
      await tester.pumpAndSettle();
      world.made = () => world.noNames = true;
      await tester.on('Add');
      expect([made(), there(brokeSaid)], [1, true]);
      await tester.on('Add');
      expect([made(), there(brokeSaid)], [1, true]);
      world
        ..made = null
        ..noNames = false;
    }

    testWidgets('another tap only reads it, until they are shown; the same name after that is another one', (
      tester,
    ) async {
      await fails(tester);
      await tester.on('Add');
      expect(
        [made(), world.data!.names],
        [
          1,
          ['Ben', 'Ada'],
        ],
      );
      expect([there('Ada'), there('Add records'), field.evaluate()], [true, true, isEmpty]);
      await tester.tapOn(find.text('Ada').first);
      await tester.on(addPersonSaid);
      await tester.enterText(field.last, 'Ada');
      await tester.pumpAndSettle();
      await tester.on('Add');
      expect(
        [made(), world.data!.names],
        [
          2,
          ['Ben', 'Ada', 'Ada'],
        ],
      );
    });

    testWidgets('gone by then: the tap after that makes them anew', (tester) async {
      await fails(tester);
      world.data!.names.removeLast();
      await tester.on('Add');
      expect([made(), field.evaluate().length], [1, 1]);
      await tester.on('Add');
      expect(
        [made(), world.data!.names],
        [
          2,
          ['Ben', 'Ada'],
        ],
      );
      expect([there('Ada'), field.evaluate()], [true, isEmpty]);
    });
  });

  group('removing', () {
    Future<void> asks(WidgetTester tester, {String name = 'Ben'}) async {
      await tester.openProfile(name);
      await tester.on('Remove $name');
    }

    Future<void> types(WidgetTester tester, String name) async {
      await tester.ensureVisible(field.last);
      await tester.enterText(field.last, name);
      await tester.pumpAndSettle();
    }

    testWidgets('what goes is asked for just before the question, which has a page of its own', (tester) async {
      final more = await openMore(tester);
      await tester.openProfile();
      const now = 'This removes 135 records.';
      recordedMore['now'] = {
        'status': 200,
        'answer': {
          ...answeredMore('ben.profile'),
          'removing': {...removing, 'said': now},
        },
      };
      more.shows['GET phone/profile'] = 'now';
      await tester.on('Remove Ben');
      expect(find.byType(RemovePage), findsOneWidget);
      for (final said in [now, removing['backup']!, removing['confirm']!]) {
        expect(there(said), isTrue, reason: said);
      }
      expect([tester.takes('Remove'), removed()], [false, 0]);
    });

    testWidgets(
      'the button waits for the name as the engine takes it: its letters exactly, whatever spaces are around',
      (tester) async {
        await openMore(tester, names: ['Ben', 'Ada']);
        await asks(tester);
        expect(there('Type it exactly as above, with capitals and accents.'), isTrue);
        for (final (typed, takes) in [
          ('Bern', false),
          ('ben', false),
          ('Be n', false),
          ('Ben', true),
          ('Be', false),
          (' Ben ', true),
          ('Ben\u00a0', true),
          ('Ben\ufeff', false), // which Dart's trim takes for a space, and Python's strip doesn't
          ('   ', false),
          ('', false),
        ]) {
          await types(tester, typed);
          expect(tester.takes('Remove'), takes, reason: '"$typed"');
        }
        expect(removed(), 0);
      },
    );

    testWidgets('what goes by the name is the one the engine has by now', (tester) async {
      final more = await openMore(tester);
      await tester.openProfile();
      recordedMore['now'] = {'status': 200, 'answer': answeredMore('ben.name.set')};
      more.shows['GET phone/profile'] = 'now';
      await tester.on('Remove Ben');
      await types(tester, 'Ben');
      expect(tester.takes('Remove'), isFalse);
      await types(tester, 'Benedict');
      expect(tester.takes('Remove'), isTrue);
    });

    testWidgets('one the engine refuses all the same: its words, and what was typed stays', (tester) async {
      await openMore(tester, names: ['Ben', 'Ada']);
      await asks(tester);
      await types(tester, 'Ben');
      world.noRemoving = (400, answeredMore('ben.remove.refused'));
      await tester.on('Remove');
      expect(there("Type the profile's name exactly to confirm."), isTrue);
      expect([tester.widget<TextField>(field.last).controller!.text, world.data!.names.length], ['Ben', 2]);
    });

    testWidgets('then the next one is there, and nothing of the one before', (tester) async {
      final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
      addTearDown(() => folder.deleteSync(recursive: true));
      await openMore(tester, names: ['Ben', 'Ada'], folder: folder.path);
      await tester.tapOn(find.text('Ben').first);
      await tester.on('Ben'); // chosen, and so kept for the next opening
      expect(File('${folder.path}/profile.json').existsSync(), isTrue);
      await tester.tapOn(tab('Labs'));
      await tester.tapOn(tab('More'));
      await asks(tester);
      await types(tester, 'Ben');
      final asked = world.remindersAsked;
      await tester.on('Remove');
      expect(
        [removed(), world.data!.names],
        [
          1,
          ['Ada'],
        ],
      );
      expect(find.byType(RecordPage, skipOffstage: false), findsNothing);
      expect(find.text('Ben', skipOffstage: false), findsNothing);
      expect(bar('Ada'), findsOneWidget);
      expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, FrameTab.overview.index);
      expect(File('${folder.path}/profile.json').existsSync(), isFalse);
      expect(world.remindersAsked, greaterThan(asked));
      expect(there("What you typed wasn't saved"), isFalse);
      expect(there('Ben is removed from this phone.'), isTrue);
      await tester.on('OK');
      expect([there('Ben is removed from this phone.'), there('Ada')], [false, true]);
    });

    testWidgets('the last one: as at the first opening, and no reminder is set any more', (tester) async {
      await openMore(tester);
      await asks(tester);
      await types(tester, 'Ben');
      await tester.on('Remove');
      expect([find.byType(WelcomeScreen).evaluate().length, removed()], [1, 1]);
      expect(find.byType(RecordPage, skipOffstage: false), findsNothing);
      expect(there('Ben is removed from this phone.'), isTrue);
      await tester.on('OK');
      await tester.enterText(field, 'Zoë');
      await tester.on('Start');
      expect([there('Zoë'), there('Add records')], [true, true]); // on the Overview, not where the last one was
    });

    testWidgets('what the engine says afterwards is said, wherever the app is then', (tester) async {
      await openMore(tester);
      world.removedSaid = 'Something was left behind.';
      await asks(tester);
      await types(tester, 'Ben');
      await tester.on('Remove');
      expect([there('Something was left behind.'), find.byType(WelcomeScreen).evaluate().length], [true, 1]);
      expect(find.textContaining('is removed'), findsNothing); // the engine says that too, where it says something
      await tester.on('OK');
      expect(there('Something was left behind.'), isFalse);
    });

    testWidgets('tapped twice it is sent once', (tester) async {
      await openMore(tester, names: ['Ben', 'Ada']);
      await asks(tester);
      await types(tester, 'Ben');
      await tester.ensureVisible(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.tap(find.text('Remove'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        [removed(), world.data!.names],
        [
          1,
          ['Ada'],
        ],
      );
    });

    testWidgets("while it's done the page stays, so that what came of it is said there", (tester) async {
      await openMore(tester);
      world
        ..noRemoving = (500, {'detail': 'It went wrong.'})
        ..removing = Completer();
      await asks(tester);
      await types(tester, 'Ben');
      await tester.tapOn(find.text('Remove'), settles: false);
      expect(tester.takes('Removing…'), isFalse);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RemovePage), findsOneWidget);
      world.removing!.complete();
      await tester.pumpAndSettle();
      expect([there('It went wrong.'), tester.takes('Remove')], [true, true]);
    });

    testWidgets("a no that comes once its page was taken away is said wherever the app is then", (tester) async {
      await openMore(tester, names: ['Ben', 'Ada'], as: () => world.meds = bensMeds());
      world
        ..noRemoving = (500, {'detail': 'It went wrong.'})
        ..removing = Completer();
      await asks(tester);
      await types(tester, 'Ben');
      await tester.tapOn(find.text('Remove'), settles: false);
      reminders
        ..tap = (profile: 2, at: null)
        ..tapped();
      await tester.pumpAndSettle();
      expect(find.byType(RemovePage), findsNothing);
      world.removing!.complete();
      await tester.pumpAndSettle();
      expect(there("Ben wasn't removed. It went wrong."), isTrue);
    });

    testWidgets('damaged: nothing was removed, and the two ways on', (tester) async {
      await openMore(tester);
      await asks(tester);
      final said = answeredMore('ben.remove.damaged')['detail'] as String;
      world.noRemoving = (409, {'detail': said, 'damaged': true});
      await types(tester, 'Ben');
      await tester.on('Remove');
      for (final it in [said, 'Save what can be read', 'Bring back a backup']) {
        expect(there(it), isTrue, reason: it);
      }
    });

    testWidgets("what would go can't be told: no question, and why", (tester) async {
      final more = await openMore(tester);
      await tester.openProfile();
      recordedMore['lost'] = {'status': 500, 'answer': FakeMore.lost.$2};
      more.shows['GET phone/profile'] = 'lost';
      await tester.on('Remove Ben');
      expect([there(brokeSaid), find.byType(RemovePage).evaluate()], [true, isEmpty]);
      expect([tester.takes('Remove Ben'), removed()], [true, 0]);
    });

    testWidgets('locked while that was asked: no question', (tester) async {
      final more = await openMore(tester);
      await tester.openProfile();
      final waits = more.holds['GET phone/profile'] = Completer();
      await tester.tapOn(find.text('Remove Ben'), settles: false);
      await tester.locks();
      waits.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RemovePage, skipOffstage: false), findsNothing);
    });

    testWidgets('the way to a backup leads there', (tester) async {
      await openMore(tester);
      await asks(tester);
      await tester.on('To Backups');
      expect([there('Make a backup'), find.byType(RecordPage).evaluate()], [true, isEmpty]);
    });

    everyoneCanUse(
      'The question',
      last: 'Remove',
      show: (tester) async {
        await openMore(tester);
        await asks(tester);
        await types(tester, 'Ben');
      },
    );
  });
}
