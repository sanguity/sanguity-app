import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/records_around.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_records.dart' as timeline;
import 'more_app.dart' show MoreTaps, openMore;
import 'timeline_app.dart' show openTimeline;

/// Files that can be kept as documents, by the name of their recorded review; [answer]: what comes of Save.
Future<void> _keeps(WidgetTester tester, String as, {Object? answer}) async {
  await openAdding(tester);
  adding.says['GET jobs/1/review'] = 'keeps.$as';
  await tester.pickFile([...((recorded['keeps.$as.sent']!['body'] as Map)['names'] as List).cast<String>()]);
  await tester.later();
  if (answer == null) return;
  adding.says['POST jobs/1/keep'] = answer;
  await tester.pushes('Save');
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
  await tester.tap(find.text('More'));
  await tester.pumpAndSettle();
  await tester.pushes('What you added');
  await tester.pumpAndSettle();
  await tester.pushes(title);
  await tester.pumpAndSettle();
  await tester.pushes('Undo');
  await tester.pumpAndSettle();
}

final addingPictures = <String, Future<void> Function(WidgetTester)>{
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
    await tester.tap(find.text('More'));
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
