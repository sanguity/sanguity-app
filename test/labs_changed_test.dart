import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/labs/lab_page.dart';
import 'package:sanguity_app/screens/record_notes.dart';
import 'package:sanguity_app/screens/whole.dart';

import 'fake_labs.dart';
import 'fake_records.dart';
import 'timeline_app.dart';

void main() {
  testWidgets('a record is hidden on the Timeline: back on Labs it asked, and the old result is gone', (tester) async {
    final office = idOf('clinic.list', 'Office visit'), hides = {'timeline': 'clinic.list.hidden'};
    await openTimeline(tester, clinic()..then('clinic.hide', {...hides, 'records/$office': 'clinic.record.hidden'}));
    final labs = world.labs = FakeLabs({1: 'ben'});
    const all = '1 labs?show=all';
    Future<void> show(String tab) async {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }

    await show('Labs');
    final value = find.text(whole('11.4 g/dL'), findRichText: true);
    expect(value, findsOneWidget);
    await show('Timeline');
    labs.books[1] = 'ada'; // what the engine answers from here on
    var before = labs.times(all);
    await tester.open('Office visit');
    await tester.correct('Hide');
    await tester.later();
    expect(labs.times(all), greaterThan(before));
    before = labs.times(all);
    await show('Labs');
    expect(labs.times(all), before + 1);
    expect(value, findsNothing);
    expect(find.text("Ada's own marker"), findsOneWidget);
    // Nothing was told since then, so the way back asks nothing
    await show('Timeline');
    before = labs.times(all);
    await show('Labs');
    expect(labs.times(all), before);
  });

  testWidgets("a lab's page is one of those that say what was put right in a record opened from there", (tester) async {
    await openTimeline(tester, clinic());
    world.labs = FakeLabs({1: 'ben'});
    await tester.tap(find.text('Labs').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hemoglobin'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(LabPage), matching: find.byType(RecordNotes)), findsOneWidget);
    expect(RecordsScope.maybeOf(tester.element(find.byType(LabPage))), isNotNull);
  });
}
