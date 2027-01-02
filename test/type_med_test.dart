import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/screens/meds/med_page.dart' show MedPageBody, aboutSaid, iStoppedSaid, removedSaid;
import 'package:sanguity_app/screens/more/export_page.dart';
import 'package:sanguity_app/told.dart' show scheduleSavedSaid;
import 'package:sanguity_app/typing.dart';

import 'fake_asker.dart' show appIs;
import 'fake_meds.dart';
import 'fake_typing.dart';
import 'may_be_saved.dart';
import 'small_phone.dart';
import 'typing_app.dart';
import 'ways.dart';

void main() {
  final start = recordedTyping['meds.added']!['body'] as Map;

  /// The list has it once it's saved.
  Future<void> open(WidgetTester tester, {List<String> names = const ['Ben']}) async {
    await openTyping(tester, book: 'meds', names: names);
    typing.saved = () => meds
      ..shows['GET medications'] = 'meds.list.1'
      ..has(page: 'meds.page.1', lines: 'meds.schedule.1');
  }

  /// As the engine was sent it.
  Future<void> chooseStart(WidgetTester tester) => tester.chooseDay('Started', 2);

  Future<void> fill(WidgetTester tester) async {
    await tester.type('Name', start['name'] as String);
    await tester.type('Strength', start['strength'] as String);
    await tester.type('Dose and instructions', start['dose'] as String);
    await tester.type('Prescribed by', start['prescriber'] as String);
  }

  testWidgets("from Medications' own button: it's saved, and ends on its page, where its schedule can be set", (
    tester,
  ) async {
    await open(tester);
    await tester.goes('Medicines');
    await tester.on('Add a medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    expect(typing.all('med').single.body, start);
    await tester.unfold(aboutSaid);
    expect(there('Your own entry'), isTrue);
    // Its first line has the strength and the dose
    expect([there('1 tablet in the morning'), there('Dr. Ada Quorvane')], [true, true]);
    expect([there('Strength'), there('Dose and instructions')], [false, false]);
    expect(there('Add a schedule'), isTrue);
    await tester.tapOn(find.byTooltip('Back'));
    expect(there('Taking now'), isTrue);
  });

  testWidgets('from "+" on another tab too', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    await tester.unfold(aboutSaid);
    expect(there('Your own entry'), isTrue);
  });

  testWidgets("what the engine won't take is said at its field and read out, and what was typed stays", (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await tester.on('Save');
    final said = find.text('Give the date it started.');
    expect(said.hitTestable(), findsOneWidget); // scrolled to
    expect(readOut(tester), contains('Give the date it started.'));
    expect(tester.getTopLeft(said).dy, greaterThan(tester.getTopLeft(find.text('Started')).dy));
    expect(tester.getTopLeft(said).dy, lessThan(tester.getTopLeft(find.text('Stopped')).dy));
    expect(textOf(tester, 'Name'), 'Fictionamide');
    await chooseStart(tester);
    expect(said, findsNothing);
    await tester.type('Name', '');
    await tester.on('Save');
    expect(wrongAt(tester, 'Name'), "Give the medication's name.");
    expect(field('Name').hitTestable(), findsOneWidget);
    await tester.type('Name', 'Fictionamide');
    expect(wrongAt(tester, 'Name'), isNull);
    await tester.on('Save');
    await tester.unfold(aboutSaid);
    expect(there('Your own entry'), isTrue);
    semantics.dispose();
  });

  testWidgets("saved, it says that nothing reminds of it yet; not of one that's over, which has no schedule to add", (
    tester,
  ) async {
    await open(tester);
    await tester.toType('A medication');
    expect(there('The name and the day it started are needed. The rest can stay empty.'), isTrue);
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    expect([there(savedMedSaid), there('Add a schedule')], [true, true]);
    await open(tester);
    typing.next['med'] = ['meds.added.2'];
    typing.saved = () => meds
      ..shows['GET medications'] = 'meds.list.2'
      ..has(page: 'meds.page.2', lines: 'meds.schedule.2');
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.chooseDay('Stopped', 20);
    await tester.on('Save');
    expect([there(savedSaid), there(savedMedSaid), there('Add a schedule')], [true, false, false]);
  });

  testWidgets('that nothing reminds of it goes once a schedule is added', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    final day = answered('meds.list.1')['day'];
    recorded['added'] = {
      'status': 201,
      'answer': {...answered('plan.added'), 'day': day},
    };
    meds.next.add('added');
    await tester.on('Add a schedule');
    await tester.on('Save');
    expect([there(savedMedSaid), there(scheduleSavedSaid)], [false, true]);
    await tester.tapOn(find.byTooltip('Back'));
    expect([there(savedMedSaid), there(scheduleSavedSaid)], [false, false]); // seen on its page
  });

  testWidgets("records that can't be read: whether it's saved isn't known, and the two ways on are there", (
    tester,
  ) async {
    const said = "Some of Ben's records can't be read, so this medication may not be saved.";
    recordedTyping['damaged'] = {
      'status': 409,
      'answer': {'detail': said, 'damaged': true},
    };
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    typing.next['med'] = ['damaged'];
    await tester.on('Save');
    expect(find.text(said).hitTestable(), findsOneWidget); // scrolled to
    expect([there(unsureMedSaid), there('Bring back a backup')], [false, true]);
    expect(textOf(tester, 'Name'), 'Fictionamide');
    // One button comes first: the way on, not trying the same again
    expect(find.widgetWithText(FilledButton, 'Save what can be read'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Save'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.on('Save what can be read');
    expect(find.byType(ExportPage), findsOneWidget);
  });

  testWidgets('with large letters a field is as high as what is in it, and stays one line', (tester) async {
    smallPhone(tester, text: 2);
    await open(tester);
    await tester.toType('A medication');
    final low = tester.getSize(field('Dose and instructions')).height;
    await tester.type('Dose and instructions', '1 tablet in the morning,\nwith food');
    expect(textOf(tester, 'Dose and instructions'), isNot(contains('\n')));
    final all = tester.renderObject<RenderEditable>(
      find
          .descendant(
            of: field('Dose and instructions'),
            matching: find.byElementPredicate((it) => it.renderObject is RenderEditable),
          )
          .last,
    );
    expect([all.maxScrollExtent, tester.getSize(field('Dose and instructions')).height > low], [0, true]);
  });

  testWidgets("where its page can't be shown it's said all the same that it's saved", (tester) async {
    await openTyping(tester, book: 'meds');
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    expect(there('Try again'), isTrue);
    expect(there(savedMedSaid), isTrue);
  });

  testWidgets('an answer that got lost: sent again with the same key it is one medication, and its page is found', (
    tester,
  ) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    typing.next['med'] = [FakeTyping.lost];
    await tester.on('Save');
    expect(there(unsureMedSaid), isTrue);
    expect(there(unsureSaid), isFalse); // the engine doesn't know a medication that's there already
    await tester.on('Save');
    expect({for (final ask in typing.all('med')) ask.once}, hasLength(1));
    await tester.unfold(aboutSaid);
    expect(there('Your own entry'), isTrue);
  });

  for (final said in [maybeSaid, maybeFullSaid]) {
    testWidgets("one that may be saved, by the engine's own words, says those, also as it's left: $said", (
      tester,
    ) async {
      await open(tester);
      await tester.toType('A medication');
      await fill(tester);
      await chooseStart(tester);
      typing.next['med'] = [said];
      final asked = meds.times('GET overview');
      await tester.on('Save');
      expect([there(said), there(unsureMedSaid)], [true, false]);
      expect(meds.times('GET overview'), greaterThan(asked));
      await tester.tapOn(find.byTooltip('Back'));
      expect([there(mayBeTyped), there("What you typed here isn't saved.")], [true, false]);
    });
  }

  group('one that may be saved', () {
    Future<void> saves(WidgetTester tester) async {
      await open(tester);
      await tester.toType('A medication');
      await fill(tester);
      await chooseStart(tester);
      typing.next['med'] = [maybeSaid];
      await tester.on('Save');
    }

    Future<void> leaves(WidgetTester tester) async {
      await tester.tapOn(find.byTooltip('Back'));
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
    }

    testWidgets('and is changed: it asks before it saves another', (tester) async {
      await saves(tester);
      await tester.type('Strength', '20 mg');
      expect(there(maybeSaid), isTrue);
      await tester.on('Save');
      expect([there(againAsked), typing.all('med').length], [true, 1]);
      expect(
        there('The first one may be saved. Look in Medicines before you save it again, or there may be two.'),
        isTrue,
      );
      await tester.on('Cancel');
      expect(typing.all('med'), hasLength(1));
      typing.next['med'] = ['meds.added'];
      await tester.on('Save');
      await tester.on(again);
      expect({for (final ask in typing.all('med')) ask.once}, hasLength(2));
    });

    testWidgets('changed and back again it is the same one, with its key', (tester) async {
      await saves(tester);
      await tester.type('Strength', '20 mg');
      await tester.type('Strength', start['strength'] as String);
      await tester.on('Save');
      expect(there(againAsked), isFalse);
      expect({for (final ask in typing.all('med')) ask.once}, hasLength(1));
    });

    testWidgets("the next one refused: that's said too, and the first may be saved all the same", (tester) async {
      await saves(tester);
      await tester.type('Strength', '20 mg');
      typing.next['med'] = [FakeTyping.full];
      await tester.on('Save');
      await tester.on(again);
      expect([there(maybeSaid), there(FakeTyping.fullSaid)], [true, true]);
      expect(jsonDecode(File('${folder.path}/typing.json').readAsStringSync()), {'profile': 1, 'saving': true});
      await leaves(tester);
    });

    testWidgets('the next one refused once the page was left: both are said', (tester) async {
      await saves(tester);
      await tester.type('Strength', '20 mg');
      typing.next['med'] = [FakeTyping.full];
      final slow = typing.holds['med'] = Completer();
      await tester.on('Save');
      await tester.reads(find.text(again));
      await tester.tap(find.text(again));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.leaveWhileSaving();
      slow.complete();
      await tester.pumpAndSettle();
      expect(there('Is it saved? $maybeSaid\n${FakeTyping.fullSaid}'), isTrue);
    });

    testWidgets('as it is on its way', (tester) async {
      await open(tester);
      await tester.toType('A medication');
      await fill(tester);
      await chooseStart(tester);
      final slow = typing.holds['med'] = Completer();
      await tester.tapOn(find.text('Save'), settles: false);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 300));
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
      slow.complete();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('one that may be saved, said once its page was left', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    typing.next['med'] = [maybeSaid];
    final slow = typing.holds['med'] = Completer();
    await tester.tapOn(find.text('Save'), settles: false);
    await tester.leaveWhileSaving();
    slow.complete();
    await tester.pumpAndSettle();
    expect(there('Is it saved? $maybeSaid'), isTrue);
  });

  testWidgets('one whose answer got lost once its page was left: said without that it did not work', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    typing.next['med'] = [FakeTyping.lost];
    final slow = typing.holds['med'] = Completer();
    await tester.tapOn(find.text('Save'), settles: false);
    await tester.leaveWhileSaving();
    slow.complete();
    await tester.pumpAndSettle();
    expect([there(unsureLateSaid), find.textContaining("That didn't work").evaluate()], [true, isEmpty]);
  });

  testWidgets("a phone that's full: the engine's words, and not that it may be saved", (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    typing.next['med'] = [FakeTyping.full];
    await tester.on('Save');
    expect([there(FakeTyping.fullSaid), there(unsureMedSaid)], [true, false]);
  });

  testWidgets("it stays the one's it was typed for, and goes to no page once it was left", (tester) async {
    await open(tester, names: ['Ben', 'Ada']);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    final slow = typing.holds['med'] = Completer();
    await tester.tapOn(find.text('Save'), settles: false);
    await tester.leaveWhileSaving();
    slow.complete();
    await tester.pumpAndSettle();
    expect(there(aboutSaid), isFalse);
    expect(there('What you typed is saved.'), isTrue);
    expect(typing.all('med').single.profile, '1');
  });

  testWidgets('why it stopped is asked only where it did, and goes with it', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    expect(there('Why it stopped'), isFalse);
    await tester.on('Stopped');
    await tester.on('OK');
    await tester.type('Why it stopped', 'It made me dizzy');
    await tester.on('No end date');
    expect(there('Why it stopped'), isFalse);
    typing.next['med'] = ['meds.nostart'];
    await tester.on('Save');
    expect([typing.all('med').single.body['stop'], typing.all('med').single.body['reason']], ['', '']);
  });

  testWidgets('an end that is still to come is not said to be over, nor is why', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    final today = DateTime.now();
    Future<void> ends(int days) async {
      await tester.on(there('Stops') ? 'Stops' : 'Stopped');
      final types = find.byTooltip('Switch to input');
      if (types.evaluate().isNotEmpty) await tester.tapOn(types);
      final day = DateTime(today.year, today.month, today.day + days);
      final its = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
      await tester.enterText(its, '${day.month}/${day.day}/${day.year}');
      await tester.tapOn(find.text('OK'));
    }

    const over = ['Stopped', 'Why it stopped'], ahead = ['Stops', 'Why it stops'];
    List<bool> are(List<String> labels) => [for (final label in labels) there(label)];
    await ends(1);
    expect(
      [are(ahead), are(over)],
      [
        [true, true],
        [false, false],
      ],
    );
    await tester.type('Why it stops', 'A course of ten days');
    await ends(0); // one that ends today is over, as once it's saved
    expect(
      [are(ahead), are(over)],
      [
        [false, false],
        [true, true],
      ],
    );
    expect(textOf(tester, 'Why it stopped'), 'A course of ten days');
    await tester.on('No end date');
    expect(
      [are(ahead), there('Stopped')],
      [
        [false, false],
        true,
      ],
    );
  });

  group('one that is there', () {
    final changed = recordedTyping['meds.changed']!['body'] as Map;

    /// Its page, as it is after the step [n] of what was recorded.
    void has(Object n) => meds
      ..shows['GET medications'] = 'meds.list.$n'
      ..has(page: 'meds.page.$n', lines: 'meds.schedule.$n');

    Future<void> its(WidgetTester tester, [int n = 1]) async {
      await openTyping(tester, book: 'meds');
      has(n);
      await tester.goes('Medicines');
      await tester.on(((recorded['meds.page.$n']!['answer'] as Map)['name'] as String));
      await tester.unfold(aboutSaid);
    }

    /// Not the schedule's, which is above it.
    final itsRemove = find.byWidgetPredicate((it) => it is Text && it.semanticsLabel == 'Remove this medication');

    Future<void> change(WidgetTester tester) async {
      await tester.on('Change');
      await tester.type('Name', changed['name'] as String);
      await tester.type('Strength', changed['strength'] as String);
    }

    testWidgets('Change has the form with what is known, and its page is then by its new name', (tester) async {
      await its(tester);
      await tester.on('Change');
      expect(there('Change this medication'), isTrue);
      expect([textOf(tester, 'Name'), textOf(tester, 'Strength')], ['Fictionamide', '10 mg']);
      expect(there('Mon 2 Nov 2026') || find.textContaining('Nov 2').evaluate().isNotEmpty, isTrue);
      await tester.on('Cancel'); // nothing differs, so nothing is asked
      await change(tester);
      typing.saved = () => has(3);
      await tester.on('Save');
      expect(typing.all('change').single.body, changed);
      expect(there('Change this medication'), isFalse);
      expect(there(savedSaid), isTrue);
      expect(find.text('Fictionamide XR 5 mg'), findsWidgets);
      expect(there('Fictionamide 10 mg'), isFalse);
      await tester.tapOn(find.byTooltip('Back'));
      expect(there('Fictionamide XR 5 mg'), isTrue);
    });

    testWidgets('a problem of the change stands at its field, and one changed since is told below the form', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await its(tester);
      await change(tester);
      typing.next['change'] = ['meds.change.badstop', 'meds.changed.again'];
      await tester.on('Save');
      final said = find.text('The stop date is before the start date.');
      expect(said.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(said).dy, greaterThan(tester.getTopLeft(find.text('Stopped')).dy));
      expect(tester.getTopLeft(said).dy, lessThan(tester.getTopLeft(find.text('Route').first).dy));
      final asked = meds.times('GET ${recorded['meds.page.1']!['asked'].toString().split(' ').last}');
      await tester.on('Save');
      final since = recordedTyping['meds.changed.again']!['answer']['detail'] as String;
      expect(find.text(since).hitTestable(), findsOneWidget);
      expect(readOut(tester), contains(since));
      expect(textOf(tester, 'Name'), 'Fictionamide XR'); // what was typed stays
      expect(
        meds.times('GET ${recorded['meds.page.1']!['asked'].toString().split(' ').last}'),
        greaterThan(asked), // the page behind it
      );
      semantics.dispose();
    });

    testWidgets("a change whose answer got lost may be saved, and is sent again as it was", (tester) async {
      await its(tester);
      await change(tester);
      typing
        ..saved = (() => has(3))
        ..next['change'] = [FakeTyping.lost];
      await tester.on('Save');
      expect(there(unsureMedSaid), isTrue);
      await tester.on('Save');
      expect([for (final ask in typing.all('change')) ask.body], [changed, changed]);
      expect(there(savedSaid), isTrue);
    });

    final stopped = ((recordedTyping['meds.stopped']!['answer'] as Map)['notes'] as List).single['said'] as String;

    testWidgets('that they stopped taking it asks for the day at once, in its form', (tester) async {
      await its(tester);
      typing.next['change'] = ['meds.stopped'];
      await tester.on(iStoppedSaid);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.on('OK');
      await tester.on('Save');
      expect((typing.all('change').single.body as Map)['stop'], isNotEmpty);
    });

    testWidgets("what a change made of its schedule is said on its page, and the reminders are asked for", (
      tester,
    ) async {
      await its(tester);
      await change(tester);
      typing
        ..saved = (() => has('stopped'))
        ..next['change'] = ['meds.stopped'];
      final reminded = world.remindersAsked;
      await tester.on('Save');
      expect(there('$savedSaid\n$stopped'), isTrue);
      expect(world.remindersAsked, greaterThan(reminded));
      await tester.tapOn(find.byTooltip('Back'));
      expect(there('$savedSaid\n$stopped'), isTrue); // over the tab too, until it's closed
    });

    for (final (over, stops) in [(true, 'yesterday'), (false, 'today'), (false, null)]) {
      testWidgets(
        'what its schedule asked for ${over ? 'goes' : 'stays'} once ${stops == null ? 'its note is another' : 'it stopped $stops'}',
        (tester) async {
          const asks = 'Schedule saved. If you took the one for 8:00 AM today, mark that one Skipped.';
          recorded['asks'] = {
            'status': 201,
            'answer': {...answered('meds.line'), 'done_said': asks},
          };
          addTearDown(() => recorded.remove('asks'));
          await its(tester);
          meds.next.add('asks');
          await tester.on('Add a schedule');
          await tester.on('Save');
          expect(there(asks), isTrue);
          await tester.on('Change');
          if (stops != null) {
            final day = DateTime.now().subtract(Duration(days: over ? 1 : 0));
            await tester.on('Stopped');
            final types = find.byTooltip('Switch to input');
            if (types.evaluate().isNotEmpty) await tester.tapOn(types);
            await tester.enterText(
              find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
              '${day.month}/${day.day}/${day.year}',
            );
            await tester.on('OK');
          } else {
            await tester.type('Note', 'With food');
          }
          typing.next['change'] = ['meds.stopped'];
          await tester.on('Save');
          expect(there(asks), !over);
        },
      );
    }

    testWidgets('and has its day once another day came, as it can say "today"', (tester) async {
      await its(tester);
      await change(tester);
      typing
        ..saved = (() => has('stopped'))
        ..next['change'] = ['meds.stopped'];
      await tester.on('Save');
      expect(find.textContaining('Said on').evaluate(), isEmpty);
      final list = recorded['meds.list.stopped']!['answer'] as Map, day = list['day'];
      addTearDown(() => list['day'] = day);
      list['day'] = '2031-01-02';
      await appIs(AppLifecycleState.paused);
      world
        ..zone = 'Asia/Tokyo'
        ..now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect([there('$savedSaid\n$stopped'), find.textContaining('Said on').evaluate().length], [true, 1]);
    });

    testWidgets('and is said over the tabs where the form was left', (tester) async {
      await its(tester);
      await change(tester);
      typing.next['change'] = ['meds.stopped'];
      final slow = typing.holds['change'] = Completer();
      await tester.tapOn(find.text('Save'), settles: false);
      await tester.leaveWhileSaving();
      slow.complete();
      await tester.pumpAndSettle();
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.textContaining(stopped), findsOneWidget);
    });

    testWidgets('a change saved after its form was left is said, and its page shows it', (tester) async {
      await its(tester);
      await change(tester);
      typing.saved = () => has(3);
      final slow = typing.holds['change'] = Completer();
      await tester.tapOn(find.text('Save'), settles: false);
      await tester.leaveWhileSaving();
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.text('Fictionamide XR 5 mg'), findsWidgets);
      await tester.tapOn(find.byTooltip('Back'));
      expect(there(savedSaid), isTrue);
    });

    testWidgets('Remove asks with what goes with it as it is now, and only then removes it', (tester) async {
      await its(tester, 3);
      has(4); // a schedule came since the page was opened
      final asks = (recorded['meds.page.4']!['answer'] as Map)['own']['remove']['asks'] as String;
      expect(asks, contains('Its schedule goes too'));
      await tester.on('Remove');
      expect(there('Remove Fictionamide XR 5 mg?'), isTrue);
      expect(there(asks), isTrue);
      await tester.on('Cancel');
      expect(typing.all('remove'), isEmpty);
      typing.saved = () => has(5);
      await tester.tapOn(itsRemove);
      await tester.on('Remove');
      expect(typing.all('remove').single.what, recordedTyping['meds.removed']!['asked']);
      expect(there(removedSaid), isTrue);
      expect(there('Your own entry'), isFalse);
      expect(there('No medications yet') || there('Taking now') || there('Ended'), isTrue);
    });

    testWidgets("Remove whose answer got lost: it's gone, and that's said", (tester) async {
      await its(tester, 4);
      typing
        ..saved = (() => has(5))
        ..next['remove'] = [FakeTyping.lost];
      await tester.tapOn(itsRemove);
      await tester.on('Remove');
      expect(there(removedSaid), isTrue);
      expect(there('Your own entry'), isFalse);
    });

    testWidgets("one that was gone already is gone; where nothing was done that's said on its page", (tester) async {
      await its(tester, 4);
      typing.next['remove'] = [FakeTyping.lost, 'meds.removed.again'];
      await tester.tapOn(itsRemove);
      await tester.on('Remove');
      expect(there(brokeSaid), isTrue);
      expect(there('Your own entry'), isTrue);
      await tester.tapOn(itsRemove);
      await tester.on('Remove');
      expect(there(removedSaid), isTrue);
    });

    testWidgets("one that has to stay says why, and nothing is asked or sent", (tester) async {
      final semantics = tester.ensureSemantics();
      await its(tester, 6);
      has(7); // a dose was logged since
      final why = (recorded['meds.page.7']!['answer'] as Map)['own']['remove']['refused'] as String;
      await tester.on('Remove');
      expect(readOut(tester), contains(why));
      expect(find.byType(AlertDialog), findsNothing);
      expect(typing.all('remove'), isEmpty);
      semantics.dispose();
    });

    testWidgets('its Change is right under what to take, and its Remove folded below the rest', (tester) async {
      await its(tester);
      final semantics = tester.ensureSemantics();
      double top(Finder it) => tester.getTopLeft(it).dy;
      final change = top(find.bySemanticsLabel('Change this medication'));
      expect(change, greaterThan(top(find.text('1 tablet in the morning').first)));
      expect(change, lessThan(top(find.text('Log a dose'))));
      expect(top(itsRemove), greaterThan(top(find.text(aboutSaid))));
      await tester.unfold(aboutSaid);
      expect([itsRemove.evaluate(), there('Change')], [isEmpty, true]);
      semantics.dispose();
    });

    for (final large in [false, true]) {
      testWidgets(
        'why one has to stay comes into sight at the top, over its Change${large ? ', with large letters' : ''}',
        (tester) async {
          smallPhone(tester, text: large ? 2 : 1);
          await its(tester, 6);
          typing.next['remove'] = ['meds.remove.refused'];
          await tester.tapOn(itsRemove);
          await tester.on('Remove');
          final said = find.text(recordedTyping['meds.remove.refused']!['answer']['detail'] as String);
          expect(said.hitTestable(), findsOneWidget);
          expect(tester.getTopLeft(said).dy, lessThan(tester.getTopLeft(find.text('Change')).dy));
          await tester.unfold(aboutSaid);
          expect(said, findsOneWidget);
        },
      );
    }

    testWidgets('one refused as it was sent says why', (tester) async {
      await its(tester, 6);
      typing.next['remove'] = ['meds.remove.refused'];
      await tester.tapOn(itsRemove);
      await tester.on('Remove');
      expect(there(recordedTyping['meds.remove.refused']!['answer']['detail'] as String), isTrue);
      expect(there('Your own entry'), isTrue);
    });

    testWidgets('one just added and removed again: only that it is removed is said', (tester) async {
      await open(tester);
      await tester.toType('A medication');
      await fill(tester);
      await chooseStart(tester);
      await tester.on('Save');
      expect(there(savedMedSaid), isTrue);
      typing.saved = () => has(5);
      await tester.unfold(aboutSaid);
      await tester.tapOn(itsRemove);
      await tester.on('Remove');
      expect(there(removedSaid), isTrue);
      expect(there(savedMedSaid), isFalse);
    });

    testWidgets("while it's removed no dose is logged and no schedule added", (tester) async {
      await its(tester);
      expect([tester.takes('Log a dose'), tester.takes('Add a schedule')], [true, true]);
      typing.saved = () => has(5);
      final slow = typing.holds['remove'] = Completer();
      await tester.tapOn(itsRemove);
      await tester.tapOn(find.text('Remove').last, settles: false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(there('Removing…'), isTrue);
      expect([tester.takes('Log a dose'), tester.takes('Add a schedule')], [false, false]);
      slow.complete();
      await tester.pumpAndSettle();
      expect(there(removedSaid), isTrue);
    });

    testWidgets("a lost Remove is one also where a newer reading of its page is the one that finds it gone", (
      tester,
    ) async {
      await its(tester, 4);
      typing
        ..saved = (() => has(5))
        ..next['remove'] = [FakeTyping.lost];
      await tester.tapOn(itsRemove);
      meds
        ..readingsOf = (recorded['meds.page.4']!['asked'] as String)
        ..readings = [];
      await tester.tapOn(find.text('Remove').last, settles: false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(meds.readings, hasLength(1));
      final page = tester.state(find.byType(MedPageBody)).widget as MedPageBody;
      page.changes.told(); // something else came in
      await tester.pump();
      expect(meds.readings, hasLength(2));
      meds.readings![0].complete();
      await tester.pump(const Duration(milliseconds: 50));
      for (final it in [...meds.readings!.skip(1)]) {
        it.complete();
      }
      meds.readings = null;
      await tester.pumpAndSettle();
      expect(there(removedSaid), isTrue);
      expect(there('Your own entry') || there('Try again'), isFalse);
    });

    testWidgets('a start from before the calendar begins opens it on its first day', (tester) async {
      final page = recorded['meds.page.1']!, own = (page['answer'] as Map)['own'] as Map;
      final fields = own['fields'] as Map, start = fields['start'];
      fields['start'] = '1890-05-01'; // as a file can have it
      addTearDown(() => fields['start'] = start);
      await its(tester);
      await tester.on('Change');
      await tester.on('Started');
      expect(tester.widget<DatePickerDialog>(find.byType(DatePickerDialog)).initialDate, DateTime(1900));
      await tester.on('Cancel');
      expect(find.textContaining('1890'), findsOneWidget);
    });

    for (final (has, opens) in [(null, 'today'), ('2025-12-01', 'the day it has')]) {
      testWidgets('Stopped opens on $opens, never on the day it started', (tester) async {
        final page = recorded['meds.page.1']!, fields = ((page['answer'] as Map)['own'] as Map)['fields'] as Map;
        final start = fields['start'], stop = fields['stop'];
        addTearDown(
          () => fields
            ..['start'] = start
            ..['stop'] = stop,
        );
        fields
          ..['start'] = '2025-11-07'
          ..['stop'] = has ?? '';
        await its(tester);
        await tester.on('Change');
        await tester.on('Stopped');
        final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
        final asked = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog)).initialDate;
        expect(asked, has == null ? today : DateTime(2025, 12));
      });
    }

    testWidgets("a strength that's only a part of the one in its name is shown", (tester) async {
      final page = recorded['meds.page.1']!, was = page['answer'];
      addTearDown(() => page['answer'] = was);
      final it = jsonDecode(jsonEncode(was)) as Map<String, Object?>;
      ((it['own'] as Map)['fields'] as Map)['strength'] = '50 mcg';
      (it['facts'] as List).first['said'] = '50 mcg';
      for (final (name, isShown) in [('Fictionamide 250 mcg', true), ('Fictionamide 50 mcg', false)]) {
        page['answer'] = {...it, 'name': name};
        await openTyping(tester, book: 'meds');
        has(1);
        await tester.goes('Medicines');
        await tester.on((was as Map)['name'] as String);
        await tester.unfold(aboutSaid);
        expect([there('Strength'), there('50 mcg')], [isShown, isShown], reason: name);
      }
    });

    testWidgets('two taps on Remove ask once', (tester) async {
      await its(tester, 4);
      meds.holds = Completer();
      await tester.tapOn(itsRemove, settles: false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takes('Remove'), isFalse);
      expect(tester.takes('Change'), isFalse);
      meds.holds!.complete();
      meds.holds = null;
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    everyoneCanUse('its page', last: 'Remove', show: (tester) => its(tester));
    everyoneCanUse(
      'the question',
      last: 'Cancel',
      show: (tester) async {
        await its(tester);
        await tester.on('Remove');
      },
    );
    everyoneCanUse(
      'why it stays',
      last: 'Remove',
      show: (tester) async {
        await its(tester, 7);
        await tester.on('Remove');
      },
    );
    everyoneCanUse(
      'the form for a change',
      last: 'Cancel',
      show: (tester) async {
        await its(tester);
        await change(tester);
        typing.next['change'] = ['meds.change.badstop'];
        await tester.on('Save');
      },
    );
  });

  testWidgets("one the records brought has neither Change nor Remove for itself", (tester) async {
    final semantics = tester.ensureSemantics();
    await openTyping(tester);
    meds.shows
      ..['GET medications'] = 'ben.list'
      ..addAll((bensMeds()).shows);
    await tester.goes('Medicines');
    await tester.on('Metformin 500 mg');
    expect(there('Log a dose'), isTrue);
    await tester.unfold(aboutSaid);
    await tester.ensureVisible(find.text(iStoppedSaid));
    await tester.pump();
    for (final does in ['Change', 'Remove']) {
      expect(find.bySemanticsLabel('$does this medication'), findsNothing);
    }
    expect(find.bySemanticsLabel('$iStoppedSaid: Metformin 500 mg'), findsOneWidget);
    semantics.dispose();
  });

  everyoneCanUse(
    'the form for a medication',
    last: 'Cancel',
    show: (tester) async {
      await open(tester);
      await tester.toType('A medication');
      await fill(tester);
      await tester.on('Save');
    },
  );
  everyoneCanUse(
    'the sheet with what can be typed',
    last: 'A medication',
    show: (tester) async {
      await open(tester);
      await tester.tapOn(plus);
      await tester.on('Type it in');
    },
  );
}
