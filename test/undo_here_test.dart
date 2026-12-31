import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/lock/lock.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'small_phone.dart';
import 'ways.dart';

/// Undo on the page of what was just added: at once, once, and only of that.
const list = 'GET imports', undo = 'POST imports/1/undo?at=1798307049';
const isOut = 'Taken out again', isIn = '18 records added';

void main() {
  setUpAll(realLetters);
  int sent() => adding.all(undo).length;

  /// A file was added to Ben's records, and its page takes taps.
  Future<void> added(WidgetTester tester, {List<String> names = const ['Ben']}) async {
    await openAdding(
      tester,
      names: names,
      says: FakeAdding({'POST jobs/1/add': 'mychart.review.saved', list: 'mychart.imports', undo: 'mychart.undo'}),
    );
    await tester.toReview();
    await tester.pushes('Add 18 records');
    await tester.later();
    expect(find.text(isIn), findsOneWidget);
  }

  void isStillIn() => expect([find.text(isIn).evaluate().length, find.text(isOut).evaluate()], [1, isEmpty]);

  testWidgets("one tap takes it out, by the engine's own undo, without a question", (tester) async {
    await added(tester, names: ['Ben', 'Ada']);
    await tester.pushes('Undo');
    expect([for (final ask in adding.all(undo)) ask.profile], ['1']);
    expect([find.text(isOut).evaluate().length, find.text(isIn).evaluate()], [1, isEmpty]);
    expect(find.text('MyChart.zip'), findsOneWidget);
    for (final said in ["See what's new", 'Undo']) {
      expect(find.text(said), findsNothing);
    }
    await tester.later();
    await tester.pushes('Done');
    await tester.pumpAndSettle();
    expect(find.textContaining('MyChart.zip'), findsNothing);
  });

  testWidgets('every tab asks again once it is out', (tester) async {
    await openAdding(tester);
    await tester.go('Medicines');
    await tester.moves();
    int asked() => world.log.where((step) => step.endsWith('/phone/medications?')).length;
    adding.says.addAll({'POST jobs/1/add': 'mychart.review.saved', list: 'mychart.imports', undo: 'mychart.undo'});
    await tester.toReview();
    await tester.pushes('Add 18 records');
    await tester.later();
    final before = asked();
    await tester.pushes('Undo');
    expect(asked(), before + 1);
  });

  testWidgets('from there another file can be chosen', (tester) async {
    await added(tester);
    await tester.pushes('Undo');
    await tester.later();
    world.toAdd = ['labs.csv'];
    adding.says['GET jobs/1/review'] = 'mychart.reading';
    await tester.pushes('Choose another file');
    expect(find.text('Reading labs.csv'), findsOneWidget);
  });

  testWidgets('a second tap does nothing: neither while it goes, nor on the page after', (tester) async {
    await added(tester);
    final late = adding.holds[undo] = Completer();
    await tester.pushes('Undo');
    expect(find.text('Undoing…'), findsOneWidget);
    await tester.tap(find.text('Undoing…'));
    await tester.tap(find.text("See what's new"));
    await tester.moves();
    late.complete();
    await tester.pump();
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(FilledButton).last));
    await tester.moves();
    expect([sent(), find.text(isOut).evaluate().length], [1, 1]);
  });

  testWidgets("what the undo did to a schedule is said in the engine's words", (tester) async {
    await added(tester);
    adding.says[undo] = but('mychart.undo', {'notes': answered('stays.undo')['notes']});
    await tester.pushes('Undo');
    expect(find.text(notesOf('stays.undo').single), findsOneWidget);
  });

  testWidgets('it was taken out elsewhere already: it says so, and nothing is sent', (tester) async {
    await added(tester);
    adding.says[list] = 'mychart.imports.undone';
    await tester.pushes('Undo');
    expect([sent(), find.text(isOut).evaluate().length], [0, 1]);
  });

  testWidgets('it was taken out just before: the no counts for nothing, as it is out', (tester) async {
    await added(tester);
    adding.says[undo] = () {
      adding.says[list] = 'mychart.imports.undone';
      return 'mychart.undo.again';
    };
    await tester.pushes('Undo');
    expect([sent(), find.text(isOut).evaluate().length], [1, 1]);
  });

  Map<String, Object?> one(Map<String, Object?> other) => {
    'imports': [
      {...((answered('mychart.imports')['imports']! as List).single as Map).cast<String, Object?>(), ...other},
    ],
  };

  testWidgets("one that can't be undone any more says why, and nothing is sent", (tester) async {
    await added(tester);
    final (:notes, :why) = switch ((answered('unread.imports')['imports']! as List).first as Map) {
      final it => (notes: it['notes'], why: it['note'] as String),
    };
    adding.says[list] = (200, one({'can_undo': false, 'notes': notes, 'note': why}));
    await tester.pushes('Undo');
    expect([sent(), find.text(why).evaluate().length], [0, 1]);
    isStillIn();
  });

  testWidgets("the engine's no is said in its words, in sight", (tester) async {
    smallPhone(tester, text: 2);
    await added(tester);
    adding.says[undo] = 'unread.undo';
    await tester.pushes('Undo');
    await tester.pumpAndSettle();
    final why = find.text(answered('unread.undo')['detail']! as String);
    expect(why, findsOneWidget);
    expect(tester.getTopLeft(why).dy, lessThan(tester.view.physicalSize.height));
    isStillIn();
    // It's no dead end
    adding.says[undo] = 'mychart.undo';
    await tester.pushes('Undo');
    expect([find.text(isOut).evaluate().length, why.evaluate()], [1, isEmpty]);
  });

  testWidgets("another import of that number isn't touched", (tester) async {
    await added(tester);
    adding.says[list] = (200, one({'job': 7}));
    await tester.pushes('Undo');
    expect([sent(), find.text(notThereSaid).evaluate().length], [0, 1]);
    isStillIn();
  });

  group('the answer was lost:', () {
    testWidgets('it is out', (tester) async {
      await added(tester);
      adding.says[undo] = () {
        adding.says[list] = 'mychart.imports.undone';
        return FakeAdding.lost;
      };
      await tester.pushes('Undo');
      expect([sent(), find.text(isOut).evaluate().length], [1, 1]);
    });

    testWidgets("it isn't, and a tap tries it again", (tester) async {
      await added(tester);
      adding.says[undo] = FakeAdding.lost;
      await tester.pushes('Undo');
      expect(find.text(notUndoneSaid), findsOneWidget);
      isStillIn();
      adding.says[undo] = 'mychart.undo';
      await tester.pushes('Undo');
      expect([sent(), find.text(isOut).evaluate().length], [2, 1]);
    });

    testWidgets("nobody knows: it doesn't say that nothing was taken out", (tester) async {
      await added(tester);
      adding.says[undo] = () {
        adding.says[list] = FakeAdding.lost;
        return FakeAdding.lost;
      };
      await tester.pushes('Undo');
      expect(find.text(notUndoneSaid), findsNothing);
      isStillIn();
    });
  });

  group('the page was left while it went out, and the tabs say what came of it:', () {
    Future<void> leaves(WidgetTester tester, Object comes) async {
      await added(tester);
      adding.says[undo] = comes;
      final late = adding.holds[undo] = Completer();
      await tester.pushes('Undo');
      await tester.pushes('Done');
      await tester.pumpAndSettle();
      expect(find.text(isIn), findsNothing);
      late.complete();
      await tester.moves();
    }

    testWidgets('it did', (tester) async {
      await leaves(tester, 'mychart.undo');
      expect(find.text('Taken out again: MyChart.zip'), findsOneWidget);
    });

    testWidgets("it didn't", (tester) async {
      await leaves(tester, 'unread.undo');
      expect(find.textContaining("can't be read any more"), findsOneWidget);
    });
  });

  testWidgets('locked while it went out: once it opens it says so, and it went once', (tester) async {
    await added(tester);
    final late = adding.holds[undo] = Completer();
    await tester.pushes('Undo');
    asker.answer = null;
    await tester.awayFor(const Duration(hours: 1));
    late.complete();
    await tester.moves();
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.moves();
    expect([sent(), find.text(isOut).evaluate().length], [1, 1]);
  });

  group('its page was left while it was added, and a line leads back:', () {
    Future<void> hasLine(WidgetTester tester) async {
      await openAdding(
        tester,
        says: FakeAdding({'POST jobs/1/add': 'mychart.review.saved', list: 'mychart.imports', undo: 'mychart.undo'}),
      );
      await tester.toReview();
      final late = adding.holds['POST jobs/1/add'] = Completer();
      await tester.pushes('Add 18 records');
      await tester.back();
      await tester.pumpAndSettle();
      late.complete();
      await tester.moves();
      expect(find.text('Added: MyChart.zip'), findsOneWidget);
    }

    testWidgets('it was taken out in What you added since, and the line goes', (tester) async {
      await hasLine(tester);
      adding.says[undo] = () {
        adding.says[list] = 'mychart.imports.undone';
        return 'mychart.undo';
      };
      await tester.go('Ways');
      await tester.pumpAndSettle();
      for (final said in ['What you added', 'MyChart.zip', 'Undo']) {
        await tester.pushes(said);
        await tester.pumpAndSettle();
      }
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the one that asked, once more
      await tester.pushes('Undo');
      await tester.pumpAndSettle();
      expect(sent(), 1);
      expect(find.text('Added: MyChart.zip', skipOffstage: false), findsNothing);
    });

    testWidgets('it was not, and its page has all it had, with its Undo', (tester) async {
      await hasLine(tester);
      await tester.pushes('Added: MyChart.zip');
      await tester.pumpAndSettle();
      isStillIn();
      expect(find.text('Lab results'), findsOneWidget); // the kinds that came
      await tester.later();
      await tester.pushes('Undo');
      expect([sent(), find.text(isOut).evaluate().length], [1, 1]);
    });

    testWidgets('the page is closed before that is known: the line is there still', (tester) async {
      await hasLine(tester);
      final late = adding.holds[list] = Completer();
      await tester.tap(find.text('Added: MyChart.zip'));
      await tester.moves();
      expect(find.textContaining('records now'), findsNothing);
      await tester.back();
      await tester.pumpAndSettle();
      late.complete();
      await tester.moves();
      expect(find.text('Added: MyChart.zip'), findsOneWidget);
    });
  });

  testWidgets('one the engine has no number for has no Undo here, and says where it is', (tester) async {
    await openAdding(
      tester,
      says: FakeAdding({
        'POST jobs/1/add': but('mychart.review.saved', {'import': null}),
      }),
    );
    await tester.toReview();
    await tester.pushes('Add 18 records');
    await tester.later();
    expect(find.text('Undo'), findsNothing);
    expect(find.textContaining('To take them out again, tap the initial'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('taken out, it fits a small phone with large letters, ${brightness.name}', (tester) async {
      smallPhone(tester, brightness: brightness, text: 2);
      await added(tester);
      adding.says[undo] = but('mychart.undo', {'notes': answered('stays.undo')['notes']});
      await tester.pushes('Undo');
      await tester.later();
      expect(tester.takeException(), isNull);
      final semantics = tester.ensureSemantics();
      expect(await tooSmall(tester), isEmpty);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }
}
