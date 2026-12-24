import 'package:flutter_test/flutter_test.dart';

import 'fake_meds.dart' as meds;
import 'fake_records.dart' as records;
import 'meds_app.dart' show openMeds;
import 'timeline_app.dart';

const said = "Ben's records are damaged and can't be shown.";
const no = {
  'status': 409,
  'answer': {'detail': said, 'damaged': true},
};

/// Records that can't be put together any more, whatever is asked of them: every tab and page says so the same way.
void main() {
  setUpAll(() => meds.recorded['damaged'] = records.recorded['damaged'] = no);

  void isSaid() {
    expect(find.text(said), findsOneWidget);
    expect(find.text('Bring back a backup'), findsOneWidget);
    expect(find.text('Try again'), findsNothing); // it would come to the same
  }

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
    await tester.tapOn(find.text('Lisinopril 10 mg').last);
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
