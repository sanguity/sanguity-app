import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/labs.dart' show Flag;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/frame.dart' show FrameTab;
import 'package:sanguity_app/screens/labs/lab_page.dart';
import 'package:sanguity_app/screens/labs/value.dart';
import 'package:sanguity_app/screens/page.dart' show pageBrokeSaid;
import 'package:sanguity_app/screens/records_around.dart';
import 'package:sanguity_app/screens/shape.dart';
import 'package:sanguity_app/screens/timeline/record_page.dart';

import 'fake_asker.dart';
import 'fake_labs.dart' show FakeLabs;
import 'fake_records.dart';
import 'small_phone.dart';
import 'timeline_app.dart';
import 'ways.dart';

void main() {
  bool there(String text) => find.text(text).evaluate().isNotEmpty;

  group('the list', () {
    testWidgets('while it waits, nothing that could be taken for an answer', (tester) async {
      final records = clinic()..holds['timeline'] = Completer();
      await openTimeline(tester, records, settles: false);
      expect([find.byType(GreyShape).evaluate().length, there('No records yet')], [1, false]);
      records.holds['timeline']!.complete();
      await tester.pumpAndSettle();
      expect(there('May 2026'), isTrue);
    });

    testWidgets('no records: a sentence and what comes here', (tester) async {
      await openTimeline(tester, FakeRecords({'timeline': 'none.list'}));
      expect([there('No records yet'), find.textContaining('not shown in this version').evaluate()], [true, isEmpty]);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets("only what isn't shown in this version: that's said", (tester) async {
      await openTimeline(tester, FakeRecords({'timeline': 'later.list'}));
      expect(find.textContaining('not shown in this version'), findsOneWidget);
      expect([there('Nothing to show here yet'), there('No records yet')], [true, false]);
    });

    testWidgets("rows by month in the engine's order, with its words; what isn't shown is said once, at the end", (
      tester,
    ) async {
      await openTimeline(tester, bens());
      expect(tester.getTopLeft(row('Office visit')).dy, lessThan(tester.getTopLeft(row('5 lab results')).dy));
      for (final said in ['December 2026', 'October 2026', 'Dec 9', 'Dr. Avery Lin · Internal medicine', 'Dec 2']) {
        expect(there(said), isTrue, reason: said);
      }
      expect(find.text('2 outside range'), findsOneWidget);
      expect(find.textContaining('not shown in this version'), findsNothing);
      await openTimeline(tester, clinic());
      final later = find.textContaining('not shown in this version');
      await tester.scrollUntilVisible(later, 300, scrollable: find.byType(Scrollable).last);
      expect(later, findsOneWidget);
    });

    testWidgets('where readings are is said at the end of all of it, with the way there', (tester) async {
      const said = 'Any blood pressure, pulse or other readings are in Records, under Labs.';
      await openTimeline(tester, clinic());
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'Letters & docs'));
      expect(there(said), isFalse); // of one kind
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'All'));
      await tester.scrollUntilVisible(find.text('Open Labs'), 300, scrollable: find.byType(Scrollable).last);
      expect(there(said), isTrue);
      await tester.tapOn(find.text('Open Labs'));
      expect(find.text('Open Labs').hitTestable(), findsNothing);
    });

    testWidgets('a screen reader hears of a row its kind, title, line and day', (tester) async {
      final semantics = tester.ensureSemantics();
      await openTimeline(tester, bens());
      expect(
        find.semantics.byLabel('Visits\nOffice visit\nDr. Avery Lin · Internal medicine\nWednesday, December 9, 2026'),
        isSemantics(isButton: true, hasTapAction: true, hint: 'Opens its page'),
      );
      semantics.dispose();
    });

    testWidgets("the chips are All and the engine's kinds; one asks for its own", (tester) async {
      final records = clinic();
      await openTimeline(tester, records);
      final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).map((chip) => (chip.label as Text).data);
      final kinds = (answered('clinic.list')['counts'] as Map)['kinds'] as List;
      expect(chips, ['All', for (final kind in kinds) (kind as Map)['label']]);
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'Letters & docs'));
      expect([there('After-visit letter'), there('1 lab result')], [true, false]);
      expect(records.asked.last.$1, 'GET timeline?kind=letter');
      final row = find.ancestor(of: find.byType(ChoiceChip).first, matching: find.byType(Scrollable)).first;
      final moved = tester.state<ScrollableState>(row).position.pixels;
      expect(moved, greaterThan(0));
      await tester.goes('Today'); // and back, with the page still open in Records
      await tester.tap(foot('Records'));
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(row).position.pixels, moved);
      expect([there('After-visit letter'), there('1 lab result')], [true, false]);
      await tester.goes('Labs');
      await tester.goes('Timeline'); // by See all
      expect(tester.state<ScrollableState>(row).position.pixels, 0);
      expect(there('1 lab result'), isTrue);
    });

    testWidgets('the chosen chip is in sight with large letters: as it is chosen, and as the page opens', (
      tester,
    ) async {
      smallPhone(tester, text: 2);
      await openTimeline(tester, clinic(), names: ['Ben', 'Ada']);
      final chips = find.byType(ChoiceChip);
      ScrollPosition row() => tester
          .state<ScrollableState>(find.ancestor(of: chips.first, matching: find.byType(Scrollable)).first)
          .position;
      // From its start on, where it's wider than the phone: the tests' letters are twice as wide as a phone's
      void isInSight() {
        final its = tester.getRect(find.byWidgetPredicate((it) => it is ChoiceChip && it.selected));
        expect(its.left >= 0 && (its.right <= 360 || its.width > 360 && its.left < 1), isTrue, reason: '$its');
      }

      for (var n = chips.evaluate().length - 1; n >= 0; n--) {
        // Only its near edge is in sight before the tap
        row().jumpTo((row().pixels + tester.getRect(chips.at(n)).left - 330).clamp(0, row().maxScrollExtent));
        await tester.pump();
        await tester.tapAt(tester.getRect(chips.at(n)).centerLeft + const Offset(12, 0));
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chips.at(n)).selected, isTrue);
        isInSight();
      }

      // Nor do larger letters, set meanwhile, push it out
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      await tester.tapOn(chips.at(5));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      isInSight();

      // Scrolled by hand it stays where it is
      row().jumpTo(row().maxScrollExtent);
      await tester.pumpAndSettle();
      expect(row().pixels, row().maxScrollExtent);
      // Another one's begins with All
      await tester.choose('Ada');
      await tester.pumpAndSettle();
      isInSight();
    });

    testWidgets('what is outside its range is said with its sign, over the line under the title', (tester) async {
      const under = 'CBC w/o diff, Vitamin D, 25-hydroxy';
      final list = answered('clinic.list');
      recorded['flagged'] = {
        'status': 200,
        'answer': {
          ...list,
          'groups': [
            for (final group in (list['groups'] as List).cast<Map>())
              {
                ...group,
                'rows': [
                  for (final row in (group['rows'] as List).cast<Map>())
                    if (row['title'] == '4 lab results') row else {...row, 'flag': null, 'flag_said': null},
                ],
              },
          ],
        },
      };
      addTearDown(() => recorded.remove('flagged'));
      final semantics = tester.ensureSemantics();
      await openTimeline(tester, clinic()..shows['timeline'] = 'flagged');
      await tester.scrollUntilVisible(find.text('4 lab results'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.widget<FlagWord>(find.byType(FlagWord)).flag, Flag.flagged);
      expect(
        tester.getTopLeft(find.text('2 outside range or flagged')).dy,
        lessThan(tester.getTopLeft(find.text(under)).dy),
      );
      expect(find.bySemanticsLabel(RegExp('4 lab results\n2 outside range or flagged\n$under\n')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('nothing of a kind: said so, with a way back to everything', (tester) async {
      await openTimeline(tester, clinic()..shows['timeline?kind=letter'] = 'clinic.found.nothing');
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'Letters & docs'));
      expect([there('Nothing of this kind'), there('No records yet')], [true, false]);
      await tester.tapOn(find.text('Show all'));
      expect(there('1 lab result'), isTrue);
    });

    testWidgets('an answer for the kind chosen before comes too late', (tester) async {
      final records = clinic()..holds['timeline?kind=visit'] = Completer();
      await openTimeline(tester, records);
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'Visits'), settles: false);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Labs'));
      await tester.moves();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Labs'));
      await tester.pumpAndSettle();
      records.holds['timeline?kind=visit']!.complete();
      await tester.pumpAndSettle();
      expect([there('1 lab result'), there('Office visit')], [true, false]);
    });

    testWidgets('it fails: the words, and a way to try again', (tester) async {
      final records = FakeRecords({});
      await openTimeline(tester, records);
      expect([there(pageBrokeSaid), there('No records yet')], [true, false]);
      records.shows['timeline'] = 'ben.list';
      await tester.tapOn(find.text('Try again'));
      expect([there(pageBrokeSaid), there('Office visit')], [false, true]);
    });

    testWidgets("an answer the app doesn't know is a fault, not a guess", (tester) async {
      final group = {
        'month': '2026-12',
        'rows': [
          {'id': 1, 'kind': 'dream', 'title': 'Unknown', 'under': '', 'day': '2026-12-01', 'docs': <Object>[]},
        ],
      };
      for (final (name, change) in [
        (
          'kind',
          {
            'groups': [group],
          },
        ),
        ('groups', {'groups': 'none'}),
        (
          'month',
          {
            'groups': [
              {...group, 'month': 'soon'},
            ],
          },
        ),
      ]) {
        recorded['odd.$name'] = {
          'status': 200,
          'answer': {...answered('ben.list'), ...change},
        };
        await openTimeline(tester, FakeRecords({'timeline': 'odd.$name'}));
        expect([there(pageBrokeSaid), there('Unknown')], [true, false], reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('page by page', () {
    Finder list() => find.byType(Scrollable).last;

    testWidgets('more comes as one scrolls, and a month that goes on is one group', (tester) async {
      final records = many();
      await openTimeline(tester, records);
      expect(records.asked.where((ask) => ask.$1.startsWith('GET timeline')), hasLength(1));
      await tester.scrollUntilVisible(find.text('Visit 101'), 500, scrollable: list(), maxScrolls: 200);
      expect(records.asked.where((ask) => ask.$1.startsWith('GET timeline')), hasLength(2));
      expect(find.text('August 2025').evaluate().length, lessThan(2));
      // Its rows are in one card: no heading between the last of one page and the first of the next
      final last = tester.getRect(find.text('Visit 100')), first = tester.getRect(find.text('Visit 101'));
      expect(first.top - last.top, lessThan(90));
      await tester.scrollUntilVisible(find.text('Visit 240'), 500, scrollable: list(), maxScrolls: 300);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('one that is overtaken by the list read again comes all the same', (tester) async {
      final records = many(), after = Uri.decodeFull(recorded['many.list.2']!['asked'] as String).split('phone/').last;
      records.holds[after] = Completer();
      await openTimeline(tester, records);
      final at = tester.state<ScrollableState>(list()).position;
      for (var i = 0; i < 20; i++) {
        at.jumpTo(at.maxScrollExtent); // which is only known once it's near
        await tester.pump();
      }
      expect(records.times('GET $after'), 1);
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      final first = records.holds.remove(after)!;
      first.complete();
      await tester.pumpAndSettle(); // which a spinner that stays never does
      expect([find.byType(CircularProgressIndicator).evaluate(), records.times('GET $after')], [isEmpty, 2]);
    });

    testWidgets('one on its way as the app locks is asked for again once it is open, and nothing meanwhile', (
      tester,
    ) async {
      final records = many(), after = Uri.decodeFull(recorded['many.list.2']!['asked'] as String).split('phone/').last;
      records.holds[after] = Completer();
      await openTimeline(tester, records);
      final at = tester.state<ScrollableState>(list()).position;
      for (var i = 0; i < 20; i++) {
        at.jumpTo(at.maxScrollExtent);
        await tester.pump();
      }
      asker.up = Completer();
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      expect(lock.state, isNot(LockState.open));
      records.holds.remove(after)!.complete();
      await tester.pump(const Duration(milliseconds: 16));
      final asked = records.asked.length;
      for (var i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(records.asked.length - asked, 0); // over three seconds
      asker.up!.complete(Asked.yes);
      await tester.pumpAndSettle();
      expect(records.times('GET $after'), 2);
    });

    testWidgets('one that fails says so at the end, and is asked for again there', (tester) async {
      final records = many(), after = Uri.decodeFull(recorded['many.list.2']!['asked'] as String).split('phone/').last;
      records.shows[after] = FakeRecords.lost;
      await openTimeline(tester, records);
      await tester.scrollUntilVisible(find.text('Try again'), 500, scrollable: list(), maxScrolls: 200);
      records.shows[after] = 'many.list.2';
      await tester.tapOn(find.text('Try again'));
      await tester.scrollUntilVisible(find.text('Visit 101'), 300, scrollable: list());
    });

    testWidgets('read again, as after a while away, it stays as long and where it was', (tester) async {
      final records = many();
      await openTimeline(tester, records);
      await tester.scrollUntilVisible(find.text('Visit 120'), 500, scrollable: list(), maxScrolls: 200);
      await tester.pumpAndSettle();
      final at = tester.getTopLeft(find.text('Visit 120'));
      final asked = records.times('GET timeline');
      await tester.awayFor(const Duration(seconds: 5));
      expect(records.times('GET timeline'), asked + 1);
      expect(tester.getTopLeft(find.text('Visit 120')), at);
    });
  });

  group('the search', () {
    testWidgets('opens the Timeline with a field, asks after a pause and not at each letter', (tester) async {
      final records = clinic();
      await openTimeline(tester, records);
      await tester.go('Records');
      await tester.pumpAndSettle();
      await tester.tapOn(find.text('Search records'));
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
      expect(find.byType(ChoiceChip).hitTestable(), findsNothing); // it goes over every kind
      final before = records.asked.length;
      for (final words in ['i', 'ir', 'iro', 'iron']) {
        await tester.search(words, waits: false);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(records.asked, hasLength(before));
      await tester.pump(const Duration(milliseconds: 101));
      await tester.pumpAndSettle();
      expect(records.asked.skip(before).map((ask) => ask.$1), ['GET timeline?q=iron']);
      expect([there('Iron 65 mg'), there('1 lab result')], [true, false]);
    });

    testWidgets('it is headed Search while it searches, for a screen reader too, and Timeline otherwise', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      int? page(String name) => find.semantics
          .byPredicate((node) => node.label == name && node.flagsCollection.namesRoute)
          .evaluate()
          .singleOrNull
          ?.id;
      List<bool> headed() => [
        for (final name in ['Search', 'Timeline'])
          find.semantics
              .byPredicate((node) => node.label == name && node.flagsCollection.isHeader)
              .evaluate()
              .isNotEmpty,
      ];
      await openTimeline(tester, clinic());
      final list = page('Timeline');
      expect(
        [headed(), list, page('Search')],
        [
          [false, true],
          isNotNull,
          null,
        ],
      );
      for (final (opens, ends) in [(find.byTooltip('Search'), 'Timeline'), (find.text('Search records'), 'Records')]) {
        await tester.tapOn(opens);
        expect(
          [headed(), page('Timeline')],
          [
            [true, false],
            null,
          ],
        );
        expect(page('Search'), allOf(isNotNull, isNot(list))); // another part, or it wouldn't be said
        await tester.tapOn(find.byTooltip('Close search'));
        expect([page('Search'), page(ends)], [null, isNotNull]);
        await tester.goes('Records');
      }
      semantics.dispose();
    });

    testWidgets('the keyboard that was closed stays closed as a result was looked at, until the field is tapped', (
      tester,
    ) async {
      await openTimeline(tester, clinic());
      await tester.search('iron');
      final keys = tester.testTextInput..hide();
      await tester.open('Iron 65 mg');
      await tester.tapOn(find.byTooltip('Back'));
      expect([there('Iron 65 mg'), keys.isVisible], [true, false]);
      await tester.tapOn(find.byType(TextField));
      expect(keys.isVisible, isTrue);
    });

    testWidgets("an older search's answer that comes after a newer one is dropped", (tester) async {
      final records = clinic()
        ..shows['timeline?q=ir'] = 'clinic.list'
        ..holds['timeline?q=ir'] = Completer();
      await openTimeline(tester, records);
      await tester.search('ir', waits: false);
      await tester.pump(const Duration(milliseconds: 301));
      await tester.search('iron');
      records.holds['timeline?q=ir']!.complete();
      await tester.pumpAndSettle();
      expect([there('Iron 65 mg'), there('1 lab result')], [true, false]);
    });

    testWidgets("while other words are typed, what the old ones found isn't shown under them", (tester) async {
      await openTimeline(tester, clinic());
      await tester.search('iron');
      await tester.search('irons', waits: false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(there('Iron 65 mg'), isFalse);
      await tester.search('iron ', waits: false); // the same words
      await tester.pump(const Duration(milliseconds: 301));
      await tester.pumpAndSettle();
      expect(there('Iron 65 mg'), isTrue);
    });

    testWidgets('nothing found: said so, and Back or the button closes the search first', (tester) async {
      await openTimeline(tester, clinic());
      await tester.search('nothing has this');
      expect([there('Nothing found'), there('No records yet')], [true, false]);
      await tester.tapOn(find.text('Show all'));
      expect([there('1 lab result'), there('Nothing found'), there('Search')], [true, false, false]);
      await tester.search('iron');
      expect(there('nothing has this'), isFalse);
      await tester.back();
      expect([find.byType(TextField).evaluate(), there('1 lab result')], [isEmpty, true]);
      await tester.back();
      expect(tester.place.spot, FrameTab.records);
    });

    testWidgets('nothing found says where it looked, in the words of the engine; from an older one, nothing', (
      tester,
    ) async {
      final said = answered('found.nothing')['none']! as String;
      await openTimeline(tester, clinic()..shows['timeline?q=walrus'] = 'found.nothing');
      await tester.search('walrus');
      expect([there('Nothing found'), there(said)], [true, true]);
    });

    testWidgets("what's only among the allergies: it says where that is", (tester) async {
      await openTimeline(tester, clinic()..shows['timeline?q=penicillin'] = 'found.allergy');
      await tester.search('penicillin');
      const said = 'Penicillin G is among the allergies, under More, Also saved. No record or document has it.';
      expect(there(said), isTrue);
    });

    testWidgets('tests come first, and each opens its page; the records found are below', (tester) async {
      await openTimeline(tester, bens()..shows['timeline?q=sugar'] = 'found.sugar');
      world.labs = FakeLabs({1: 'ben'});
      await tester.search('sugar');
      expect(tester.getTopLeft(find.text('Tests')).dy, lessThan(tester.getTopLeft(row('Letter about your sugar')).dy));
      expect(there('104 mg/dL, Feb 12, 2026'), isTrue);
      await tester.tapOn(find.text('Glucose'));
      expect(find.byType(LabPage), findsOneWidget);
      await tester.back();
      expect(there('Tests'), isTrue);
    });

    testWidgets('only tests: no "Nothing found"', (tester) async {
      await openTimeline(tester, bens()..shows['timeline?q=glucose'] = 'found.glucose');
      await tester.search('glucose');
      expect([there('104 mg/dL, Feb 12, 2026'), there('Nothing found')], [true, false]);
    });

    testWidgets('what was searched for is gone once the search is closed, and is in no log', (tester) async {
      final said = <String>[], print = debugPrint;
      debugPrint = (text, {wrapWidth}) => said.add('$text');
      await openTimeline(tester, clinic());
      await tester.search('iron');
      await tester.open('Iron 65 mg');
      await tester.back();
      await tester.tapOn(find.byTooltip('Close search'));
      await tester.tapOn(find.byTooltip('Search'));
      debugPrint = print;
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      expect([field.enableSuggestions, field.autocorrect, field.enableIMEPersonalizedLearning], everyElement(isFalse));
      expect(said.where((line) => line.toLowerCase().contains('iron')), isEmpty);
    });
  });

  group("what's new", () {
    Future<void> opens(WidgetTester tester, [String answer = 'found.added']) async {
      await openTimeline(tester, clinic()..shows['timeline?added=4'] = answer);
      final around = tester.state<RecordsAroundState>(find.byType(RecordsAround));
      around.openAdded(around.context, import: 4);
      await tester.pumpAndSettle();
    }

    testWidgets("only that import's records, under what it's called, and each opens", (tester) async {
      await opens(tester);
      for (final it in ["What's new", 'Health records file', '2 records', 'Chest X-ray', 'Phone visit']) {
        expect(there(it), isTrue, reason: it);
      }
      await tester.tapOn(find.text('Phone visit'));
      expect(find.byType(OneRecordPage), findsOneWidget);
      await tester.back();
      await tester.back();
      expect([there("What's new"), there('May 2026')], [false, true]);
    });

    testWidgets("an engine that doesn't know of it never has the whole Timeline pass for new", (tester) async {
      await opens(tester, 'clinic.found.iron');
      expect([there(pageBrokeSaid), there('Try again')], [true, true]);
    });

    testWidgets('undone meanwhile: that is said, with nothing to try again', (tester) async {
      const gone = "What was added isn't here any more. It may have been undone.";
      await opens(tester, 'found.added.gone');
      expect([there(gone), there('Try again')], [true, false]);
    });

    testWidgets('an import with nothing on the Timeline says so', (tester) async {
      await opens(tester, 'found.added.none');
      expect([there('0 records'), there('Nothing of it is in the Timeline.')], [true, true]);
    });

    everyoneCanUse(
      "what's new",
      last: 'Riverbend 2026 with a very long name.zip',
      show: (tester) async {
        final its = answered('found.added');
        recorded['long.added'] = {
          'status': 200,
          'answer': {
            ...its,
            'added': {...its['added']! as Map, 'title': 'Riverbend 2026 with a very long name.zip'},
          },
        };
        await opens(tester, 'long.added');
      },
    );
  });

  group('whose it is', () {
    testWidgets("an answer on its way when the profile is switched never shows under another's name", (tester) async {
      final records = clinic()
        ..shows['1 timeline'] = 'clinic.list'
        ..shows['2 timeline'] = 'ada.list'
        ..holds['timeline?kind=letter'] = Completer();
      await openTimeline(tester, records, names: ['Ben', 'Ada']);
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'Letters & docs'), settles: false);
      await tester.choose('Ada');
      records.holds['timeline?kind=letter']!.complete();
      await tester.pumpAndSettle();
      expect([there("Ada's own visit"), there('After-visit letter')], [true, false]);
    });

    testWidgets('what was searched for goes with the lock; a short way away it stays', (tester) async {
      final records = clinic();
      await openTimeline(tester, records);
      await tester.search('iron');
      await tester.awayFor(const Duration(seconds: 5));
      expect([there('iron'), there('Iron 65 mg')], [true, true]);
      asker.answer = Asked.no;
      await tester.awayFor(const Duration(hours: 1));
      expect(lock.state, LockState.locked);
      expect(find.text('iron', skipOffstage: false), findsNothing);
      final before = records.asked.length;
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect([lock.state, find.byType(TextField).evaluate(), there('1 lab result')], [LockState.open, isEmpty, true]);
      expect(records.asked.skip(before).map((ask) => ask.$1), isNot(contains('GET timeline?q=iron')));
    });

    testWidgets('locked before the search was sent: it never is', (tester) async {
      final records = clinic();
      await openTimeline(tester, records);
      await tester.search('iron', waits: false);
      asker.answer = Asked.no;
      await tester.awayFor(const Duration(hours: 1));
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(records.times('GET timeline?q=iron'), 0);
    });

    testWidgets('a search ends with a switch', (tester) async {
      final records = clinic()..shows['2 timeline'] = 'ada.list';
      await openTimeline(tester, records, names: ['Ben', 'Ada']);
      await tester.search('iron');
      await tester.choose('Ada');
      expect([find.byType(TextField).evaluate(), there('Iron 65 mg')], [isEmpty, false]);
      expect(there("Ada's own visit"), isTrue);
    });

    testWidgets("an answer that comes while it's locked is dropped, and asked for again once it's open", (
      tester,
    ) async {
      final records = clinic();
      await openTimeline(tester, records);
      records.holds['timeline'] = Completer();
      asker.up = Completer();
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(lock.state, isNot(LockState.open));
      final late = records.holds.remove('timeline')!;
      records.shows['timeline'] = 'clinic.list.moved';
      late.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('May 2026'), findsNothing);
      final asked = records.times('GET timeline');
      asker.up!.complete(Asked.yes);
      await tester.pumpAndSettle();
      expect([lock.state, records.times('GET timeline')], [LockState.open, asked + 1]);
      expect(there('June 2026'), isTrue);
    });

    testWidgets('another time zone: asked again', (tester) async {
      final records = clinic();
      await openTimeline(tester, records);
      final asked = records.times('GET timeline');
      world.zone = 'Asia/Tokyo';
      await tester.awayFor(const Duration(seconds: 5));
      expect(records.times('GET timeline'), greaterThan(asked + 1)); // the return, and the zone
    });

    testWidgets('a new day: asked again', (tester) async {
      final records = clinic();
      await openTimeline(tester, records);
      final asked = records.times('GET timeline');
      await tester.pump(const Duration(hours: 24, seconds: 2));
      await tester.pumpAndSettle();
      expect(records.times('GET timeline'), greaterThan(asked));
    });
  });

  group('everyone can use', () {
    for (final (name, records, last) in [
      ('the list', bens, 'Phone visit'),
      ('no records', () => FakeRecords({'timeline': 'none.list'}), 'No records yet'),
      (
        'only what this version has no screen for',
        () => FakeRecords({'timeline': 'later.list'}),
        'Nothing to show here yet',
      ),
      ('a fault', () => FakeRecords({}), 'Try again'),
    ]) {
      everyoneCanUse(
        name,
        last: last,
        show: (tester) async {
          await openTimeline(tester, records());
          await tester.scrollUntilVisible(find.text(last), 100, scrollable: find.byType(Scrollable).last);
        },
      );
    }
    everyoneCanUse(
      'very long names',
      last: 'A very long letter',
      show: (tester) async {
        await openTimeline(tester, longs());
        await tester.scrollUntilVisible(find.text('A very long letter'), 300, scrollable: find.byType(Scrollable).last);
      },
    );
    everyoneCanUse(
      'the search',
      last: 'Phone visit',
      show: (tester) async {
        await openTimeline(tester, bens());
        await tester.search('avery');
        await tester.scrollUntilVisible(find.text('Phone visit'), 100, scrollable: find.byType(Scrollable).last);
      },
    );
    everyoneCanUse(
      'tests that were found',
      last: 'Letter about your sugar',
      show: (tester) async {
        await openTimeline(tester, bens()..shows['timeline?q=sugar'] = 'found.sugar');
        await tester.search('sugar');
      },
    );
    everyoneCanUse(
      'nothing found',
      last: 'Show all',
      show: (tester) async {
        await openTimeline(tester, clinic());
        await tester.search('nothing has this');
      },
    );
  });
}
