import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/records_screen.dart';

import '../integration_test/around.dart' as phone;
import 'fake_records.dart';
import 'overview_app.dart' show bookOf, openOverview;
import 'timeline_app.dart' show openTimeline;
import 'ways.dart' as ways;

/// The ways through the app that the tests on a phone take, here with the faked app: also straight after a tap that closes a
/// page, while that still covers the bar at the foot.
void main() {
  Place placeOf(WidgetTester tester) => ways.Ways(tester).place;

  /// A page over the frame has just been told to close, by its own button; [deep] one over another.
  Future<void> closes(WidgetTester tester, {bool deep = false}) async {
    for (final name in ['One', if (deep) 'Another']) {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(
        RecordPage.open(
          navigator.context.mounted ? tester.element(find.byType(Frame, skipOffstage: false)) : navigator.context,
          profile: const Profile(1, 'Ben'),
          title: name,
          body: (_) => TextButton(onPressed: navigator.pop, child: Text('Done with $name')),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Done with ${deep ? 'Another' : 'One'}'));
    await tester.pump();
  }

  final both = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});

  Future<void> opens(WidgetTester tester, RecordsPage? page) async {
    await openTimeline(tester, clinic(), names: ['Ben', 'Ada'], goes: false);
    if (page == null) return;
    placeOf(tester).open(page);
    await tester.pumpAndSettle();
  }

  testWidgets('what the tests on a phone wait for is there of anybody, and the name once, in the greeting', (
    tester,
  ) async {
    for (final book in ['none', 'saved', 'flight', 'many']) {
      await openOverview(tester, bookOf(book), names: ['Zoë 🌻', 'Ada']);
      await phone.OnThePhone(tester).shownHome('Zoë 🌻');
      expect([phone.greets('Zoë 🌻').evaluate().length, find.textContaining('Zoë 🌻').evaluate().length], [1, 1]);
      expect(phone.greets('Zoë'), findsNothing);
    }
  });

  testWidgets('from Today, as a page over it closes', (tester) async {
    await opens(tester, null);
    await closes(tester);
    await phone.OnThePhone(tester).toToday();
    expect(placeOf(tester).spot, FrameTab.today);
    await closes(tester);
    await phone.OnThePhone(tester).toRecords();
    expect(placeOf(tester).spot, FrameTab.records);
  }, variant: both);

  testWidgets('from a page of Records, as a page over it closes', (tester) async {
    await opens(tester, RecordsPage.labs);
    await closes(tester);
    await phone.OnThePhone(tester).toRecords();
    expect(placeOf(tester).spot, FrameTab.records);
    await phone.OnThePhone(tester).to('Medicines');
    await closes(tester);
    await phone.OnThePhone(tester).toToday();
    expect(placeOf(tester).spot, FrameTab.today);
    // Medicines is open there still
    await closes(tester);
    await phone.OnThePhone(tester).toRecords();
    expect(placeOf(tester).spot, FrameTab.records);
  }, variant: both);

  testWidgets('where a page is left that has no bar: by its way back', (tester) async {
    await opens(tester, null);
    await closes(tester, deep: true); // One is there still
    await phone.OnThePhone(tester).toRecords();
    expect(placeOf(tester).spot, FrameTab.records);
    placeOf(tester).openSettings(MorePage.backups);
    await closes(tester);
    await phone.OnThePhone(tester).toToday();
    expect(placeOf(tester).spot, FrameTab.today);
  }, variant: both);

  testWidgets('each place, from anywhere', (tester) async {
    await opens(tester, null);
    final on = phone.OnThePhone(tester).to;
    for (final (name, page) in [
      ('Labs', RecordsPage.labs),
      ('Papers', RecordsPage.documents),
      ('Medicines', RecordsPage.meds),
    ]) {
      await on(name);
      expect(placeOf(tester).spot, page);
      expect(find.byType(RecordsScreen), findsNothing); // its latest may have the same words
    }
    await phone.OnThePhone(tester).toTimeline();
    expect(placeOf(tester).spot, RecordsPage.timeline);
    expect(find.byType(RecordsScreen), findsNothing);
    await phone.OnThePhone(tester).behindInitial('What you added');
    expect(placeOf(tester).spot, MorePage.added);
    await phone.OnThePhone(tester).toTimeline();
    expect(placeOf(tester).spot, RecordsPage.timeline);
    await phone.OnThePhone(tester).toPerson();
    await phone.OnThePhone(tester).tapOn('Ada');
    await phone.OnThePhone(tester).toToday();
    expect(phone.greets('Ada'), findsOneWidget);
  }, variant: both);
}
