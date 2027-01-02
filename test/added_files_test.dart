import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;

import 'adding_app.dart';
import 'fake_adding.dart';
import 'small_phone.dart';
import 'ways.dart';

void main() {
  FakeAdding has(String list, {String review = 'mychart.review.saved'}) =>
      FakeAdding({'GET imports': list, recorded[review]!['asked'] as String: review});

  /// More, "What you added", and the one with this name.
  Future<void> openList(WidgetTester tester, [String? then]) async {
    await tester.go('Ways');
    await tester.pumpAndSettle();
    await tester.pushes('What you added');
    await tester.pumpAndSettle();
    if (then == null) return;
    await tester.pushes(then);
    await tester.pumpAndSettle();
  }

  Future<void> undo(WidgetTester tester) async {
    await tester.pushes('Undo');
    expect(find.text('Undo this?'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // until then a tap could be the one that asked, once more
    await tester.pushes('Undo');
  }

  const chart = 'MyChart.zip', chartKind = 'MyChart export', export = 'Sanguity-export.zip';
  final undoChart = recorded['mychart.undo']!['asked'] as String,
      undoExport = recorded['stays.undo']!['asked'] as String;

  testWidgets('none yet', (tester) async {
    await openAdding(tester);
    await openList(tester);
    expect(find.text('Nothing added yet.'), findsOneWidget);
    await tester.pushes('Add records');
    await tester.pumpAndSettle();
    expect(find.text("Add to Ben's records"), findsOneWidget);
  });

  testWidgets('one, whose page says what it brought; undone, it says so and every tab asks again', (tester) async {
    await openAdding(tester, says: has('mychart.imports'));
    await openList(tester, chart);
    expect(find.text('18 records added'), findsOneWidget);
    expect(find.text('Any blood pressure, pulse or other readings are in Records, under Labs.'), findsOneWidget);
    await tester.pushes('Undo');
    expect(adding.all(undoChart), isEmpty);
    await tester.pushes('Cancel');
    adding.says[undoChart] = () {
      adding.says['GET imports'] = 'mychart.imports.undone';
      return 'mychart.undo';
    };
    final asked = adding.all('GET imports').length, reminded = world.remindersAsked;
    await undo(tester);
    await tester.pumpAndSettle();
    expect(world.remindersAsked, reminded + 1); // a medication may have gone with it
    expect(adding.all(undoChart), hasLength(1));
    expect(find.text('Undone. What it brought is gone.'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(adding.all('GET imports').length, greaterThan(asked + 1)); // this page and the list behind it
    await tester.back();
    expect(find.textContaining('Undone '), findsOneWidget);
  });

  testWidgets('a file is known by its own name, with its kind below; one that was undone says so first', (
    tester,
  ) async {
    Map<String, Object?> one(String list) => ((answered(list)['imports'] as List).first as Map).cast<String, Object?>();
    final says = has('mychart.imports')
      ..says['GET imports'] = (
        200,
        {
          ...answered('mychart.imports'),
          'imports': [
            {...one('mychart.imports'), 'file': 'Riverbend 2026.zip'},
            {...one('mychart.imports.undone'), 'id': 99, 'file': 'Quest.pdf'},
          ],
        },
      );
    await openAdding(tester, says: says);
    await openList(tester);
    expect([find.text('Undone: Quest.pdf').evaluate().length, find.text(chartKind).evaluate()], [1, isEmpty]);
    expect(find.textContaining('$chartKind\nAdded '), findsNWidgets(2));
    await tester.pushes('Riverbend 2026.zip');
    await tester.pumpAndSettle();
    expect([find.text('Riverbend 2026.zip').evaluate(), find.text(chartKind).evaluate()], [isNotEmpty, isNotEmpty]);
  });

  testWidgets('a file whose name is empty is known by its kind', (tester) async {
    final says = has('mychart.imports'), all = answered('mychart.imports');
    says.says['GET imports'] = (
      200,
      {
        ...all,
        'imports': [
          for (final one in all['imports'] as List) {...one as Map, 'file': ' '},
        ],
      },
    );
    await openAdding(tester, says: says);
    await openList(tester);
    expect(find.text(chartKind), findsOneWidget);
    expect(find.text(' '), findsNothing);
  });

  for (final (what, title, kind, said) in [
    (
      'a scan',
      'Referral, as scanned',
      'Scanned page',
      "“Referral, as scanned” goes from Ben's records for good. Sanguity has the only copy.",
    ),
    (
      'a scan that is hidden',
      'Scanned page',
      null,
      "What this brought goes from Ben's records for good. Sanguity has the only copy.",
    ),
    (
      'a document kept from a file',
      'Cardiology letter',
      'Kept from a file',
      "“Cardiology letter” goes from Ben's records. Sanguity's copy goes. You can add the file again if you still have it.",
    ),
    (
      'one of those that is hidden',
      'hidden.jpg',
      'Kept from a file',
      "“hidden.jpg” goes from Ben's records. Sanguity's copy goes. You can add the file again if you still have it.",
    ),
    ('typed in', 'Typed in', null, "What this brought goes from Ben's records. You can type it in again."),
    (
      'a file',
      'labs.csv',
      'Lab results spreadsheet',
      "What this brought goes from Ben's records. You can add the file again.",
    ),
  ]) {
    testWidgets('$what: the question says what goes, and what other copy there is', (tester) async {
      final all = answered('keeps.imports')['imports'] as List;
      await openAdding(tester, says: has('keeps.imports', review: 'one.review.saved'));
      for (final one in all.cast<Map<dynamic, dynamic>>()) {
        adding.says['GET jobs/${one['job']}/review'] = 'one.review.saved';
      }
      await openList(tester);
      final row = find.widgetWithText(ListTile, title);
      final under = kind == null ? 'Added ' : '$kind\nAdded ';
      expect(find.descendant(of: row, matching: find.textContaining(RegExp('^$under'))), findsOneWidget);
      await tester.pushes(title);
      await tester.pumpAndSettle();
      await tester.pushes('Undo');
      expect(find.text(said), findsOneWidget);
    });
  }

  testWidgets('something this version has no name for: the question promises nothing', (tester) async {
    final all = answered('mychart.imports');
    final says = has('mychart.imports')
      ..says['GET imports'] = (
        200,
        {
          ...all,
          'imports': [
            for (final one in all['imports'] as List) {...one as Map, 'origin': 'sync', 'file': null, 'job': null},
          ],
        },
      );
    await openAdding(tester, says: says);
    await openList(tester, chartKind);
    await tester.pushes('Undo');
    expect(find.text("What this brought goes from Ben's records."), findsOneWidget);
  });

  testWidgets("what stays is said before it's undone, and after", (tester) async {
    await openAdding(tester, says: has('stays.imports', review: 'stays.review'));
    await openList(tester, export);
    await tester.pushes('Undo');
    expect(
      find.text('“Fictipril 5 mg” goes too. The schedule you made for it stays, but its reminders stop.'),
      findsOneWidget,
    );
    await tester.pushes('Cancel');
    adding.says[undoExport] = () {
      adding.says['GET imports'] = (
        200,
        {
          'can_undo': true,
          'imports': [answered('stays.undo')],
        },
      );
      return 'stays.undo';
    };
    await undo(tester);
    expect(
      find.textContaining(
        "isn't among your medications any more. The schedule you made for it stays, but its reminders have stopped.",
      ),
      findsOneWidget,
    );
  });

  /// The list with one more of what the undo of its import says.
  FakeAdding saying(List<String> notes) {
    final all = answered('stays.imports');
    return has('stays.imports', review: 'stays.review')
      ..says['GET imports'] = (
        200,
        {
          ...all,
          'imports': [
            for (final one in all['imports'] as List)
              {
                ...one as Map,
                'note': notes.join(' '),
                'notes': [
                  for (final said in notes) {'open': true, 'said': said, 'read': false},
                ],
              },
          ],
        },
      );
  }

  testWidgets('more than one sentence of what its undo does: each on its own', (tester) async {
    const paused = 'The schedule of “Fictinol 5 mg” will stay paused: 1 tablet at 8:00 AM every day.';
    const stays = '“Fictipril 5 mg” goes too. Its schedule stays.';
    await openAdding(tester, says: saying([paused, stays]));
    await openList(tester, export);
    await tester.pushes('Undo');
    expect([find.text(paused).evaluate().length, find.text(stays).evaluate().length], [1, 1]);
  });

  testWidgets("one that can't be undone says why, and has no Undo", (tester) async {
    final last = (answered('unread.imports')['imports'] as List).first as Map, said = last['note'] as String;
    await openAdding(
      tester,
      says: has('unread.imports', review: 'unread.review')
        ..says['GET imports'] = (
          200,
          {
            'can_undo': true,
            'imports': [last],
          },
        ),
    );
    await openList(tester, export);
    expect([find.text(said).evaluate().length, find.text('Undo').evaluate()], [1, isEmpty]);
  });

  testWidgets("one that isn't undone: the engine's sentence, and it can be asked again", (tester) async {
    await openAdding(tester, says: has('mychart.imports'));
    await openList(tester, chart);
    const said = 'Another file is being saved. Wait until it is done.';
    adding.says[undoChart] = (409, {'detail': said});
    await undo(tester);
    await tester.pumpAndSettle();
    expect([find.text(said).evaluate().length, find.text('Undo').evaluate().length], [1, 1]);
  });

  testWidgets('an answer that got lost: how it is now is asked, and shown', (tester) async {
    await openAdding(tester, says: has('mychart.imports'));
    await openList(tester, chart);
    adding.says[undoChart] = () {
      adding.says['GET imports'] = 'mychart.imports.undone';
      return FakeAdding.lost;
    };
    await undo(tester);
    await tester.pumpAndSettle();
    expect(find.text('Undone. What it brought is gone.'), findsOneWidget);
  });

  testWidgets("left while it's undone, the tabs say that it wasn't", (tester) async {
    await openAdding(tester, says: has('mychart.imports'));
    await openList(tester, chart);
    const said = 'Another file is being saved. Wait until it is done.';
    final late = adding.holds[undoChart] = Completer();
    adding.says[undoChart] = (409, {'detail': said});
    await undo(tester);
    await tester.back();
    late.complete();
    await tester.pumpAndSettle();
    expect(find.text(said), findsOneWidget);
    await tester.pushes('OK');
    expect(find.text(said), findsNothing);
  });

  testWidgets("left while it's undone, the tabs say what that did to a schedule", (tester) async {
    await openAdding(tester, says: has('stays.imports', review: 'stays.review'));
    await openList(tester, export);
    final late = adding.holds[undoExport] = Completer();
    adding.says[undoExport] = 'stays.undo';
    await undo(tester);
    await tester.back();
    late.complete();
    await tester.pumpAndSettle();
    expect(
      find.text('${answered('stays.undo')['note']}\nUndone: $export'),
      findsOneWidget,
    ); // there may be room for little
  });

  testWidgets('the list is of the person whose name is over it', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada'], says: has('mychart.imports'));
    await openList(tester);
    expect(
      [
        find.text('Ben').evaluate().length,
        {for (final ask in adding.all('GET imports')) ask.profile},
      ],
      [
        1,
        {'1'},
      ],
    );
  });

  testWidgets("records that can't be put together any more: what the engine says, and the two ways on", (tester) async {
    const said = "Ben's records are damaged and can't be shown.";
    final damaged = (409, {'detail': said, 'damaged': true});
    await openAdding(tester, says: FakeAdding({'GET imports': damaged}));
    await openList(tester);
    expect([find.text(said).evaluate().length, find.text('Try again').evaluate()], [1, isEmpty]);
    expect(find.text('Save what can be read'), findsOneWidget);
    await tester.pushes('Bring back a backup');
    expect(find.textContaining('Everything in Sanguity on this phone is replaced'), findsOneWidget);
  });

  everyoneCanUse(
    'the list',
    last: 'Undone: $chart',
    show: (tester) async {
      await openAdding(tester, says: has('mychart.imports.undone'));
      await openList(tester);
    },
  );
  everyoneCanUse(
    'one of them',
    last: 'Undo',
    show: (tester) async {
      await openAdding(tester, says: has('mychart.imports'));
      await openList(tester, chart);
    },
  );
  everyoneCanUse(
    'the question before an undo',
    last: 'Cancel',
    show: (tester) async {
      await openAdding(tester, says: has('stays.imports', review: 'stays.review'));
      await openList(tester, export);
      await tester.pushes('Undo');
    },
  );
  everyoneCanUse(
    'damaged records',
    last: 'Bring back a backup',
    show: (tester) async {
      await openAdding(
        tester,
        says: FakeAdding({
          'GET imports': (409, {'detail': "These records are damaged and can't be shown.", 'damaged': true}),
        }),
      );
      await openList(tester);
    },
  );
}
