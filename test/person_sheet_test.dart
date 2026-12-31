import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart' show LockState;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/page.dart';
import 'package:sanguity_app/screens/person_sheet.dart';
import 'package:sanguity_app/screens/records_screen.dart';

import 'more_app.dart';
import 'small_phone.dart';

const _people = ['Ada', 'Ben', 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger'];
const _rows = [
  'Backups', 'Lock', 'Changes you made', 'What you added', 'Export', "Ada's profile", 'About Sanguity', //
];

/// What's behind a person's initial, in the whole app.
void main() {
  /// Its words, from the top.
  List<String> rows(WidgetTester tester) => [
    for (final row in tester.widgetList<ListTile>(
      find.descendant(of: find.byType(PersonSheet), matching: find.byType(ListTile)),
    ))
      (row.title! as Text).data!,
  ];

  testWidgets('one person: they are there too, with the way to another, and then all the rest', (tester) async {
    await openMore(tester, names: ['Ada']);
    expect(rows(tester), ['Ada', addPersonSaid, ..._rows]);
    expect([there('Whose records?'), there('Lock again after: 1 minute')], [true, true]);
  });

  testWidgets('three people: the one that shows is marked; another is chosen, in the same place', (tester) async {
    final semantics = tester.ensureSemantics();
    await openMore(tester, names: _people, goes: false);
    await tester.goes('Labs');
    await tester.goes('Ways');
    expect(rows(tester), [..._people, addPersonSaid, ..._rows]);
    for (final name in _people) {
      final its = find.semantics.byPredicate((node) => node.label == name);
      expect(its, isSemantics(isSelected: name == 'Ada', hasTapAction: true), reason: name);
    }
    await tester.on('Ben');
    expect([find.byType(PersonSheet).evaluate(), tester.place.spot], [isEmpty, RecordsPage.labs]);
    expect(
      find.semantics.byLabel('Ben, whose records these are. Opens people and settings.'),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(find.text('Ada', skipOffstage: false), findsNothing);
    semantics.dispose();
  });

  testWidgets('the initial is there on Today, on Records and on each of its pages, and nowhere the name is', (
    tester,
  ) async {
    await openMore(tester, goes: false);
    final place = tester.place;
    for (final page in [FrameTab.today, FrameTab.records, ...RecordsPage.values]) {
      page is RecordsPage ? place.open(page) : place.show(page as FrameTab);
      await tester.pumpAndSettle();
      final its = tester.getRect(find.byType(PersonButton));
      expect([its.width, its.height], everyElement(greaterThanOrEqualTo(48)));
      expect(its.right, greaterThan(tester.view.physicalSize.width / tester.view.devicePixelRatio - 40));
    }
  });

  testWidgets('each leads to its page, and Back from there to where it was opened', (tester) async {
    await openMore(tester, names: ['Ada'], goes: false);
    for (final from in ['Today', 'Labs']) {
      await tester.goes(from);
      final was = tester.place.spot;
      for (final said in _rows) {
        await tester.goes('Ways');
        await tester.on(said);
        expect([find.byType(PersonSheet).evaluate(), there(said) || said.contains('profile')], [isEmpty, true]);
        expect([find.byType(PersonButton).evaluate(), find.byType(FootBar).evaluate()], [isEmpty, isEmpty]);
        await tester.back();
        expect(tester.place.spot, was, reason: said);
        expect(find.byType(FootBar), findsOneWidget);
      }
    }
  });

  testWidgets('it goes as the lock covers the app, and nothing of it is there once it is open again', (tester) async {
    for (final sheet in ['Ways', 'Add']) {
      await openMore(tester, names: _people, goes: false);
      sheet == 'Ways' ? await tester.goes('Ways') : await tester.tapOn(plus);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.locks();
      expect([lock.state, find.byType(BottomSheet, skipOffstage: false).evaluate()], [LockState.locked, isEmpty]);
      await tester.locksAndOpens();
      expect(find.byType(BottomSheet, skipOffstage: false), findsNothing);
    }
  });

  testWidgets('closed without choosing: the same person, in the same place', (tester) async {
    await openMore(tester, names: _people);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(
      [find.byType(PersonSheet).evaluate(), greets('Ada').evaluate().isNotEmpty, tester.place.spot],
      [isEmpty, true, FrameTab.today],
    );
  });

  testWidgets('another person while a page of Records is open: nothing of the first one, there or on the way', (
    tester,
  ) async {
    await openMore(
      tester,
      names: ['Ben', 'Ada'],
      goes: false,
      as: () => world.more.shows['2 GET phone/also'] = 'none.also',
    );
    await tester.goes('Records');
    expect(there('Also saved') || there(RecordsPage.alsoSaved.said), isTrue);
    await tester.on(RecordsPage.alsoSaved.said);
    expect(there('Riverbend Anemia'), isTrue);
    await tester.choose('Ada');
    expect(find.text('Riverbend Anemia', skipOffstage: false), findsNothing);
    await tester.back();
    expect([find.byType(RecordsScreen).evaluate().length, there(RecordsPage.alsoSaved.said)], [1, false]);
  });

  testWidgets('it stands still where the phone asks for less motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openMore(tester, goes: false);
    for (final way in [find.byType(PersonButton), plus]) {
      await tester.tap(way);
      await tester.pump();
      await tester.pump();
      final at = tester.getRect(find.byType(BottomSheet));
      expect(at.height, greaterThan(200));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getRect(find.byType(BottomSheet)), at);
      await tester.back();
    }
  });

  for (final (what, names) in [
    ('one person', ['Ada']),
    ('three people', _people),
  ]) {
    everyoneCanUse(
      'the sheet, $what',
      last: 'About Sanguity',
      show: (tester) => openMore(tester, names: names),
    );
  }

  testWidgets('its headings say so', (tester) async {
    await openMore(tester);
    expect(find.descendant(of: find.byType(PersonSheet), matching: find.byType(Heading)), findsOneWidget);
  });
}
