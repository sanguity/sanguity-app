import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/opening.dart' show busySaid;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/lock/lock.dart' show Asked;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/more/export_page.dart';
import 'package:sanguity_app/screens/replace_page.dart';
import 'package:sanguity_app/screens/restore_screen.dart';

import 'fake_asker.dart' show appIs;
import 'documents_app.dart' show DocumentTaps, documents, openDocuments;
import 'fake_documents.dart' show answeredDocument, recordedDocuments;
import 'fake_meds.dart' as meds;
import 'fake_more.dart';
import 'fake_records.dart' as records;
import 'fake_world.dart' show backupSaid;
import 'labs_app.dart' as app;
import 'meds_app.dart' show openMeds;
import 'more_app.dart';
import 'overview_app.dart' show openOverview, answers;
import 'small_phone.dart';
import 'timeline_app.dart' show openTimeline, row;

const said = "Ben's records are damaged and can't be shown.";
const no = {
  'status': 409,
  'answer': {'detail': said, 'damaged': true},
};
const yes = 'Replace with this backup';
const save = 'Save what can be read', bring = 'Bring back a backup', replace = "Replace what's on this phone";

/// Records that can't be put together any more, whatever is asked of them: every tab and page says so the same way, with the
/// two ways on. And the way a backup takes the place of what's on the phone.
void main() {
  setUpAll(
    () => meds.recorded['damaged'] = records.recorded['damaged'] = recordedDocuments['damaged'] =
        recordedMore['damaged'] = no,
  );

  /// Said once, and each of the ways leads where it says.
  Future<void> isSaid(WidgetTester tester) async {
    expect([find.text(said), find.text(save), find.text(bring)], everyElement(findsOneWidget));
    expect(find.text('Try again'), findsNothing); // it would come to the same
    await tester.on(save);
    expect(find.byType(ExportPage), findsOneWidget);
    await tester.back();
    await tester.on(bring);
    expect(find.byType(ReplacePage), findsOneWidget);
    await tester.back();
    expect(find.text(said), findsOneWidget);
    expect([app.world.replaces, app.world.savedFrom], [isEmpty, isEmpty]);
  }

  group('every tab and page', () {
    testWidgets('the Overview', (tester) async {
      await openOverview(tester, meds.FakeMeds({'GET overview': 'damaged'}));
      await isSaid(tester);
    });

    testWidgets('Labs', (tester) async {
      await app.openLabs(tester, ['ben'], as: () => app.labs.fails['labs?show=all'] = (409, no['answer']!));
      await isSaid(tester);
    });

    testWidgets("a lab's page", (tester) async {
      await app.openLabs(tester, ['ben'], as: () => app.labs.fails['labs/'] = (409, no['answer']!));
      await tester.openLab('Hemoglobin');
      await isSaid(tester);
    });

    testWidgets('Documents, and one of them', (tester) async {
      await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents', 'damaged'));
      await isSaid(tester);
      final first = (answeredDocument('clinic.list')['rows'] as List).first as Map;
      final id = first['id'], title = first['title'] as String;
      await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents/$id', 'damaged'));
      await tester.openOne(title);
      await isSaid(tester);
    });

    testWidgets('Medications', (tester) async {
      await openMeds(tester, meds.FakeMeds({'GET medications': 'damaged'}));
      await isSaid(tester);
    });

    testWidgets("a medication's page", (tester) async {
      final has = meds.bensMeds();
      await openMeds(tester, has);
      for (final what in has.shows.keys.toList()) {
        if (what.startsWith('GET medications/')) has.shows[what] = 'damaged';
      }
      await app.Taps(tester).tapOn(find.text('Lisinopril 10 mg').last);
      await isSaid(tester);
    });

    testWidgets('the Timeline', (tester) async {
      await openTimeline(tester, records.FakeRecords({'timeline': 'damaged'}));
      await isSaid(tester);
    });

    testWidgets("a record's page", (tester) async {
      final has = records.clinic();
      await openTimeline(tester, has);
      has.shows['records/${records.idOf('clinic.list', 'Office visit')}'] = 'damaged';
      final visit = row('Office visit');
      await tester.dragUntilVisible(visit, find.byType(CustomScrollView).last, const Offset(0, -200));
      await tester.tapOn(visit.first);
      await isSaid(tester);
    });

    testWidgets("Records: the ways to its pages stay, with this above them", (tester) async {
      await openMore(tester, goes: false, as: () => world.more.shows['GET phone/also'] = 'damaged');
      await tester.goes('Records');
      expect(there('Papers'), isTrue);
      await isSaid(tester);
    });

    for (final (row, what) in [("Ben's profile", 'profile'), (MoreRow.changes, 'changes')]) {
      testWidgets("More's page: $what", (tester) async {
        final more = await openMore(tester);
        more.shows['GET phone/$what'] = 'damaged';
        await tester.tapOn(find.widgetWithText(ListTile, row));
        await isSaid(tester);
      });
    }

    testWidgets("the export's own page: what can be read can be saved from it all the same", (tester) async {
      final more = await openMore(tester);
      more.shows['GET phone/profile'] = 'damaged';
      await tester.on(MoreRow.export);
      expect([there(said), there(save), there(bring)], [true, false, true]);
      more.next.add('ben.export.unread');
      await tester.on("Export Ben's records");
      await tester.waits();
      await tester.on('Save the file');
      expect(world.saved.length, 1);
    });
  });

  testWidgets("it's the person's whose page it is", (tester) async {
    await openMore(tester, names: ['Ben', 'Ada']);
    await tester.on('Ada');
    await tester.goes('Ways');
    world.more.shows['2 GET phone/changes'] = 'damaged';
    await tester.on(MoreRow.changes);
    await tester.on(save);
    expect(tester.widget<ExportPage>(find.byType(ExportPage)).profile.name, 'Ada');
  });

  group('what the Overview has to tell', () {
    testWidgets('of damage: the way to save what can be read; any other leads nowhere', (tester) async {
      answers('told', 'none.overview', {
        'notices': [
          {'id': 'zone', 'said': 'Your phone is in another time zone.'},
          {'id': 'damaged', 'said': 'Some of it is damaged.'},
        ],
      });
      await openOverview(tester, meds.FakeMeds({'GET overview': 'told'}));
      expect([find.text('Your phone is in another time zone.'), find.text(save)], everyElement(findsOneWidget));
      await tester.on(save);
      expect(find.byType(ExportPage), findsOneWidget);
    });
  });

  group("what the engine says at once of records it can't read", () {
    const told = 'Some of the records on this phone are damaged.';

    testWidgets("the Overview has it itself, so nothing else says it", (tester) async {
      await openMore(tester, as: () => world.damaged = told);
      expect(there(told), isFalse);
    });

    testWidgets('where a reminder led past the Overview: once', (tester) async {
      await openMore(
        tester,
        goes: false,
        as: () {
          world
            ..damaged = told
            ..meds = meds.bensMeds();
          reminders.tap = (profile: 1, at: null);
        },
      );
      expect(find.text(told), findsOneWidget);
      await tester.on('OK');
      reminders
        ..tap = (profile: 1, at: null)
        ..tapped();
      await tester.pumpAndSettle();
      expect(there(told), isFalse);
    });
  });

  group("a backup in the place of what's here", () {
    void picks() => world
      ..fileNames = ['Zoë']
      ..fileKeys = [newKey()];

    /// The last question, which says whose the backup is.
    Future<void> isSure(WidgetTester tester, {String name = 'Zoë'}) async {
      expect(
        [
          there(backupSaid([name])),
          world.replaces,
        ],
        [true, isEmpty],
      );
      await tester.waits();
      await tester.on(yes);
    }

    /// From a tab that's damaged to the page that asks.
    Future<void> asks(WidgetTester tester, {List<String> names = const ['Ben']}) async {
      await openMore(tester, names: names, goes: false, as: () => world.more.shows['GET phone/also'] = 'damaged');
      await tester.goes('Records');
      picks();
      await tester.on(bring);
    }

    testWidgets('the page says that all goes, and its button waits a moment', (tester) async {
      await asks(tester);
      expect(
        there(
          "Everything in Sanguity on this phone is replaced by what's in the backup. Anyone who isn't in the backup is removed "
          "from this phone. It can't be undone.",
        ),
        isTrue,
      );
      expect(there('Schedules and their reminders come back as they were when the backup was made.'), isTrue);
      final before = asker.asked;
      await tester.tap(find.text(replace), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect([asker.asked, world.pickedTo], [before, null]);
      await tester.waits();
      await tester.on(replace);
      await isSure(tester);
      expect(
        [asker.asked, world.pickedTo, world.replaces],
        [
          before + 1,
          '/app/sanguity/tmp/incoming.sanguity',
          [true],
        ],
      );
      expect(
        [greets('Zoë').evaluate().isNotEmpty, find.textContaining('Ben', skipOffstage: false).evaluate()],
        [true, isEmpty],
      );
      expect(tester.place.spot, FrameTab.today);
    });

    for (final answer in [Asked.no, null]) {
      testWidgets("the phone's lock says ${answer ?? 'nothing'}: no file is asked for", (tester) async {
        await asks(tester);
        asker.answer = answer;
        await tester.waits();
        await tester.on(replace);
        expect([find.byType(ReplacePage).evaluate().length, world.pickedTo, world.replaces], [1, null, isEmpty]);
      });
    }

    testWidgets("a yes on a screen of the phone's own counts once the app is back in front, and not before", (
      tester,
    ) async {
      await asks(tester);
      await tester.waits();
      final up = asker.up = Completer();
      await tester.tapOn(find.text(replace), settles: false);
      await appIs(AppLifecycleState.paused);
      up.complete(Asked.yes);
      await tester.pump(const Duration(seconds: 1));
      expect(world.pickedTo, isNull);
      asker.up = null;
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await isSure(tester);
      expect(world.replaces, [true]);
    });

    testWidgets('a yes, and back only much later: locked, and no file is asked for', (tester) async {
      await asks(tester);
      await tester.waits();
      final up = asker.up = Completer();
      await tester.tapOn(find.text(replace), settles: false);
      await appIs(AppLifecycleState.paused);
      up.complete(Asked.yes);
      await tester.pump(const Duration(seconds: 1));
      asker.up = null;
      await app.Taps(tester).locks();
      expect(world.pickedTo, isNull);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect([find.byType(ReplacePage).evaluate().length, world.pickedTo], [1, null]);
      expect(tester.takes(replace), isTrue);
    });

    testWidgets('something else is under way just then: that is said, and nothing is replaced', (tester) async {
      await openMore(tester, goes: false, as: () => world.more.shows['GET phone/also'] = 'damaged');
      picks();
      await tester.goes('Records');
      await tester.goes('Ways');
      await tester.openProfile();
      final says = world.saying = Completer();
      world.more.next.add('ben.name.set');
      await tester.enterText(find.byType(TextField).first, 'Benedict');
      await tester.pumpAndSettle();
      await tester.on('Save'); // and who's there is asked for anew
      await tester.back();
      await tester.on(bring);
      await tester.waits();
      await tester.on(replace);
      expect([there(busySaid), world.pickedTo], [true, null]);
      says.complete();
      await tester.on('OK');
      expect([there(busySaid), there(bring)], [false, true]);
    });

    testWidgets('no file is picked: all as it was', (tester) async {
      await asks(tester);
      world.picks = false;
      await tester.waits();
      await tester.on(replace);
      expect([world.replaces, find.byType(RestoreScreen).evaluate(), there(said)], [isEmpty, isEmpty, true]);
      expect(called('Ben, whose records these are'), findsOne);
    });

    testWidgets("one that can't be used: said, with what's here as it was, and then it's there", (tester) async {
      await asks(tester);
      world.foreign = true;
      await tester.waits();
      await tester.on(replace);
      expect([there('Not a backup.'), saidIn('is as it was')], [true, true]);
      expect(find.text('Ben', skipOffstage: false), findsNothing); // nothing shows under it meanwhile
      await tester.back();
      expect(
        [called('Ben, whose records these are').evaluate().isNotEmpty, world.data!.names],
        [
          true,
          ['Ben'],
        ],
      );
    });

    testWidgets('one with a password', (tester) async {
      await asks(tester);
      world.filePassword = 'three spoons';
      await tester.waits();
      await tester.on(replace);
      await tester.enterText(find.byType(TextField), 'three spoons');
      await tester.on('Open the backup');
      await isSure(tester);
      expect(greets('Zoë').evaluate().isNotEmpty, isTrue);
    });

    testWidgets("what can be read is saved first, of each person", (tester) async {
      await asks(tester, names: ['Ben', 'Ada']);
      expect([there('$save: Ben'), there('$save: Ada')], [true, true]);
      await tester.on('$save: Ada');
      expect(tester.widget<ExportPage>(find.byType(ExportPage)).profile.name, 'Ada');
      await tester.back();
      expect(find.byType(ReplacePage), findsOneWidget);
    });

    testWidgets("records that don't open for damage: the same page, and nothing to save", (tester) async {
      await openMore(tester, as: () => world.opensFail.add('damaged!'));
      expect([there(damagedSaid), there('Try again'), there('I have a backup')], [true, true, false]);
      expect(saidIn('install it again'), isFalse);
      picks();
      await tester.on(bring);
      expect(there(save), isFalse);
      await tester.waits();
      await tester.on(replace);
      await isSure(tester);
      expect(
        [world.replaces, greets('Zoë').evaluate().isNotEmpty],
        [
          [true],
          true,
        ],
      );
    });

    testWidgets("left there: the same screen, and Try again opens what's here", (tester) async {
      await openMore(tester, as: () => world.opensFail.add('damaged!'));
      await tester.on(bring);
      await tester.back();
      await tester.on('Try again');
      expect([greets('Ben').evaluate().isNotEmpty, world.replaces], [true, isEmpty]);
    });

    testWidgets('from Backups, where nothing is damaged: a backup of what is here first, not what can still be read', (
      tester,
    ) async {
      await openMore(tester);
      picks();
      await tester.on('Backups');
      await tester.on(bring);
      expect([there(save), saidIn('make a backup of it first')], [false, true]);
      await tester.back();
      expect([there('Make a backup'), world.replaces, world.pickedTo], [true, isEmpty, null]);
      await tester.on(bring);
      await tester.waits();
      await tester.on(replace);
      await isSure(tester);
      expect(
        [greets('Zoë').evaluate().isNotEmpty, world.replaces],
        [
          true,
          [true],
        ],
      );
    });

    testWidgets("from nowhere else: a key that's gone or not given, any other failure", (tester) async {
      for (final other in <void Function()>[
        () => world.keys = KeyUnreadable(),
        () => world.keys = KeyThere([newKey()]),
        () => world.opensFail.add('failed!'),
      ]) {
        await openMore(tester, as: other);
        expect([there(bring), find.byType(NavigationBar).evaluate()], [false, isEmpty]);
      }
    });

    everyoneCanUse(
      'The page that asks',
      last: replace,
      show: (tester) async {
        await asks(tester, names: ['Ben', 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger']);
        await tester.waits();
      },
    );
  });
}
