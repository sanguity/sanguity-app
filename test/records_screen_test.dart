import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/records.dart' show Kind;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/page.dart';
import 'package:sanguity_app/screens/records_screen.dart';
import 'package:sanguity_app/screens/timeline/timeline_list.dart';

import 'fake_records.dart';
import 'overview_app.dart' show openOverview, bookOf, answers;
import 'overview_app.dart' as overview show world;
import 'small_phone.dart';
import 'timeline_app.dart';
import 'ways.dart';

/// Records, in the whole app.
void main() {
  bool there(String said) => find.text(said).evaluate().isNotEmpty;

  /// The app opened, on Records.
  Future<void> show(WidgetTester tester, [FakeRecords? records, List<String> names = const ['Ben']]) async {
    await openTimeline(tester, records ?? clinic(), names: names, goes: false);
    await tester.goes('Records');
  }

  testWidgets('each tile opens its page, and the way back leads here', (tester) async {
    await show(tester);
    for (final (said, page) in [
      ('Labs', RecordsPage.labs),
      ('Medicines', RecordsPage.meds),
      ('Visits', RecordsPage.timeline),
      ('Papers', RecordsPage.documents),
    ]) {
      await tester.tapOn(find.descendant(of: find.byType(RecordsScreen), matching: find.text(said)));
      expect(tester.place.spot, page);
      expect(find.byType(FootBar), findsOneWidget);
      await tester.tapOn(find.byTooltip('Back'));
      expect(tester.place.spot, FrameTab.records);
    }
  });

  testWidgets('Visits is the Timeline with its visits chosen; See all is all of it, whatever was chosen before', (
    tester,
  ) async {
    final records = clinic();
    await show(tester, records);
    Kind? chosen() => tester.widget<KindChips>(find.byType(KindChips)).list.kind;
    await tester.tapOn(find.text('Visits'));
    expect(chosen(), Kind.visit);
    expect(records.asked.last.$1, 'GET timeline?kind=visit');
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Visits')).selected, isTrue);
    await tester.back();
    await tester.goes('Timeline');
    expect(chosen(), null);
    await tester.back();
    await tester.tapOn(find.text('Visits'));
    expect(chosen(), Kind.visit);
  });

  testWidgets('the latest six, as the Timeline has them, each opens its page', (tester) async {
    await show(tester);
    final rows = [for (final month in answered('clinic.list')['groups'] as List) ...(month as Map)['rows'] as List]
        .cast<Map>();
    expect(rows.length, greaterThan(6));
    final shown = [for (final row in tester.widgetList<TimelineRow>(find.byType(TimelineRow))) row.row.title];
    expect(shown, [for (final row in rows.take(6)) row['title']]);
    await tester.tapOn(find.text('Office visit'));
    expect(find.byType(RecordPage), findsOneWidget);
    await tester.back();
    expect([tester.place.spot, there('Latest')], [FrameTab.records, true]);
  });

  testWidgets('the search opens with its field, and Back leads here again; nothing of it stays', (tester) async {
    await show(tester);
    await tester.tapOn(find.text('Search records'));
    expect([tester.place.searches, tester.place.spot], [true, RecordsPage.timeline]);
    await tester.search('iron');
    expect(find.byType(TimelineList), findsOneWidget);
    await tester.back();
    expect([tester.place.spot, tester.place.searches], [FrameTab.records, false]);
    await tester.tapOn(find.text('Search records'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('what was searched, chosen and scrolled is as it was after Today, and gone for another person', (
    tester,
  ) async {
    await show(tester, clinic(), ['Ben', 'Ada']);
    await tester.tapOn(find.text('Search records'));
    await tester.search('iron');
    await tester.goes('Today');
    await tester.tap(foot('Records'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'iron');
    await tester.back();
    await tester.tapOn(find.text('Visits'));
    await tester.goes('Today');
    await tester.tap(foot('Records'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Visits')).selected, isTrue);
    await tester.tapOn(find.byType(PersonButton));
    await tester.tapOn(find.widgetWithText(ListTile, 'Ada'));
    expect([tester.place.spot, there('Ada')], [RecordsPage.timeline, true]);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All')).selected, isTrue);
  });

  testWidgets('nothing yet: no list, and a way to add', (tester) async {
    await show(tester, FakeRecords({'timeline': 'none.list'}));
    expect(
      [there('Latest'), there('See all'), there('No records yet'), there('Add records')],
      [false, false, true, true],
    );
  });

  testWidgets('only records this version has no screen for: the way to where that is said', (tester) async {
    await show(tester, FakeRecords({'timeline': 'later.list'}));
    expect([there('Latest'), there('No records yet'), there('See all')], [false, false, true]);
    await tester.tapOn(find.text('See all'));
    expect(there('Nothing to show here yet'), isTrue);
  });

  group('on the tile of Labs', () {
    const said = 'Outside range (3)';

    testWidgets("stands the engine's sentence that Today has, and it isn't asked for", (tester) async {
      await openOverview(tester, bookOf('bens'));
      final before = overview.world.meds!.asked.where((it) => it.what == 'GET overview').length;
      expect(before, 1);
      await tester.goes('Records');
      expect(find.descendant(of: find.byType(RecordsScreen), matching: find.text(said)), findsOneWidget);
      expect(overview.world.meds!.asked.where((it) => it.what == 'GET overview').length, before);
    });

    testWidgets('nothing where Today has none, nor once something changed and it may be another', (tester) async {
      answers('none.outside', 'bens.overview', {
        'outside': <Object>[],
        'outside_said': null,
        'outside_notes': <Object>[],
      });
      final none = bookOf('bens')..shows['GET overview'] = 'none.outside';
      await openOverview(tester, none);
      await tester.goes('Records');
      expect(find.textContaining('Outside range'), findsNothing);

      await openOverview(tester, bookOf('bens'));
      await tester.goes('Records');
      await tester.awayFor(const Duration(days: 2));
      expect(find.text(said), findsNothing);
      await tester.goes('Today');
      await tester.goes('Records');
      expect(find.text(said), findsOneWidget);
    });
  });

  testWidgets('as the app opens nothing of Records is asked for', (tester) async {
    final records = clinic();
    await tester.pumpWidget(const SizedBox());
    await openTimeline(tester, records, goes: false);
    expect([records.asked, world.log.where((it) => it.contains('also'))], [isEmpty, isEmpty]);
  });

  testWidgets('while a page of it shows, a change is not asked for here; once this shows again it is', (tester) async {
    final records = clinic();
    await show(tester, records);
    await tester.goes('Papers');
    final before = records.times('GET timeline');
    await tester.awayFor(const Duration(seconds: 5));
    expect(records.times('GET timeline'), before);
    records.shows['timeline'] = 'clinic.list.hidden';
    await tester.back();
    expect([records.times('GET timeline'), there('Office visit')], [before + 1, false]);
    await tester.goes('Papers');
    await tester.back();
    expect(records.times('GET timeline'), before + 1); // nothing was told since
  });

  testWidgets("it can't be read: said, with a way to try again", (tester) async {
    final records = FakeRecords({});
    await show(tester, records);
    expect(find.byType(Broken), findsOneWidget);
    records.shows['timeline'] = 'clinic.list';
    await tester.tapOn(find.text('Try again'));
    expect([find.byType(Broken).evaluate(), there('Latest')], [isEmpty, true]);
  });

  everyoneCanUse('Records', last: 'See all', show: (tester) => show(tester));
  everyoneCanUse('Records with long names', last: 'See all', show: (tester) => show(tester, longs()));
}
