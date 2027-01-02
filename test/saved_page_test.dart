import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/adding/review.dart';
import 'package:sanguity_app/screens/question.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'small_phone.dart';
import 'ways.dart';

/// The page once a file was added: what came, and the rest a tap away.
void main() {
  setUpAll(realLetters);

  /// The file as [review] was added, after its check where it has one.
  Future<void> adds(WidgetTester tester, Object review, {Object saved = 'one.review.saved'}) async {
    await openAdding(tester, says: FakeAdding({'POST jobs/1/add': saved}));
    await tester.pickFile();
    adding.says['GET jobs/1/review'] = review;
    await tester.nextLook();
    await tester.later();
    final button = find.textContaining(RegExp(r'^Add \d'));
    if (button.evaluate().isNotEmpty) {
      await tester.tap(button);
      await tester.moves();
      await tester.later();
      if (find.byType(Question).evaluate().isNotEmpty) await tester.saysTheyreBens();
    }
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, Finder it) => tester.getTopLeft(it.first).dy;

  testWidgets('it says how many of each kind came, and the records themselves are a tap away', (tester) async {
    await adds(tester, 'long.review', saved: but('one.review.saved', {'headline': '5 records added'}));
    final [group] = answered('long.review')['groups']! as List;
    final first = (((group as Map)['rows'] as List).first as Map)['what'] as String;
    expect(find.text('5 records added'), findsOneWidget);
    expect(find.textContaining("In Ben's records now."), findsOneWidget);
    final line = find.ancestor(of: find.text('Lab results'), matching: find.byType(Row)).first;
    expect(find.descendant(of: line, matching: find.text('5')), findsOneWidget);
    expect(find.text(first), findsNothing);
    await tester.unfold('Details');
    expect(find.text(first), findsWidgets);
    expect(find.text('and 2 more'), findsOneWidget);
    expect(find.textContaining('Lab results spreadsheet'), findsOneWidget); // what it was, and from when
  });

  testWidgets('every kind has its line, in the order of the engine', (tester) async {
    await adds(tester, 'mychart.review', saved: 'mychart.review.saved');
    final names = [for (final it in answered('mychart.review')['groups']! as List) (it as Map)['name'] as String];
    final tops = [for (final name in names) top(tester, find.text(name))];
    expect(tops, [...tops]..sort());
  });

  testWidgets('what has to be looked at is in sight, and never in what is folded', (tester) async {
    await adds(tester, 'mychart.review', saved: 'mychart.review.saved');
    for (final said in [...notesOf('mychart.review.saved'), answered('mychart.review.saved')['later']! as String]) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
    await tester.unfold('Details');
    for (final said in notesOf('mychart.review.saved')) {
      expect(find.text(said), findsOneWidget, reason: said); // not said twice either
    }
  });

  group('what was left out, or is to be looked at,', () {
    List<Map<String, Object?>> notes(int n) => [
      for (var i = 1; i <= n; i++) {'open': true, 'read': true, 'said': 'Medicine $i has no start date.'},
    ];
    Future<void> with_(WidgetTester tester, int n, {String? left}) => adds(
      tester,
      but('one.review', {'notes': notes(n), 'left': left}),
      saved: but('one.review.saved', {'notes': notes(n)}),
    );

    testWidgets('is over the kinds, under its heading', (tester) async {
      await with_(tester, 1, left: "1 thing can't be added. See below.");
      final tops = [
        for (final said in [
          '1 record added',
          leftHeadingSaid,
          "1 thing can't be added. See below.",
          'Medicine 1 has no start date.',
          'Lab results',
        ])
          top(tester, find.text(said)),
      ];
      expect(tops, [...tops]..sort());
    });

    testWidgets('has the first three, and the others a tap away', (tester) async {
      await with_(tester, 3);
      expect(
        [find.textContaining('has no start date'), find.textContaining('Show all')].map((it) => it.evaluate().length),
        [3, 0],
      );
      await with_(tester, 5);
      expect(find.textContaining('has no start date'), findsNWidgets(3));
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      await tester.pushes('Show all 5');
      await tester.pumpAndSettle();
      expect(find.textContaining('has no start date'), findsNWidgets(5));
      expect(find.text('Undo').hitTestable(), findsOneWidget);
    });

    testWidgets("isn't there where there's nothing of it", (tester) async {
      await with_(tester, 0);
      expect(find.text(leftHeadingSaid), findsNothing);
      expect(find.text(noticedSaid), findsNothing);
    });

    testWidgets('is said where only the page of what was saved knows of it, as after a restart', (tester) async {
      await adds(tester, 'one.review', saved: but('one.review.saved', {'notes': notes(2)}));
      expect(find.textContaining('has no start date'), findsNWidgets(2));
    });
  });

  testWidgets("that a file wasn't read comes before all else", (tester) async {
    await adds(tester, 'mixed.review', saved: 'mixed.review.saved');
    final unread = find.textContaining('Not read in this import');
    expect(unread, findsWidgets);
    expect(top(tester, unread), lessThan(top(tester, find.textContaining("In Ben's records now."))));
  });

  Map<String, Object?> note(String said, {bool open = false, bool read = false}) => {
    'open': open,
    'read': read,
    'said': said,
  };
  const plain = 'A closed note of the reader.';

  testWidgets("a reader's note that needs no look is in the details, once", (tester) async {
    final notes = {
      'notes': [note(plain, read: true)],
    };
    await adds(tester, but('one.review', notes), saved: but('one.review.saved', notes));
    expect(find.text(plain), findsNothing);
    await tester.unfold('Details');
    expect(find.text(plain), findsOneWidget);
  });

  // It can be another person of that first name: this alone tells
  const whose = 'These files say their records are of “Ben Lovett”, born Jan 2, 1950.';
  final otherBen = but('one.review', {
    'notes': [note('Medicine 1 has no start date.', open: true, read: true), note(whose), note(plain, read: true)],
  });

  testWidgets("the app's own note of whose they are stays in sight, right by whose records they're in now", (
    tester,
  ) async {
    // As an export it goes in by itself
    await adds(tester, but('mychart.review', {'notes': (otherBen.$2! as Map)['notes'], 'left': null}));
    expect(find.text('1 record added'), findsOneWidget);
    final tops = [
      for (final said in ["In Ben's records now.", whose, leftHeadingSaid, 'Details']) top(tester, find.text(said)),
    ];
    expect(tops, [...tops]..sort());
    await tester.unfold('Details');
    expect(find.text(whose), findsOneWidget);
    expect(find.text(plain), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('whose they are is read on a small phone with large letters, with Undo in sight, ${brightness.name}', (
      tester,
    ) async {
      smallPhone(tester, brightness: brightness, text: 2);
      await adds(tester, otherBen);
      // At most a little further: a third of the page
      final page = find.ancestor(of: find.text(whose), matching: find.byType(Scrollable)).first;
      final low = tester.getBottomLeft(find.text(whose)).dy - tester.getBottomLeft(page).dy;
      expect(low, lessThan(tester.getSize(page).height / 3));
      if (low > 0) await tester.drag(page, Offset(0, -low - 24));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text(whose)).dy, lessThanOrEqualTo(tester.getBottomLeft(page).dy));
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('where allergies are is in sight wherever some came', (tester) async {
    for (final (review, saved) in [
      ('export.review', 'export.review.saved'),
      (
        but('one.review', {
          'groups': [
            {
              'name': 'Allergies',
              'n': 1,
              'rows': [
                {'what': 'Penicillin', 'value': null, 'day': null, 'ahead': false},
              ],
              'more': 0,
            },
          ],
        }),
        'one.review.saved',
      ),
    ]) {
      await adds(tester, review, saved: saved);
      expect(find.text(whereAllergiesAreNow), findsOneWidget);
      expect(find.text(whereAllergiesAre), findsNothing);
    }
  });

  testWidgets("a second tap on Add doesn't close the page that came of the first", (tester) async {
    await openAdding(tester, says: FakeAdding({'POST jobs/1/add': 'mychart.review.saved'}));
    await tester.toReview();
    await tester.pushes('Add 18 records');
    for (final said in ["See what's new", 'Done']) {
      await tester.tap(find.text(said), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('18 records added'), findsOneWidget);
    await tester.later();
    await tester.pushes('Done');
    await tester.pumpAndSettle();
    expect(find.text('18 records added'), findsNothing);
  });

  testWidgets('a screen reader hears each kind with its number, once and in order', (tester) async {
    final semantics = tester.ensureSemantics();
    await adds(tester, 'long.review', saved: but('one.review.saved', {'headline': '5 records added'}));
    expect(tester.getSemantics(find.text('Lab results')).label, 'Lab results\n5');
    semantics.dispose();
  });

  final many = {
    'left': "9 things can't be added. See below.",
    'notes': [
      for (var i = 0; i < 9; i++)
        {
          'open': true,
          'read': true,
          'said':
              'summary $i.xml: left out Acetaminophen 500 MG Oral Tablet: it has no start date. Add it under Medications.',
        },
    ],
  };
  for (final (name, review, saved) in <(String, Object, Object)>[
    ('an export', 'export.review', 'export.review.saved'),
    ('one with much left out', but('mychart.review', many), but('mychart.review.saved', {'notes': many['notes']})),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('$name fits a small phone with large letters, all open, ${brightness.name}', (tester) async {
        smallPhone(tester, brightness: brightness, text: 2);
        await adds(tester, review, saved: saved);
        expect(find.text('Undo').hitTestable(), findsOneWidget);
        if (review != 'export.review') await tester.pushes('Show all 9');
        expect(find.byType(OutlinedButton).hitTestable(), findsWidgets);
        await tester.unfold('Details');
        expect(tester.takeException(), isNull);
        final semantics = tester.ensureSemantics();
        expect(await tooSmall(tester), isEmpty);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      });
    }
  }
}
