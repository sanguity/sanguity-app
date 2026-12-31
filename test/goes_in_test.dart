import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/adding/review.dart';
import 'package:sanguity_app/screens/page.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_asker.dart' show appIs;
import 'small_phone.dart';
import 'ways.dart';

/// A file that needs no answer goes in by itself, and by itself only then.
const goesIn = "A health export goes straight into Ben's records, and you can take it back. Anything else, you check first.";
const nothingYet = "Nothing is added yet. You'll see what's in it first.";
const add = 'POST jobs/1/add', review = 'GET jobs/1/review';

void main() {
  setUpAll(realLetters);
  int sent() => adding.all(add).length;
  File note() => File('${folder.path}/reading.json');

  /// Picked, and being read.
  Future<void> picks(WidgetTester tester, {List<String> names = const ['Ben']}) async {
    await openAdding(tester, names: names, says: FakeAdding({add: 'one.review.saved'}));
    await tester.pickFile(['export.zip']);
    expect(find.text('Reading export.zip'), findsOneWidget);
  }

  Future<void> isRead(WidgetTester tester, [Object as = 'health.review']) async {
    adding.says[review] = as;
    await tester.nextLook();
  }

  testWidgets('read, it is added without a tap, as the very one that was read, and once', (tester) async {
    await picks(tester);
    expect([find.text(goesIn).evaluate().length, find.text(nothingYet).evaluate()], [1, isEmpty]);
    await isRead(tester);
    expect(adding.all(add).single.body, {'mark': answered('health.review')['mark']});
    expect(find.text('1 record added'), findsOneWidget);
    await tester.nextLook();
    await tester.awayFor(const Duration(seconds: 5));
    expect(sent(), 1);
  });

  testWidgets("while it's added the page says so, with nothing to tap that could be meant for something else", (
    tester,
  ) async {
    await picks(tester);
    final late = adding.holds[add] = Completer();
    await isRead(tester);
    expect(find.text('Adding export.zip'), findsOneWidget);
    expect(find.text(goesIn), findsOneWidget);
    for (final said in ['Check before adding', 'Stop', 'Add 1 record', "Don't add"]) {
      expect(find.text(said), findsNothing, reason: said);
    }
    late.complete();
    await tester.moves();
    expect(find.text('1 record added'), findsOneWidget);
  });

  testWidgets('one that says something to look at stops at the check', (tester) async {
    await picks(tester);
    await isRead(tester, 'partly.review');
    expect([sent(), find.text('Check before adding').evaluate().length], [0, 1]);
  });

  testWidgets('what only the app has a reason to stop for says that first', (tester) async {
    Map<String, Object?> group(String name, {bool ahead = false}) => {
      'name': name,
      'n': 1,
      'rows': [
        {'what': 'Flu vaccine', 'value': null, 'day': '2028-01-01', 'ahead': ahead},
      ],
      'more': 0,
    };
    for (final (why, other) in <(String, Map<String, Object?>)>[
      (
        'Something here is dated after today. Check the days before you add it.',
        {
          'groups': [group('Lab results'), group('Vaccines', ahead: true)],
        },
      ),
      (
        // (what else is said of it stops nothing, so that isn't why)
        'Something here is dated after today. Check the days before you add it.',
        {
          'left': "1 thing can't be added. See below.",
          'notes': [
            {'open': true, 'read': true, 'said': 'An order has no date.'},
          ],
          'groups': [group('Lab results'), group('Vaccines', ahead: true)],
        },
      ),
      (
        'This brings more than records. Look at it before you add it.',
        {
          'groups': [group('Lab results'), group('About Ben')],
        },
      ),
    ]) {
      await picks(tester);
      await isRead(tester, but('one.review', {'title': 'MyChart export', ...other}));
      expect([sent(), find.text(why).evaluate().length], [0, 1], reason: why);
      expect(tester.getTopLeft(find.text(why)).dy, lessThan(tester.getTopLeft(find.text('Lab results')).dy));
      if (other['left'] case final String left) {
        expect(tester.getTopLeft(find.text(why)).dy, lessThan(tester.getTopLeft(find.text(left)).dy));
      }
      // It's open, not a tap away
      if (other['groups'] != null) expect(find.text('Flu vaccine'), findsWidgets, reason: why);
    }
  });

  testWidgets('any other file stops though there is nothing to say of it: that is the ordinary check', (tester) async {
    for (final title in ['Lab results spreadsheet', 'Lab report', 'Payments spreadsheet', 'Something new']) {
      await picks(tester);
      await isRead(tester, but('one.review', {'title': title}));
      expect([sent(), find.text('Check before adding').evaluate().length], [0, 1], reason: title);
      // Nothing is said of why
      expect(find.byType(Note), findsNothing, reason: title);
      expect(find.text(leftHeadingSaid), findsNothing, reason: title);
      await tester.later();
      await tester.awayFor(const Duration(seconds: 5));
      expect(sent(), 0);
      await tester.pushes('Add 1 record');
      expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
    }
  });

  testWidgets('while it is checked, all there is to look at shows at once', (tester) async {
    await picks(tester);
    await isRead(
      tester,
      but('one.review', {
        'notes': [
          for (var i = 1; i <= 7; i++) {'open': true, 'read': true, 'said': 'Column $i was not read.'},
        ],
      }),
    );
    expect(find.textContaining('was not read.'), findsNWidgets(7));
    expect(find.textContaining('Show all'), findsNothing);
  });

  // In the engine's words for such files, whose reader alone says so
  for (final (what, left, why) in [
    (
      'with two people in it',
      "Some things can't be added. See below.",
      "labs.csv: the column “Patient” (column 1) wasn't read. It has more than one value, so check that all of these results are one person's.",
    ),
    (
      "of somebody else",
      "Some things can't be added. See below.",
      "labs.csv: the column “Patient” (column 1) wasn't read.",
    ),
    (
      'with a cancelled row',
      "Some things can't be added. See below.",
      "labs.csv: the column “Status” (column 5) wasn't read. 1 row is marked cancelled, withdrawn or entered in error there, and was read as a result all the same (line 3).",
    ),
    (
      'whose days could be months',
      null,
      "labs.csv: dates like 03/04/2025 could be read either way and nothing in the file settles it, so they were read as month/day. Check the dates if that's wrong.",
    ),
  ]) {
    testWidgets('a spreadsheet $what stops, and the check says why first', (tester) async {
      await picks(tester);
      await isRead(
        tester,
        but('one.review', {
          'left': left,
          'notes': [
            {'open': true, 'read': true, 'said': why},
          ],
        }),
      );
      expect([sent(), find.text('Check before adding').evaluate().length], [0, 1]);
      double top(String said) => tester.getTopLeft(find.text(said)).dy;
      expect(find.text(why), findsOneWidget);
      expect(top(why), lessThan(top('Lab results')));
      if (left != null) expect(top(left), lessThan(top(why)));
      await tester.later();
      await tester.pushes('Add 1 record');
      expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
    });
  }

  group('nobody looks at its page as it was read, so it waits to be checked:', () {
    Future<void> waits(WidgetTester tester) async {
      expect(sent(), 0);
      await tester.later();
      expect([find.text(notHereSaid).evaluate().length, sent()], [1, 0]);
      await tester.pushes('Add 1 record');
      expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
    }

    testWidgets('they had gone back', (tester) async {
      await picks(tester);
      await tester.back();
      await isRead(tester);
      await tester.pushes('Ready to check: export.zip');
      await waits(tester);
    });

    testWidgets("another person's records show by then", (tester) async {
      await picks(tester, names: ['Ben', 'Ada']);
      await tester.back();
      await tester.choose('Ada');
      await isRead(tester);
      expect([sent(), find.textContaining('export.zip').evaluate()], [0, isEmpty]);
      await tester.choose('Ben');
      await tester.pushes('Ready to check: export.zip');
      await waits(tester);
      expect(adding.all(add).single.profile, '1');
    });

    testWidgets('something else came over it', (tester) async {
      await picks(tester);
      world.send(['ada.pdf']);
      await tester.moves();
      expect(find.text("Add to Ben's records?"), findsOneWidget);
      await isRead(tester);
      expect(sent(), 0);
      await tester.pushes("Don't add");
      await tester.pumpAndSettle();
      await waits(tester);
    });

    testWidgets('the phone had something else in front', (tester) async {
      await picks(tester);
      await appIs(AppLifecycleState.inactive);
      await isRead(tester);
      expect(sent(), 0);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      await waits(tester);
    });
  });

  group('a file of which something was left out goes in, and the page after says what:', () {
    void saysIt() {
      expect(find.text('18 records added'), findsOneWidget);
      for (final said in [answered('mychart.review')['left']! as String, ...notesOf('mychart.review')]) {
        expect(find.text(said), findsOneWidget, reason: said);
      }
    }

    testWidgets('at once', (tester) async {
      await picks(tester);
      adding.says[add] = 'mychart.review.saved';
      await isRead(tester, 'mychart.review');
      expect(adding.all(add).single.body, {'mark': answered('mychart.review')['mark']});
      saysIt();
      expect(find.text('Messages'), findsOneWidget);
    });

    testWidgets('put away and locked while it was added', (tester) async {
      await picks(tester);
      adding.says[add] = 'mychart.review.saved';
      final late = adding.holds[add] = Completer();
      await isRead(tester, 'mychart.review');
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says[review] = 'mychart.review.saved';
      late.complete();
      await tester.moves();
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(sent(), 1);
      saysIt();
      expect(find.text('Messages'), findsOneWidget); // the kinds are there still
    });

    testWidgets('the answer was lost', (tester) async {
      await picks(tester);
      adding.says[add] = () {
        adding.says[review] = 'mychart.review.saved';
        return FakeAdding.lost;
      };
      await isRead(tester, 'mychart.review');
      expect(sent(), 1);
      saysIt();
    });

    testWidgets("nobody looks at its page: it waits, and isn't added unsaid", (tester) async {
      await picks(tester);
      await tester.back();
      await isRead(tester, 'mychart.review');
      expect([sent(), find.text('Ready to check: export.zip').evaluate().length], [0, 1]);
    });
  });

  testWidgets('locked as it was read: nothing is sent behind the lock, and once it opens it is asked for anew', (
    tester,
  ) async {
    await picks(tester);
    final late = adding.holds[review] = Completer();
    adding.says[review] = 'health.review';
    await tester.pump(const Duration(seconds: 1));
    asker.answer = null;
    await tester.awayFor(const Duration(hours: 1));
    late.complete();
    adding.holds.clear();
    await tester.nextLook();
    expect(sent(), 0);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.moves();
    expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
  });

  testWidgets('locked while it is added: what came of it is said once it opens, and it is added once', (tester) async {
    await picks(tester);
    final late = adding.holds[add] = Completer();
    await isRead(tester);
    asker.answer = null;
    await tester.awayFor(const Duration(hours: 1));
    adding.says[review] = 'one.review.saved';
    late.complete();
    await tester.moves();
    expect(find.text('1 record added', skipOffstage: false), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.moves();
    expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
  });

  testWidgets("one they tried to stop doesn't go in, though that didn't work", (tester) async {
    await picks(tester);
    adding.says['POST stop'] = FakeAdding.lost;
    await tester.pushes('Stop');
    expect([find.text(nothingYet).evaluate().length, find.text(goesIn).evaluate()], [1, isEmpty]);
    await isRead(tester);
    expect([sent(), find.text('Add 1 record').evaluate().length], [0, 1]);
  });

  testWidgets('one stopped as it was read is thrown away', (tester) async {
    await picks(tester);
    adding.says
      ..[review] = 'health.review'
      ..['POST jobs/1/discard'] = 'mychart.discard'
      ..['POST stop'] = (200, {'stopped': false});
    await tester.pushes('Stop');
    await tester.pumpAndSettle();
    expect([sent(), adding.all('POST jobs/1/discard').length, find.text(stoppedSaid).evaluate().length], [0, 1, 1]);
  });

  testWidgets('one that waits from an earlier opening is checked', (tester) async {
    final waits = ((recorded['mychart.jobs.waiting']!['answer'] as List).single as Map).cast<String, Object?>();
    await openAdding(
      tester,
      says: FakeAdding({
        'GET jobs?state=preview': (
          200,
          [
            {...waits, 'id': 1},
          ],
        ),
        review: 'one.review',
      }),
    );
    await tester.pushes('Ready to check: MyChart.zip');
    await tester.later();
    expect([sent(), isOnScreen('Add 1 record')], [0, true]);
  });

  testWidgets("one that's read again after it was checked is checked again", (tester) async {
    await openAdding(tester);
    await tester.toReview('columns.answered');
    expect(sent(), 0);
    adding.says[add] = adding.says[review] = 'mychart.reading';
    await tester.pushes('Read the spreadsheet');
    expect([find.text(nothingYet).evaluate().length, find.text(goesIn).evaluate()], [1, isEmpty]);
    await isRead(tester);
    expect([sent(), isOnScreen('Add 1 record')], [1, true]); // (the one that had it read)
  });

  group("a save that didn't work stops at the check, says why, and isn't tried again by itself:", () {
    testWidgets('something changed since it was read', (tester) async {
      await picks(tester);
      // (what's there now needs no answer either)
      adding.says[add] = (
        409,
        {'detail': "This isn't the review you saw. Look at it again.", 'review': answered('mychart.review')},
      );
      await isRead(tester);
      expect([sent(), find.text(changedSinceReadSaid).evaluate().length], [1, 1]);
      adding.says[review] = 'mychart.review';
      await tester.nextLook();
      await tester.awayFor(const Duration(seconds: 5));
      expect(sent(), 1);
      expect(find.text('Check before adding'), findsOneWidget);
    });

    testWidgets("the phone's full", (tester) async {
      await picks(tester);
      adding.says[add] = (507, {'detail': 'The phone is full.'});
      await isRead(tester);
      expect([sent(), find.text('The phone is full.').evaluate().length], [1, 1]);
      await tester.later();
      adding.says[add] = 'one.review.saved';
      await tester.pushes('Add 1 record');
      expect([sent(), find.text('1 record added').evaluate().length], [2, 1]);
    });

    testWidgets('the answer was lost, and it was not added', (tester) async {
      await picks(tester);
      adding.says[add] = FakeAdding.lost;
      await isRead(tester);
      expect([sent(), find.text(notAddedSaid).evaluate().length], [1, 1]);
    });

    testWidgets('the answer was lost, and it was: then it says so', (tester) async {
      await picks(tester);
      adding.says[add] = () {
        adding.says[review] = 'one.review.saved';
        return FakeAdding.lost;
      };
      await isRead(tester);
      expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
    });
  });

  testWidgets('sent by another app: whose it is, is asked, and the page says whose records it goes into', (
    tester,
  ) async {
    await openAdding(tester, names: ['Ben', 'Ada'], says: FakeAdding({add: 'one.review.saved'}));
    await tester.sends(['export.zip']);
    expect(adding.all('POST phone/add'), isEmpty);
    await tester.pushes('Ada');
    expect(find.text("A health export goes straight into Ada's records, and you can take it back. Anything else, you check first."), findsOneWidget);
    await isRead(tester);
    expect([adding.all(add).single.profile, find.text('1 record added').evaluate().length], ['2', 1]);
    expect(find.textContaining("In Ada's records now."), findsOneWidget);
  });

  testWidgets("left while it's added: a line says that it was, and leads to its page", (tester) async {
    await picks(tester);
    final late = adding.holds[add] = Completer();
    await isRead(tester);
    await tester.back();
    expect(find.text('Adding export.zip'), findsOneWidget);
    adding.says[review] = 'one.review.saved';
    late.complete();
    await tester.moves();
    await tester.pushes('Added: export.zip');
    await tester.pumpAndSettle();
    expect([sent(), find.text('1 record added').evaluate().length], [1, 1]);
  });

  group('the app ended while it was added:', () {
    Future<void> ends(WidgetTester tester, {List<String> names = const ['Ben']}) async {
      await picks(tester, names: names);
      adding.holds[add] = Completer();
      await isRead(tester);
      expect(jsonDecode(note().readAsStringSync()), hasLength(1)); // for the next opening to look
      adding.holds.clear();
    }

    Map<String, Object?> job(String state) => {
      ...answered('failed.interrupted.job'),
      'id': 1,
      'state': state,
      'title': 'export.zip',
    };

    testWidgets('it was: the next opening says so until it was read, and to whom', (tester) async {
      await ends(tester, names: ['Ben', 'Ada']);
      adding.says
        ..['GET jobs/1'] = (200, job('done'))
        ..[review] = 'one.review.saved';
      for (var i = 0; i < 2; i++) {
        await openAgain(tester);
        await tester.pumpAndSettle();
        expect(find.text('export.zip, for Ben'), findsOneWidget);
        expect(find.textContaining('1 record added.'), findsOneWidget);
        expect(find.textContaining(ifAllergiesCame), findsOneWidget); // nobody here knows
        expect(find.text('Pick it again'), findsNothing); // it would be there twice
      }
      await tester.pushes('OK');
      await tester.pumpAndSettle();
      expect(find.text('Added: export.zip'), findsNothing); // there was nothing more to say
      expect(note().existsSync(), isFalse);
      await openAgain(tester);
      await tester.pumpAndSettle();
      expect([find.textContaining('1 record added.').evaluate(), sent()], [isEmpty, 1]);
    });

    testWidgets('it was, and something was left out: that is said too, with the way to what, and to its Undo', (
      tester,
    ) async {
      await ends(tester);
      adding.says
        ..['GET jobs/1'] = (200, job('done'))
        ..[review] = 'mychart.review.saved';
      await openAgain(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining(leftOutSaid), findsOneWidget);
      await tester.pushes('See it');
      await tester.pumpAndSettle();
      await tester.later();
      for (final said in ['18 records added', ifAllergiesCame, 'Undo', ...notesOf('mychart.review.saved')]) {
        expect(find.text(said), findsOneWidget, reason: said);
      }
      expect(note().existsSync(), isFalse);
      await tester.pushes('Done');
      await tester.pumpAndSettle();
      expect(find.textContaining('export.zip'), findsNothing);
    });

    testWidgets('closed without a look at that, a line still leads to it', (tester) async {
      await ends(tester);
      adding.says
        ..['GET jobs/1'] = (200, job('done'))
        ..[review] = 'mychart.review.saved';
      await openAgain(tester);
      await tester.pumpAndSettle();
      await tester.pushes('OK');
      await tester.pumpAndSettle();
      await tester.pushes('Added: export.zip');
      await tester.pumpAndSettle();
      expect(find.text(notesOf('mychart.review.saved').first), findsOneWidget);
    });

    group('and was taken out again since, in What you added:', () {
      const list = 'GET imports';

      /// The next opening, with its notice closed: a line still leads to it.
      Future<void> hasLine(WidgetTester tester) async {
        await ends(tester);
        adding.says
          ..['GET jobs/1'] = (200, job('done'))
          ..[review] = 'mychart.review.saved'
          ..[list] = 'mychart.imports';
        await openAgain(tester);
        await tester.pumpAndSettle();
        await tester.pushes('OK');
        await tester.pumpAndSettle();
        expect(find.text('Added: export.zip'), findsOneWidget);
      }

      testWidgets('there is no notice of it, and no line', (tester) async {
        await ends(tester);
        adding.says
          ..['GET jobs/1'] = (200, job('done'))
          ..[review] = 'mychart.review.saved'
          ..[list] = 'mychart.imports.undone';
        await openAgain(tester);
        await tester.pumpAndSettle();
        expect(find.textContaining('export.zip'), findsNothing);
        expect(find.textContaining('records now'), findsNothing);
        expect(note().existsSync(), isFalse);
      });

      testWidgets('what the list says is not known yet: it is asked again before anything is said', (tester) async {
        await ends(tester);
        adding.says
          ..['GET jobs/1'] = (200, job('done'))
          ..[review] = 'mychart.review.saved'
          ..[list] = FakeAdding.lost;
        await openAgain(tester);
        await tester.pumpAndSettle();
        expect(find.textContaining('export.zip'), findsNothing);
        expect(jsonDecode(note().readAsStringSync()), hasLength(1));
        adding.says[list] = 'mychart.imports';
        await tester.nextLook();
        await tester.pumpAndSettle();
        expect(find.text('export.zip'), findsOneWidget);
      });

      testWidgets('its line goes', (tester) async {
        await hasLine(tester);
        adding.says[list] = 'mychart.imports.undone';
        await tester.awayFor(const Duration(seconds: 1));
        expect(find.textContaining('export.zip'), findsNothing);
      });

      testWidgets("opened from its line, it doesn't say they're in the records", (tester) async {
        await hasLine(tester);
        adding.says[list] = 'mychart.imports.undone'; // and nobody told
        await tester.pushes('Added: export.zip');
        await tester.pumpAndSettle();
        expect(find.textContaining('records now'), findsNothing);
        expect(find.text('Taken out again'), findsOneWidget);
      });

      testWidgets(
        "opened from its line, and the engine doesn't say: neither does the page, and it can be tried again",
        (tester) async {
          await hasLine(tester);
          adding.says[list] = FakeAdding.lost;
          await tester.pushes('Added: export.zip');
          await tester.pumpAndSettle();
          expect(find.textContaining('records now'), findsNothing);
          adding.says[list] = 'mychart.imports';
          // A screen reader hears which file's page it is
          expect(tester.widget<Named>(find.byType(Named).last).name, 'export.zip');
          await tester.pushes('Try again');
          await tester.pumpAndSettle();
          expect(find.textContaining("In Ben's records now."), findsOneWidget);
        },
      );
    });

    testWidgets("it wasn't: it waits to be checked, and isn't added by itself", (tester) async {
      await ends(tester);
      final waits = job('preview');
      adding.says
        ..['GET jobs/1'] = (200, waits)
        ..['GET jobs?state=preview'] = (200, [waits])
        ..[review] = 'health.review';
      await openAgain(tester);
      await tester.pushes('Ready to check: export.zip');
      await tester.later();
      expect([sent(), isOnScreen('Add 1 record')], [1, true]);
    });

    testWidgets("the engine still saves it, as only the screen was closed: that's a line, and then that it was", (
      tester,
    ) async {
      await ends(tester);
      adding.says
        ..['GET jobs/1'] = (200, job('running'))
        ..[review] = 'mychart.review.add';
      await openAgain(tester);
      expect(find.text('Adding export.zip'), findsOneWidget);
      expect(jsonDecode(note().readAsStringSync()), hasLength(1)); // it can end once more
      adding.says[review] = 'one.review.saved';
      await tester.nextLook();
      expect(find.text('Added: export.zip'), findsOneWidget);
      expect(note().existsSync(), isFalse);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('the page while a file is read fits a small phone with large letters, ${brightness.name}', (
      tester,
    ) async {
      smallPhone(tester, brightness: brightness, text: 2);
      await picks(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Stop').hitTestable(), findsOneWidget);
      final semantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }
}

bool isOnScreen(String said) => find.text(said).hitTestable().evaluate().length == 1;
