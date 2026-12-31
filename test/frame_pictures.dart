import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/frame.dart' show RecordsPage;

import 'fake_documents.dart';
import 'fake_labs.dart' show FakeLabs;
import 'fake_records.dart' show clinic;
import 'more_app.dart';
import 'overview_app.dart' show bookOf;

// What pictures.dart shows of the two places, the pages of Records, and the sheets behind the initial and "+".

const _others = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';

/// Somebody with something everywhere, and [where] in the app.
Future<void> _at(WidgetTester tester, [String? where, List<String> names = const ['Ben']]) async {
  await openMore(
    tester,
    names: names,
    goes: false,
    as: () => world
      ..meds = bookOf('bens')
      ..labs = FakeLabs({1: 'ben'})
      ..records = clinic()
      ..documents = FakeDocuments(['clinic']),
  );
  if (where != null) await tester.goes(where);
}

final framePictures = <String, Future<void> Function(WidgetTester)>{
  'frame-today': _at,
  'frame-today-three': (tester) => _at(tester, null, ['Ben', 'Ada', _others]),
  'frame-records': (tester) => _at(tester, 'Records'),
  'frame-records-end': (tester) async {
    await _at(tester, 'Records');
    await tester.ensureVisible(find.text('See all'));
    await tester.pumpAndSettle();
  },
  'frame-records-three': (tester) => _at(tester, 'Records', [_others, 'Ada', 'Ben']),
  'frame-records-none': (tester) async {
    await openMore(
      tester,
      book: 'none',
      goes: false,
      as: () => world.records = clinic()..shows['timeline'] = 'none.list',
    );
    await tester.goes('Records');
  },
  'frame-labs': (tester) => _at(tester, 'Labs'),
  'frame-medicines': (tester) => _at(tester, 'Medicines'),
  'frame-timeline': (tester) => _at(tester, 'Timeline'),
  'frame-visits': (tester) async {
    await _at(tester, 'Records');
    await tester.on('Visits');
  },
  'frame-search': (tester) async {
    await _at(tester, 'Records');
    await tester.on('Search records');
  },
  'frame-papers': (tester) => _at(tester, 'Papers'),
  'frame-allergies': (tester) async {
    await _at(tester, 'Records');
    await tester.on(RecordsPage.alsoSaved.said);
  },
  'frame-person-one': (tester) => _at(tester, 'Ways'),
  'frame-person-three': (tester) => _at(tester, 'Ways', ['Ben', 'Ada', _others]),
  'frame-add': (tester) async {
    await _at(tester);
    await tester.tapOn(plus);
  },
};
