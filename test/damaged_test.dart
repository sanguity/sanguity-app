import 'package:flutter_test/flutter_test.dart';

import 'documents_app.dart' show DocumentTaps, documents, openDocuments;
import 'fake_documents.dart' show answeredDocument, recordedDocuments;
import 'fake_meds.dart' as meds;
import 'fake_records.dart' as records;
import 'meds_app.dart' show openMeds;
import 'labs_app.dart' as app;
import 'overview_app.dart' show openOverview;
import 'timeline_app.dart';

const said = "Ben's records are damaged and can't be shown.";
const no = {
  'status': 409,
  'answer': {'detail': said, 'damaged': true},
};

/// Records that can't be put together any more, whatever is asked of them: every tab and page says so the same way.
void main() {
  setUpAll(() => meds.recorded['damaged'] = records.recorded['damaged'] = recordedDocuments['damaged'] = no);

  void isSaid() {
    expect(find.text(said), findsOneWidget);
    expect(find.text('Bring back a backup'), findsOneWidget);
    expect(find.text('Try again'), findsNothing); // it would come to the same
  }

  testWidgets('the Overview', (tester) async {
    await openOverview(tester, meds.FakeMeds({'GET overview': 'damaged'}));
    isSaid();
  });

  testWidgets('Labs', (tester) async {
    await app.openLabs(tester, ['ben'], as: () => app.labs.fails['labs?show=all'] = (409, no['answer']!));
    isSaid();
  });

  testWidgets("a lab's page", (tester) async {
    await app.openLabs(tester, ['ben'], as: () => app.labs.fails['labs/'] = (409, no['answer']!));
    await tester.openLab('Hemoglobin');
    isSaid();
  });

  testWidgets('Documents, and one of them', (tester) async {
    await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents', 'damaged'));
    isSaid();
    final first = (answeredDocument('clinic.list')['rows'] as List).first as Map;
    final id = first['id'], title = first['title'] as String;
    await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents/$id', 'damaged'));
    await tester.openOne(title);
    isSaid();
  });

  testWidgets('Medications', (tester) async {
    await openMeds(tester, meds.FakeMeds({'GET medications': 'damaged'}));
    isSaid();
  });

  testWidgets("a medication's page", (tester) async {
    final has = meds.bensMeds();
    await openMeds(tester, has);
    for (final what in has.shows.keys.toList()) {
      if (what.startsWith('GET medications/')) has.shows[what] = 'damaged';
    }
    await app.Taps(tester).tapOn(find.text('Lisinopril 10 mg').last);
    isSaid();
  });

  testWidgets('the Timeline', (tester) async {
    await openTimeline(tester, records.FakeRecords({'timeline': 'damaged'}));
    isSaid();
  });

  testWidgets("a record's page", (tester) async {
    final has = records.clinic();
    await openTimeline(tester, has);
    has.shows['records/${records.idOf('clinic.list', 'Office visit')}'] = 'damaged';
    await tester.open('Office visit');
    isSaid();
  });
}
