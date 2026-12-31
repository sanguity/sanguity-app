import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/corrections.dart';
import 'package:sanguity_app/engine/answer.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/records.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/overview_screen.dart';
import 'package:sanguity_app/screens/records_around.dart';
import 'package:sanguity_app/screens/timeline/record_page.dart';
import 'package:sanguity_app/screens/timeline/timeline_screen.dart';

import 'fake_records.dart';
import 'timeline_app.dart';
import 'ways.dart';

void main() {
  bool there(String text) => find.text(text).evaluate().isNotEmpty;
  final visit = idOf('clinic.list', 'Office visit');

  testWidgets('any tab opens a record; hidden from there, its Undo is there, until the tab is left', (tester) async {
    final records = clinic()
      ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
    await openTimeline(tester, records);
    await tester.go('Today');
    await tester.pumpAndSettle();
    final home = tester.element(find.byType(OverviewScreen));
    RecordsAround.of(home).open(home, id: visit, title: 'Office visit');
    await tester.pumpAndSettle();
    await tester.correct('Hide');
    await tester.later();
    expect([there('There are no records here yet'), there('Hidden'), there('Undo')], everyElement(isTrue));
    await tester.go('Timeline');
    await tester.pumpAndSettle();
    expect([there('Undo'), there('Office visit'), there('After-visit letter')], [false, false, true]);
  });

  for (final page in ["Ben's profile", MoreRow.changes, MoreRow.export]) {
    testWidgets('$page leaves the tab too: the note of what was hidden is over neither', (tester) async {
      final records = clinic()
        ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Hide');
      await tester.later();
      expect([there('Hidden'), there('Undo')], [true, true]);
      await tester.goes('Ways');
      await tester.tapOn(find.widgetWithText(ListTile, page));
      expect(there('Hidden'), isFalse);
      await tester.tapOn(find.byTooltip('Back').last);
      expect([there('Hidden'), there('Undo')], [false, false]);
      expect(find.byType(TimelineScreen), findsOneWidget);
    });
  }

  testWidgets("a lab's page opens one too; hidden from there, the lab says so, with its Undo", (tester) async {
    Finder note() => find.text('Hidden', skipOffstage: false); // also under the page

    /// A stand-in, on which the record was opened and hidden.
    Future<FakeRecords> hidden() async {
      final records = clinic()
        ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
      await openTimeline(tester, records);
      final list = tester.element(find.byType(TimelineScreen));
      unawaited(
        RecordPage.open(
          list,
          profile: const Profile(1, 'Ben'),
          title: 'Ferritin',
          body: (_) => Builder(
            builder: (context) => OutlinedButton(
              onPressed: () => RecordsAround.of(context).open(context, id: visit, title: 'Office visit'),
              child: const Text('Its visit'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapOn(find.text('Its visit'));
      await tester.correct('Hide');
      await tester.later();
      expect([there('Ferritin'), there('Its visit')], [true, true]);
      expect(note(), findsOneWidget);
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      return records;
    }

    final records = await hidden();
    records.then('clinic.undo.hide', {'records/$visit': 'clinic.record.$visit', 'timeline': 'clinic.list'});
    await tester.tapOn(find.text('Undo'));
    expect(records.changes.last.$1, 'DELETE edits/${answered('clinic.hide')['id']}');
    expect([there('Ferritin'), note().evaluate()], [true, isEmpty]);

    await hidden();
    await tester.back();
    expect([there('Ferritin'), note().evaluate().length, there('Undo')], [false, 1, true]);
  });

  testWidgets("opened from another record's page and hidden: that page says so, and the closing one doesn't", (
    tester,
  ) async {
    final letter = idOf('clinic.list', 'After-visit letter');
    Finder note() => find.text('Hidden', skipOffstage: false);
    final records = clinic()
      ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
    await openTimeline(tester, records);
    await tester.open('After-visit letter');
    final page = tester.element(find.byType(OneRecordPage));
    RecordsAround.of(page).open(page, id: visit, title: 'Office visit');
    await tester.pumpAndSettle();
    await tester.tapOn(find.byTooltip('Correct this record'));
    await tester.tap(find.text('Hide'));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final its = find.byWidgetPredicate((one) => one is OneRecordPage && one.id == visit, skipOffstage: false);
      expect(
        find.descendant(of: its, matching: note(), skipOffstage: false),
        findsNothing,
        reason: 'frame $i',
      );
    }
    await tester.later();
    expect(tester.widget<OneRecordPage>(find.byType(OneRecordPage)).id, letter);
    expect(note(), findsOneWidget);
    records.then('clinic.undo.hide', {'records/$visit': 'clinic.record.$visit', 'timeline': 'clinic.list'});
    await tester.tapOn(find.text('Undo').hitTestable());
    expect([records.changes.length, note().evaluate()], [2, isEmpty]);
    expect(tester.widget<OneRecordPage>(find.byType(OneRecordPage)).id, letter);
  });

  test('a note nobody saw stays when the tab is left', () {
    final corrections = Corrections(_Answers(), () {}, (_) {})..tell(const Sent.not('No.'));
    addTearDown(corrections.dispose);
    corrections.left();
    expect(corrections.notes, hasLength(1));
    corrections
      ..drawn()
      ..left();
    expect(corrections.notes, isEmpty);
  });

  test("a page that can't show what came of one doesn't stop the next", () async {
    final answers = _Answers(), corrections = Corrections(answers, () {}, (_) {});
    addTearDown(corrections.dispose);
    final it = readAnswer(answered('clinic.record.$visit'), RecordWords.new);
    await expectLater(corrections.rename(it, 'One', () => throw StateError('no page')), throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(corrections.takes, isTrue);
    expect((await corrections.rename(it, 'Two', () async {}))!.done, isTrue);
  });
}

class _Answers implements Records {
  @override
  Future<Corrected> rename(int id, String title) async => (undo: 1, notes: const <String>[]);
  @override
  dynamic noSuchMethod(Invocation what) => super.noSuchMethod(what);
}
