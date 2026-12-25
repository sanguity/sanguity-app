import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/records_around.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_records.dart' as timeline;
import 'more_app.dart' show MoreTaps, openMore;
import 'timeline_app.dart' show openTimeline;

const _said = "Sanguity can't read results out of this file. You can keep it as a document.";

Future<void> _keeps(WidgetTester tester, List<String> names, {Object? answer}) async {
  await openAdding(tester);
  adding.says['GET jobs/1/review'] = but('payments.none', {
    'headline': null,
    'said': _said,
    'keep': {'n': names.length, 'pictures': names.length, 'title': 'IMG_4021'},
  });
  await tester.pickFile(names);
  await tester.later();
  if (answer == null) return;
  adding.says['POST jobs/1/keep'] = answer;
  await tester.pushes('Save');
}

/// The review with a file that wasn't read, a question, and more notes than need a look.
final _review = but('born.review', {
  'headline': '4,413 new records',
  'groups': [
    for (final (name, n) in [('Lab results', 4102), ('Visits', 311), ('Medications', 1), ('Vaccines', 12)])
      {'name': name, 'n': n, 'rows': <Object>[], 'more': n},
  ],
  'later': "Also in the file, and kept, but this version can't show it: 2 weights, 3 ECGs.",
  'notes': [
    {'open': true, 'read': false, 'said': "“notes.docx” isn't a kind of file Sanguity can read. Nothing of it is added."},
    {'open': false, 'read': false, 'said': 'Settings for 12 new medications come with it.'},
    {'open': false, 'read': true, 'said': '3 visits have no place.'},
  ],
});

/// The page of what's to be undone, with the question.
Future<void> _undo(WidgetTester tester, Map<String, Object?> its) async {
  final all = answered('mychart.imports');
  await openAdding(
    tester,
    says: FakeAdding({
      'GET imports': (
        200,
        {
          ...all,
          'imports': [
            for (final one in all['imports'] as List) {...(one as Map).cast<String, Object?>(), ...its, 'job': null},
          ],
        },
      ),
    }),
  );
  await tester.tap(find.text('More'));
  await tester.pumpAndSettle();
  await tester.pushes('What you added');
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('Added ').last);
  await tester.pumpAndSettle();
  await tester.pushes('Undo');
  await tester.pumpAndSettle();
}

void _found(String name, Map<String, Object?> its, {String like = 'ben.found'}) => timeline.recorded[name] = {
  'status': 200,
  'answer': {...timeline.answered(like), ...its},
};

final addingPictures = <String, Future<void> Function(WidgetTester)>{
  'people-keep': (tester) => _keeps(tester, ['IMG_4021.jpg']),
  'people-keep-pages': (tester) => _keeps(tester, ['IMG_4021.jpg', 'IMG_4022.jpg', 'IMG_4023.jpg']),
  'people-keep-refused': (tester) => _keeps(
    tester,
    ['IMG_4021.jpg'],
    answer: (507, {'detail': "There isn't enough space on this phone to keep this. Nothing was saved."}),
  ),
  'people-keep-saved': (tester) => _keeps(
    tester,
    ['IMG_4021.jpg'],
    answer: (
      201,
      {
        'docs': [
          {'doc': 'd1', 'title': 'Letter from the clinic'},
        ],
        'import': 7,
        'said': '“Letter from the clinic” is kept in Documents.',
      },
    ),
  ),
  'people-backup-picked': (tester) async {
    await openAdding(
      tester,
      says: FakeAdding({
        'POST phone/add': (
          409,
          {'detail': 'This is a Sanguity backup. Bringing it back replaces everything on this phone.', 'backup': true},
        ),
      }),
    );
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
  'people-review': (tester) async {
    await openAdding(tester);
    adding.says['GET jobs/1/review'] = _review;
    await tester.pickFile(['MyChart.zip', 'notes.docx']);
    await tester.later();
  },
  'people-review-lower': (tester) async {
    await openAdding(tester);
    adding.says['GET jobs/1/review'] = _review;
    await tester.pickFile(['MyChart.zip', 'notes.docx']);
    await tester.later();
    await tester.ensureVisible(find.text('2 notes about this file'));
    await tester.pumpAndSettle();
  },
  'people-saved': (tester) async {
    await openAdding(tester);
    adding.says['GET jobs/1/review'] = 'mychart.review';
    await tester.pickFile(['MyChart.zip', 'notes.docx']);
    await tester.later();
    adding.says['POST jobs/1/add'] = but('mychart.review.saved', {'notes': (_review.$2 as Map)['notes']});
    await tester.pushes('Add 20 records');
    await tester.pumpAndSettle();
  },
  'people-undo-scan': (tester) =>
      _undo(tester, {'origin': 'manual', 'format': 'documents', 'name': 'Letter from the clinic', 'file': null}),
  'people-undo-kept': (tester) =>
      _undo(tester, {'origin': 'manual', 'format': 'documents', 'file': 'Letter from the clinic'}),
  'people-new': (tester) async {
    _found('added.4', {
      'added': {'title': 'MyChart export', 'day': '2026-12-20', 'said': '2 visits and 1 message'},
    });
    await openTimeline(tester, timeline.bens()..shows['timeline?added=4'] = 'added.4');
    final around = tester.state<RecordsAroundState>(find.byType(RecordsAround));
    around.openAdded(around.context, import: 4);
    await tester.pumpAndSettle();
  },
  'people-search': (tester) async {
    _found('tests.found', {
      'tests': [
        {'key': 'a1c', 'name': 'Hemoglobin A1c', 'under': '6.1 %, Dec 2, 2026'},
        {'key': 'glucose', 'name': 'Glucose', 'under': '98 mg/dL, Dec 2, 2026'},
      ],
    });
    await openTimeline(tester, timeline.bens()..shows['timeline?q=sugar'] = 'tests.found');
    await tester.search('sugar');
  },
  'people-search-none': (tester) async {
    _found('none.said', {'none': 'No test, record or document has “sugar”.'}, like: 'clinic.found.nothing');
    await openTimeline(tester, timeline.bens()..shows['timeline?q=sugar'] = 'none.said');
    await tester.search('sugar');
  },
};
