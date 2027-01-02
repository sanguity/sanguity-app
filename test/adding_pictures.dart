import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/records_around.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_records.dart' as timeline;
import 'more_app.dart' show MoreTaps, openMore;
import 'timeline_app.dart' show openTimeline;
import 'ways.dart';

/// Files that can be kept as documents, by the name of their recorded review; [answer]: what comes of Save.
Future<void> _keeps(WidgetTester tester, String as, {Object? answer}) async {
  await openAdding(tester);
  adding.says['GET jobs/1/review'] = 'keeps.$as';
  await tester.pickFile([...((recorded['keeps.$as.sent']!['body'] as Map)['names'] as List).cast<String>()]);
  await tester.later();
  if (answer == null) return;
  adding.says['POST jobs/1/keep'] = answer;
  await tester.pushes('Save');
  await tester.undated();
}

/// The review of a lot of files of which one was read.
Future<void> _mixed(WidgetTester tester) async {
  await openAdding(tester);
  adding.says['GET jobs/1/review'] = 'mixed.review';
  await tester.pickFile(['My labs.csv', 'A summary.xml', 'notes.txt', 'letter.jpg']);
  await tester.later();
}

/// The page of what's to be undone, with the question.
Future<void> _undo(WidgetTester tester, String title) async {
  await openAdding(
    tester,
    says: FakeAdding({
      'GET imports': 'keeps.imports',
      for (final one in answered('keeps.imports')['imports']! as List)
        'GET jobs/${(one as Map)['job']}/review': 'one.review.saved',
    }),
  );
  await tester.go('Ways');
  await tester.pumpAndSettle();
  await tester.pushes('What you added');
  await tester.pumpAndSettle();
  await tester.pushes(title);
  await tester.pumpAndSettle();
  await tester.pushes('Undo');
  await tester.pumpAndSettle();
}

/// A chart whose files name somebody else.
final _others = but('mychart.review', {
  'notes': [
    {'open': true, 'read': false, 'said': otherName},
  ],
});

/// A file that's being read, as far as [review].
Future<void> _reads(
  WidgetTester tester, [
  Object? review,
  String said = '1 record added',
  String file = 'Lab results.csv',
]) async {
  await openAdding(
    tester,
    says: FakeAdding({
      'POST jobs/1/add': but('one.review.saved', {'import': 1, 'headline': said}),
      'GET imports': 'mychart.imports',
      'POST imports/1/undo?at=1798307049': 'mychart.undo',
    }),
  );
  await tester.pickFile([file]);
  if (review == null) return;
  adding.says['GET jobs/1/review'] = review;
  await tester.nextLook();
  await tester.later();
}

/// An export of lab results alone, that goes in by itself.
Future<void> _labs(WidgetTester tester) =>
    _reads(tester, but('long.review', {'title': 'MyChart export'}), '5 records added', 'MyChart labs.zip');

/// A hospital's export that goes in by itself, of which things were left out.
Future<void> _chart(WidgetTester tester, [Map<String, Object?> also = const {}]) async {
  await openAdding(
    tester,
    says: FakeAdding({
      'POST jobs/1/add': but('mychart.review.saved', {'notes': ?also['notes']}),
    }),
  );
  await tester.pickFile();
  adding.says['GET jobs/1/review'] = but('mychart.review', also);
  await tester.nextLook();
  await tester.later();
  await tester.pumpAndSettle();
}

final _many = {
  'left': "8 things can't be added. See below.",
  'notes': [
    for (final what in ['Acetaminophen 500 MG', 'Cetirizine 10 MG', 'Ibuprofen 200 MG', 'Vitamin D3 1,000 IU'])
      for (final where in ['summary.xml', 'visit.xml'])
        {
          'open': true,
          'read': true,
          'said':
              '$where: left out $what Oral Tablet: it has no start date. Add it under Medications, with the date it was '
              'started, to keep it.',
        },
  ],
};

/// An export with allergies, once it was added. Its undo says something of a schedule.
Future<void> _export(WidgetTester tester) async {
  await openAdding(tester);
  adding.says
    ..['GET jobs/1/review'] = 'export.review'
    ..['POST jobs/1/add'] = but('export.review.saved', {'import': 1})
    ..['GET imports'] = 'mychart.imports'
    ..['POST imports/1/undo?at=1798307049'] = but('mychart.undo', {'notes': answered('stays.undo')['notes']});
  await tester.pickFile(['Sanguity-export.zip']);
  await tester.later();
  await tester.pushes('Add 14 records');
  await tester.later();
  await tester.pumpAndSettle();
}

/// The next opening after the app ended while it added a file.
Future<void> _ended(WidgetTester tester) async {
  await openAdding(tester);
  await tester.pickFile();
  adding.says
    ..['GET jobs/1'] = (200, {...answered('failed.interrupted.job'), 'id': 1, 'state': 'done', 'title': 'MyChart.zip'})
    ..['GET jobs/1/review'] = 'mychart.review.saved';
  await openAgain(tester);
  await tester.pumpAndSettle();
}

final addingPictures = <String, Future<void> Function(WidgetTester)>{
  'straight-reading': _reads,
  'straight-question': (tester) => _reads(tester, 'unit.review'),
  'straight-whose': (tester) => _reads(tester, _others),
  'straight-whose-asked': (tester) async {
    await _reads(tester, _others);
    await tester.pushes('Add 18 records');
    await tester.pump(const Duration(seconds: 1));
  },
  'straight-left-out': (tester) => _chart(tester),
  'straight-left-out-lower': (tester) async {
    await _chart(tester);
    await tester.ensureVisible(find.text('Details'));
    await tester.pumpAndSettle();
  },
  'straight-left-out-many': (tester) => _chart(tester, _many),
  'straight-left-out-button': (tester) async {
    await _chart(tester, _many);
    await tester.ensureVisible(find.text('Show all 8'));
    await tester.pumpAndSettle();
  },
  'straight-left-out-all': (tester) async {
    await _chart(tester, _many);
    await tester.pushes('Show all 8');
    await tester.pumpAndSettle();
  },
  'straight-ended': _ended,
  'straight-ended-page': (tester) async {
    await _ended(tester);
    adding.says['GET imports'] = 'mychart.imports';
    await tester.pushes('See it');
    await tester.pumpAndSettle();
  },
  'straight-two-people': (tester) => _reads(
    tester,
    but('one.review', {
      'left': "Some things can't be added. See below.",
      'notes': [
        {
          'open': true,
          'read': true,
          'said':
              'labs.csv: the column “Patient” (column 1) wasn\'t read. It has more than one value, so check that all of these '
              "results are one person's.",
        },
      ],
    }),
  ),
  'straight-first-name': (tester) => _chart(tester, {
    'left': null,
    'notes': [
      {'open': false, 'read': false, 'said': 'These files say their records are of “Ben Lovett”, born Jan 2, 1950.'},
    ],
  }),
  'straight-ahead': (tester) => _reads(
    tester,
    but('one.review', {
      'groups': [
        {
          'name': 'Vaccines',
          'n': 1,
          'rows': [
            {'what': 'Flu vaccine', 'value': null, 'day': '2028-01-01', 'ahead': true},
          ],
          'more': 0,
        },
      ],
    }),
  ),
  'straight-plain': (tester) => _reads(tester, 'one.review'),
  'straight-saved': _labs,
  'straight-details': (tester) async {
    await _labs(tester);
    await tester.unfold('Details');
    await tester.ensureVisible(find.text('Details'));
    await tester.pumpAndSettle();
  },
  'straight-undone': (tester) async {
    await _labs(tester);
    await tester.pushes('Undo');
    await tester.pumpAndSettle();
  },
  'straight-export-saved': _export,
  'straight-export-kinds': (tester) async {
    await _export(tester);
    await tester.ensureVisible(find.text('Details'));
    await tester.pumpAndSettle();
  },
  'straight-export-undone': (tester) async {
    await _export(tester);
    await tester.pushes('Undo');
    await tester.pumpAndSettle();
  },
  'straight-not-undone': (tester) async {
    await _export(tester);
    adding.says['POST imports/1/undo?at=1798307049'] = 'unread.undo';
    await tester.pushes('Undo');
    await tester.pumpAndSettle();
  },
  'people-keep': (tester) => _keeps(tester, 'letter'),
  'people-keep-pages': (tester) => _keeps(tester, 'pages'),
  'people-keep-locked': (tester) => _keeps(tester, 'locked'),
  'people-keep-refused': (tester) => _keeps(tester, 'letter', answer: 'keeps.letter.here'),
  'people-keep-cut': (tester) async {
    await openAdding(tester);
    adding.says['GET jobs/1/review'] = 'keeps.cut.beside';
    await tester.pickFile(['IMG_4026.jpg', 'IMG_4025.jpg']);
    await tester.later();
  },
  'people-report-photo': (tester) async {
    await openAdding(tester);
    adding.says['GET jobs/1/review'] = 'report.review';
    await tester.pickFile(['quest.pdf', 'letter.jpg']);
    await tester.later();
  },
  'people-keep-saved': (tester) => _keeps(tester, 'letter', answer: 'keeps.letter.kept'),
  'people-keep-saved-each': (tester) => _keeps(tester, 'each', answer: 'keeps.each.kept'),
  'people-backup-picked': (tester) async {
    await openAdding(tester, says: FakeAdding({'POST phone/add': 'backup.refused'}));
    await tester.pickFile(['Sanguity 2026-12-20.sanguity']);
    await tester.pumpAndSettle();
  },
  'people-backups': (tester) async {
    await openMore(tester);
    await tester.on('Backups');
  },
  'people-backups-lower': (tester) async {
    await openMore(tester);
    await tester.on('Backups');
    await tester.ensureVisible(find.text('Bring back a backup'));
    await tester.pumpAndSettle();
  },
  'people-replace': (tester) async {
    await openMore(tester);
    await tester.on('Backups');
    await tester.on('Bring back a backup');
    await tester.waits();
  },
  'people-review': _mixed,
  'people-review-lower': (tester) async {
    await _mixed(tester);
    await tester.ensureVisible(find.textContaining('Also in the file, and kept'));
    await tester.pumpAndSettle();
  },
  'people-saved': (tester) async {
    await _mixed(tester);
    adding.says['POST jobs/1/add'] = 'mixed.review.saved';
    await tester.pushes('Add 19 records');
    await tester.pumpAndSettle();
  },
  'people-added': (tester) async {
    await openAdding(tester, says: FakeAdding({'GET imports': 'keeps.imports'}));
    await tester.go('Ways');
    await tester.pumpAndSettle();
    await tester.pushes('What you added');
    await tester.pumpAndSettle();
  },
  'people-undo-scan': (tester) => _undo(tester, 'Referral, as scanned'),
  'people-undo-kept': (tester) => _undo(tester, 'Cardiology letter'),
  'people-undo-typed': (tester) => _undo(tester, 'Typed in'),
  'people-new': (tester) async {
    await openTimeline(tester, timeline.bens()..shows['timeline?added=4'] = 'found.added');
    final around = tester.state<RecordsAroundState>(find.byType(RecordsAround));
    around.openAdded(around.context, import: 4);
    await tester.pumpAndSettle();
  },
  for (final (name, words, answer) in [
    ('people-search', 'sugar', 'found.sugar'),
    ('people-search-none', 'walrus', 'found.nothing'),
    ('people-search-allergy', 'penicillin', 'found.allergy'),
  ])
    name: (tester) async {
      await openTimeline(tester, timeline.bens()..shows['timeline?q=$words'] = answer);
      await tester.search(words);
    },
};
