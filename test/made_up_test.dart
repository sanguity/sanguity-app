import 'dart:async';
import 'dart:convert';

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/example.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/made_up.dart';
import 'package:sanguity_app/screens/over.dart';
import 'package:sanguity_app/screens/question.dart' show Notice, Question;
import 'package:sanguity_app/screens/welcome_screen.dart' show lookAroundSaid;

import 'around_app.dart';
import 'fake_asker.dart';
import 'fake_documents.dart';
import 'fake_example.dart';
import 'fake_more.dart';
import 'fake_reminder_phone.dart';
import 'small_phone.dart';
import 'ways.dart';

const looks = lookAroundSaid, sheet = 'These records are made up', notNow = 'Not now';

void main() {
  setUp(aNewPhone);

  Future<void> tap(WidgetTester tester, Finder what) => tester.tapsOn(what);
  bool isMarked() => find.text(madeUpSaid).evaluate().isNotEmpty;
  bool there(String said) => find.text(said).evaluate().isNotEmpty;

  testWidgets('one tap: it says what it does, then Today is there, marked, and asks for no backup', (tester) async {
    playsExample(world, reads: 3);
    await tester.opens();
    await tester.tap(find.text(looks));
    await tester.tap(find.text(looks), warnIfMissed: false);
    await tester.pump();
    expect([there('Making up some records…'), isMarked()], [true, false]);
    await tester.pumpAndSettle();
    expect([greets(exampleName).evaluate().length, isMarked()], [1, true]);
    expect(world.data!.names, [exampleName]);
    expect([find.textContaining('No backup yet').evaluate(), there('Make a backup')], [isEmpty, false]);
  });

  testWidgets('"Start with your own": the first page, at once, and then a person of their own without the mark', (
    tester,
  ) async {
    await tester.looksAround();
    await tester.tap(band(startOwnSaid));
    await tester.tap(band(startOwnSaid));
    await tester.pumpAndSettle();
    expect([there('Get started'), isMarked(), world.data!.names], [true, false, isEmpty]);
    expect(find.byType(AlertDialog), findsNothing); // nothing is said of it, or asked
    await tap(tester, find.text('Get started'));
    await tester.enterText(find.byType(TextField), exampleName);
    await tap(tester, find.text('Go on'));
    expect([greets(exampleName).evaluate().length, isMarked()], [1, false]);
  });

  testWidgets('while they go the button is off; refused, a notice says so, and it can be tapped again', (tester) async {
    await tester.looksAround();
    bool isOn() => tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, startOwnSaid)).enabled;
    world
      ..removing = Completer()
      ..noRemoving = (500, {'detail': brokeSaid});
    await tester.tap(band(startOwnSaid));
    await tester.pump();
    expect(isOn(), isFalse);
    world.removing!.complete();
    await tester.pumpAndSettle();
    expect([there(stillThereSaid), world.data!.names], [true, [exampleName]]);
    expect(find.descendant(of: find.byType(Notice), matching: find.text(stillThereSaid)), findsOneWidget);
    await tap(tester, find.text('OK'));
    expect([isOn(), there(stillThereSaid)], [true, false]);
    world.noRemoving = (409, {'detail': 'Not now, please.'});
    await tap(tester, band(startOwnSaid));
    expect([isOn(), there('Not now, please.')], [false, true]); // there's one notice at a time
    await tap(tester, find.text('OK'));
    await tap(tester, band(startOwnSaid));
    expect(there('Get started'), isTrue);
  });

  testWidgets('the mark is over every page and every sheet, and pages that are open go with the records', (
    tester,
  ) async {
    await tester.looksAround();
    for (final where in ['Records', 'Medicines', 'Today']) {
      await tester.goes(where);
      expect(band(madeUpSaid).hitTestable(), findsOneWidget, reason: where);
    }
    await tester.goes('Medicines');
    await tap(tester, find.text('Lisinopril 10 mg').last);
    expect(find.byType(BackButtonIcon).hitTestable(), findsOneWidget);
    expect(band(madeUpSaid).hitTestable(), findsOneWidget);
    unawaited(
      openDialog<void>(
        tester.element(find.byType(Frame, skipOffstage: false)),
        builder: (_) => Question(title: 'Sure?', does: 'Yes', yes: () {}, no: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(band(startOwnSaid).hitTestable(), findsOneWidget);
    await tester.tap(band(startOwnSaid));
    await tester.pumpAndSettle();
    expect([there('Get started'), there('Sure?'), there('Lisinopril 10 mg')], [true, false, false]);
  });

  testWidgets("a screen reader hears the mark first, also over a question's", (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.looksAround();
    List<String> heard() => [for (final SemanticsNode it in tester.semantics.simulatedAccessibilityTraversal()) it.label];
    expect(heard().take(2), [madeUpSaid, startOwnSaid]);
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(heard().take(2), [madeUpSaid, startOwnSaid]);
    expect(heard(), contains(notNow));
    semantics.dispose();
  });

  testWidgets("it takes the room of the phone's bar at the top, once", (tester) async {
    tester.view.padding = const FakeViewPadding(top: 90);
    addTearDown(tester.view.reset);
    await tester.looksAround();
    final top = 90 / tester.view.devicePixelRatio;
    expect(tester.getTopLeft(band(madeUpSaid)).dy, greaterThanOrEqualTo(top));
    expect(MediaQuery.paddingOf(tester.element(find.byType(Frame))).top, 0);
    await tap(tester, band(startOwnSaid));
    expect(tester.getTopLeft(find.byType(Scaffold)).dy, 0); // as any page is
  });

  group('nothing of their own comes among them:', () {
    Future<void> leadsToTheSheet(WidgetTester tester, Future<void> Function() way) async {
      final before = world.log.length;
      await way();
      await tester.pumpAndSettle();
      expect([there(sheet), there('Start with your own to add yours.')], [true, true]);
      expect(world.log.skip(before).where((it) => it.contains('/phone/add') || it == '/api/profiles'), isEmpty);
      await tester.tap(find.text(notNow));
      await tester.pumpAndSettle();
      expect([there(sheet), isMarked()], [false, true]);
    }

    testWidgets('"+", also with two quick taps', (tester) async {
      await tester.looksAround();
      await leadsToTheSheet(tester, () async {
        await tester.tap(plus);
        await tester.tap(plus);
      });
    });

    testWidgets('someone new, a backup, an export', (tester) async {
      await tester.looksAround();
      for (final row in [addPersonSaid, 'Backups', 'Export']) {
        await tester.goes('Ways');
        await leadsToTheSheet(tester, () => tap(tester, find.text(row)));
      }
    });

    testWidgets('a medicine typed in under Medicines', (tester) async {
      await tester.looksAround();
      await tester.goes('Medicines');
      final add = find.textContaining(RegExp('^Add a medic')).last;
      await leadsToTheSheet(tester, () => tap(tester, add));
    });

    testWidgets("another name, and somebody new from the profile's page", (tester) async {
      await tester.looksAround();
      await tester.goes('Ways');
      await tap(tester, find.text("$exampleName's profile"));
      await tester.enterText(find.byType(TextField).first, 'Zoë');
      await leadsToTheSheet(tester, () => tester.testTextInput.receiveAction(TextInputAction.done));
      expect(world.more.sent, isEmpty);
      await leadsToTheSheet(tester, () => tap(tester, find.text(addPersonSaid)));
    });

    testWidgets('a copy of a made-up paper', (tester) async {
      world.documents = FakeDocuments(['ben']);
      await tester.looksAround();
      await tester.goes('Papers');
      await tester.reads(find.text('Quorvane visit notes'));
      await tap(tester, find.text('Quorvane visit notes'));
      final save = find.textContaining('Save a copy (');
      await tester.reads(save);
      await leadsToTheSheet(tester, () => tap(tester, save));
      expect(world.documents!.asked.where((it) => it.contains('copy')), isEmpty);
    });

    testWidgets('units, which are for everybody on the phone; the rest of the profile can be changed', (tester) async {
      world.more = FakeMore('ben');
      await tester.looksAround();
      await tester.goes('Ways');
      await tap(tester, find.text("$exampleName's profile"));
      for (final field in (answeredMore('ben.profile')['fields'] as List).cast<Map>()) {
        if (!(field['key'] as String).startsWith('units.')) continue;
        final its = find.byKey(ValueKey(field['key'] as String));
        await tester.reads(its);
        await leadsToTheSheet(
          tester,
          () => tap(tester, find.descendant(of: its, matching: find.byType(InkWell)).first),
        );
      }
      expect(world.more.sent, isEmpty);
    });

    testWidgets('"Remind me" on a schedule, and in the form of one', (tester) async {
      await tester.looksAround();
      await tester.goes('Medicines');
      world.meds!.has(page: 'ben.metformin', lines: 'ben.metformin.schedule'); // its is off
      await tap(tester, find.text('Metformin 500 mg').last);
      final sent = world.meds!.changes.length;
      bool isOn() => tester.widget<Switch>(find.byType(Switch).first).value;
      await leadsToTheSheet(tester, () => tap(tester, find.byType(Switch).first));
      expect([isOn(), world.meds!.changes.length], [false, sent]);
      await tap(tester, find.textContaining(RegExp('^Add (a|another) schedule')));
      final remind = find.widgetWithText(SwitchListTile, 'Remind me');
      await tester.reads(remind);
      expect(tester.widget<SwitchListTile>(remind).value, isFalse); // also where a person's own starts with it on
      await leadsToTheSheet(tester, () => tap(tester, remind));
      expect(tester.widget<SwitchListTile>(remind).value, isFalse);
      expect([find.text('Continue').evaluate(), reminders.asked], [isEmpty, 0]);
    });

    testWidgets('a tapped old notification', (tester) async {
      await tester.looksAround();
      for (final profile in [1, 7, null]) {
        await leadsToTheSheet(tester, () async {
          reminders.tap = (profile: profile, at: null);
          reminders.tapped();
        });
      }
    });

    testWidgets("a file another app sends isn't lost: it's asked about once they have their own", (tester) async {
      await tester.looksAround();
      await leadsToTheSheet(tester, () async => world.send(['MyChart.zip']));
      await tester.tap(plus);
      await tester.pumpAndSettle();
      await tester.tap(find.text(startOwnSaid).last);
      await tester.pumpAndSettle();
      expect([there('Get started'), there(sheet)], [true, false]);
      await tap(tester, find.text('Get started'));
      await tester.enterText(find.byType(TextField), 'Zoë');
      await tap(tester, find.text('Go on'));
      expect(there(sheet), isFalse);
      expect(find.textContaining('MyChart.zip'), findsWidgets);
      expect(world.imports!.all('POST phone/add'), hasLength(1)); // the made-up ones'
    });
  });

  testWidgets('no reminder is set for them and no leave asked, whatever the engine has', (tester) async {
    world.reminders = (200, answerOf([due('a', '2099-01-01T08:00:00Z', name: exampleName)]));
    await tester.looksAround();
    await appIs(AppLifecycleState.paused);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect([reminders.told.every((it) => it.all.isEmpty && it.due.isEmpty), reminders.asked], [true, 0]);
    await tap(tester, band(startOwnSaid));
    await tap(tester, find.text('Get started'));
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tap(tester, find.text('Go on'));
    expect(reminders.last, ['a']); // (and a person's own are)
  });


  testWidgets('locked while they are made: nothing shows over the lock, and they are there behind it', (tester) async {
    playsExample(world, reads: 8);
    await tester.opens();
    await tester.tap(find.text(looks));
    await tester.pump(const Duration(milliseconds: 300));
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    world.now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect([lock.state, there('Unlock'), isMarked()], [LockState.locked, true, false]);
    expect([world.data!.names, keptOf(folder)], [[exampleName], jsonEncode({'profile': 1})]);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect([greets(exampleName).evaluate().length, isMarked()], [1, true]);
  });

  testWidgets("where it doesn't work the first page says why, and the next try can", (tester) async {
    playsExample(world);
    world.imports!.says['POST phone/add'] = 'lost';
    await tester.opens();
    await tap(tester, find.text(looks));
    expect([there(notMadeSaid), there('Get started'), world.data!.names], [true, true, isEmpty]);
    playsExample(world);
    await tap(tester, find.text(looks));
    expect([greets(exampleName).evaluate().length, isMarked()], [1, true]);
  });

  for (final (size, text) in const [(Size(360, 640), 2.0), (Size(640, 360), 2.0), (Size(375, 667), 3.1)]) {
    testWidgets('a page is left under the band, also once refused: ${size.width}x${size.height}, text at ${text * 100}%', (
      tester,
    ) async {
      smallPhone(tester, text: text);
      tester.view.physicalSize = size;
      await tester.looksAround();
      void leavesAPage() {
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(Frame)).height, greaterThan(size.height * 2 / 3));
        for (final it in [band(madeUpSaid), band(startOwnSaid), plus]) {
          expect(it.hitTestable(), findsOneWidget);
        }
      }

      leavesAPage();
      world.noRemoving = (500, {'detail': brokeSaid});
      await tester.tap(band(startOwnSaid));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(Frame, skipOffstage: false)).height, greaterThan(size.height * 2 / 3));
      await tester.ensureVisible(find.text(stillThereSaid)); // it scrolls
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(there(stillThereSaid), isFalse);
      leavesAPage();
      await tester.tap(plus);
      await tester.pumpAndSettle();
      await tap(tester, find.text(notNow)); // the sheet can be left too
      leavesAPage();
    });
  }

  testWidgets('with the keyboard up what is typed in stays in sight under the band', (tester) async {
    smallPhone(tester, text: 2);
    await tester.looksAround();
    await tester.goes('Ways');
    await tap(tester, find.text("$exampleName's profile"));
    final field = find.byType(TextField).first;
    await tester.tap(field);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect([band(madeUpSaid).hitTestable().evaluate().length, field.hitTestable().evaluate().length], [1, 1]);
    final its = tester.getRect(field);
    expect(its.top, greaterThanOrEqualTo(tester.getRect(find.byType(OutlinedButton).first).bottom));
    expect(its.bottom, lessThanOrEqualTo(340));
  });

  for (final brightness in Brightness.values) {
    for (final text in [1.0, 2.0]) {
      testWidgets('everyone can use the band and the sheet: ${brightness.name}, text at ${text * 100}%', (
        tester,
      ) async {
        smallPhone(tester, brightness: brightness, text: text);
        await tester.looksAround();
        world.noRemoving = (409, {'detail': 'Not now, please.'});
        await tap(tester, band(startOwnSaid));
        await everyoneCanUseIt(tester, last: 'Not now, please.');
        await tap(tester, find.text('OK'));
        await tester.goes('Records');
        await everyoneCanUseIt(tester, last: madeUpSaid);
        await tester.tap(plus);
        await tester.pumpAndSettle();
        await everyoneCanUseIt(tester, last: notNow);
      });
    }
  }
}
