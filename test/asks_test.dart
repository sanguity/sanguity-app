import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/screens/adding/asks.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_asker.dart' show appIs;
import 'small_phone.dart';

const post = 'POST jobs/1/review';
const day = 'Which column has the day of each result?', name = 'Which column has the name of each test?';
const when = '“When” (2025-04-01, 2025-05-02)', what = '“What” (Ferritin, Ferritin)', of = '“Of” (ng/mL, ng/mL)';
const apart = 'Keep them as their own chart, “Quixotin (mmol/L)”';
const own = 'Keep it as a test of its own';
const goOn = 'Pick an answer to go on';

/// What stands for the option that says [said]: the engine's own affair, so it's never written here.
String valueOf(String review, String ask, String said) {
  final its = (answered(review)['asks'] as List).cast<Map>().singleWhere((it) => it['id'] == ask);
  return (its['options'] as List).cast<Map>().singleWhere((it) => it['said'] == said)['value'] as String;
}

void main() {
  Finder card(String asks) => find.ancestor(of: find.text(asks), matching: find.byType(AskCard));
  Finder option(String asks, String said) => find.descendant(of: card(asks), matching: find.text(said));
  bool isPicked(WidgetTester tester, Finder what) =>
      tester.getSemantics(what).getSemanticsData().flagsCollection.isChecked == CheckedState.isTrue;
  bool isOn(WidgetTester tester, String said) =>
      tester
          .widget<ButtonStyleButton>(find.ancestor(of: find.text(said), matching: find.bySubtype<ButtonStyleButton>()))
          .onPressed !=
      null;

  /// What was answered, in the order it came to the engine.
  List<Object?> given() => [for (final ask in adding.all(post)) (ask.body as Map)['answers']];

  /// A tap that's drawn, while the engine may not have answered it.
  Future<void> picks(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> opens(WidgetTester tester, String review, {Map<String, Object?> also = const {}}) async {
    await openAdding(tester);
    adding.keepsAnswers(review, also: also);
    await tester.pickFile();
    await tester.later();
  }

  Future<void> locks(WidgetTester tester) async {
    asker.answer = null;
    await tester.awayFor(const Duration(hours: 1));
  }

  /// Open again, and what's asked for then is drawn: a moment hasn't gone by.
  Future<void> unlocks(WidgetTester tester) async {
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The name's question, with one more to pick from.
  (int, Object?) more({String picked = '“Quixotin Level”'}) => but('name.review', {
    'mark': 'one more, $picked',
    'asks': [
      {
        ...((answered('name.review')['asks'] as List).single as Map).cast<String, Object?>(),
        'picked': valueOf('name.review', 'name:0', picked),
        'options': [
          {'value': 'serum', 'said': '“Quixotin Serum”', 'own': false},
          ...((answered('name.review')['asks'] as List).single as Map)['options'] as List,
        ],
      },
    ],
  });

  group('an answer', () {
    testWidgets('is sent as it is given, and what the engine then says is what can be added', (tester) async {
      await openAdding(tester);
      await tester.toReview('unit.review');
      expect(find.text('Answer this first'), findsOneWidget);
      expect([isOn(tester, 'Add 1 record'), isPicked(tester, find.text(apart))], [false, false]);
      adding.says[post] = 'unit.apart';
      await picks(tester, find.text(apart));
      expect(given(), [
        {'unit:0': valueOf('unit.review', 'unit:0', apart)},
      ]);
      expect(find.text('Quixotin (mmol/L)'), findsOneWidget); // what it's saved as then
      expect(find.text(changedSaid), findsNothing);
      await tester.later();
      expect([find.text(goOn).evaluate(), isPicked(tester, find.text(apart))], [isEmpty, isTrue]);
      adding.says['POST jobs/1/add'] = 'unit.apart.saved';
      await tester.pushes('Add 1 record');
      expect(adding.all('POST jobs/1/add').single.body, {'mark': answered('unit.apart')['mark']});
      expect(find.text('1 record added'), findsOneWidget);
    });

    testWidgets('can be changed, and taken back', (tester) async {
      await openAdding(tester);
      await tester.toReview('unit.apart');
      adding.says[post] = 'unit.back';
      await picks(tester, find.text('Take the answer back'));
      await tester.later();
      expect(given().single, {'unit:0': null});
      expect([isPicked(tester, find.text(apart)), isOn(tester, 'Add 1 record')], [false, false]);
      expect(find.text('Take the answer back'), findsNothing);
    });

    testWidgets('where the engine is sure can be another, and has nothing to take back', (tester) async {
      await openAdding(tester);
      await tester.toReview('name.review');
      expect(isPicked(tester, find.text('“Quixotin Level”')), isTrue);
      expect([find.text('Answer this first').evaluate(), find.text('Take the answer back').evaluate()], [
        isEmpty,
        isEmpty,
      ]);
      expect(isOn(tester, 'Add 1 record'), isTrue);
      adding.says[post] = 'name.own';
      await picks(tester, find.text('Keep it as a test of its own'));
      await tester.later();
      expect([for (final said in ['“Quixotin Level”', 'Keep it as a test of its own']) isPicked(tester, find.text(said))], [
        false,
        true,
      ]);
    });

    testWidgets('the button waits for the engine, and then a moment, as the tap can be of what was there before', (
      tester,
    ) async {
      await opens(tester, 'name.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, find.text('Keep it as a test of its own'));
      expect([isOn(tester, 'Add 1 record'), isPicked(tester, find.text('Keep it as a test of its own'))], [
        false,
        true,
      ]);
      late.complete();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(isOn(tester, 'Add 1 record'), isFalse);
      await tester.later();
      expect(isOn(tester, 'Add 1 record'), isTrue);
    });
  });

  group('quick ones', () {
    testWidgets('to one question: one at a time, and the last one is what stays', (tester) async {
      await opens(tester, 'columns.review');
      final late = adding.holds[post] = Completer();
      for (final said in [when, what, of]) {
        await picks(tester, option(day, said));
      }
      expect(given().length, 1);
      expect(isPicked(tester, option(day, of)), isTrue);
      late.complete();
      await tester.moves();
      expect(given(), [
        {'column:0:date': valueOf('columns.review', 'column:0:date', when)},
        {'column:0:date': valueOf('columns.review', 'column:0:date', of)},
      ]);
      expect([for (final said in [when, what, of]) isPicked(tester, option(day, said))], [false, false, true]);
    });

    testWidgets('to two questions both count, in the order they were given', (tester) async {
      await opens(tester, 'columns.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, option(name, what));
      await picks(tester, option(day, when));
      late.complete();
      await tester.moves();
      expect(given(), [
        {'column:0:test': valueOf('columns.review', 'column:0:test', what)},
        {'column:0:date': valueOf('columns.review', 'column:0:date', when)},
      ]);
      expect([isPicked(tester, option(name, what)), isPicked(tester, option(day, when))], [true, true]);
    });

    testWidgets('while one is on its way, nothing is added and no older review comes back', (tester) async {
      await opens(tester, 'name.review');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final old = adding.holds['GET jobs/1/review'] = Completer();
      await tester.pushes('Ready to check: MyChart.zip'); // which asks again
      await picks(tester, find.text('Keep it as a test of its own'));
      await tester.pump(const Duration(milliseconds: 50));
      old.complete();
      await tester.moves();
      expect(isPicked(tester, find.text('Keep it as a test of its own')), isTrue);
      await tester.later();
      adding.says['POST jobs/1/add'] = 'name.own';
      await tester.pushes('Add 1 record');
      expect((adding.all('POST jobs/1/add').single.body as Map)['mark'], 'mark of {"name:0":"${valueOf('name.review', 'name:0', own)}"}');
    });
  });

  group("an export for somebody born on another day", () {
    const here = 'The same person, born May 2, 2015', theirs = 'The same person, born Mar 14, 1986';
    const add = 'Add 1 record', stays = 'Your birth date here stays as it is.';

    testWidgets('asks whose it is before anything is added, and the review follows each answer', (tester) async {
      await openAdding(tester);
      await tester.toReview('born.review');
      expect(find.text('Answer this first'), findsOneWidget);
      expect([isOn(tester, add), find.text(stays).evaluate()], [false, isEmpty]);
      adding.says[post] = 'born.here';
      await picks(tester, find.text(here));
      await tester.later();
      expect([isOn(tester, add), find.text(stays).evaluate().length], [true, 1]);
      expect(find.text("1 thing can't be added. See below."), findsOneWidget);
      adding.says[post] = 'born.theirs';
      await picks(tester, find.text(theirs));
      await tester.later();
      expect([isOn(tester, add), find.text(stays).evaluate()], [true, isEmpty]);
      expect(given(), [
        {'born': 'keep'},
        {'born': 'export'},
      ]);
    });

    testWidgets("somebody else's isn't added here, and why stands at the button", (tester) async {
      await openAdding(tester);
      await tester.toReview('born.review');
      adding.says[post] = 'born.other';
      await picks(tester, find.text('Someone else'));
      await tester.later();
      expect(isOn(tester, add), isFalse);
      expect(find.text(answered('born.other')['said'] as String).hitTestable(), findsOneWidget);
    });

    testWidgets('its group about the person has the person as its sign', (tester) async {
      await openAdding(tester);
      await tester.toReview('born.review');
      final head = find.ancestor(of: find.text('About Ben'), matching: find.byType(Row)).first;
      final sign = tester.widget<LucideIcon>(find.descendant(of: head, matching: find.byType(LucideIcon)).first);
      expect(sign.icon, Lucide.user);
    });
  });

  group('a review that changed by itself', () {
    testWidgets('takes no answer for a moment, as the tap was meant for what was there before', (tester) async {
      await opens(tester, 'name.review');
      await locks(tester);
      adding.says['GET jobs/1/review'] = more();
      await unlocks(tester);
      expect(find.text(changedSaid), findsOneWidget);
      await tester.ensureVisible(find.text(own));
      await tester.pump();
      await tester.tap(find.text(own));
      await tester.pump(const Duration(milliseconds: 50));
      expect([given(), find.text(changedSaid).evaluate().length], [isEmpty, 1]);
      await tester.later();
      await picks(tester, find.text(own));
      expect(given(), hasLength(1));
    });

    testWidgets('nor after an "Add" that was refused for it', (tester) async {
      await openAdding(tester);
      await tester.toReview('name.review');
      adding.says['POST jobs/1/add'] = (409, {'detail': 'It changed.', 'review': more().$2});
      await tester.tap(find.text('Add 1 record'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(changedSaid), findsOneWidget);
      await tester.ensureVisible(find.text(own));
      await tester.pump();
      await tester.tap(find.text(own));
      await tester.pump(const Duration(milliseconds: 50));
      expect(given(), isEmpty);
    });

    testWidgets('nor as it was read again within the moment', (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.answered');
      adding.says['POST jobs/1/add'] = 'columns.next';
      adding.says[post] = 'columns.again';
      await tester.tap(find.text('Read the spreadsheet'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await picks(tester, find.text('Yes, pick them again'));
      expect(given(), isEmpty);
      await tester.later();
      await picks(tester, find.text('Yes, pick them again'));
      expect(given(), hasLength(1));
    });

    testWidgets('nor in the sheet of a long list', (tester) async {
      await opens(tester, 'payments.review', also: {'asks': lots()});
      await tester.pushes('Pick from 9');
      await tester.pumpAndSettle();
      adding.says['GET jobs/1/review'] = but('payments.review', {'mark': 'another', 'asks': lots(' too')});
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await locks(tester);
      await unlocks(tester);
      expect(find.text('“Category 1 too” (1)').hitTestable(), findsOneWidget);
      await tester.tap(find.text('“Category 1 too” (1)'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(given(), isEmpty);
    });

    testWidgets('says so until the next review comes, not until the next tap', (tester) async {
      await opens(tester, 'name.review');
      await locks(tester);
      adding.says['GET jobs/1/review'] = more();
      await unlocks(tester);
      await tester.later();
      final late = adding.holds[post] = Completer();
      adding.says[post] = more(picked: own);
      await picks(tester, find.text(own));
      expect(find.text(changedSaid), findsOneWidget);
      late.complete();
      await tester.moves();
      expect([find.text(changedSaid).evaluate(), isPicked(tester, find.text(own))], [isEmpty, isTrue]);
    });

    testWidgets("after the person's own answer the next one needn't wait", (tester) async {
      await opens(tester, 'columns.review');
      await picks(tester, option(day, when));
      await tester.pump(const Duration(milliseconds: 50));
      await picks(tester, option(name, what));
      expect(given(), hasLength(2));
    });

    testWidgets('is seen before an answer that waited behind the lock is sent, and still says that it changed', (
      tester,
    ) async {
      await opens(tester, 'columns.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, option(day, when));
      await picks(tester, option(name, what));
      await locks(tester);
      // Another import has changed it meanwhile, and the first answer was lost with that
      final columns = answered('columns.review');
      adding.says['GET jobs/1/review'] = (200, {...columns, 'mark': 'another', 'title': 'Another title'});
      adding.says[post] = but('columns.one', {'title': 'Another title'});
      late.complete();
      await tester.moves();
      final looks = adding.asked.length;
      await unlocks(tester);
      await tester.moves();
      expect([for (final ask in adding.asked.skip(looks)) ask.what].where((it) => it.contains('jobs/1/review')), [
        'GET jobs/1/review',
        post,
      ]);
      expect(find.text(changedSaid), findsOneWidget);
    });
  });

  group('an earlier answer', () {
    const other = '“Zorblax”: which of your tests is it?', first = '“Quixotin”: which of your tests is it?';

    /// Two names are asked about, with these picks; the first one's question is another one, once another test was saved.
    Map<String, Object?> two({String one = '“Quixotin Level”', String two = '“Quixotin Level”', bool isChanged = false}) => {
      'mark': '$one $two $isChanged',
      'asks': [
        for (final (id, said, picked) in [('name:0', first, one), ('name:1', other, two)])
          {
            ...((more(picked: picked).$2 as Map)['asks'] as List).single as Map,
            if (!isChanged || id != 'name:0') 'options': ((answered('name.review')['asks'] as List).single as Map)['options'],
            'id': id,
            'said': said,
          },
      ],
    };

    testWidgets('that turned back into the pick of the engine behind the lock: said, and nothing is taken at once', (
      tester,
    ) async {
      await openAdding(tester);
      await tester.toReview(but('name.review', two()));
      adding.says[post] = but('name.review', two(one: own));
      await picks(tester, option(first, own));
      final late = adding.holds[post] = Completer();
      await picks(tester, option(other, own));
      await locks(tester);
      adding.says['GET jobs/1/review'] = but('name.review', two(two: own, isChanged: true));
      late.complete();
      await tester.moves();
      await unlocks(tester);
      expect([isPicked(tester, option(first, '“Quixotin Level”')), isPicked(tester, option(other, own))], [true, true]);
      expect(find.text(changedSaid), findsOneWidget);
      expect([option(first, otherPickSaid).evaluate().length, option(other, otherPickSaid).evaluate()], [1, isEmpty]);
      await tester.ensureVisible(option(first, own));
      await tester.pump();
      await tester.tap(option(first, own));
      await tester.pump(const Duration(milliseconds: 50));
      expect(given(), hasLength(2));
      await tester.later();
      await picks(tester, option(first, own));
      expect(option(first, otherPickSaid), findsNothing);
    });

    testWidgets('that turned back while another one was on its way: the same', (tester) async {
      await openAdding(tester);
      await tester.toReview(but('name.review', two()));
      adding.says[post] = but('name.review', two(one: own));
      await picks(tester, option(first, own));
      adding.says[post] = but('name.review', two(two: own, isChanged: true));
      await picks(tester, option(other, own));
      await tester.pump(const Duration(milliseconds: 50));
      expect([find.text(changedSaid).evaluate().length, option(first, otherPickSaid).evaluate().length], [1, 1]);
      expect(isOn(tester, 'Add 1 record'), isFalse);
    });

    testWidgets('that left a long list and is asked again: said', (tester) async {
      await openAdding(tester);
      await tester.toReview('many.review');
      final [_, gone as Map, ...] = answered('many.review')['asks'] as List;
      final said = gone['said'] as String;
      adding.says[post] = 'many.one';
      await picks(tester, find.descendant(of: card(said), matching: find.byType(RadioListTile<String>)));
      await tester.later();
      expect([card(said).evaluate(), find.text(changedSaid).evaluate()], [isEmpty, isEmpty]);
      adding.says[post] = 'many.review'; // without its answer
      final next = (answered('many.one')['asks'] as List)[1] as Map;
      await picks(tester, find.descendant(of: card(next['said'] as String), matching: find.byType(RadioListTile<String>)));
      await tester.moves();
      expect([find.text(changedSaid).evaluate().length, option(said, otherPickSaid).evaluate().length], [1, 1]);
    });

    testWidgets('one of a long list whose reply was lost, but that was kept, has left it: nothing changed', (tester) async {
      await openAdding(tester);
      await tester.toReview('many.review');
      final said = ((answered('many.review')['asks'] as List)[1] as Map)['said'] as String;
      adding.says[post] = FakeAdding.lost;
      adding.says['GET jobs/1/review'] = 'many.one';
      await picks(tester, find.descendant(of: card(said), matching: find.byType(RadioListTile<String>)));
      await tester.moves();
      expect([card(said).evaluate(), find.text(changedSaid).evaluate()], [isEmpty, isEmpty]);
      adding.says['GET jobs/1/review'] = 'many.review'; // without its answer
      await locks(tester);
      await unlocks(tester);
      expect([find.text(changedSaid).evaluate().length, option(said, otherPickSaid).evaluate().length], [1, 1]);
    });

    testWidgets("whose question isn't asked any more, and nobody knows of the answer: it says that it changed", (
      tester,
    ) async {
      await opens(tester, 'name.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, find.text(own));
      await locks(tester);
      adding.says['GET jobs/1/review'] = but('name.review', {'asks': <Object>[], 'mark': 'none'});
      late.complete();
      await tester.moves();
      await unlocks(tester);
      expect(find.text(changedSaid), findsOneWidget);
    });

    testWidgets('that was kept, though its reply and the look after it were lost: nothing changed', (tester) async {
      await opens(tester, 'name.review');
      final keeps = adding.says['GET jobs/1/review']!, takes = adding.says[post]! as Object Function();
      adding.says['GET jobs/1/review'] = FakeAdding.lost;
      adding.says[post] = () {
        takes();
        return FakeAdding.lost;
      };
      await picks(tester, find.text(own));
      await tester.moves();
      adding.says['GET jobs/1/review'] = keeps;
      adding.holds[post] = Completer(); // it's sent again
      await locks(tester);
      await unlocks(tester);
      expect([find.text(changedSaid).evaluate(), find.text(otherPickSaid).evaluate()], [isEmpty, isEmpty]);
      expect(isPicked(tester, find.text(own)), isTrue);
    });

    testWidgets('where nothing was picked before, a pick is no other one', (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.review');
      await locks(tester);
      adding.says['GET jobs/1/review'] = 'columns.one';
      await unlocks(tester);
      expect([find.text(changedSaid).evaluate().length, find.text(otherPickSaid).evaluate()], [1, isEmpty]);
    });

    testWidgets('goes with the file as that is read again: what is asked then is new', (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.answered');
      adding.says['POST jobs/1/add'] = adding.says['GET jobs/1/review'] = 'columns.again.add';
      await tester.pushes('Read the spreadsheet');
      adding.says['GET jobs/1/review'] = 'columns.one';
      await tester.nextLook();
      expect([find.byType(AskCard).evaluate().length, find.text(otherPickSaid).evaluate()], [greaterThan(1), isEmpty]);
    });
  });

  testWidgets('a tap once it is open again waits for the look at what holds by then', (tester) async {
    await opens(tester, 'name.review');
    await locks(tester);
    final look = adding.holds['GET jobs/1/review'] = Completer();
    adding.says['GET jobs/1/review'] = but('name.review', {'headline': '9 new records', 'mark': 'nine'});
    await unlocks(tester);
    adding.says[post] = but('name.own', {'headline': '9 new records', 'mark': 'nine, own'});
    await picks(tester, find.text(own));
    expect(given(), isEmpty);
    look.complete();
    await tester.moves();
    expect(given(), hasLength(1));
    expect([find.text(changedSaid).evaluate().length, isPicked(tester, find.text(own))], [1, true]);
  });

  group('that is not taken:', () {
    testWidgets('what was said of it goes with the next answer', (tester) async {
      await opens(tester, 'name.review');
      final keeps = adding.says[post]!;
      adding.says[post] = 'unit.refused';
      await picks(tester, find.text(own));
      await tester.moves();
      final said = answered('unit.refused')['detail'] as String;
      expect(find.text(said), findsOneWidget);
      adding.says[post] = keeps;
      await picks(tester, find.text(own));
      await tester.moves();
      expect([find.text(said).evaluate(), isPicked(tester, find.text(own))], [isEmpty, isTrue]);
    });

    testWidgets("the engine's words on its card, which shows what the engine has", (tester) async {
      await opens(tester, 'columns.one');
      adding.says[post] = 'unit.refused';
      await picks(tester, option(day, what));
      await tester.moves();
      expect(option(day, answered('unit.refused')['detail'] as String), findsOneWidget);
      expect([isPicked(tester, option(day, what)), isPicked(tester, option(day, when))], [false, true]);
    });

    testWidgets('lost, and not kept: that is said', (tester) async {
      await opens(tester, 'name.review');
      adding.says[post] = FakeAdding.lost;
      await picks(tester, find.text('Keep it as a test of its own'));
      await tester.moves();
      expect(find.text(notAnsweredSaid), findsOneWidget);
      expect(isPicked(tester, find.text('“Quixotin Level”')), isTrue);
    });

    testWidgets('lost, but kept: it shows as any other', (tester) async {
      await opens(tester, 'name.review');
      adding.says[post] = () {
        adding.says['GET jobs/1/review'] = 'name.own';
        return FakeAdding.lost;
      };
      await picks(tester, find.text('Keep it as a test of its own'));
      await tester.moves();
      expect([find.text(notAnsweredSaid).evaluate(), find.text(changedSaid).evaluate()], [isEmpty, isEmpty]);
      expect(isPicked(tester, find.text('Keep it as a test of its own')), isTrue);
    });

    testWidgets('lost, and nothing can be asked: both are sent once that works again', (tester) async {
      await opens(tester, 'columns.review');
      final keeps = [adding.says[post]!, adding.says['GET jobs/1/review']!];
      final late = adding.holds[post] = Completer();
      adding.says[post] = adding.says['GET jobs/1/review'] = FakeAdding.lost;
      await picks(tester, option(day, when));
      await picks(tester, option(name, what));
      late.complete();
      await tester.moves();
      await tester.nextLook();
      await tester.nextLook();
      expect(find.byType(AskCard), findsNothing);
      adding.says[post] = keeps.first;
      adding.says['GET jobs/1/review'] = keeps.last;
      await tester.pushes('Try again');
      expect([isPicked(tester, option(day, when)), isPicked(tester, option(name, what))], [true, true]);
      expect(find.text(notAnsweredSaid), findsNothing);
    });

    testWidgets('once it was added elsewhere: what came of it shows', (tester) async {
      await opens(tester, 'unit.review');
      adding.says[post] = 'unit.late';
      adding.says['GET jobs/1/review'] = 'unit.apart.saved';
      await picks(tester, find.text(apart));
      await tester.moves();
      expect(find.text('1 record added'), findsOneWidget);
    });
  });

  group('the lock', () {
    testWidgets('an answer that comes behind it is not shown, and is there once it opens; the next waits for that', (
      tester,
    ) async {
      await opens(tester, 'columns.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, option(day, when));
      await picks(tester, option(name, what));
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      late.complete();
      await tester.moves();
      expect(given(), [
        {'column:0:date': valueOf('columns.review', 'column:0:date', when)},
      ]);
      expect(find.textContaining('“When”'), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(given().last, {'column:0:test': valueOf('columns.review', 'column:0:test', what)});
      expect([isPicked(tester, option(day, when)), isPicked(tester, option(name, what))], [true, true]);
      expect(find.text(changedSaid), findsNothing);
    });

    testWidgets('nothing of what the engine says behind it is taken', (tester) async {
      await openAdding(tester);
      await tester.toReview('unit.review');
      final late = adding.holds[post] = Completer();
      adding.says[post] = 'unit.apart';
      await picks(tester, find.text(apart));
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      late.complete();
      await tester.moves();
      expect(find.text('Quixotin (mmol/L)', skipOffstage: false), findsNothing);
      adding.says['GET jobs/1/review'] = 'unit.apart';
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(find.text('Quixotin (mmol/L)'), findsOneWidget);
    });

    testWidgets("an answer that wasn't kept is said, and that something else changed", (tester) async {
      await opens(tester, 'name.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, find.text(own));
      await locks(tester);
      adding.says['GET jobs/1/review'] = more();
      late.complete();
      await tester.moves();
      await unlocks(tester);
      expect([isPicked(tester, find.text(own)), isPicked(tester, find.text('“Quixotin Level”'))], [false, true]);
      expect([find.text(notAnsweredSaid).evaluate().length, find.text(changedSaid).evaluate().length], [1, 1]);
    });

    testWidgets("one that was lost, with a newer one to the same question that waits: nothing is said of it", (
      tester,
    ) async {
      await opens(tester, 'columns.review');
      final late = adding.holds[post] = Completer();
      final keeps = adding.says[post]!;
      adding.says[post] = FakeAdding.lost;
      await picks(tester, option(day, when));
      await picks(tester, option(day, of));
      await locks(tester);
      late.complete();
      await tester.moves();
      adding.says[post] = keeps;
      await unlocks(tester);
      await tester.moves();
      expect(isPicked(tester, option(day, of)), isTrue);
      expect([find.text(notAnsweredSaid).evaluate(), find.text(changedSaid).evaluate()], [isEmpty, isEmpty]);
    });

    testWidgets("one that was kept is told as neither, and what shows takes no tap at once", (tester) async {
      await opens(tester, 'name.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, find.text(own));
      await locks(tester);
      adding.says['GET jobs/1/review'] = more(picked: own);
      late.complete();
      await tester.moves();
      await unlocks(tester);
      expect(isPicked(tester, find.text(own)), isTrue);
      expect([find.text(notAnsweredSaid).evaluate(), find.text(changedSaid).evaluate()], [isEmpty, isEmpty]);
      await tester.tap(find.text('“Quixotin Level”'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(given(), hasLength(1));
    });

    testWidgets('a reply that comes once it is open again: what holds is asked for', (tester) async {
      await opens(tester, 'name.review');
      final late = adding.holds[post] = Completer();
      await picks(tester, find.text(own));
      await locks(tester);
      await unlocks(tester);
      late.complete();
      await tester.moves();
      expect(isPicked(tester, find.text(own)), isTrue);
      expect(find.text(notAnsweredSaid), findsNothing);
      await tester.later();
      expect(isOn(tester, 'Add 1 record'), isTrue);
    });

    testWidgets('what was answered is there after going back, and after the app was closed', (tester) async {
      await opens(tester, 'columns.review');
      await picks(tester, option(day, when));
      await tester.moves();
      await tester.back();
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.pumpAndSettle();
      expect(isPicked(tester, option(day, when)), isTrue);
      adding.says['GET jobs?state=preview'] = 'mychart.jobs.waiting';
      final id = ((recorded['mychart.jobs.waiting']!['answer'] as List).single as Map)['id'];
      adding.says['GET jobs/$id/review'] = adding.says['GET jobs/1/review']!;
      await openAgain(tester);
      await tester.moves();
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.pumpAndSettle();
      expect(isPicked(tester, option(day, when)), isTrue);
    });
  });

  group('before it can go on', () {
    testWidgets('a line over the button leads to the first question without an answer', (tester) async {
      await opens(tester, 'columns.one');
      expect(isOn(tester, 'Read the spreadsheet'), isFalse);
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text(name).hitTestable(), findsNothing);
      await tester.tap(find.text(goOn));
      await tester.pumpAndSettle();
      expect(find.text(name).hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(card(name)).dy, lessThan(200));
    });

    testWidgets("the engine's own words come first", (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.twice');
      expect(find.text(answered('columns.twice')['said'] as String), findsOneWidget);
      expect(find.text(goOn), findsNothing);
      expect(isOn(tester, 'Read the spreadsheet'), isFalse);
    });

    testWidgets('it is read again with the answers, and no change is spoken of', (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.answered');
      adding.says['POST jobs/1/add'] = 'columns.again.add';
      adding.says['GET jobs/1/review'] = 'columns.again.add';
      await tester.pushes('Read the spreadsheet');
      expect(adding.all('POST jobs/1/add').single.body, {'mark': answered('columns.answered')['mark']});
      expect(find.text('Reading MyChart.zip'), findsOneWidget);
      adding.says['GET jobs/1/review'] = 'columns.read';
      await tester.nextLook();
      expect(find.text('2 new records'), findsOneWidget);
      expect(find.text(changedSaid), findsNothing);
    });

    testWidgets('an answer that still waited as the file is read again is of no use to the next review', (tester) async {
      await opens(tester, 'columns.review');
      adding.says[post] = adding.says['GET jobs/1/review'] = 'columns.again.add';
      final late = adding.holds[post] = Completer();
      await picks(tester, option(day, when));
      await picks(tester, option(name, what));
      late.complete();
      await tester.moves();
      adding.says['GET jobs/1/review'] = 'columns.review';
      await tester.nextLook();
      await tester.later();
      expect(find.text('Answer this first'), findsWidgets);
      expect(given(), hasLength(1));
    });

    testWidgets('read again before the app was told: no change is spoken of either', (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.answered');
      adding.says['POST jobs/1/add'] = 'columns.read';
      await tester.pushes('Read the spreadsheet');
      expect([find.text('2 new records').evaluate().length, find.text(changedSaid).evaluate()], [1, isEmpty]);
    });

    testWidgets('a second reading that takes long says so too', (tester) async {
      await openAdding(tester);
      await tester.toReview('columns.answered');
      await tester.pump(const Duration(minutes: 5));
      adding.says['POST jobs/1/add'] = adding.says['GET jobs/1/review'] = 'columns.again.add';
      await tester.pushes('Read the spreadsheet');
      expect(find.textContaining('Still reading'), findsNothing);
      await tester.pump(slowAfter);
      await tester.moves();
      expect(find.textContaining('Still reading'), findsOneWidget);
    });
  });

  group('the place', () {
    testWidgets('stays on the next question as an answered one gives way to others', (tester) async {
      await openAdding(tester);
      await tester.toReview('many.review');
      final said = [for (final ask in answered('many.review')['asks'] as List) (ask as Map)['said'] as String];
      await tester.ensureVisible(card(said[1]));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(card(said[2])).dy;
      adding.says[post] = 'many.one';
      await tester.tap(find.descendant(of: card(said[1]), matching: find.byType(RadioListTile<String>)));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (card(said[1]).evaluate().isEmpty) expect(tester.getTopLeft(card(said[2])).dy, closeTo(before, .5));
      }
      expect(card(said[1]), findsNothing);
      expect(find.text(said[2]).hitTestable(), findsOneWidget);
    });

    testWidgets('stays on the answered one, with the groups as they were and the focus where it was', (tester) async {
      await opens(tester, 'name.review');
      await tester.pushes('Lab results'); // closed by hand
      await tester.pumpAndSettle();
      final its = find.text(own);
      final before = tester.getTopLeft(its).dy;
      Focus.of(tester.element(its)).requestFocus();
      await tester.pump();
      final focus = FocusManager.instance.primaryFocus;
      await picks(tester, its);
      await tester.later();
      expect(find.text('13 ng/mL'), findsNothing);
      expect(tester.getTopLeft(its).dy, closeTo(before, .5));
      expect([focus, FocusManager.instance.primaryFocus!.hasFocus], [FocusManager.instance.primaryFocus, isTrue]);
    });

    testWidgets("the questions that wait come first, and don't change places as they are answered", (tester) async {
      Map<String, Object?> ask(String id, {required bool must}) => {
        ...((answered('name.review')['asks'] as List).single as Map).cast<String, Object?>(),
        'id': id,
        'said': 'The question $id',
        'must': must,
        'picked': must ? null : valueOf('name.review', 'name:0', own),
      };
      await opens(
        tester,
        'name.review',
        also: {
          'asks': [ask('a', must: false), ask('b', must: true), ask('c', must: false), ask('d', must: true)],
        },
      );
      // What's to be added stands between them, and those that can wait come after it
      double top(Finder it) => tester.getTopLeft(it).dy;
      expect(top(card('The question d')), lessThan(top(find.text('Lab results'))));
      expect(top(card('The question a')), greaterThan(top(find.text('Lab results'))));
      List<String> order() => [for (final it in tester.widgetList<AskCard>(find.byType(AskCard))) it.ask.id];
      expect(order(), ['b', 'd', 'a', 'c']);
      // This answer has the file read again, so the others needn't wait for one
      adding.says[post] = but('name.review', {
        'asks': [for (final id in ['a', 'b', 'c', 'd']) ask(id, must: false)],
      });
      await picks(tester, option('The question d', 'Keep it as a test of its own'));
      await tester.later();
      expect(order(), ['b', 'd', 'a', 'c']);
    });
  });

  group('several at once', () {
    const which = 'Which categories are for care?';
    testWidgets('each tap sends all that are ticked; the last one gone, it is unanswered again', (tester) async {
      await opens(tester, 'payments.review');
      await picks(tester, option(which, '“Medical” (2)'));
      await picks(tester, option(which, '“Pharmacy” (1)'));
      await picks(tester, option(which, '“Medical” (2)'));
      await picks(tester, option(which, '“Pharmacy” (1)'));
      final [medical, pharmacy] = [
        for (final said in ['“Medical” (2)', '“Pharmacy” (1)']) valueOf('payments.review', 'pay:0', said),
      ];
      expect(given(), [
        for (final value in [
          [medical],
          [medical, pharmacy],
          [pharmacy],
          null,
        ])
          {'pay:0': value},
      ]);
    });

    testWidgets('"None of these" is an answer', (tester) async {
      await opens(tester, 'payments.review');
      await picks(tester, option(which, 'None of these'));
      expect(given().single, {'pay:0': <String>[]});
      expect(isPicked(tester, option(which, 'None of these')), isTrue);
      await picks(tester, option(which, '“Rent” (1)'));
      expect(isPicked(tester, option(which, 'None of these')), isFalse);
    });

    testWidgets('more than six: a sheet to pick from, with a search', (tester) async {
      await opens(tester, 'payments.review', also: {'asks': lots()});
      expect(find.text('“Category 7” (1)'), findsNothing);
      await tester.pushes('Pick from 9');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'gory 7');
      await tester.pumpAndSettle();
      expect([find.text('“Category 7” (1)').evaluate().length, find.text('“Category 6” (1)').evaluate()], [1, isEmpty]);
      await tester.tap(find.text('“Category 7” (1)'));
      await tester.moves();
      expect(given().single, {
        'pay:0': ['7'],
      });
      expect(isPicked(tester, find.text('“Category 7” (1)').last), isTrue);
      await tester.enterText(find.byType(TextField), 'nothing such');
      await tester.pumpAndSettle();
      expect(find.text('Nothing found'), findsOneWidget);
      await tester.pushes('Done');
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('“Category 7” (1)'), findsOneWidget); // on its card
    });

    testWidgets('the sheet of a question that is gone says so', (tester) async {
      await opens(tester, 'payments.review', also: {'asks': lots()});
      await tester.pushes('Pick from 9');
      await tester.pumpAndSettle();
      adding.says['GET jobs/1/review'] = 'columns.again.add';
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      expect(find.text("This isn't asked any more."), findsOneWidget);
      await tester.pushes('Done');
      expect(find.text('Reading MyChart.zip'), findsOneWidget);
    });
  });

  testWidgets('the sheet of an import that ended elsewhere says that nothing is asked any more', (tester) async {
    await opens(tester, 'payments.review', also: {'asks': lots()});
    await tester.pushes('Pick from 9');
    await tester.pumpAndSettle();
    adding.says['GET jobs/1/review'] = (404, {'detail': 'It is gone.'});
    await locks(tester);
    await unlocks(tester);
    await tester.moves();
    expect(find.text("This isn't asked any more."), findsOneWidget);
  });

  group('picked as for an earlier file', () {
    Map<String, Object?> earlier(String from, String mark) => {
      'mark': mark,
      'asks': [
        for (final ask in answered(from)['asks'] as List)
          {...(ask as Map).cast<String, Object?>(), 'must': false, 'why': 'As you picked before.'},
      ],
    };

    testWidgets('it reads as a suggestion, not as an answer of theirs', (tester) async {
      await openAdding(tester);
      await tester.toReview(but('columns.answered', earlier('columns.answered', 'x')));
      expect(find.text('As you picked before.'), findsNWidgets(4));
      expect(isPicked(tester, option(day, when)), isTrue);
      expect([find.text('Answered').evaluate(), find.text('Take the answer back').evaluate()], [isEmpty, isEmpty]);
      expect(isOn(tester, 'Read the spreadsheet'), isTrue);
    });

    testWidgets("one column for two things: what's wrong still stands at the button", (tester) async {
      await openAdding(tester);
      await tester.toReview(but('columns.twice', earlier('columns.twice', 'x')));
      final said = find.text(answered('columns.twice')['said'] as String);
      expect(said, findsOneWidget);
      expect(find.ancestor(of: said, matching: find.byType(TextButton)), findsOneWidget);
    });
  });

  testWidgets("an option's value can be any text", (tester) async {
    final ask = (lots().single as Map).cast<String, Object?>();
    await opens(
      tester,
      'payments.review',
      also: {
        'asks': [
          {
            ...ask,
            'options': [
              for (final value in ['none', '', '{"a": 1}']) {'value': value, 'said': 'The value $value', 'own': false},
            ],
          },
        ],
      },
    );
    await picks(tester, find.text('The value none'));
    expect(given().single, {
      ask['id']: ['none'],
    });
  });

  testWidgets("the app's own options are told from the file's in words", (tester) async {
    await openAdding(tester);
    await tester.toReview('columns.review');
    const unit = 'Which column has the unit?';
    expect(option(unit, ownSaid), findsOneWidget);
    expect(find.text(ownSaid), findsOneWidget); // the other questions have none of the app's
  });

  testWidgets('picking the columns again is asked last, and nothing waits for it', (tester) async {
    await openAdding(tester);
    await tester.toReview('columns.next');
    expect([find.text('Answer this first').evaluate(), isOn(tester, 'Add 2 records')], [isEmpty, isTrue]);
    adding.says[post] = 'columns.again';
    await picks(tester, find.text('Yes, pick them again'));
    await tester.later();
    expect(isOn(tester, 'Pick the columns'), isTrue);
  });

  group('for everyone:', () {
    for (final (name, says, last) in <(String, Object, String)>[
      ('a unit', 'unit.review', "Don't add"),
      ('a unit that was answered', 'unit.apart', 'Add 1 record'),
      ('payments', 'payments.review', "Don't add"),
      ('a sign', 'payments.sign', 'Read the payments'),
      ("a lab's name", 'name.review', 'Add 1 record'),
      ('one column for two things', 'columns.twice', "Don't add"),
      ('forty questions', 'many.review', "Don't add"),
      (
        'the longest options',
        but('columns.review', {
          'said': 'word ' * 60,
          'asks': [
            {
              'id': 'x',
              'said': 'word ' * 80,
              'why': 'W' * 400,
              'must': true,
              'many': false,
              'options': [
                {'value': '0', 'said': 'W' * 120, 'own': false},
                {'value': '1', 'said': 'word ' * 24, 'own': true},
              ],
              'picked': '0',
            },
          ],
        }),
        "Don't add",
      ),
    ]) {
      everyoneCanUse(
        name,
        last: last,
        show: (tester) async {
          await openAdding(tester);
          await tester.toReview(says);
        },
      );
    }
    everyoneCanUse(
      'the sheet of a long list',
      last: 'Done',
      show: (tester) async {
        await opens(tester, 'payments.review', also: {'asks': lots('W' * 100)});
        await tester.pushes('Pick from 9');
      },
    );
  });
}

/// A question with nine to pick from.
List<Object?> lots([String more = '']) => [
  {
    ...((answered('payments.review')['asks'] as List)[1] as Map).cast<String, Object?>(),
    'options': [
      for (var i = 0; i < 9; i++) {'value': '$i', 'said': '“Category $i$more” (1)', 'own': false},
    ],
  },
];
