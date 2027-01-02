import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/screens/hospital/hospital_line.dart';
import 'package:sanguity_app/screens/hospital/words.dart' show nameOf;

import 'hospital_app.dart';
import 'small_phone.dart';

void main() {
  late int opened;

  Future<void> show(WidgetTester tester, List<AtHospital> all, {bool updates = true}) async {
    opened = 0;
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: Center(
            child: HospitalLine(all, now: now, updates: updates, open: () => opened++),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  AtHospital is_(Connection it, {bool failed = false, bool isUpdating = false}) =>
      (connection: it, failed: failed, isUpdating: isUpdating);
  String said(WidgetTester tester) => tester.widget<Text>(find.byType(Text)).data!.replaceAll('\u202f', ' ');

  testWidgets('of one: when it was updated, by the clock today and by the day before that', (tester) async {
    for (final (at_, expected) in [
      (thisMorning, 'Willowbrook Health, updated 9:12 AM'),
      (DateTime(2026, 12, 31, 23, 59), 'Willowbrook Health, updated Thursday'),
      (tuesday, 'Willowbrook Health, updated Tuesday'),
      (DateTime(2026, 12, 25, 8), 'Willowbrook Health, updated Dec 25, 2026'), // as today, a week ago
      (DateTime(2027, 1, 3), 'Willowbrook Health, updated Jan 3, 2027'), // the clock was wrong
      (null, 'Willowbrook Health, no records yet'),
    ]) {
      await show(tester, [is_(at(willowbrook, lastGood: at_))]);
      expect(said(tester), expected);
    }
    await tester.tap(find.byType(HospitalLine));
    expect(opened, 1);
  });

  testWidgets('of several: the one updated longest ago, and how many more', (tester) async {
    final two = [is_(at(willowbrook, lastGood: thisMorning)), is_(at(lakeside, lastGood: tuesday))];
    await show(tester, two);
    expect(said(tester), "Lakeside Children's Hospital, updated Tuesday, and 1 more");
    await show(tester, [...two, is_(at(noTown))]);
    expect(said(tester), 'Willow Community Health, no records yet, and 2 more');
  });

  testWidgets('what needs them comes before what failed, and that before what is fine', (tester) async {
    final ended = is_(at(willowbrook, lastGood: thisMorning, signInNeeded: true));
    final failed = is_(at(lakeside, lastGood: tuesday), failed: true);
    await show(tester, [ended]);
    expect(said(tester), 'Sign in again to update');
    await show(tester, [failed]);
    expect(said(tester), "Couldn't update. Last updated Tuesday.");
    await show(tester, [is_(at(noTown, lastGood: tuesday)), failed]);
    expect(said(tester), "Couldn't update Lakeside Children's Hospital. Last updated Tuesday.");
    await show(tester, [failed, ended]);
    expect(said(tester), 'Sign in again to update Willowbrook Health');
    await show(tester, [is_(at(willowbrook, lastGood: tuesday), isUpdating: true), failed]);
    expect(said(tester), 'Updating…');
  });

  testWidgets("where the app doesn't update, it asks nobody to sign in for that", (tester) async {
    await show(tester, [is_(at(willowbrook, lastGood: tuesday, signInNeeded: true), failed: true)], updates: false);
    expect(said(tester), 'Willowbrook Health, updated Tuesday');
  });

  testWidgets('with none there is no line', (tester) async {
    await show(tester, []);
    expect(find.byType(Text), findsNothing);
  });

  everyoneCanUse(
    "Today's line",
    last: 'Sign in again to update ${nameOf(longest)}',
    show: (tester) =>
        show(tester, [is_(at(longest, signInNeeded: true, lastGood: tuesday)), is_(at(lakeside, lastGood: tuesday))]),
  );
}
