import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/imports.dart' show cantAskSaid;
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/adding/add_page.dart' show Foot;
import 'package:sanguity_app/screens/adding/review.dart' show whereAllergiesAre;
import 'package:sanguity_app/screens/page.dart' show Group, Note;
import 'package:sanguity_app/screens/question.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_meds.dart' as overview show answered;
import 'fake_records.dart' as timeline;
import 'overview_app.dart' show bookOf;
import 'small_phone.dart';
import 'ways.dart';

const minute = Duration(minutes: 1);
const goesIn =
    "A health export goes straight into Ben's records, and you can take it back. Anything else, you check first.";
const stillReading = 'Still reading. A big file can take several minutes.';

/// Whether a button can be tapped.
bool isOn(WidgetTester tester, String said) =>
    tester
        .widget<ButtonStyleButton>(find.ancestor(of: find.text(said), matching: find.bySubtype<ButtonStyleButton>()))
        .onPressed !=
    null;

/// Whether files are still where the engine looks for them.
bool filesAreThere() => Directory('${folder.path}/sanguity/tmp/adding').existsSync();

void main() {
  setUpAll(realLetters);

  testWidgets('"+" is on every page with the bar at the foot, and its sheet has whose records and the ways there are', (
    tester,
  ) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    for (final tab in ['Today', 'Records', 'Labs', 'Medicines', 'Timeline', 'Papers']) {
      await tester.go(tab);
      await tester.moves();
      expect(plus, findsOneWidget, reason: tab);
    }
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(find.text("Add to Ben's records"), findsOneWidget);
    expect(find.text('From your hospital, pharmacy or phone'), findsOneWidget);
    expect(find.text('A medicine, a result or a visit'), findsOneWidget);
    expect(find.text('Point the camera at it'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.byType(ListTile)), findsNWidgets(3));
  });

  testWidgets('from the picker to the records', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    expect(find.text('Reading MyChart.zip'), findsOneWidget);
    expect(find.text(goesIn), findsOneWidget);
    expect(filesAreThere(), isFalse); // the engine has them
    final sent = adding.all('POST phone/add').single;
    expect(
      [sent.profile, sent.body, sent.once],
      [
        '1',
        {
          'names': ['MyChart.zip'],
        },
        isA<String>(),
      ],
    );

    adding.says['GET jobs/1/review'] = stops('mychart.review');
    await tester.nextLook();
    for (final said in ['Check before adding', 'MyChart.zip', '18 new records', 'Add 18 records', "Don't add"]) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
    await tester.later();
    adding.says
      ..['POST jobs/1/add'] = 'mychart.review.add'
      ..['GET jobs/1/review'] = 'mychart.review.add';
    await tester.pushes('Add 18 records');
    expect(adding.all('POST jobs/1/add').single.body, {'mark': answered('mychart.review')['mark']});
    expect(isOn(tester, 'Adding…'), isFalse);

    final lists = world.log.where((step) => step.contains('/phone/medications')).length;
    adding.says['GET jobs/1/review'] = 'mychart.review.saved';
    world.records = timeline.clinic();
    world.records!.shows['timeline?added=1'] = 'found.added';
    await tester.nextLook();
    await tester.pumpAndSettle();
    expect([find.text('18 records added').evaluate().length, find.text('MyChart.zip').evaluate().length], [1, 1]);
    expect(find.textContaining("In Ben's records now."), findsOneWidget);
    expect(lists, 0); // no tab of them was open, and none is asked for that nobody sees
    await tester.later();
    await tester.pushes("See what's new");
    await tester.pumpAndSettle();
    expect(find.text('18 records added'), findsNothing);
    // Only what this one brought, and the way back
    expect([find.text("What's new").evaluate().length, find.text('Phone visit').evaluate().length], [1, 1]);
    await tester.back();
    expect(find.textContaining('MyChart.zip'), findsNothing); // it's done with
  });

  group("files that name another than the person they're for", () {
    Future<void> shows(WidgetTester tester, String said) async {
      await openAdding(tester);
      await tester.toReview(
        but('mychart.review', {
          'notes': [
            {'open': true, 'read': false, 'said': said},
          ],
        }),
      );
    }

    for (final said in [
      otherName,
      'These files say their records are of someone born Apr 2, 1980. This profile\'s birth date is another: Jan 2, 1950.',
      'These files give more than one name: “Ben”; “Robin”. If they aren\'t one person, adding it puts them all in this profile.',
      'These files hold records of 2 people: “Ben”, born Jan 2, 1950; “Robin”, born Apr 2, 1980. Adding it puts them all in this profile.',
    ]) {
      testWidgets('are added only after a yes: $said', (tester) async {
        await shows(tester, said);
        await tester.pushes('Add 18 records');
        expect(find.text("Are these Ben's records?"), findsOneWidget);
        expect(find.descendant(of: find.byType(Question), matching: find.text(said)), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect([adding.all('POST jobs/1/add'), find.text('Add 18 records').evaluate().length], [isEmpty, 1]);
        adding.says['POST jobs/1/add'] = 'mychart.review.saved';
        await tester.pushes('Add 18 records');
        await tester.saysTheyreBens();
        expect(adding.all('POST jobs/1/add'), hasLength(1));
      });
    }

    testWidgets('a sentence of something else asks nothing', (tester) async {
      await shows(tester, toLookAtSaid);
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.pushes('Add 18 records');
      expect(adding.all('POST jobs/1/add'), hasLength(1));
    });
  });

  testWidgets('every tab asks again once something was added', (tester) async {
    await openAdding(tester);
    await tester.go('Medicines');
    await tester.moves();
    int asked() => world.log.where((step) => step.endsWith('/phone/medications?')).length;
    await tester.toReview();
    final before = asked();
    adding.says['POST jobs/1/add'] = 'mychart.review.saved';
    await tester.pushes('Add 18 records');
    expect(asked(), before + 1);
  });

  testWidgets('the reminders are asked for again once something was added', (tester) async {
    await openAdding(tester);
    await tester.toReview();
    final before = world.remindersAsked;
    adding.says['POST jobs/1/add'] = 'mychart.review.saved';
    await tester.pushes('Add 18 records');
    expect(world.remindersAsked, before + 1);
  });

  testWidgets('a backup is asked for on Today, and not over what was just added', (tester) async {
    await openAdding(tester);
    await tester.toReview();
    adding.says['POST jobs/1/add'] = 'mychart.review.saved';
    world
      ..asks = true
      ..meds = bookOf('bens');
    await tester.pushes('Add 18 records');
    await tester.pumpAndSettle();
    expect(find.textContaining('backup'), findsNothing);
    await tester.later();
    await tester.pushes('Done');
    await tester.pumpAndSettle();
    expect(find.text((overview.answered('bens.overview')['backup'] as Map)['said'] as String), findsOneWidget);
    await tester.pushes('Make a backup');
    await tester.pumpAndSettle();
    expect(find.text('Backups'), findsOneWidget);
  });

  testWidgets('with large letters too what came is in sight', (tester) async {
    smallPhone(tester, text: 2);
    await openAdding(tester);
    await tester.toReview();
    adding.says['POST jobs/1/add'] = 'mychart.review.saved';
    await tester.pushes('Add 18 records');
    await tester.pumpAndSettle();
    final foot = tester.getTopLeft(find.byType(Foot)).dy;
    expect(tester.getBottomLeft(find.text('18 records added')).dy, lessThan(foot));
    expect(find.textContaining("In Ben's records now."), findsOneWidget);
  });

  testWidgets("what an Apple Health file has that isn't read is counted in sight, by its name", (tester) async {
    await openAdding(tester);
    await tester.toReview(stops('health.review'));
    final notes = [for (final note in answered('health.review')['notes'] as List) (note as Map)['said'] as String];
    expect(notes.first, startsWith('1 high heart rate notification '));
    for (final said in notes) {
      await tester.ensureVisible(find.text(said));
      expect(find.text(said).hitTestable(), findsOneWidget, reason: said);
    }
  });

  testWidgets('from an engine that gives it no number there is no way to what is new, and Done closes the page', (
    tester,
  ) async {
    await openAdding(tester);
    adding.says['POST jobs/1/add'] = but('one.review.saved', {'import': null});
    await tester.pickFile();
    adding.says['GET jobs/1/review'] = 'health.review'; // an export goes in by itself
    await tester.nextLook();
    await tester.pumpAndSettle();
    expect(find.text('1 record added'), findsOneWidget);
    expect(find.text("See what's new"), findsNothing);
    await tester.later();
    await tester.pushes('Done');
    expect(find.text('There are no records here yet'), findsOneWidget);
  });

  group('reading', () {
    testWidgets('after a minute it says that it can take long', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      await tester.pump(const Duration(seconds: 55));
      expect(find.text(stillReading), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.moves();
      expect(find.text(stillReading), findsOneWidget);
    });

    testWidgets('going back leaves it: a line on the tabs leads to it, and says when it can be checked', (
      tester,
    ) async {
      await openAdding(tester);
      await tester.pickFile();
      await tester.back();
      expect(find.text('Reading MyChart.zip'), findsOneWidget);
      expect(find.text(goesIn), findsNothing);
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.nextLook();
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(called('Ready to check: MyChart.zip')),
        isSemantics(isLiveRegion: true, isButton: true),
      );
      semantics.dispose();
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.pumpAndSettle();
      expect(find.text('18 new records'), findsOneWidget);
    });

    testWidgets('it stays with its own person', (tester) async {
      await openAdding(tester, names: ['Ben', 'Ada']);
      await tester.pickFile();
      await tester.back();
      await tester.choose('Ada');
      await tester.moves();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.nextLook();
      expect(find.textContaining('MyChart.zip'), findsNothing);
      expect(
        {
          for (final ask in adding.asked)
            if (ask.what == 'GET jobs/1/review') ask.profile,
        },
        {'1'},
      );
      await tester.choose('Ben');
      await tester.moves();
      expect(find.text('Ready to check: MyChart.zip'), findsOneWidget);
    });

    testWidgets('it goes on behind the lock, where nothing of it is taken, and is asked for once it opens', (
      tester,
    ) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      final late = adding.holds['GET jobs/1/review'] = Completer();
      await tester.pump(const Duration(seconds: 1));
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says['GET jobs/1/review'] = 'mychart.again';
      late.complete();
      adding.holds.clear();
      await tester.moves();
      expect(find.text('18 new records', skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(find.text('Nothing new'), findsOneWidget);
    });

    testWidgets("one that can't be asked for offers to try again", (tester) async {
      await openAdding(tester, says: FakeAdding({'GET jobs/1/review': FakeAdding.lost}));
      await tester.pickFile();
      expect(find.text('Try again'), findsNothing); // once or twice is nothing yet
      await tester.nextLook();
      await tester.nextLook();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.pushes('Try again');
      expect(find.text('18 new records'), findsOneWidget);
    });
  });

  group('a look that fails', () {
    testWidgets('is followed by another, also behind the line on the tabs', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      await tester.back();
      adding.says['GET jobs/1/review'] = FakeAdding.lost;
      await tester.nextLook();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.nextLook();
      expect(find.text('Ready to check: MyChart.zip'), findsOneWidget);
    });

    testWidgets('by itself comes back from "Not there" too, but not where the records are damaged', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['GET jobs/1/review'] = FakeAdding.lost;
      for (var i = 0; i < 3; i++) {
        await tester.nextLook();
      }
      expect(find.text('Try again'), findsOneWidget);
      adding.says['GET jobs/1/review'] = 'mychart.reading';
      await tester.nextLook();
      expect(find.text(goesIn), findsOneWidget);
      adding.says['GET jobs/1/review'] = (500, {'detail': 'Damaged.', 'damaged': true});
      await tester.nextLook();
      expect(find.text('Damaged.'), findsOneWidget);
      final asked = adding.all('GET jobs/1/review').length;
      await tester.nextLook();
      expect(adding.all('GET jobs/1/review').length, asked);
    });

    testWidgets('as it is never answered: another one is asked, and the late one is dropped', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      final late = adding.holds['GET jobs/1/review'] = Completer();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.pump(const Duration(seconds: 1));
      adding.holds.clear();
      adding.says['GET jobs/1/review'] = 'partly.review';
      await tester.pump(const Duration(seconds: 31));
      await tester.nextLook();
      expect(find.text('Add 3 records'), findsOneWidget);
      late.complete();
      await tester.moves();
      expect(find.text('Add 3 records'), findsOneWidget);
    });

    testWidgets('an older one that comes after a newer one is dropped', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      final late = adding.holds['GET jobs/1/review'] = Completer();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.pump(const Duration(seconds: 1));
      adding.holds.clear();
      adding.says['GET jobs/1/review'] = 'partly.review';
      await tester.tap(find.byTooltip('Back'));
      await tester.moves();
      await tester.pushes('Reading MyChart.zip'); // which asks at once
      expect(find.text('Add 3 records'), findsOneWidget);
      late.complete();
      await tester.moves();
      expect(find.text('Add 3 records'), findsOneWidget);
    });

    testWidgets('an answer from before the lock is dropped, also once it is open again', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      final late = adding.holds['GET jobs/1/review'] = Completer();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.pump(const Duration(seconds: 1));
      adding.holds.clear();
      adding.says['GET jobs/1/review'] = 'partly.review';
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      final next = adding.holds['GET jobs/1/review'] = Completer();
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      late.complete();
      await tester.moves();
      expect(find.text('Add 18 records'), findsNothing);
      next.complete();
      await tester.moves();
      expect(find.text('Add 3 records'), findsOneWidget);
    });
  });

  testWidgets("why the engine couldn't read says itself what the engine said", (tester) async {
    const said = "Sanguity couldn't open its file reader on this phone, so nothing was read.";
    await openAdding(
      tester,
      says: FakeAdding({
        'POST phone/add': (503, {'detail': said}),
        'GET jobs': (200, <Object>[]),
      }),
    );
    await tester.pickFile();
    await tester.later();
    expect([find.text(said).evaluate().length, find.text(notReadSaid).evaluate()], [1, isEmpty]);
  });

  testWidgets('sent, and the answer to that lost: it is looked for among the imports', (tester) async {
    await openAdding(tester, says: FakeAdding({'POST phone/add': FakeAdding.lost}));
    adding.says['GET jobs'] = () => (
      200,
      [
        {...answered('mychart.jobs.reading'), 'id': 7, 'created': DateTime.now().millisecondsSinceEpoch ~/ 1000},
      ],
    );
    adding.says['GET jobs/7/review'] = stops('mychart.review');
    await tester.pickFile();
    await tester.later();
    expect([find.text('Add 18 records').evaluate().length, find.text(notReadSaid).evaluate()], [1, isEmpty]);
  });

  testWidgets('one that is over stays away, though an older list still has it', (tester) async {
    await openAdding(tester);
    final job = (recorded['mychart.jobs.waiting']!['answer'] as List).single as Map;
    adding.says['POST phone/add'] = (202, {'id': job['id']});
    adding.says['GET jobs/${job['id']}/review'] = 'mychart.review';
    adding.says['POST jobs/${job['id']}/discard'] = 'mychart.discard';
    await tester.pickFile();
    await tester.later();
    await tester.pushes("Don't add");
    adding.says['GET jobs?state=preview'] = 'mychart.jobs.waiting';
    await tester.pushes('Stop adding');
    await tester.awayFor(const Duration(hours: 1));
    await tester.moves();
    expect(find.textContaining('Ready to check'), findsNothing);
  });

  testWidgets('one without a number yet is not there twice', (tester) async {
    await openAdding(tester);
    final late = adding.holds['POST phone/add'] = Completer();
    adding.says['GET jobs?state=preview'] = 'mychart.jobs.waiting';
    await tester.pickFile();
    await tester.back();
    await tester.awayFor(const Duration(hours: 1));
    await tester.moves();
    expect(find.textContaining('MyChart.zip'), findsOneWidget);
    late.complete();
    await tester.moves();
  });

  group('stop', () {
    testWidgets('it names the import, and says that nothing was saved', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['POST stop'] = () {
        adding.says['GET jobs/1/review'] = 'stopped.review';
        return (200, {'stopped': true});
      };
      await tester.pushes('Stop');
      await tester.pumpAndSettle();
      expect(adding.all('POST stop').single.body, {'job': 1});
      expect(find.text(stoppedSaid), findsOneWidget);
      expect(find.text('Choose another file'), findsOneWidget);
      await tester.pushes('Close');
      await tester.pumpAndSettle();
      expect(find.textContaining('MyChart.zip'), findsNothing);
    });

    testWidgets('while the engine takes the files in it names the word they were sent with, and its no is no failure', (
      tester,
    ) async {
      await openAdding(tester);
      final held = adding.holds['POST phone/add'] = Completer();
      adding.says['POST phone/add'] = (409, {'detail': 'You stopped it.'});
      await tester.pickFile();
      await tester.pushes('Stop');
      expect(adding.all('POST stop').first.body, {'once': adding.all('POST phone/add').single.once});
      held.complete();
      await tester.nextLook();
      await tester.pumpAndSettle();
      expect(find.text(stoppedSaid), findsOneWidget);
      expect(find.text('You stopped it.'), findsNothing);
      expect(filesAreThere(), isFalse);
    });

    testWidgets('what is read by then is thrown away', (tester) async {
      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.pickFile();
      adding.says
        ..['GET jobs/1/review'] = stops('mychart.review')
        ..['POST stop'] = (200, {'stopped': false});
      await tester.pushes('Stop');
      await tester.pumpAndSettle();
      expect(adding.all('POST jobs/1/discard'), hasLength(1));
      expect(find.text(stoppedSaid), findsOneWidget);
    });

    testWidgets('one the engine has as "Nothing new" by then is thrown away as any other, else it would wait there', (
      tester,
    ) async {
      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.pickFile();
      adding.says
        ..['GET jobs/1/review'] = 'mychart.again'
        ..['POST stop'] = (200, {'stopped': false});
      await tester.pushes('Stop');
      await tester.pumpAndSettle();
      await tester.pushes('Close');
      await tester.pumpAndSettle();
      expect(adding.all('POST jobs/1/discard'), hasLength(1));
    });

    testWidgets("what is being saved can't be stopped any more", (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says
        ..['GET jobs/1/review'] = 'mychart.review.add'
        ..['POST stop'] = (200, {'stopped': false});
      await tester.pushes('Stop');
      expect(find.text(cantStopSaid), findsOneWidget);
      adding.says['GET jobs/1/review'] = 'mychart.review.saved';
      await tester.nextLook();
      expect(find.text('18 records added'), findsOneWidget);
    });

    testWidgets("that didn't work isn't told as stopped, and can be asked for again", (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['POST stop'] = FakeAdding.lost;
      await tester.pushes('Stop');
      expect([find.text('Stopped').evaluate(), isOn(tester, 'Stop')], [isEmpty, isTrue]);
      expect(find.text(notStoppedSaid), findsOneWidget);
      adding.says['GET jobs/1/review'] = 'failed.unknown';
      await tester.nextLook();
      expect(find.text('Stopped'), findsNothing);
    });

    testWidgets('that is never answered can be asked for again after half a minute', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.holds['POST stop'] = Completer();
      await tester.pushes('Stop');
      expect(isOn(tester, 'Stopping…'), isFalse);
      await tester.pump(const Duration(seconds: 31));
      await tester.moves();
      expect([isOn(tester, 'Stop'), find.text(notStoppedSaid).evaluate().length], [true, 1]);
    });

    testWidgets('while it stops, what was just read takes no tap', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.holds['POST stop'] = Completer();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      final looks = adding.holds['GET jobs/1/review'] = Completer();
      await tester.pump(const Duration(seconds: 1));
      await tester.pushes('Stop');
      looks.complete();
      await tester.moves();
      await tester.later();
      expect(isOn(tester, 'Add 18 records'), isFalse);
    });
  });

  group('copying', () {
    testWidgets('is said once it takes more than a moment, and can be stopped', (tester) async {
      await openAdding(tester);
      world.copying.value = true;
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Copying…'), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.text('Copying…'), findsOneWidget);
      await tester.pushes('Stop');
      expect(world.stops, 1);
      world.copying.value = false;
      await tester.pumpAndSettle();
      expect(find.text('Copying…'), findsNothing);
      expect(find.text(stoppedSaid), findsOneWidget);
      await tester.pushes('OK');
      expect(find.text(stoppedSaid), findsNothing);
    });

    testWidgets('stopped as it was done: the file is read, and nobody says it was stopped', (tester) async {
      await openAdding(tester);
      world.adding = Completer();
      await tester.pickFile();
      world.copying.value = true;
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      await tester.pushes('Stop');
      world.copying.value = false; // the phone says this first
      await tester.moves();
      expect(find.text(stoppedSaid), findsNothing);
      world.adding!.complete();
      await tester.moves();
      expect(find.text('Reading MyChart.zip'), findsOneWidget);
      await tester.back();
      expect(find.text(stoppedSaid), findsNothing);
    });

    testWidgets('one from another app, stopped as it was done: the same', (tester) async {
      await openAdding(tester);
      world.copying.value = true;
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      await tester.pushes('Stop');
      world.copying.value = false;
      world.send(['ada.pdf']);
      await tester.moves();
      expect(find.text("Add to Ben's records?"), findsOneWidget);
      expect(find.text(stoppedSaid), findsNothing);
    });

    testWidgets("what can't be copied is said, once", (tester) async {
      await openAdding(tester, as: () => world.addFails = PhoneFailed(copySaid));
      await tester.pickFile();
      expect(find.text(copySaid), findsOneWidget);
      await tester.pushes('OK');
      await tester.pumpAndSettle();
      expect(find.text(copySaid), findsNothing);
      expect(adding.all('POST phone/add'), isEmpty);
    });
  });

  testWidgets('files the engine refuses are gone from the phone too', (tester) async {
    await openAdding(tester, says: FakeAdding({'POST phone/add': 'failed.empty'}));
    await tester.pickFile(['labs.csv']);
    await tester.pumpAndSettle();
    expect(find.text("labs.csv is empty: there's nothing in it to read."), findsOneWidget);
    expect(filesAreThere(), isFalse);
    world.toAdd = ['other.csv'];
    adding.says['POST phone/add'] = (202, {'id': 1});
    await tester.pushes('Choose another file');
    expect(find.text('Reading other.csv'), findsOneWidget);
  });

  group('a backup', () {
    const no = 'backup.refused';
    final said = answered(no)['detail']! as String;

    for (final (how, brings) in <(String, Future<void> Function(WidgetTester))>[
      ('picked', (tester) => tester.pickFile(['Sanguity.sanguity'])),
      (
        'from another app',
        (tester) async {
          await tester.sends(['Sanguity.sanguity']);
          await tester.pushes('Add');
        },
      ),
    ]) {
      testWidgets('$how: what it is, and the way to the page that says all is replaced', (tester) async {
        await openAdding(tester, says: FakeAdding({'POST phone/add': no}));
        final before = asker.asked;
        await brings(tester);
        await tester.pumpAndSettle();
        expect([find.text(said).evaluate().length, find.text('Choose another file').evaluate()], [1, isEmpty]);
        await tester.pushes('Bring back a backup');
        await tester.pumpAndSettle();
        expect(find.textContaining("is replaced by what's in the backup."), findsOneWidget);
        expect([asker.asked, world.pickedTo, world.replaces], [before, null, isEmpty]);
        await tester.back();
        expect(find.textContaining('.sanguity'), findsNothing); // it's done with
      });
    }

    everyoneCanUse(
      'a backup that was picked',
      last: 'Close',
      show: (tester) async {
        await openAdding(tester, says: FakeAdding({'POST phone/add': no}));
        await tester.pickFile(['Sanguity.sanguity']);
      },
    );
  });

  group('several files', () {
    testWidgets('are named while they are read; from then on it is called what was read', (tester) async {
      await openAdding(tester);
      await tester.pickFile(['My labs.csv', 'A summary.xml', 'notes.txt', 'letter.jpg']);
      expect(find.text('Reading My labs.csv and 3 more'), findsOneWidget);
      final [letter, spreadsheet, text, whose, _] = notesOf('mixed.review');
      adding.says['GET jobs/1/review'] = 'mixed.review';
      await tester.nextLook();
      expect(find.textContaining('My labs.csv and'), findsNothing);
      expect(find.textContaining(RegExp('^Health summary, ')), findsOneWidget);
      double top(String it) => tester.getTopLeft(find.text(it)).dy;
      final tops = [
        for (final said in [letter, spreadsheet, text, whose, 'Lab results']) top(said),
      ];
      expect(tops, [...tops]..sort());
      expect(find.text('Noticed while reading these files'), findsNWidgets(2)); // of what wasn't read, and of the rest
      await tester.back();
      expect(find.text('Ready to check: Health summary'), findsOneWidget);
      await tester.pushes('Ready to check: Health summary');
      await tester.later();
      adding.says['POST jobs/1/add'] = 'mixed.review.saved';
      await tester.pushes('Add 19 records');
      await tester.saysTheyreBens();
      await tester.pumpAndSettle();
      expect([find.text(letter).evaluate().length, find.textContaining('My labs.csv and').evaluate()], [1, isEmpty]);
      expect(top(text), lessThan(tester.getTopLeft(find.textContaining("In Ben's records now.")).dy));
    });
  });

  testWidgets("a file that wasn't read, in the reader's words: over all else, once, and still once it's saved", (
    tester,
  ) async {
    final [unread, whose, other, ...] = notesOf('damaged.review');
    await openAdding(tester);
    await tester.toReview('damaged.review');
    double top(String it) => tester.getTopLeft(find.text(it)).dy;
    expect(find.text(unread), findsOneWidget);
    expect([
      top(unread) < top(whose),
      top(whose) < top('Lab results'),
      top('Lab results') < top(other),
    ], everyElement(isTrue));
    adding.says['POST jobs/1/add'] = 'damaged.review.saved';
    await tester.pushes('Add 15 records');
    await tester.saysTheyreBens();
    await tester.pumpAndSettle();
    expect([find.text(unread).evaluate().length, top(unread) < top(other)], [1, true]);
  });

  testWidgets("a file that wasn't read stays where it stood, over the records, while they're being added", (
    tester,
  ) async {
    final [unread, whose, ...] = notesOf('damaged.review');
    await openAdding(tester);
    await tester.toReview('damaged.review');
    List<double> tops() => [
      for (final it in [unread, whose, 'Lab results']) tester.getTopLeft(find.text(it)).dy,
    ];
    void isOver() => expect(tops(), [...tops()]..sort());
    isOver();
    // The engine leaves that line out from here on
    adding.says
      ..['POST jobs/1/add'] = 'damaged.review.add'
      ..['GET jobs/1/review'] = 'damaged.review.add';
    await tester.pushes('Add 15 records');
    await tester.saysTheyreBens();
    expect(find.text('Adding…'), findsOneWidget);
    expect(find.text(answered('damaged.review')['left'] as String), findsNothing);
    isOver();
  });

  testWidgets("a second file of a kind, and one from a zip: both stand over what's asked and found", (tester) async {
    final [zipped, second, other, ...] = notesOf('second.review');
    expect(second, endsWith('Sanguity reads one file of this kind from an export.'));
    await openAdding(tester);
    await tester.toReview('second.review');
    double top(String it) => tester.getTopLeft(find.text(it)).dy;
    expect([
      top(zipped) < top(second),
      top(second) < top('Lab results'),
      top('Lab results') < top(other),
    ], everyElement(isTrue));
  });

  testWidgets('where every file was read, no note of the reader stands over all else', (tester) async {
    await openAdding(tester);
    await tester.toReview();
    final said = notesOf('mychart.review').first;
    expect(tester.getTopLeft(find.text(said)).dy, greaterThan(tester.getTopLeft(find.text('Messages')).dy));
  });

  group('the review', () {
    testWidgets("one line has what's in it, before the first question", (tester) async {
      await openAdding(tester);
      await tester.toReview(
        but('born.review', {
          'groups': [
            for (final (name, n) in [('Lab results', 4102), ('Visits', 311), ('Allergies', 1), ('Something new', 2)])
              {'name': name, 'n': n, 'rows': <Object>[], 'more': n},
          ],
        }),
      );
      final line = find.text('4,102 lab results, 311 visits, 1 allergy, and more');
      expect(line, findsOneWidget);
      expect(tester.getTopLeft(line).dy, lessThan(tester.getTopLeft(find.text('Answer this first').first).dy));
    });

    testWidgets('what needs no look is folded, and what does is not', (tester) async {
      await openAdding(tester);
      await tester.toReview(
        stops('mychart.review', {
          'notes': [
            {'open': true, 'read': false, 'said': 'Look at this.'},
            {'open': false, 'read': false, 'said': 'One.'},
            {'open': false, 'read': true, 'said': 'Two.'},
          ],
        }),
      );
      expect(
        [
          for (final it in ['Look at this.', 'One.', 'Two.']) find.text(it).evaluate().length,
        ],
        [1, 0, 0],
      );
      await tester.pushes('2 notes about this file');
      expect(
        [
          for (final it in ['One.', 'Two.']) find.text(it).evaluate().length,
        ],
        [1, 1],
      );
    });

    testWidgets('what this version has no screen for is said after the groups, and before the notes', (tester) async {
      final later = answered('mychart.review')['later']! as String;
      await openAdding(tester);
      await tester.toReview();
      double top(String it) => tester.getTopLeft(find.text(it)).dy;
      expect([top('Messages') < top(later), top(later) < top(notesOf('mychart.review').first)], [true, true]);
    });

    testWidgets("how much can't be added is said at the top, over the records", (tester) async {
      final left = answered('mychart.review')['left']! as String;
      await openAdding(tester);
      await tester.toReview();
      expect(tester.getTopLeft(find.text(left)).dy, lessThan(tester.getTopLeft(find.text('Lab results')).dy));
    });

    testWidgets('an empty sentence is no note', (tester) async {
      await openAdding(tester);
      await tester.toReview(stops('mychart.review', {'left': ''}));
      expect(find.widgetWithText(Note, ''), findsNothing);
    });

    testWidgets('its groups open and close, with rows, days and what is left out', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      expect(find.text('MyChart export, Feb 14, 2026 to Mar 12, 2026'), findsOneWidget);
      expect(find.text('Cellularity'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('Mar 10, 2026'), findsWidgets);
      expect(find.text('and 4 more'), findsOneWidget);
      final (what, message) = lastRow('mychart.review');
      expect(find.text(message), findsNothing);
      await tester.pushes(what);
      await tester.pushes('Lab results');
      expect([find.text(message).evaluate().length, find.text('Cellularity').evaluate()], [1, isEmpty]);
      expect(find.text('Noticed while reading these files'), findsOneWidget);
      expect(find.text(notesOf('mychart.review').first), findsOneWidget);
    });

    testWidgets("what it changes in the person's records stands over the groups", (tester) async {
      await openAdding(tester);
      await tester.toReview('export.review');
      final said = "“Fictipril 5 mg” won't be listed in your medications any more";
      expect(tester.getTopLeft(find.text(said)).dy, lessThan(tester.getTopLeft(find.text('Lab results')).dy));
      expect(find.text('Noticed while reading these files'), findsNothing);
      expect(find.text(answered('export.review')['later']! as String), findsOneWidget);
    });

    testWidgets('an allergy has the sign, and that the app has no page for it, though its card is closed', (
      tester,
    ) async {
      await openAdding(tester);
      await tester.toReview('export.review');
      final card = find.ancestor(of: find.text(whereAllergiesAre), matching: find.byType(Group));
      expect(find.descendant(of: card, matching: find.text('Allergies')), findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.byWidgetPredicate((it) => it is LucideIcon && it.icon == Lucide.triangleAlert),
        ),
        findsOneWidget,
      );
      expect(find.text('Penicillin'), findsNothing);
    });

    testWidgets('a day that has yet to come is told in words, and what is here already', (tester) async {
      await openAdding(tester);
      await tester.toReview('partly.review');
      expect(find.text('Dated after today'), findsOneWidget);
      expect(find.text("2 are here already and won't be added again"), findsOneWidget);
    });

    testWidgets('a tap just as it comes adds nothing', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 12 && find.text('Add 18 records').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Add 18 records'));
      await tester.moves();
      expect(adding.all('POST jobs/1/add'), isEmpty);
    });

    testWidgets('two taps add it once', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.tap(find.text('Add 18 records'));
      await tester.tap(find.text('Add 18 records'));
      await tester.moves();
      expect(adding.all('POST jobs/1/add'), hasLength(1));
    });

    testWidgets('an answer that got lost: whether it was added is asked first, and shown', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = () {
        adding.says['GET jobs/1/review'] = 'mychart.review.saved';
        return FakeAdding.lost;
      };
      await tester.pushes('Add 18 records');
      expect(find.text('18 records added'), findsOneWidget);
      expect(adding.all('POST jobs/1/add'), hasLength(1));
    });

    testWidgets("an answer that got lost, and it wasn't added: that is said, and it can be tried again", (
      tester,
    ) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = FakeAdding.lost;
      await tester.pushes('Add 18 records');
      expect(find.text(notAddedSaid), findsOneWidget);
      expect(isOn(tester, 'Add 18 records'), isTrue);
    });

    testWidgets("a phone that's full: the engine's sentence, and nothing is lost", (tester) async {
      await openAdding(tester);
      await tester.toReview();
      const full = 'There is no room on this phone for these records. Make 20 MB of room, then add them again.';
      adding.says['POST jobs/1/add'] = (507, {'detail': full});
      await tester.pushes('Add 18 records');
      expect(find.text(full), findsOneWidget);
      expect(isOn(tester, 'Add 18 records'), isTrue);
    });

    testWidgets('one that changed meanwhile is shown anew, and only that one is added', (tester) async {
      await openAdding(tester);
      await tester.toReview('partly.review');
      adding.says['POST jobs/1/add'] = 'mychart.old';
      await tester.tap(find.text('Add 3 records'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(changedSaid), findsOneWidget);
      expect(find.text('18 new records'), findsOneWidget);
      expect(isOn(tester, 'Add 18 records'), isFalse);
      await tester.later();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.pushes('Add 18 records');
      expect(adding.all('POST jobs/1/add').last.body, {'mark': answered('mychart.review')['mark']});
    });

    testWidgets('one that changed while the app was locked says so, and takes no tap at once', (tester) async {
      await openAdding(tester);
      await tester.toReview('partly.review');
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says['GET jobs/1/review'] = stops('mychart.review');
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(changedSaid), findsOneWidget);
      expect(find.text('18 new records'), findsOneWidget);
      expect(isOn(tester, 'Add 18 records'), isFalse);
      await tester.later();
      expect(isOn(tester, 'Add 18 records'), isTrue);
    });

    testWidgets('one that comes back as it was being saved, changed, says so; as it was, that nothing was added', (
      tester,
    ) async {
      for (final (back, button, said) in [
        ('partly.review', 'Add 3 records', changedSaid),
        ('mychart.review', 'Add 18 records', notAddedSaid),
      ]) {
        await openAdding(tester);
        await tester.toReview();
        adding.says['POST jobs/1/add'] = adding.says['GET jobs/1/review'] = 'mychart.review.add';
        await tester.pushes('Add 18 records');
        adding.says['GET jobs/1/review'] = back;
        await tester.nextLook();
        expect([find.text(said).evaluate().length, find.text(button).evaluate().length], [1, 1], reason: back);
      }
    });

    testWidgets('why it is back is in sight, however far down the page was, and read out', (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      addTearDown(tester.view.reset);
      for (final (answer, said) in <(Object, String)>[
        ('mychart.old', changedSaid),
        ((507, {'detail': 'The phone is full.'}), 'The phone is full.'),
      ]) {
        await openAdding(tester);
        await tester.toReview(answer == 'mychart.old' ? 'export.review' : stops('mychart.review'));
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
        await tester.pumpAndSettle();
        adding.says['POST jobs/1/add'] = answer;
        await tester.pushes(answer == 'mychart.old' ? 'Add 14 records' : 'Add 18 records');
        await tester.pumpAndSettle();
        expect(find.text(said).hitTestable(), findsOneWidget);
        final semantics = tester.ensureSemantics();
        expect(tester.getSemantics(find.text(said)), isSemantics(isLiveRegion: true));
        semantics.dispose();
      }
    });

    testWidgets('one that changes again under the same words is shown from its top again', (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      addTearDown(tester.view.reset);
      await openAdding(tester);
      await tester.toReview('export.review');
      for (final (mark, review) in [('one', 'mychart.review'), ('two', 'mychart.review')]) {
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
        await tester.pumpAndSettle();
        asker.answer = null;
        await tester.awayFor(const Duration(hours: 1));
        adding.says['GET jobs/1/review'] = but(review, {'mark': mark});
        asker.answer = Asked.yes;
        await tester.tap(find.text('Unlock'));
        await tester.moves();
        expect(find.text(changedSaid).hitTestable(), findsOneWidget, reason: mark);
      }
    });

    testWidgets("one that couldn't be saved says so, though the app was locked or a look failed meanwhile", (
      tester,
    ) async {
      for (final locks in [true, false]) {
        await openAdding(tester);
        await tester.toReview();
        final late = adding.holds['POST jobs/1/add'] = Completer();
        adding.says['POST jobs/1/add'] = (507, {'detail': 'The phone is full.'});
        await tester.pushes('Add 18 records');
        if (locks) {
          asker.answer = null;
          await tester.awayFor(const Duration(hours: 1));
          late.complete();
          await tester.moves();
          asker.answer = Asked.yes;
          await tester.tap(find.text('Unlock'));
        } else {
          adding.says['GET jobs/1/review'] = FakeAdding.lost;
          late.complete();
          await tester.moves();
          adding.says['GET jobs/1/review'] = stops('mychart.review');
          await tester.nextLook();
        }
        await tester.moves();
        expect(find.text('The phone is full.'), findsOneWidget, reason: 'locks: $locks');
      }
    });

    testWidgets("a \"Stop adding\" that's refused: how it is now is asked, and it isn't gone", (tester) async {
      await openAdding(
        tester,
        says: FakeAdding({
          'POST jobs/1/discard': (409, {'detail': 'Not now.'}),
        }),
      );
      await tester.toReview();
      final asked = adding.all('GET jobs/1/review').length;
      await tester.pushes("Don't add");
      await tester.pushes('Stop adding');
      expect(adding.all('GET jobs/1/review').length, asked + 1);
      expect([find.text('Not now.').evaluate().length, find.text('Add 18 records').evaluate().length], [1, 1]);
    });

    testWidgets('an answer to "Add" from before the lock is asked for again, though it is open by then', (
      tester,
    ) async {
      await openAdding(tester);
      await tester.toReview();
      final late = adding.holds['POST jobs/1/add'] = Completer();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.pushes('Add 18 records');
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      final asked = adding.all('GET jobs/1/review').length;
      adding.says['GET jobs/1/review'] = 'mychart.review.saved';
      late.complete();
      await tester.moves();
      expect(adding.all('GET jobs/1/review').length, asked + 1);
      expect(find.text('18 records added'), findsOneWidget);
    });

    testWidgets('thrown away while something else came over its page: the page closes', (tester) async {
      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.toReview();
      final late = adding.holds['POST jobs/1/discard'] = Completer();
      await tester.pushes("Don't add");
      await tester.pushes('Stop adding');
      world.send(['ada.pdf']);
      await tester.moves();
      expect(find.text("Add to Ben's records?"), findsOneWidget);
      late.complete();
      await tester.moves();
      expect(find.text('Check before adding', skipOffstage: false), findsNothing);
      expect(find.text('Sent to Sanguity: ada.pdf'), findsOneWidget); // which nobody answered
    });

    testWidgets("an answer once the page was left closes nothing else", (tester) async {
      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.toReview();
      final late = adding.holds['POST jobs/1/discard'] = Completer();
      await tester.pushes("Don't add");
      await tester.pushes('Stop adding');
      await tester.tap(find.byTooltip('Back'));
      await tester.moves();
      await tester.tap(plus);
      await tester.moves();
      late.complete();
      await tester.moves();
      expect(way('A file'), findsOneWidget);
    });

    testWidgets('a question in a way this version does not know: it is said, and nothing can be added', (tester) async {
      final ask = (answered('name.review')['asks'] as List).single as Map;
      for (final odd in [
        {...ask, 'kind': 'slider'},
        {...ask, 'options': <Object>[]},
        {...ask, 'picked': 'something not listed'},
      ]) {
        await openAdding(tester);
        await tester.toReview(
          but('name.review', {
            'asks': [odd],
          }),
        );
        expect([find.text(cantAskSaid).evaluate().length, isOn(tester, 'Add 1 record')], [1, false]);
      }
    });

    testWidgets("one that was added already says so instead of adding it twice", (tester) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = 'mychart.twice';
      await tester.pushes('Add 18 records');
      expect(find.text('18 records added'), findsOneWidget);
    });

    testWidgets('locked while it is saved: what came of it is asked for once it opens', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      final late = adding.holds['POST jobs/1/add'] = Completer();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.pushes('Add 18 records');
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says['GET jobs/1/review'] = 'mychart.review.saved';
      late.complete();
      await tester.moves();
      expect(find.text('18 records added', skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(find.text('18 records added'), findsOneWidget);
    });

    testWidgets("\"Don't add\" asks first, and then nothing of it is left", (tester) async {
      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.toReview();
      await tester.pushes("Don't add");
      expect(find.text('Stop adding this?'), findsOneWidget);
      await tester.pushes('Cancel');
      expect(adding.all('POST jobs/1/discard'), isEmpty);
      await tester.pushes("Don't add");
      await tester.pushes('Stop adding');
      await tester.pumpAndSettle();
      expect(adding.all('POST jobs/1/discard'), hasLength(1));
      expect(find.text('There are no records here yet'), findsOneWidget);
      expect(find.textContaining('MyChart.zip'), findsNothing);
    });

    testWidgets('nothing new, and what could not be read: the sentence, another file, and Close', (tester) async {
      for (final (book, said) in [
        ('mychart.again', 'Everything that can be added is here already.'),
        ('failed.unknown', answered('failed.unknown')['said'] as String),
      ]) {
        await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
        await tester.toReview(book);
        expect(find.text(said), findsOneWidget);
        expect(find.text('Choose another file'), findsOneWidget);
        await tester.pushes('Close');
        await tester.pumpAndSettle();
        expect(find.textContaining('MyChart.zip'), findsNothing);
        // "Nothing new" would wait at the engine for ever
        expect(adding.all('POST jobs/1/discard'), hasLength(book == 'mychart.again' ? 1 : 0));
      }
    });

    testWidgets("nothing new, and how much can't be added stands there too, over what it is", (tester) async {
      const left = "3 things can't be added. See below.", all = 'Everything that can be added is here already.';
      await openAdding(tester);
      await tester.toReview(but('mychart.again', {'left': left, 'said': all}));
      final notes = answered('mychart.again')['notes'] as List;
      final order = [
        for (final said in [all, left, (notes.first as Map)['said'] as String]) tester.getTopLeft(find.text(said)).dy,
      ];
      expect(order, [...order]..sort());
      expect(find.widgetWithText(Note, left), findsOneWidget);
    });

    testWidgets("a file with nothing to choose from is as one with nothing new, and doesn't wait at the engine", (
      tester,
    ) async {
      final its = answered('payments.none');
      Future<void> leaves() async {
        expect(
          [
            for (final said in [its['headline'], its['said']]) find.text(said as String).evaluate().length,
          ],
          [1, 1],
        );
        expect([find.text('Add').evaluate(), find.text("Don't add").evaluate()], [isEmpty, isEmpty]);
        expect([isOn(tester, 'Choose another file'), isOn(tester, 'Close')], [true, true]);
        await tester.pushes('Close');
        await tester.pumpAndSettle();
        expect(find.textContaining('MyChart.zip'), findsNothing);
        expect(adding.all('POST jobs/1/discard'), hasLength(1));
      }

      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.toReview('payments.none');
      await leaves();
      // The app was closed before they saw it: it's the same then
      await openAdding(
        tester,
        says: FakeAdding({'POST jobs/1/discard': 'mychart.discard', 'GET jobs/1/review': 'payments.none'}),
      );
      final waits = ((recorded['mychart.jobs.waiting']!['answer'] as List).single as Map).cast<String, Object?>();
      adding.says['GET jobs?state=preview'] = (
        200,
        [
          {...waits, 'id': 1},
        ],
      );
      await openAgain(tester);
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.later();
      await leaves();
    });

    testWidgets('a question this version does not know is no such end', (tester) async {
      await openAdding(tester);
      await tester.toReview(
        but('payments.none', {
          'asks': [
            {'id': 'x', 'new': true},
          ],
        }),
      );
      expect([find.text(cantAskSaid).evaluate().length, find.text("Don't add").evaluate().length], [1, 1]);
    });

    testWidgets('what waits from an earlier opening is there to be checked', (tester) async {
      await openAdding(
        tester,
        says: FakeAdding({
          'GET jobs?state=preview': 'mychart.jobs.waiting',
          'GET jobs/1/review': stops('mychart.review'),
        }),
      );
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.later();
      expect(isOn(tester, 'Add 18 records'), isTrue);
    });
  });

  group('for everyone:', () {
    Map<String, Object?> note(int n) => {
      'open': n.isEven,
      'read': n % 3 != 0,
      'said': 'The ${n}th thing to say of this file, in as many words as it takes: https://example.com/$n',
    };
    final long = '${'L' * 80} ${'word ' * 40}';
    for (final (name, says, last) in <(String, Object, String)>[
      ('the review', stops('mychart.review'), "Don't add"),
      ('the review of an export', 'export.review', 'Add 14 records'),
      (
        'forty notes',
        stops('mychart.review', {
          'notes': [for (var n = 0; n < 40; n++) note(n)],
        }),
        'Add 18 records',
      ),
      (
        'long texts',
        but('long.review', {
          'notes': [note(0)], // else there's nothing to check
        }),
        'Add 5 records',
      ),
      (
        'the longest texts',
        stops('mychart.review', {
          'title': long,
          'headline': long,
          'already': long,
          'later': long,
          'groups': [
            {
              'name': 'Lab results',
              'n': 12345,
              'more': 12342,
              'rows': [
                for (var i = 0; i < 3; i++) {'what': long, 'value': long, 'day': '2026-03-10', 'ahead': true},
              ],
            },
          ],
        }),
        'Add 18 records',
      ),
      // (with one note: of more, a line lies half under the buttons, which its contrast can't be told of)
      (
        'nothing new',
        but('mychart.again', {'notes': (answered('mychart.again')['notes'] as List).take(1).toList()}),
        'Close',
      ),
      ('one that failed', 'failed.unknown', 'Close'),
    ]) {
      everyoneCanUse(
        name,
        last: last,
        show: (tester) async {
          await openAdding(tester);
          await tester.toReview(says);
          expect(find.text(last).hitTestable(), findsOneWidget); // at the bottom, without scrolling
        },
      );
    }
    everyoneCanUse(
      'what was added',
      last: 'Done',
      show: (tester) async {
        await openAdding(tester);
        await tester.toReview();
        adding.says['POST jobs/1/add'] = 'mychart.review.saved';
        await tester.pushes('Add 18 records');
      },
    );
    everyoneCanUse(
      'the sheet of "+"',
      last: 'Type it in',
      show: (tester) async {
        await openAdding(tester, names: ['Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger']);
        await tester.goes('Records'); // Today has the same ways, as it's empty
        await tester.tap(plus);
      },
      cut: 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger',
    );
  });
}
