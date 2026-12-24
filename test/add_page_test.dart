import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'small_phone.dart';

const minute = Duration(minutes: 1);
const nothingYet = "Nothing is added yet. You'll see what's in it first.";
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
  testWidgets('"+" is on every tab, and its sheet has whose records and the one way there is', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    for (final tab in ['Overview', 'Labs', 'Meds', 'Timeline', 'More']) {
      await tester.tap(find.text(tab).last);
      await tester.moves();
      expect(find.byTooltip('Add records'), findsOneWidget, reason: tab);
    }
    await tester.tap(find.byTooltip('Add records'));
    await tester.pumpAndSettle();
    expect(find.text("Add to Ben's records"), findsOneWidget);
    expect(find.text('A hospital export, a lab PDF, Apple Health, a spreadsheet'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.byType(ListTile)), findsOneWidget);
  });

  testWidgets('from the picker to the records', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    expect(find.text('Reading MyChart.zip'), findsOneWidget);
    expect(find.text(nothingYet), findsOneWidget);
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

    adding.says['GET jobs/1/review'] = 'mychart.review';
    await tester.nextLook();
    for (final said in ['Check before adding', '20 new records', 'Add 20 records', "Don't add"]) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
    await tester.later();
    adding.says
      ..['POST jobs/1/add'] = 'mychart.review.add'
      ..['GET jobs/1/review'] = 'mychart.review.add';
    await tester.pushes('Add 20 records');
    expect(adding.all('POST jobs/1/add').single.body, {'mark': answered('mychart.review')['mark']});
    expect(isOn(tester, 'Adding…'), isFalse);

    final lists = world.log.where((step) => step.contains('/phone/medications')).length;
    adding.says['GET jobs/1/review'] = 'mychart.review.saved';
    world.asks = true;
    await tester.nextLook();
    await tester.pumpAndSettle();
    expect(find.text('20 records added'), findsOneWidget);
    expect(find.textContaining("In Ben's records now."), findsOneWidget);
    expect(lists, 0); // no tab of them was open, and none is asked for that nobody sees
    await tester.pushes("See what's new");
    await tester.pumpAndSettle();
    expect([find.text('20 records added').evaluate(), find.text('Labs').evaluate().length], [isEmpty, greaterThan(1)]);
    expect(find.textContaining('MyChart.zip'), findsNothing); // it's done with
  });

  testWidgets('every tab asks again once something was added', (tester) async {
    await openAdding(tester);
    await tester.tap(find.text('Meds'));
    await tester.moves();
    int asked() => world.log.where((step) => step.endsWith('/phone/medications?')).length;
    await tester.toReview();
    final before = asked();
    adding.says['POST jobs/1/add'] = 'mychart.review.saved';
    await tester.pushes('Add 20 records');
    expect(asked(), before + 1);
  });

  testWidgets('a backup is offered where the engine asks for one, and opens the page about them', (tester) async {
    await openAdding(tester);
    await tester.toReview();
    adding.says['POST jobs/1/add'] = 'mychart.review.saved';
    world.asks = true;
    await tester.pushes('Add 20 records');
    await tester.pumpAndSettle();
    await tester.pushes('Make a backup');
    await tester.pumpAndSettle();
    expect(find.text('Backups'), findsOneWidget);
  });

  testWidgets('without a new lab result there is no way to Labs, and Done closes the page', (tester) async {
    await openAdding(tester);
    await tester.toReview(but('one.review', {'groups': <Object>[]}));
    adding.says['POST jobs/1/add'] = 'one.review.saved';
    await tester.pushes('Add 1 record');
    await tester.pumpAndSettle();
    expect(find.text("See what's new"), findsNothing);
    expect(find.text('Make a backup now?'), findsNothing);
    await tester.pushes('Done');
    expect(find.text('Records kept on this phone'), findsOneWidget);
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
      expect(find.text(nothingYet), findsNothing);
      adding.says['GET jobs/1/review'] = 'mychart.review';
      await tester.nextLook();
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(called('Ready to check: MyChart.zip')),
        isSemantics(isLiveRegion: true, isButton: true),
      );
      semantics.dispose();
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.pumpAndSettle();
      expect(find.text('20 new records'), findsOneWidget);
    });

    testWidgets('it stays with its own person', (tester) async {
      await openAdding(tester, names: ['Ben', 'Ada']);
      await tester.pickFile();
      await tester.back();
      await tester.tap(find.text('Ben').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ada').last);
      await tester.moves();
      adding.says['GET jobs/1/review'] = 'mychart.review';
      await tester.nextLook();
      expect(find.textContaining('MyChart.zip'), findsNothing);
      expect(
        {
          for (final ask in adding.asked)
            if (ask.what == 'GET jobs/1/review') ask.profile,
        },
        {'1'},
      );
      await tester.tap(find.text('Ada').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ben').last);
      await tester.moves();
      expect(find.text('Ready to check: MyChart.zip'), findsOneWidget);
    });

    testWidgets('it goes on behind the lock, where nothing of it is taken, and is asked for once it opens', (
      tester,
    ) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['GET jobs/1/review'] = 'mychart.review';
      final late = adding.holds['GET jobs/1/review'] = Completer();
      await tester.pump(const Duration(seconds: 1));
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says['GET jobs/1/review'] = 'mychart.again';
      late.complete();
      adding.holds.clear();
      await tester.moves();
      expect(find.text('20 new records', skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(find.text('Nothing new'), findsOneWidget);
    });

    testWidgets("one that can't be asked for offers to try again", (tester) async {
      await openAdding(tester, says: FakeAdding({'GET jobs/1/review': FakeAdding.lost}));
      await tester.pickFile();
      await tester.pumpAndSettle();
      adding.says['GET jobs/1/review'] = 'mychart.review';
      await tester.pushes('Try again');
      expect(find.text('20 new records'), findsOneWidget);
    });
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
      expect(find.text('Pick another file'), findsOneWidget);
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
        ..['GET jobs/1/review'] = 'mychart.review'
        ..['POST stop'] = (200, {'stopped': false});
      await tester.pushes('Stop');
      await tester.pumpAndSettle();
      expect(adding.all('POST jobs/1/discard'), hasLength(1));
      expect(find.text(stoppedSaid), findsOneWidget);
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
      expect(find.text('20 records added'), findsOneWidget);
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
    await tester.pushes('Pick another file');
    expect(find.text('Reading other.csv'), findsOneWidget);
  });

  group('the review', () {
    testWidgets('its groups open and close, with rows, days and what is left out', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      expect(find.text('MyChart export, Feb 14, 2026 to Mar 12, 2026'), findsOneWidget);
      expect(find.text('Cellularity'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('Mar 10, 2026'), findsWidgets);
      expect(find.text('and 4 more'), findsOneWidget);
      expect(find.text('160.1 lb'), findsNothing);
      await tester.pushes('Vital signs');
      await tester.pushes('Lab results');
      expect([find.text('160.1 lb').evaluate().length, find.text('Cellularity').evaluate()], [1, isEmpty]);
      expect(find.text('Noticed while reading these files'), findsOneWidget);
      expect(find.text('1 letter had no date and was left out.'), findsOneWidget);
    });

    testWidgets("what it changes in the person's records stands over the groups", (tester) async {
      await openAdding(tester);
      await tester.toReview('export.review');
      final said = "“Fictipril 5 mg” won't be listed in your medications any more";
      expect(tester.getTopLeft(find.text(said)).dy, lessThan(tester.getTopLeft(find.text('Lab results')).dy));
      expect(find.text('Noticed while reading these files'), findsNothing);
      expect(find.text('Saved, but not shown in this version: 1 claim and 1 journal entry'), findsOneWidget);
    });

    testWidgets('a day that has yet to come is told in words, and what is here already', (tester) async {
      await openAdding(tester);
      await tester.toReview('partly.review');
      expect(find.text('Dated after today'), findsOneWidget);
      expect(find.text("2 are here already and won't be added again"), findsOneWidget);
    });

    testWidgets("one with questions can't be added yet, and says so", (tester) async {
      await openAdding(tester);
      await tester.toReview('asks.columns');
      expect(find.text('4 questions first'), findsOneWidget);
      expect(find.textContaining("this version can't ask it yet"), findsOneWidget);
      expect(isOn(tester, (answered('asks.columns')['button'] as String?) ?? 'Add'), isFalse);
    });

    testWidgets('a tap just as it comes adds nothing', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says['GET jobs/1/review'] = 'mychart.review';
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 12 && find.text('Add 20 records').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Add 20 records'));
      await tester.moves();
      expect(adding.all('POST jobs/1/add'), isEmpty);
    });

    testWidgets('two taps add it once', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.tap(find.text('Add 20 records'));
      await tester.tap(find.text('Add 20 records'));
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
      await tester.pushes('Add 20 records');
      expect(find.text('20 records added'), findsOneWidget);
      expect(adding.all('POST jobs/1/add'), hasLength(1));
    });

    testWidgets("an answer that got lost, and it wasn't added: that is said, and it can be tried again", (
      tester,
    ) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = FakeAdding.lost;
      await tester.pushes('Add 20 records');
      expect(find.text(notAddedSaid), findsOneWidget);
      expect(isOn(tester, 'Add 20 records'), isTrue);
    });

    testWidgets("a phone that's full: the engine's sentence, and nothing is lost", (tester) async {
      await openAdding(tester);
      await tester.toReview();
      const full = 'There is no room on this phone for these records. Make 20 MB of room, then add them again.';
      adding.says['POST jobs/1/add'] = (507, {'detail': full});
      await tester.pushes('Add 20 records');
      expect(find.text(full), findsOneWidget);
      expect(isOn(tester, 'Add 20 records'), isTrue);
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
      expect(find.text('20 new records'), findsOneWidget);
      expect(isOn(tester, 'Add 20 records'), isFalse);
      await tester.later();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.pushes('Add 20 records');
      expect(adding.all('POST jobs/1/add').last.body, {'mark': answered('mychart.review')['mark']});
    });

    testWidgets('one that changed while the app was locked says so, and takes no tap at once', (tester) async {
      await openAdding(tester);
      await tester.toReview('partly.review');
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says['GET jobs/1/review'] = 'mychart.review';
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(changedSaid), findsOneWidget);
      expect(find.text('20 new records'), findsOneWidget);
      expect(isOn(tester, 'Add 20 records'), isFalse);
      await tester.later();
      expect(isOn(tester, 'Add 20 records'), isTrue);
    });

    testWidgets("one that was added already says so instead of adding it twice", (tester) async {
      await openAdding(tester);
      await tester.toReview();
      adding.says['POST jobs/1/add'] = 'mychart.twice';
      await tester.pushes('Add 20 records');
      expect(find.text('20 records added'), findsOneWidget);
    });

    testWidgets('locked while it is saved: what came of it is asked for once it opens', (tester) async {
      await openAdding(tester);
      await tester.toReview();
      final late = adding.holds['POST jobs/1/add'] = Completer();
      adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tester.pushes('Add 20 records');
      asker.answer = null;
      await tester.awayFor(const Duration(hours: 1));
      adding.says['GET jobs/1/review'] = 'mychart.review.saved';
      late.complete();
      await tester.moves();
      expect(find.text('20 records added', skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(find.text('20 records added'), findsOneWidget);
    });

    testWidgets("\"Don't add\" asks first, and then nothing of it is left", (tester) async {
      await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
      await tester.toReview();
      await tester.pushes("Don't add");
      expect(find.text('Throw this away?'), findsOneWidget);
      await tester.pushes('Keep it');
      expect(adding.all('POST jobs/1/discard'), isEmpty);
      await tester.pushes("Don't add");
      await tester.pushes('Throw away');
      await tester.pumpAndSettle();
      expect(adding.all('POST jobs/1/discard'), hasLength(1));
      expect(find.text('Records kept on this phone'), findsOneWidget);
      expect(find.textContaining('MyChart.zip'), findsNothing);
    });

    testWidgets('nothing new, and what could not be read: the sentence, another file, and Close', (tester) async {
      for (final (book, said) in [
        ('mychart.again', 'All of this is here already.'),
        ('failed.unknown', answered('failed.unknown')['said'] as String),
      ]) {
        await openAdding(tester, says: FakeAdding({'POST jobs/1/discard': 'mychart.discard'}));
        await tester.toReview(book);
        expect(find.text(said), findsOneWidget);
        expect(find.text('Pick another file'), findsOneWidget);
        await tester.pushes('Close');
        await tester.pumpAndSettle();
        expect(find.textContaining('MyChart.zip'), findsNothing);
        // "Nothing new" would wait at the engine for ever
        expect(adding.all('POST jobs/1/discard'), hasLength(book == 'mychart.again' ? 1 : 0));
      }
    });

    testWidgets('what waits from an earlier opening is there to be checked', (tester) async {
      await openAdding(
        tester,
        says: FakeAdding({'GET jobs?state=preview': 'mychart.jobs.waiting', 'GET jobs/1/review': 'mychart.review'}),
      );
      await tester.pushes('Ready to check: MyChart.zip');
      await tester.later();
      expect(isOn(tester, 'Add 20 records'), isTrue);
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
      ('the review', 'mychart.review', "Don't add"),
      ('the review of an export', 'export.review', 'Add 14 records'),
      (
        'forty notes',
        but('mychart.review', {
          'notes': [for (var n = 0; n < 40; n++) note(n)],
        }),
        'Add 20 records',
      ),
      ('long texts', 'long.review', 'Add 5 records'),
      (
        'the longest texts',
        but('mychart.review', {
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
        'Add 20 records',
      ),
      ('questions', 'asks.columns', "Don't add"),
      ('nothing new', 'mychart.again', 'Close'),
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
        world.asks = true;
        await tester.pushes('Add 20 records');
      },
    );
    everyoneCanUse(
      'the sheet of "+"',
      last: 'A file',
      show: (tester) async {
        await openAdding(tester, names: ['Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger']);
        await tester.tap(find.byTooltip('Add records'));
      },
      cut: 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger',
    );
  });
}
