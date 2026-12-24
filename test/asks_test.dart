import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/adding/asks.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_asker.dart' show appIs;
import 'small_phone.dart';

const post = 'POST jobs/1/review';
const day = 'Which column has the day of each result?', name = 'Which column has the name of each test?';
const when = '“When” (2025-04-01, 2025-05-02)', what = '“What” (Ferritin, Ferritin)', of = '“Of” (ng/mL, ng/mL)';
const apart = 'Keep them as their own chart, “Quixotin (mmol/L)”';
const goOn = 'Pick an answer to go on';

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

  group('an answer', () {
    testWidgets('is sent as it is given, and what the engine then says is what can be added', (tester) async {
      await openAdding(tester);
      await tester.toReview('unit.review');
      expect(find.text('Answer this first'), findsOneWidget);
      expect([isOn(tester, 'Add 1 record'), isPicked(tester, find.text(apart))], [false, false]);
      adding.says[post] = 'unit.apart';
      await picks(tester, find.text(apart));
      expect(given(), [
        {'unit:0': 'apart'},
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
        {'column:0:date': '0'},
        {'column:0:date': '3'},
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
        {'column:0:test': '1'},
        {'column:0:date': '0'},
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
      expect((adding.all('POST jobs/1/add').single.body as Map)['mark'], 'mark of {"name:0":"own"}');
    });
  });

  group('that is not taken:', () {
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
        {'column:0:date': '0'},
      ]);
      expect(find.textContaining('“When”'), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(given().last, {'column:0:test': '1'});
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
      final own = find.text('Keep it as a test of its own');
      final before = tester.getTopLeft(own).dy;
      Focus.of(tester.element(own)).requestFocus();
      await tester.pump();
      final focus = FocusManager.instance.primaryFocus;
      await picks(tester, own);
      await tester.later();
      expect(find.text('13 ng/mL'), findsNothing);
      expect(tester.getTopLeft(own).dy, closeTo(before, .5));
      expect([focus, FocusManager.instance.primaryFocus!.hasFocus], [FocusManager.instance.primaryFocus, isTrue]);
    });

    testWidgets("the questions that wait come first, and don't change places as they are answered", (tester) async {
      Map<String, Object?> ask(String id, {required bool must}) => {
        ...((answered('name.review')['asks'] as List).single as Map).cast<String, Object?>(),
        'id': id,
        'said': 'The question $id',
        'must': must,
        'picked': must ? null : 'own',
      };
      await opens(
        tester,
        'name.review',
        also: {
          'asks': [ask('a', must: false), ask('b', must: true), ask('c', must: false), ask('d', must: true)],
        },
      );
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
      expect(given(), [
        for (final value in [
          ['0'],
          ['0', '4'],
          ['4'],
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
