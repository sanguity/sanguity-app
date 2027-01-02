import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show Engine, brokeSaid;
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/meds.dart' show Meds, TodayInShort;
import 'package:sanguity_app/overview.dart';
import 'package:sanguity_app/phone/phone.dart' show stillCopyingSaid;
import 'package:sanguity_app/reminders.dart' show Allowed;
import 'package:sanguity_app/screens/adding/add_sheet.dart';
import 'package:sanguity_app/screens/backup_screen.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/labs/lab_page.dart';
import 'package:sanguity_app/screens/labs/value_row.dart';
import 'package:sanguity_app/screens/meds/dose_rows.dart' show todaysDosesSaid;
import 'package:sanguity_app/screens/meds/today_card.dart';
import 'package:sanguity_app/screens/more/also.dart' show AlsoPage;
import 'package:sanguity_app/screens/today_screen.dart';
import 'package:sanguity_app/screens/page.dart' show Group, Note, Waiting, pageBrokeSaid;
import 'package:sanguity_app/screens/reminders.dart' show blockedSaid, notAskedSaid;
import 'package:sanguity_app/screens/shape.dart';
import 'package:sanguity_app/screens/typing/type_sheet.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_meds.dart';
import 'fake_more.dart' show FakeMore, recordedMore;
import 'fake_records.dart' show clinic, idOf;
import 'fake_records.dart' as records show FakeRecords;
import 'fake_reminder_phone.dart';
import 'meds_app.dart' show isTicked;
import 'more_app.dart' show alsoSays;
import 'overview_app.dart';
import 'small_phone.dart';
import 'ways.dart';

/// Today's medicines.
final theCard = find.byType(MedicineCard);

void main() {
  bool there(String said) => find.text(said).evaluate().isNotEmpty;
  bool some(String said) => find.textContaining(said).evaluate().isNotEmpty;
  String said(String book, String what) => answered('$book.overview')[what] as String;
  const morning = 'Metformin 500 mg, 1 tablet at 8:00\u00a0AM';
  final backupSaid = (answered('bens.overview')['backup'] as Map)['said'] as String;
  final newSaid = (answered('bens.overview')['new'] as Map)['said'] as String;

  /// The greeting in the bar, and all that's said on Today, in the order a screen reader goes.
  List<String> heard(WidgetTester tester) {
    final all = <String>[];
    bool look(SemanticsNode node) {
      final its = node.getSemanticsData();
      if (!node.isMergedIntoParent && its.label.isNotEmpty && !its.flagsCollection.scopesRoute) all.add(its.label);
      for (final child in node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
        if (!node.mergeAllDescendantsIntoThisNode) look(child);
      }
      return true;
    }

    look(tester.getSemantics(find.text(tester.widget<Text>(find.textContaining(RegExp('^Good '))).data!)));
    look(tester.getSemantics(find.byType(TodayScreen)));
    return all;
  }

  /// Longer than what's new has to be before them, or than what takes no tap for a moment.
  Future<void> moment(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
  }

  /// So high a screen that all of it is there at once.
  void tall(WidgetTester tester) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 3000);
    addTearDown(tester.view.reset);
  }

  Future<void> toTheEnd(WidgetTester tester) async {
    final at = tester.state<ScrollableState>(theList).position;
    at.jumpTo(at.maxScrollExtent);
    await tester.pump();
  }

  group("what's there", () {
    testWidgets('all the cards, in their order, for the eye and for a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 3000);
      addTearDown(tester.view.reset);
      answers('noticed', 'bens.overview', {
        'notices': [
          {'id': 'one', 'said': 'A first thing to know, whole.'},
          {'id': 'two', 'said': 'And a second.'},
        ],
      });
      await openOverview(
        tester,
        bookOf('bens')..shows['GET overview'] = 'noticed',
        now: () => DateTime(2026, 12, 11, 7),
      );
      final order = [
        'Good morning, Ben',
        'A first thing to know, whole.',
        'And a second.',
        yourMedicinesSaid,
        '1 of 3 logged today',
        'Undo: Lisinopril',
        'Mark taken: $morning',
        'This week: 2 of 14',
        said('bens', 'headline'),
        said('bens', 'under'),
        said('bens', 'outside_said'),
        'Hemoglobin\n',
        'Glucose\n',
        'Hemoglobin A1c\n',
        'All labs',
        newSaid,
        'Next up: Annual physical',
        backupSaid,
        'Make a backup',
      ];
      final all = heard(tester);
      final at = [for (final one in order) all.indexWhere((it) => it.startsWith(one))];
      expect(at, everyElement(greaterThanOrEqualTo(0)), reason: '$at in $all');
      expect(at, [...at]..sort());
      expect(tester.getSemantics(find.text(said('bens', 'headline'))), isSemantics(isHeader: true));
      expect(tester.getSemantics(find.text('Good morning, Ben')), isSemantics(isHeader: true));
      expect(
        all.firstWhere((it) => it.startsWith('Hemoglobin\n')),
        contains('Low on the last 2 results, since Aug 4, 2026'),
      );
      semantics.dispose();
    });

    testWidgets("Ada's: only what the engine has of her, and no empty card", (tester) async {
      await openOverview(tester, bookOf('ada'));
      expect(there("Ada's own marker"), isTrue);
      expect([theCard.evaluate().isNotEmpty, some('Next up')], [false, false]);
      expect(there('1 lab result'), isTrue);
    });

    group('the allergies', () {
      final its = answered('manyallergies.overview')['allergies'], allergies = (its! as Map)['said'] as String;
      final sign = find.byWidgetPredicate((it) => it is LucideIcon && it.icon == Lucide.triangleAlert);
      Future<void> opens(WidgetTester tester, {bool has = true}) {
        answers('allergies', 'bens.overview', {'allergies': has ? its : null});
        return openOverview(
          tester,
          bookOf('bens')..shows['GET overview'] = 'allergies',
          as: () {
            world.more = FakeMore('ben');
            alsoSays(allergies: [('Latex', null), ('Penicillin', 'Noted 2010'), ('Zinc', null)]);
            final also = recordedMore['names.also']!['answer'] as Map;
            also['unread'] = List.filled(12, 'Some of what is saved could not be read.').join(' ');
          },
        );
      }

      testWidgets('by name, right below what is outside, with the sign; a tap leads to all there is of them', (
        tester,
      ) async {
        smallPhone(tester, text: 2);
        await opens(tester);
        final said = find.text(allergies);
        double top(Finder what) => tester.getTopLeft(what).dy;
        expect([top(theCard) < top(find.text('All labs')), top(find.text('All labs')) < top(said)], [true, true]);
        expect(
          find.descendant(
            of: find.ancestor(of: said, matching: find.byType(Group)),
            matching: sign,
          ),
          findsOne,
        );
        await tester.tapOn(said);
        expect(find.byType(AlsoPage), findsOneWidget);
        expect(find.text('Allergies').hitTestable(), findsOneWidget); // scrolled to
      });

      testWidgets('one from the problem list, in its own words', (tester) async {
        final from = answered('problemallergy.overview')['allergies'];
        answers('allergies', 'bens.overview', {'allergies': from});
        await openOverview(tester, bookOf('bens')..shows['GET overview'] = 'allergies');
        expect(there('Allergies: Latex, “Allergy to penicillin”'), isTrue);
      });

      testWidgets("none recorded, or an engine that doesn't tell: nothing is said, not that there are none", (
        tester,
      ) async {
        await opens(tester, has: false);
        expect(find.textContaining(RegExp('allerg', caseSensitive: false)), findsNothing);
        await openOverview(tester, bookOf('bens'));
        expect(find.textContaining(RegExp('allerg', caseSensitive: false)), findsNothing);
      });

      everyoneCanUse('the line', last: allergies, show: opens);
    });

    testWidgets('nothing outside: no card of labs', (tester) async {
      for (final (book, notes) in [('fine', false), ('unranged', true), ('held', false)]) {
        await openOverview(tester, bookOf(book));
        // ("All labs" is where a note says why there is none)
        expect(
          [there(said(book, 'headline')), there('All labs'), theCard.evaluate().isNotEmpty],
          [true, notes, false],
          reason: book,
        );
        expect(find.byType(ValueRow), findsNothing);
      }
    });

    testWidgets("what can't be judged is said whole, without a heading that isn't there", (tester) async {
      await openOverview(tester, bookOf('unsure'));
      for (final note in answered('unsure.overview')['outside_notes'] as List) {
        expect(there(note as String), isTrue);
      }
      expect(there('All labs'), isTrue);
    });

    testWidgets('a medication that starts later: said, with no dose to tick', (tester) async {
      await openOverview(tester, bookOf('notyet'));
      expect([theCard.evaluate().isNotEmpty, some('starts Jan 4, 2027')], [true, true]);
      expect(find.byTooltip('More'), findsNothing);
    });

    testWidgets('no records: the headline and what comes here', (tester) async {
      await openOverview(tester, bookOf('none'));
      expect([there(said('none', 'headline')), there(said('none', 'under'))], [true, true]);
      expect([theCard.evaluate().isNotEmpty, there('All labs')], [false, false]);
    });

    testWidgets('fourteen labs outside: each of them, and that there are more', (tester) async {
      await openOverview(tester, bookOf('all'));
      final rows = answered('all.overview')['outside'] as List;
      expect(rows, hasLength(14));
      expect(tester.widgetList<ValueRow>(find.byType(ValueRow)).map((it) => it.title), [
        for (final row in rows) (row as Map)['name'],
      ]);
      expect(there('5 more in Labs.'), isTrue);
    });

    testWidgets('of backups only that one is due, with the way there: a day it was made is on Backups', (tester) async {
      await openOverview(tester, bookOf('saved'));
      final line = find.text((answered('saved.overview')['backup'] as Map)['said'] as String);
      expect(line, findsNothing);
      await openOverview(tester, bookOf('bens'));
      expect(find.widgetWithText(Note, backupSaid), findsOneWidget);
      await tester.tapOn(find.text('Make a backup'));
      expect(find.byType(BackupScreen), findsOneWidget);
    });

    testWidgets('a person without records is not warned: a backup of the others is a card at the end', (tester) async {
      await openOverview(tester, bookOf('none'));
      expect([find.widgetWithText(Note, backupSaid), find.text('Make a backup')], everyElement(findsNothing));
      await tester.tapOn(find.text(backupSaid));
      expect(find.byType(BackupScreen), findsOneWidget);
    });

    testWidgets("reminders that can't come are said here too, above today's doses, with the way to change it", (
      tester,
    ) async {
      final phone = FakeReminderPhone()..answer = Allowed.notAsked;
      const lost = "Some of Ben's reminders won't come.";
      await openOverview(
        tester,
        bookOf('bens'),
        reminders: phone,
        as: () => world.reminders = (200, answerOf([due('a', '2099-01-01T08:00:00Z')], notices: [lost])),
      );
      double top(String said) => tester.getTopLeft(find.text(said)).dy;
      final order = [
        top(lost),
        top(notAskedSaid),
        top(yourMedicinesSaid),
        top(said('bens', 'outside_said')),
        top(backupSaid),
      ];
      expect(order, [...order]..sort());
      expect(there(blockedSaid), isFalse); // nobody has said no
      await tester.tapOn(find.text('Allow reminders'));
      await tester.tapOn(find.text('Continue'));
      expect([phone.asked, there(notAskedSaid)], [1, false]);
    });

    testWidgets("a button that does nothing isn't there: no page of what was added, so no button", (tester) async {
      await openOverview(tester, bookOf('bens'));
      await alongside(tester);
      expect(find.ancestor(of: find.text(newSaid), matching: find.byType(InkWell)), findsNothing);
    });

    testWidgets("an answer that isn't as the app knows it is a fault, not an empty screen", (tester) async {
      for (final (index, its) in <Map<String, Object?>>[
        {'headline': null},
        {'notices': null},
        {'outside': 'none'},
        {'doses': null},
        {'backup': null},
        {
          'new': {'said': 'New'},
        },
      ].indexed) {
        answers('odd$index', 'bens.overview', its);
        await openOverview(tester, FakeMeds({'GET overview': 'odd$index'}));
        expect([there(pageBrokeSaid), theCard.evaluate().isNotEmpty], [true, false], reason: '$its');
      }
    });

    testWidgets("it fails: the engine's sentence and a way to try again", (tester) async {
      final has = bookOf('bens')..shows['GET overview'] = 'broken';
      recorded['broken'] = {
        'status': 500,
        'answer': {'detail': 'It went wrong.'},
      };
      await openOverview(tester, has);
      expect([there('It went wrong.'), theCard.evaluate().isNotEmpty], [true, false]);
      has.shows['GET overview'] = 'bens.overview';
      await tester.tapOn(find.text('Try again'));
      expect([there('It went wrong.'), theCard.evaluate().isNotEmpty], [false, true]);
    });

    testWidgets('records a backup did not replace: said first, only then', (tester) async {
      await openOverview(tester, bookOf('none'));
      expect(find.text(keptSaid), findsNothing);
      await alongside(tester, kept: true);
      expect(
        tester.getTopLeft(find.text(keptSaid)).dy,
        lessThan(tester.getTopLeft(find.text(said('none', 'headline'))).dy),
      );
      expect(keptSaid, contains('which may be newer than the backup'));
      // What's lost is said before how to do it
      expect(keptSaid.indexOf('deletes the records'), lessThan(keptSaid.indexOf('install Sanguity again')));
    });

    testWidgets('a phone with no screen lock: it says so, until there is one', (tester) async {
      await openOverview(tester, bookOf('none'), as: () => asker.hasLock = false);
      expect(there(noLockSaid), isTrue);
      asker.hasLock = true;
      await tester.awayFor(const Duration(seconds: 5));
      expect(there(noLockSaid), isFalse);
    });
  });

  testWidgets("what's damaged is said before anything else: of the records, of the doses, and of all there is", (
    tester,
  ) async {
    const lost = 'Some of what is saved could not be read.';
    final doses = (answered('bens.overview')['doses']! as Map).cast<String, Object?>();
    final line = (answered('damaged.overview')['doses']! as Map)['damaged'];
    answers('two damaged', 'bens.overview', {
      'notices': [
        {'id': 'zone', 'said': 'Something else.'},
        {'id': Overview.damagedNotice, 'said': lost},
      ],
      'doses': {...doses, 'damaged': line},
    });
    double top(Finder it) => tester.getTopLeft(it).dy;
    await openOverview(
      tester,
      bookOf('bens')..shows['GET overview'] = 'two damaged',
      now: () => DateTime(2026, 12, 11, 9),
    );
    final greeting = find.text('Good morning, Ben'); // it's in the bar
    final order = [
      top(greeting),
      top(find.text(lost)),
      top(find.text((line! as Map)['said'] as String)),
      top(find.text('Something else.')),
      top(theCard),
    ];
    expect(order, [...order]..sort());
    double under() => top(find.byType(Note).first) - tester.getTopLeft(theList).dy;
    expect(under(), lessThan(16)); // nothing on the page is above it
    recorded['all damaged'] = {
      'status': 409,
      'answer': {'detail': lost, 'damaged': true},
    };
    await openOverview(tester, FakeMeds({'GET overview': 'all damaged'}), now: () => DateTime(2026, 12, 11, 9));
    expect(top(find.text(lost)) - tester.getTopLeft(theList).dy, lessThan(60));
  });

  group("a schedule's line that can't be read", () {
    String damaged(String book) => ((answered('$book.overview')['doses'] as Map)['damaged'] as Map)['said'] as String;

    testWidgets('is said over the doses that can be, with the way to the medications', (tester) async {
      await openOverview(tester, bookOf('damaged'));
      expect(find.widgetWithText(Note, damaged('damaged')), findsOneWidget);
      expect([there('Lisinopril 10 mg'), there('Metformin 500 mg'), there('Mark taken')], [true, true, true]);
      expect(tester.getTopLeft(find.text(damaged('damaged'))).dy, lessThan(tester.getTopLeft(theCard).dy));
      await tester.tapOn(find.text('All medications'));
      expect(tester.widget<TodayScreen>(find.byType(TodayScreen, skipOffstage: false)).place.spot, RecordsPage.meds);
      expect(find.widgetWithText(Note, damaged('damaged')), findsOneWidget); // there too
      expect(find.text('Taking now'), findsOneWidget);
    });

    testWidgets('is said where it is all there is, and never that there is nothing to take', (tester) async {
      await openOverview(tester, bookOf('unreadable'));
      expect(there(damaged('unreadable')), isTrue);
      await tester.tapOn(find.text('All medications'));
      expect([there(damaged('unreadable')), there('No medications yet')], [true, false]);
    });
  });

  group('nothing at all', () {
    testWidgets('one card, with what the engine says and the three ways of "+"', (tester) async {
      await openOverview(tester, bookOf('none'));
      await alongside(tester);
      expect(
        [there(said('none', 'headline')), there(bringInSaid), there('A file')],
        [true, false, false],
      ); // no way, no words
      final ways = <AddWay>[];
      await alongside(tester, add: ways.add);
      double top(String said) => tester.getTopLeft(find.text(said)).dy;
      final order = [bringInSaid, said('none', 'headline'), said('none', 'under'), 'A file', 'A paper', 'Type it in'];
      expect([...order.map(top)], [...order.map(top)]..sort());
      for (final way in AddWay.values) {
        await tester.tapOn(find.text(way.said));
      }
      expect(ways, AddWay.values);
    });

    testWidgets('in the app each leads where that way of "+" does, without the sheet', (tester) async {
      await openOverview(tester, bookOf('none'));
      await tester.tapOn(find.text('Type it in'));
      expect([find.byType(TypeSheet).evaluate().length, find.byType(AddSheet).evaluate()], [1, isEmpty]);
    });

    testWidgets('a second tap on "A file" opens nothing more', (tester) async {
      await openOverview(tester, bookOf('none'));
      world.adding = Completer();
      final before = world.mosts.length;
      final file = find.text('A file');
      await tester.tapOn(file, settles: false);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(file);
      await tester.pumpAndSettle();
      expect([world.mosts.length - before, there(stillCopyingSaid)], [1, false]);
      world.adding!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('only there: not where there is a visit, or medications', (tester) async {
      for (final book in ['held', 'nolabs', 'bens']) {
        await openOverview(tester, bookOf(book));
        await alongside(tester, add: (_) {});
        expect([there(said(book, 'headline')), there(bringInSaid)], [true, false], reason: book);
      }
    });
  });

  testWidgets("a key that the engine always sends and that isn't there is a fault, not nothing to say", (tester) async {
    Map<String, Object?> without(Map it, String key) => {...it.cast<String, Object?>()}..remove(key);
    final whole = answered('bens.overview'), doses = whole['doses'] as Map;
    final missing = {
      for (final key in ['empty', 'under', 'outside_said', 'new', 'next', 'backup']) key: without(whole, key),
      for (final key in ['week_said', 'more', 'more_said', 'none_said', 'damaged'])
        key: {...whole, 'doses': without(doses, key)},
    };
    for (final MapEntry(:key, :value) in missing.entries) {
      recorded['without'] = {'status': 200, 'answer': value};
      await openOverview(tester, FakeMeds({'GET overview': 'without'}));
      expect([there(pageBrokeSaid), theCard.evaluate().isNotEmpty], [true, false], reason: key);
    }
  });

  group('where it leads', () {
    testWidgets("a lab's row opens its page, and Back comes back; All labs is the tab", (tester) async {
      await openOverview(tester, bookOf('bens'));
      await tester.tapOn(find.text('Hemoglobin'));
      expect(tester.widget<LabPage>(find.byType(LabPage)).labKey, 'c8c29204e164b4f5b4397b7da88d');
      await tester.scrollTo(find.text('What is this test?'));
      await tester.back();
      expect(there(said('bens', 'headline')), isTrue);
      await tester.tapOn(find.text('All labs'));
      expect(tester.place.spot, RecordsPage.labs);
    });

    testWidgets('more doses than have room lead to Medications', (tester) async {
      await openOverview(tester, bookOf('many'));
      await tester.tapOn(find.text('5 more on Medications'));
      expect(tester.place.spot, RecordsPage.meds);
    });

    testWidgets("they open again at a second tap, closed after the first while its answer still waits", (tester) async {
      final has = bookOf('many');
      await openOverview(tester, has);
      await tester.goes('Medicines');
      has
        ..readingsOf = 'GET medications'
        ..readings = [];
      for (var i = 0; i < 2; i++) {
        tester.place.openDoses(); // as that line does, also where Medications shows already
        await tester.pumpAndSettle();
        await moment(tester);
        expect(called('Mark taken: Corvadine 5 mg').first.hitTestable(), findsOneWidget);
        await tester.unfold(todaysDosesSaid);
        expect(called('Mark taken: Corvadine 5 mg'), findsNothing);
      }
      for (final one in has.readings!) {
        one.complete();
      }
      has.readings = null;
      await tester.pumpAndSettle();
    });

    testWidgets("and there today's doses are open and in sight, each time; another way there leaves them folded", (
      tester,
    ) async {
      smallPhone(tester, text: 2);
      await openOverview(tester, bookOf('many'));
      final title = find.text(todaysDosesSaid), dose = called('Mark taken: Corvadine 5 mg');
      await tester.goes('Medicines');
      expect([title.hitTestable().evaluate(), dose.evaluate()], [isEmpty, isEmpty]);
      for (var i = 0; i < 2; i++) {
        await tester.goes('Today');
        await tester.tapOn(find.text('5 more on Medications'));
        await moment(tester);
        expect(title.hitTestable(), findsOneWidget);
        expect(dose.first.hitTestable(), findsOneWidget);
        await tester.unfold(todaysDosesSaid);
        expect(dose, findsNothing);
      }
    });
  });

  group('a dose', () {
    /// Ben's, once the morning's dose is logged.
    void taken(FakeMeds has) => has
      ..shows['GET overview'] = 'bens.overview.taken'
      ..shows['GET medications'] = 'bens.meds.taken';
    void open(FakeMeds has) => has
      ..shows['GET overview'] = 'bens.overview'
      ..shows['GET medications'] = 'bens.meds';
    Finder box(String what) => called('$what: $morning');

    testWidgets('ticked here: logged once, ticked on Medications too, and undone there is undone here', (tester) async {
      final semantics = tester.ensureSemantics(), has = bookOf('bens');
      await openOverview(tester, has);
      await tester.goes('Medicines');
      await tester.goes('Today');
      await moment(tester);
      has.next.add(() {
        taken(has);
        return 'bens.taken';
      });
      await tester.tapOn(box('Mark taken'));
      expect(tester.getSemantics(box('Undo')), isTicked(true));
      expect(has.changes.map((it) => it.what), ['POST doses']);
      has.holds = Completer(); // nothing more is answered
      await tester.goes('Medicines');
      await tester.unfold(todaysDosesSaid);
      expect(tester.getSemantics(box('Undo')), isTicked(true));
      has.holds!.complete();
      has.holds = null;
      await moment(tester);
      has.next.add(() {
        open(has);
        return 'bens.undone';
      });
      await tester.tapOn(box('Undo'));
      has.holds = Completer();
      await tester.go('Today');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // the other one is gone by then
      expect(tester.getSemantics(box('Mark taken')), isTicked(false));
      has.holds!.complete();
      await tester.pumpAndSettle();
      semantics.dispose();
    });

    testWidgets('tapped twice: sent once; while it is on its way nothing looks taken', (tester) async {
      final semantics = tester.ensureSemantics(), has = bookOf('bens');
      await openOverview(tester, has);
      has
        ..holdsChanges = Completer()
        ..next.add(() {
          taken(has);
          return 'bens.taken';
        });
      await tester.ensureVisible(box('Mark taken'));
      await tester.pumpAndSettle();
      final at = tester.getCenter(box('Mark taken'));
      await tester.tapAt(at);
      await tester.tapAt(at);
      await tester.pump();
      expect([there('Saving…'), box('Undo').evaluate()], [true, isEmpty]);
      has.holdsChanges!.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at); // the same finger, a moment late
      await tester.pump(const Duration(milliseconds: 300));
      expect(has.changes, hasLength(1));
      expect(tester.getSemantics(box('Undo')), isTicked(true));
      semantics.dispose();
    });

    testWidgets('of the questions that waited for a dose to be logged, only the last is asked', (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has
        ..holdsChanges = Completer()
        ..next.add(() {
          taken(has);
          return 'bens.taken';
        });
      await tester.tapOn(box('Mark taken'), settles: false);
      final before = has.times('GET overview');
      final told = tester.widget<TodayScreen>(find.byType(TodayScreen)).told;
      for (var i = 0; i < 4; i++) {
        told.changed();
        await tester.pump();
      }
      expect(has.times('GET overview'), before);
      has.holdsChanges!.complete();
      await tester.pumpAndSettle();
      expect(has.times('GET overview'), before + 1);
      expect(box('Undo'), findsOneWidget);
    });

    testWidgets('logged or taken back here: the reminders are set again', (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      for (final (what, then, answer) in [('Mark taken', taken, 'bens.taken'), ('Undo', open, 'bens.undone')]) {
        final before = world.remindersAsked;
        has.next.add(() {
          then(has);
          return answer;
        });
        await tester.tapOn(box(what));
        expect(world.remindersAsked, greaterThan(before), reason: what);
        await moment(tester);
      }
    });

    testWidgets('two, one right after the other: both are logged', (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      const evening = 'Metformin 500 mg, 1 tablet at 6:00\u00a0PM';
      has.next.addAll([
        () {
          taken(has);
          return 'bens.taken';
        },
        'bens.evening',
      ]);
      await tester.tapOn(box('Mark taken'));
      await tester.tapOn(called('Mark taken: $evening'));
      expect(has.changes, hasLength(2));
      await moment(tester);
    });

    testWidgets('its answer lost: said at the row, asked for again, and shown as it was logged', (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      final asked = has.times('GET overview');
      has.next.add(FakeMeds.lost);
      await tester.tapOn(box('Mark taken'));
      expect([there(brokeSaid), has.times('GET overview')], [true, asked + 1]);
      final once = has.changes.single.once;
      await moment(tester);
      has.next.add(() {
        taken(has);
        return 'bens.taken';
      });
      await tester.tapOn(box('Mark taken'));
      expect([has.changes.last.once == once, there(brokeSaid)], [true, false]);
      expect(box('Undo'), findsOneWidget);
    });

    testWidgets('logged, but its answer lost: it shows as taken, and nothing says it was not', (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has.next.add(() {
        taken(has);
        return FakeMeds.lost;
      });
      await tester.tapOn(box('Mark taken'));
      expect([box('Undo').evaluate().length, there(brokeSaid)], [1, false]);
    });

    testWidgets("a new day's list meanwhile: that is shown, and what wasn't logged is said over it", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has.next.add(() {
        has
          ..shows['GET overview'] = 'bens.overview.newday'
          ..shows['GET medications'] = 'bens.meds.newday';
        return 'bens.newday';
      });
      await tester.tapOn(box('Mark taken'));
      final no = answered('bens.newday')['detail'] as String;
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(no)), findsOneWidget);
      await tester.back(); // the dialog goes, and what it said stays until it's closed
      expect([find.byType(AlertDialog).evaluate(), there(no)], [isEmpty, true]);
      await tester.tapOn(find.text('OK'));
      expect(there(no), isFalse);
      expect(called('Mark taken: Lisinopril'), findsOneWidget);
    });

    testWidgets("an answer from before the dose isn't shown after it", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has
        ..readingsOf = 'GET overview'
        ..readings = [];
      engine.onZone!(); // it's asked again, and that waits
      await tester.pump();
      // (another zone: the old answer went)
      final early = has.readings!.single;
      early.complete();
      await tester.pumpAndSettle();
      await moment(tester);
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.pump();
      final before = has.readings!.last;
      expect(before.isCompleted, isFalse);
      has.next.add(() {
        taken(has);
        return 'bens.taken';
      });
      await tester.tapOn(box('Mark taken'), settles: false);
      before.complete(); // as it was before the tap
      await tester.pump();
      await tester.pump();
      expect(box('Undo'), findsOneWidget);
      expect(box('Mark taken'), findsNothing);
      has.readings!.last.complete();
      await tester.pump();
      for (final one in has.readings!) {
        if (!one.isCompleted) one.complete();
      }
      has.readings = null;
      await tester.pumpAndSettle();
      expect(box('Undo'), findsOneWidget);
    });

    /// An answer of the Overview that was asked for before [act] comes after it, with Medications in front.
    Future<void> late(WidgetTester tester, FakeMeds has, Future<void> Function() act, {required String then}) async {
      has
        ..readingsOf = 'GET overview'
        ..readings = [];
      await tester.goes('Today');
      await tester.goes('Medicines');
      await tester.unfold(todaysDosesSaid);
      await act();
      expect(box(then), findsOneWidget);
      expect(has.readings, hasLength(1));
      has.readings!.single.complete();
      await tester.pump();
      await tester.pump();
      expect(box(then), findsOneWidget, reason: 'the old answer has come');
      for (final one in has.readings!.skip(1)) {
        one.complete();
      }
      has.readings = null;
      await tester.pumpAndSettle();
      expect(box(then), findsOneWidget);
      await tester.goes('Today');
      expect(box(then), findsOneWidget);
    }

    FakeMeds withPage() => bookOf('bens')..has(page: 'ben.metformin', lines: 'ben.metformin.schedule');

    Future<void> openPage(WidgetTester tester) => tester.tapOn(find.widgetWithText(ListTile, 'Metformin 500 mg').last);

    /// On the medication's page, from its form, and back.
    Future<void> logThere(WidgetTester tester, FakeMeds has) async {
      await openPage(tester);
      await tester.tapOn(find.text('Log a dose'));
      has.next.add(() {
        taken(has);
        return 'ben.page.today';
      });
      await tester.tapOn(find.text('Save'));
      await tester.tapOn(find.byTooltip('Back'));
    }

    testWidgets("an answer from before one was logged on its medication's page", (tester) async {
      final has = withPage();
      await openOverview(tester, has);
      await tester.goes('Medicines');
      await late(tester, has, () => logThere(tester, has), then: 'Undo');
    });

    testWidgets("an answer from before one was taken out of the log on its medication's page", (tester) async {
      final has = withPage();
      taken(has);
      await openOverview(tester, has);
      await tester.goes('Medicines');
      await late(tester, has, () async {
        await openPage(tester);
        has.next.add(() {
          open(has);
          return 'ben.undone';
        });
        await tester.unfold('Doses logged');
        await tester.tapOn(called('Undo: Taken'));
        await tester.tapOn(find.text('Take it out'));
        await tester.tapOn(find.byTooltip('Back'));
      }, then: 'Mark taken');
    });

    testWidgets("an answer from before a note's Undo", (tester) async {
      final has = withPage();
      await openOverview(tester, has);
      await tester.goes('Medicines');
      await logThere(tester, has);
      await late(tester, has, () async {
        has.next.add(() {
          open(has);
          return 'ben.undone';
        });
        await tester.tapOn(find.widgetWithText(TextButton, 'Undo').first);
      }, then: 'Mark taken');
    });

    testWidgets('an answer from before a record was put right', (tester) async {
      final has = bookOf('bens'), visit = idOf('clinic.list', 'Office visit');
      final records = clinic()
        ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
      await openOverview(tester, has, as: () => world.records = records);
      await tester.goes('Medicines');
      await late(tester, has, () async {
        await tester.goes('Timeline');
        await tester.scrollTo(find.text('Office visit'));
        await tester.tapOn(find.text('Office visit').first);
        taken(has);
        await tester.tapOn(find.byTooltip('Correct this record'));
        await tester.tapOn(find.text('Hide').last);
        await moment(tester);
        await tester.goes('Medicines');
      }, then: 'Undo');
    });

    testWidgets('a notice or a damaged line more above them: a tap at the old place is let go of', (tester) async {
      tall(tester);
      answers('a notice', 'bens.overview', {
        'notices': [
          {'id': 'one', 'said': 'Something to know, on two lines or on three, as wide as this screen is.'},
        ],
      });
      answers('a line', 'bens.overview', {
        'notices': [
          {'id': Overview.damagedNotice, 'said': 'Some of what is saved could not be read.'},
        ],
      });
      for (final more in ['a notice', 'a line']) {
        final has = bookOf('bens')..next.addAll(['bens.taken', 'bens.evening']);
        await openOverview(tester, has);
        final boxes = called('Mark taken: Metformin');
        final before = [for (final it in boxes.evaluate()) tester.getCenter(find.byElementPredicate((e) => e == it))];
        has.shows['GET overview'] = more;
        tester.widget<TodayScreen>(find.byType(TodayScreen)).told.changed();
        await tester.pump();
        await tester.pump();
        final now = [for (final it in boxes.evaluate()) tester.getCenter(find.byElementPredicate((e) => e == it))];
        expect(now.first.dy, greaterThan(before.first.dy), reason: more);
        for (final at in [...before, ...now]) {
          await tester.tapAt(at);
        }
        await tester.pump();
        expect(has.changes, isEmpty, reason: more);
        await moment(tester);
        await tester.tapAt(now.first);
        await tester.pumpAndSettle();
        expect(has.changes, hasLength(1), reason: more);
        await moment(tester);
      }
    });

    for (final (what, book) in [('midnight', 'newday'), ('another time zone', 'tokyo')]) {
      testWidgets("$what: a tap meant for the old day's row is let go of", (tester) async {
        tall(tester);
        var now = DateTime(2026, 12, 11, 23, 59, 30);
        final has = bookOf('bens');
        await openOverview(tester, has, now: () => now);
        final at = tester.getCenter(box('Mark taken'));
        has.shows['GET overview'] = 'bens.overview.$book';
        if (book == 'newday') {
          now = DateTime(2026, 12, 12, 0, 0, 1);
          await tester.pump(const Duration(seconds: 31));
        } else {
          engine.onZone!();
        }
        await tester.pump();
        await tester.pump();
        expect(called('Mark taken: Lisinopril'), findsOneWidget);
        await tester.tapAt(at);
        await tester.tap(box('Mark taken'));
        await tester.pump();
        expect(has.changes, isEmpty);
        await moment(tester);
        has.next.add('bens.taken');
        await tester.tap(box('Mark taken'));
        await tester.pumpAndSettle();
        expect(has.changes, hasLength(1));
      });
    }

    testWidgets("a second tap on Try again isn't one on a row that has come there", (tester) async {
      tall(tester);
      final has = bookOf('bens')..shows['GET overview'] = FakeMeds.lost;
      await openOverview(tester, has);
      has.shows['GET overview'] = 'bens.overview';
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      await tester.tap(box('Mark taken'));
      await tester.pump();
      expect(has.changes, isEmpty);
      await moment(tester);
    });

    testWidgets('refused for one logged in between: said at its row, and stays; then it is logged as meant', (
      tester,
    ) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has.next.addAll([
        () {
          has
            ..shows['GET overview'] = 'bens.overview.evening'
            ..shows['GET medications'] = 'bens.meds.evening';
          return 'bens.morning.unseen';
        },
        'bens.taken',
      ]);
      await tester.tapOn(box('Mark taken'));
      await moment(tester);
      final no = answered('bens.morning.unseen')['detail'] as String;
      expect([there(no), find.byType(AlertDialog).evaluate()], [true, isEmpty]);
      expect(called('Undo: Metformin 500 mg, 1 tablet at 6:00'), findsOneWidget);
      await tester.tapOn(box('Mark taken'));
      expect((has.changes.first.body as Map)['seen'], isEmpty);
      expect((has.changes.last.body as Map)['seen'], isNotEmpty);
      await moment(tester);
    });

    testWidgets("a new day's refusal on a crowded day is said over it, not at the old day's row", (tester) async {
      final has = bookOf('many');
      await openOverview(tester, has);
      has
        ..readingsOf = 'GET overview'
        ..readings = [];
      has.next.add('bens.newday');
      await tester.tapOn(called('Mark taken: Corvadine 5 mg').first, settles: false);
      expect(find.byType(AlertDialog), findsOneWidget);
      for (final one in has.readings!) {
        one.complete();
      }
      has.readings = null;
      await tester.pumpAndSettle();
    });

    testWidgets("an old answer that comes late doesn't untick what was ticked on Medications", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      await tester.goes('Medicines');
      has
        ..readingsOf = 'GET overview'
        ..readings = [];
      await tester.goes('Today');
      await tester.goes('Medicines');
      await tester.unfold(todaysDosesSaid);
      has.next.add(() {
        taken(has);
        return 'bens.taken';
      });
      await tester.tapOn(box('Mark taken'));
      expect(box('Undo'), findsOneWidget);
      has.readings!.first.complete(); // as it was before the tap
      await tester.pump();
      await tester.pump();
      expect(box('Undo'), findsOneWidget);
      for (final one in has.readings!.skip(1)) {
        one.complete();
      }
      has.readings = null;
      await tester.pumpAndSettle();
    });

    testWidgets("what the Overview's answer has of the doses is on Medications at once", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      await tester.goes('Medicines');
      has
        ..shows['GET overview'] = 'bens.overview.taken'
        ..shows['GET medications'] = FakeMeds.lost;
      await tester.goes('Today');
      has.holds = Completer(); // its own answer isn't there yet
      await tester.goes('Medicines');
      await tester.unfold(todaysDosesSaid);
      expect(box('Undo'), findsOneWidget);
    });

    testWidgets("a tap just as the rows have changed isn't taken", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has.shows['GET overview'] = 'bens.overview.taken';
      await tester.ensureVisible(box('Undo').evaluate().isEmpty ? box('Mark taken') : box('Undo'));
      tester.widget<TodayScreen>(find.byType(TodayScreen)).told.changed(); // asked again
      await tester.pump();
      await tester.pump();
      await tester.tap(box('Undo')); // it was "Mark taken" a moment ago
      await tester.pump();
      expect(has.changes, isEmpty);
      await moment(tester);
      has.next.add('bens.undone');
      await tester.tapOn(box('Undo'));
      expect(has.changes, hasLength(1));
    });

    testWidgets('on a day of very many: ticked in its place, and then the engine says which show', (tester) async {
      final has = bookOf('many');
      await openOverview(tester, has);
      final first = called('Mark taken: Corvadine 5 mg').first;
      has
        ..next.add('many.taken')
        ..readingsOf = 'GET overview'
        ..readings = [];
      await tester.tapOn(first, settles: false);
      expect(called('Undo: Corvadine 5 mg'), findsOneWidget);
      expect([there('Dorvadine 5 mg'), there('5 more on Medications')], [true, true]);
      has.shows['GET overview'] = 'many.overview.taken';
      for (final one in has.readings!) {
        one.complete(); // it was asked while the old answer was
      }
      has.readings = null;
      await tester.awayFor(const Duration(seconds: 5));
      expect(called('Undo: Corvadine 5 mg'), findsNothing);
      expect(called('Mark taken: Corvadine 5 mg'), findsOneWidget);
    });

    testWidgets("a refusal at a row that has no room any more isn't said to be gone", (tester) async {
      final has = bookOf('many');
      await openOverview(tester, has);
      final no = answered('bens.future')['detail'] as String, first = called('Mark taken: Corvadine 5 mg').first;
      has.next.add('bens.future');
      await tester.tapOn(first);
      expect([there(no), find.byType(AlertDialog).evaluate()], [true, isEmpty]);
      has.shows['GET overview'] = 'many.overview.taken';
      await tester.awayFor(const Duration(seconds: 5));
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  test('whatever Meds changes is counted, as it begins and as it ends, also where it fails', () async {
    final meds = Meds(Engine(FakeChannel())..close(), 1);
    for (final (what, change) in <(String, Future<Object?> Function())>[
      ('log', () => meds.log({}, once: 'a')),
      ('undo', () => meds.undo(1)),
      ('add', () => meds.add('a', {}, once: 'a')),
      ('change', () => meds.change('a', 1, {})),
      ('remind', () => meds.remind('a', 1, true)),
      ('pause', () => meds.pause('a', 1, true)),
      ('remove', () => meds.remove('a', 1)),
    ]) {
      final before = meds.changes, ends = expectLater(change(), throwsA(anything), reason: what);
      expect([meds.isChanging, meds.changes], [true, before + 1], reason: what);
      final still = meds.isStill;
      await ends;
      await still;
      expect([meds.isChanging, meds.changes], [false, before + 2], reason: what);
    }
    await expectLater(meds.list(), throwsA(anything));
    expect(meds.changes, 14);
  });

  test('a short day of the doses goes on with the whole one, and stays as it is over another day', () {
    final short = TodayInShort((answered('many.overview')['doses'] as Map).cast());
    final whole = TodayInShort({
      ...answered('many.taken'),
      'more': 0,
      'more_said': null,
      'none_said': null,
      'damaged': null,
    }).today;
    final now = short.asOf(whole);
    expect([for (final row in now.today.timed) row.id], [for (final row in short.today.timed) row.id]);
    expect([now.today.timed.first.state, now.today.weekSaid], ['taken', whole.weekSaid]);
    final other = TodayInShort((answered('bens.overview.newday')['doses'] as Map).cast()).today;
    expect(short.asOf(other), same(short));
  });

  group("what's new", () {
    testWidgets('seen for a moment, and then left: the engine is told once', (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      await toTheEnd(tester);
      await tester.pumpAndSettle();
      await moment(tester);
      expect(has.seen, isEmpty);
      has.shows['GET overview'] = 'bens.overview.seen';
      await tester.goes('Medicines');
      expect(has.seen, ['1: 3']);
      await tester.goes('Today');
      expect(there(newSaid), isFalse);
      await tester.goes('Medicines');
      expect(has.seen, ['1: 3']);
    });

    testWidgets("not once it's only scrolled past, below the screen, or left at once", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      await moment(tester);
      expect(find.text(newSaid).hitTestable(), findsNothing);
      await tester.goes('Medicines');
      await tester.goes('Today');
      await toTheEnd(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.go('Medicines');
      await moment(tester);
      expect(has.seen, isEmpty);
    });

    testWidgets('not while a sheet is over it, or behind the lock', (tester) async {
      final has = bookOf('ada')..shows['2 GET overview'] = 'none.overview';
      Future<void> soon() => tester.pump(const Duration(milliseconds: 200));

      await openOverview(tester, has, names: ['Ada', 'Ben'], settles: false);
      await tester.tap(find.byType(PersonButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.binding.handlePopRoute();
      await soon();
      await soon();
      await tester.go('Labs');
      await tester.pumpAndSettle();
      expect(has.seen, isEmpty);

      await openOverview(tester, has, settles: false);
      await tester.locks();
      await tester.pump(const Duration(seconds: 3));
      expect(lock.state, isNot(LockState.open));
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await soon();
      await soon();
      expect(lock.state, LockState.open);
      await tester.go('Labs');
      await tester.pumpAndSettle();
      expect(has.seen, isEmpty);
    });

    testWidgets('back while the engine has not heard yet: it is told first, once, and then asked', (tester) async {
      tall(tester);
      final has = bookOf('ada');
      await openOverview(tester, has);
      await moment(tester);
      has.holdsChanges = Completer();
      await tester.goes('Labs');
      final asked = has.times('GET overview');
      await tester.goes('Today');
      await appIs(AppLifecycleState.inactive);
      await appIs(AppLifecycleState.resumed);
      await tester.pump();
      await moment(tester); // what was there still is, until the answer comes
      expect([there('1 lab result'), has.times('GET overview')], [true, asked]);
      await tester.goes('Labs');
      expect(has.seen, ['1: 4']);
      has.holdsChanges!.complete();
      await tester.pumpAndSettle();
      expect(
        [has.seen, has.times('GET overview')],
        [
          ['1: 4'],
          greaterThan(asked),
        ],
      );
    });

    testWidgets('an answer that came behind the lock and was never shown is not seen', (tester) async {
      final has = bookOf('ada');
      await openOverview(tester, has, as: () => asker.answer = Asked.no);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
      expect(has.seen, isEmpty);
    });

    testWidgets("it's told of the one it was shown for, as another's records are chosen", (tester) async {
      tall(tester);
      final has = bookOf('ada')..shows['2 GET overview'] = 'fine.overview';
      await openOverview(tester, has, names: ['Ada', 'Ben']);
      await moment(tester);
      await tester.choose('Ben');
      expect(has.seen, ['1: 4']);
      await moment(tester);
      await tester.goes('Labs');
      expect(has.seen, ['1: 4', '2: 5']);
    });

    testWidgets("that doesn't get through: it's new again, and told the next time", (tester) async {
      tall(tester);
      final has = bookOf('ada')..seenFails = true;
      await openOverview(tester, has);
      await moment(tester);
      await tester.goes('Labs');
      has.seenFails = false;
      await tester.goes('Today');
      expect(there('1 lab result'), isTrue);
      await moment(tester);
      await tester.goes('Labs');
      expect(has.seen, ['1: 4', '1: 4']);
    });

    for (final (stays, seen) in [
      (600, isEmpty),
      (1100, ['1: 77']),
    ]) {
      testWidgets("one that took another's place has a moment of its own: left after $stays ms", (tester) async {
        tall(tester);
        final has = bookOf('ada');
        answers('another', 'ada.overview', {
          'new': {'said': 'New: another', 'under': '2 lab results', 'import': 77},
        });
        await openOverview(tester, has, settles: false);
        await tester.pump(const Duration(milliseconds: 400));
        has.shows['GET overview'] = 'another';
        tester.widget<TodayScreen>(find.byType(TodayScreen)).told.changed();
        await tester.pump();
        await tester.pump();
        expect(there('New: another'), isTrue);
        await tester.pump(Duration(milliseconds: stays));
        await tester.goes('Labs');
        expect(has.seen, seen);
      });
    }

    testWidgets('its card leads to what was added where there is such a page, and is seen by the tap', (tester) async {
      final has = bookOf('ada');
      await openOverview(tester, has);
      int? opened;
      await alongside(tester, openAdded: (import) => opened = import);
      expect(has.seen, isEmpty);
      await tester.tapOn(find.text('1 lab result'));
      expect(
        [opened, has.seen],
        [
          4,
          ['1: 4'],
        ],
      );
    });

    testWidgets('in the app its card opens what that import brought, and Back leads here again', (tester) async {
      final has = bookOf('ada');
      await openOverview(
        tester,
        has,
        as: () => world.records = records.FakeRecords({'timeline?added=4': 'found.added'}),
      );
      await tester.tapOn(find.text('1 lab result'));
      expect(
        [there("What's new"), there('Health records file'), has.seen],
        [
          true,
          true,
          ['1: 4'],
        ],
      );
      await tester.back();
      expect(there('1 lab result'), isTrue);
    });
  });

  group('when it is asked again', () {
    int shapes() => find.byType(GreyShape).evaluate().length;

    testWidgets('the first answer takes a while: a quiet wait, and nothing else', (tester) async {
      final has = bookOf('bens')..holds = Completer();
      await openOverview(tester, has, settles: false);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      expect([shapes(), theCard.evaluate().isNotEmpty, some('Backup')], [1, false, false]);
      has.holds!.complete();
      await tester.pumpAndSettle();
      expect(theCard.evaluate().isNotEmpty, isTrue);
    });

    testWidgets('after Try again it is a wait after a tap, not a page that comes for the first time', (tester) async {
      final has = bookOf('bens')..shows['GET overview'] = FakeMeds.lost;
      await openOverview(tester, has);
      has
        ..shows['GET overview'] = 'bens.overview'
        ..holds = Completer();
      await tester.tapOn(find.text('Try again'), settles: false);
      expect([shapes(), find.byType(Waiting).evaluate().length, theCard.evaluate().isNotEmpty], [0, 1, false]);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      has.holds!.complete();
      await tester.pumpAndSettle();
      expect(theCard.evaluate().isNotEmpty, isTrue);
    });

    testWidgets("a question that a newer one took the place of isn't asked again", (tester) async {
      final has = bookOf('fine');
      await openOverview(tester, has);
      has
        ..readingsOf = 'GET overview'
        ..readings = [];
      final told = tester.widget<TodayScreen>(find.byType(TodayScreen)).told..changed();
      await tester.pump();
      told.changed();
      await tester.pump();
      expect(has.readings, hasLength(2));
      for (final one in [...has.readings!]) {
        one.complete();
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(has.readings, hasLength(2));
    });

    testWidgets("another's records while the answer is on its way: it isn't shown for them", (tester) async {
      final has = bookOf('ada')
        ..shows['2 GET overview'] = 'fine.overview'
        ..readingsOf = 'GET overview'
        ..readings = [];
      await openOverview(tester, has, names: ['Ada', 'Ben'], settles: false);
      await tester.choose('Ben');
      has.readings!.first.complete();
      await tester.pump();
      await tester.pump();
      expect(there("Ada's own marker"), isFalse);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      has.readings!.last.complete();
      await tester.pumpAndSettle();
      expect(there(said('fine', 'headline')), isTrue);
    });

    testWidgets('locked while the answer is on its way: it is dropped, and asked for as the lock opens', (
      tester,
    ) async {
      final has = bookOf('ada')
        ..readingsOf = 'GET overview'
        ..readings = [];
      await openOverview(tester, has, settles: false);
      await tester.locks();
      has.readings!.first.complete();
      has.shows['GET overview'] = 'fine.overview';
      for (final one in has.readings!) {
        if (!one.isCompleted) one.complete();
      }
      has.readings = null;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text("Ada's own marker", skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(there(said('fine', 'headline')), isTrue);
    });

    testWidgets('midnight: the new day, and nothing of the old one while it is asked', (tester) async {
      var now = DateTime(2026, 12, 11, 23, 59, 30);
      final has = bookOf('bens');
      await openOverview(tester, has, now: () => now);
      expect(called('Undo: Lisinopril'), findsOneWidget);
      has
        ..shows['GET overview'] = 'bens.overview.newday'
        ..holds = Completer();
      now = DateTime(2026, 12, 12, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect([find.bySemanticsLabel('Loading').evaluate().length, theCard.evaluate().isNotEmpty], [1, false]);
      expect([shapes(), find.byType(Waiting).evaluate().length], [0, 1]);
      has.holds!.complete();
      await tester.pumpAndSettle();
      expect(called('Undo: Lisinopril'), findsNothing);
      expect(called('Mark taken: Lisinopril'), findsOneWidget);
    });

    testWidgets('midnight on another tab: back on this one nothing is of the old day', (tester) async {
      var now = DateTime(2026, 12, 11, 23, 59, 30);
      final has = bookOf('bens');
      await openOverview(tester, has, now: () => now);
      await tester.goes('Labs');
      now = DateTime(2026, 12, 12, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      has
        ..shows['GET overview'] = 'bens.overview.newday'
        ..holds = Completer();
      await tester.go('Today');
      await tester.pump();
      await tester.pump();
      expect([theCard.evaluate().isNotEmpty, called('Undo: Lisinopril').evaluate()], [false, isEmpty]);
      has.holds!.complete();
      await tester.pumpAndSettle();
      expect(called('Mark taken: Lisinopril'), findsOneWidget);
    });

    testWidgets("another time zone: that one's day", (tester) async {
      final has = bookOf('bens');
      await openOverview(tester, has);
      has
        ..shows['GET overview'] = 'bens.overview.tokyo'
        ..holds = Completer();
      engine.onZone!();
      await tester.pump();
      expect(theCard.evaluate().isNotEmpty, isFalse);
      has.holds!.complete();
      await tester.pumpAndSettle();
      expect(called('Mark taken: Lisinopril'), findsOneWidget);
    });

    testWidgets('back on the tab, back in the app, and pulled down; until then the last answer stays', (tester) async {
      final has = bookOf('fine');
      await openOverview(tester, has);
      final headline = said('fine', 'headline');
      int asked() => has.times('GET overview');
      var before = asked();
      await tester.goes('Timeline');
      expect(asked(), before);
      has.holds = Completer();
      await tester.go('Today');
      await tester.pump();
      expect([asked(), there(headline)], [before + 1, true]);
      has.holds!.complete();
      await tester.pumpAndSettle();
      before = asked();
      await tester.awayFor(const Duration(seconds: 5));
      expect(asked(), greaterThan(before));
      before = asked();
      has.shows['GET overview'] = 'held.overview';
      await tester.fling(find.text(headline), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect([asked(), there(said('held', 'headline'))], [before + 1, true]);
    });
  });

  test('the answer is read whole or not at all', () {
    for (final name in recorded.keys.where((it) => it.contains('.overview'))) {
      expect(() => Overview(answered(name)), returnsNormally, reason: name);
    }
  });

  testWidgets('another time zone: what comes of the doses is a second sentence of the same notice', (tester) async {
    await openOverview(tester, bookOf('flight'));
    final notice = (answered('flight.overview')['notices'] as List).single as Map;
    expect(find.text('${notice['said']}\n\n${notice['doses_said']}'), findsOneWidget);
    expect(find.textContaining('You logged one at 6:00\u00a0PM (8:00\u00a0AM Tokyo time).'), findsOneWidget);
  });

  everyoneCanUse(
    'The Overview, after a flight',
    last: 'All labs',
    show: (tester) => openOverview(tester, bookOf('flight')),
  );

  for (final book in ['bens', 'all', 'many', 'none', 'notyet']) {
    everyoneCanUse(
      'The Overview ($book)',
      last: (answered('$book.overview')['backup'] as Map)['said'] as String,
      show: (tester) async {
        answers('$book.noticed', '$book.overview', {
          'notices': [
            {'id': 'one', 'said': 'Something the app has to tell about medications with quite long names, whole.'},
          ],
        });
        await openOverview(tester, bookOf(book)..shows['GET overview'] = '$book.noticed');
      },
    );
  }

  everyoneCanUse(
    'The Overview, with nothing in it',
    last: 'Type it in',
    show: (tester) async {
      await openOverview(tester, bookOf('none'));
      await alongside(tester, add: (_) {});
    },
  );

  everyoneCanUse(
    'The Overview, broken',
    last: 'Try again',
    show: (tester) => openOverview(tester, FakeMeds({}), as: () => asker.hasLock = false),
  );
}
