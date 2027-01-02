import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/scanning.dart';
import 'package:sanguity_app/screens/adding/paper_fields.dart' show noDaySaid, whichDaySaid;
import 'package:sanguity_app/screens/documents/document_page.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/pages_screen.dart';
import 'package:sanguity_app/screens/question.dart';
import 'package:sanguity_app/screens/scan_screen.dart';

import 'adding_app.dart';
import 'fake_asker.dart';
import 'fake_documents.dart';
import 'fake_scans.dart';
import 'may_be_saved.dart';
import 'scan_app.dart';
import 'small_phone.dart';
import 'ways.dart';

/// Opened again after it ended with a page that wasn't saved: the notice of that is up.
Future<Directory> _left(WidgetTester tester) async {
  await openAdding(tester);
  await tester.hasPages(1);
  await openAgain(tester);
  await tester.pumpAndSettle();
  expect(find.text(goneSaid), findsOneWidget);
  return folder;
}

void main() {
  testWidgets('nothing asks for the camera before "Scan a page" is tapped', (tester) async {
    await openAdding(tester);
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(cameras.made, isEmpty);
    await tester.tap(way('A paper'));
    await tester.moves();
    expect(cameras.on, 1);
    expect(find.text('Hold the page inside the frame'), findsOneWidget);
  });

  testWidgets('one page, its title and the date on it, saved and opened', (tester) async {
    final id = recordedScans['saved']!['answer']['doc'] as String;
    await openAdding(
      tester,
      as: () =>
          world.documents = FakeDocuments(const [])
            ..more['1 GET documents/$id'] = (200, recordedScans['unreadable']!['answer']),
    );
    await tester.hasPages(1);
    expect(cameras.on, 0);
    // (the frame is a sheet of paper in the middle of what the camera sees)
    final part = world.cuts.single;
    expect([part.center.dx, part.center.dy], [closeTo(.5, .001), closeTo(.5, .001)]);
    expect(part.height * 1273 / (part.width * 900), closeTo(1.414, .001));

    await tester.enterText(find.byType(TextField), 'Referral letter');
    expect(find.text("Not set"), findsOneWidget);
    await tester.tapOn(find.text('The date on the paper'));
    await tester.tapOn(find.text('OK'));
    expect(find.text("Not set"), findsNothing);
    await tester.tapOn(find.text('Clear the date'));
    expect(find.text("Not set"), findsOneWidget);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    expect(world.scans.sent.single, {'title': 'Referral letter', 'day': null, 'pages': 1});
    expect(find.text('Referral letter'), findsOneWidget);
    expect(kept(), isEmpty);

    // Nothing could be read in it: it's kept all the same, and its page says so
    await tester.tap(find.text('See it'));
    await tester.moves();
    expect(find.byType(PagesScreen), findsNothing);
    expect(find.descendant(of: find.byType(DocumentPage), matching: find.text('Referral letter')), findsWidgets);
    expect(find.text(recordedScans['unreadable']!['answer']['words_said'] as String), findsOneWidget);
    await tester.back();
    expect(find.text('Today'), findsWidgets);
  });

  testWidgets('saved without a day: it asks for it, and only once', (tester) async {
    await openAdding(tester, as: () => world.scans.comes.add('full'));
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    expect(find.text(whichDaySaid), findsOneWidget);
    await tester.binding.handlePopRoute(); // neither: it isn't saved
    await tester.pumpAndSettle();
    expect(world.scans.sent, isEmpty);
    await tester.tapOn(find.text('Save'));
    await tester.tapOn(find.text('Choose the date'));
    await tester.tapOn(find.text('Cancel'));
    expect(world.scans.sent, isEmpty);
    await tester.tapOn(find.text('Save'));
    await tester.tapOn(find.text(noDaySaid));
    expect(world.scans.sent.single['day'], isNull);
    await tester.tapOn(find.text('Save'));
    expect(find.text(whichDaySaid), findsNothing);
    expect(world.scans.sent, hasLength(2));
  });

  testWidgets('saved without a day, and the day that is chosen then goes with it', (tester) async {
    await openAdding(tester);
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    await tester.tapOn(find.text('Choose the date'));
    await tester.tapOn(find.text('OK'));
    expect(world.scans.sent.single['day'], isNotNull);
  });

  testWidgets('five pages: one again, turned, deleted and moved, by the names a screen reader has for them', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openAdding(tester);
    await tester.scans();
    expect(find.bySemanticsLabel('Take photo, page 1'), findsOneWidget);
    await tester.takes();
    expect(find.bySemanticsLabel('Take photo, page 2'), findsOneWidget);
    expect(find.bySemanticsLabel('1 page'), findsOneWidget);
    await tester.takes(3);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.addsPage();
    expect(find.bySemanticsLabel('Take photo, page 5'), findsOneWidget);
    await tester.takes();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(numbers(tester), [1, 2, 3, 4, 5]);

    await tester.pressed('Take again, page 2');
    expect(find.bySemanticsLabel('Take photo, page 2'), findsOneWidget);
    await tester.takes(); // and it's back by itself
    expect(find.byType(ScanScreen), findsNothing);
    expect(numbers(tester), [1, 6, 3, 4, 5]);
    await tester.pressed('Turn, page 2');
    await tester.pressed('Move up, page 2');
    expect(numbers(tester), [6, 1, 3, 4, 5]);
    await tester.pressed('Delete, page 3');
    await tester.tapOn(find.text('Cancel'));
    expect(numbers(tester), [6, 1, 3, 4, 5]);
    await tester.pressed('Delete, page 3');
    await tester.tapOn(find.text('Delete').last);
    expect(numbers(tester), [6, 1, 4, 5]);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    expect(world.scans.found.single, [6, 1, 4, 5]);
    expect(find.text('Scan of 5 pages'), findsOneWidget); // (the recorded answer's own words)
    semantics.dispose();
  });

  testWidgets('Back from the camera keeps the pages, and Back from them asks before it throws them away', (
    tester,
  ) async {
    await openAdding(tester);
    await tester.scans();
    await tester.takes(2);
    await tester.back();
    expect(find.text('2 pages'), findsWidgets);
    await tester.back();
    expect(find.text('Throw these 2 pages away?'), findsOneWidget);
    await tester.tapOn(find.text('Cancel'));
    expect(find.text('2 pages'), findsWidgets);
    expect(kept(), hasLength(2));
    await tester.back();
    await tester.tapOn(find.text('Throw away'));
    expect(find.byType(PagesScreen), findsNothing);
    expect([kept(), world.scans.done], [isEmpty, 1]);
  });

  testWidgets('Back from the camera without a page leaves nothing to ask about', (tester) async {
    await openAdding(tester);
    await tester.scans();
    await tester.back();
    expect(find.byType(PagesScreen), findsNothing);
    expect([cameras.on, world.scans.done], [0, 0]);
  });

  testWidgets('the camera refused: a plain sentence, the way to the settings, and a file instead', (tester) async {
    await openAdding(tester, as: () => cameras.fails = CameraOff());
    await tester.scans();
    expect(find.text(cameraOffSaid), findsOneWidget);
    await tester.tapOn(find.text("Open the phone's settings"));
    expect(world.settingsOpened, 1);
    world.settingsFail = true;
    await tester.tapOn(find.text("Open the phone's settings"));
    expect(find.text(settingsSaid), findsOneWidget);
    cameras.fails = null; // allowed there
    await tester.tap(find.text('Try again'));
    await tester.moves();
    expect(cameras.on, 1);
    await tester.back();

    cameras.fails = CameraOff();
    await tester.scans();
    world.toAdd = ['MyChart.zip'];
    await tester.tap(find.text('Add a photo or a file'));
    await tester.moves();
    expect(find.text('Reading MyChart.zip'), findsOneWidget);
    expect(find.byType(PagesScreen), findsNothing);
  });

  group("allowed in the phone's settings meanwhile, it looks again by itself:", () {
    testWidgets('the camera is there', (tester) async {
      await openAdding(tester, as: () => cameras.fails = CameraOff());
      await tester.scans();
      cameras.fails = null;
      await tester.goesAway(const Duration(seconds: 20));
      expect([find.byType(ScanScreen).evaluate().length, cameras.on], [1, 1]);
    });

    testWidgets('only once it is unlocked', (tester) async {
      await openAdding(tester, as: () => cameras.fails = CameraOff());
      await tester.scans();
      cameras.fails = null;
      asker.answer = Asked.no;
      await tester.goesAway(const Duration(minutes: 3));
      expect([find.byType(ScanScreen, skipOffstage: false).evaluate(), cameras.on], [isEmpty, 0]);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect([find.byType(ScanScreen).evaluate().length, cameras.on], [1, 1]);
    });

    testWidgets('for the page that was to be taken again', (tester) async {
      await openAdding(tester);
      await tester.hasPages(2);
      final before = numbers(tester);
      cameras.fails = CameraOff();
      await tester.pressed('Take again, page 1');
      expect(find.text(cameraOffSaid), findsOneWidget);
      cameras.fails = null;
      await tester.goesAway(const Duration(seconds: 20));
      await tester.takes();
      expect(find.byType(ScanScreen), findsNothing);
      expect(
        [numbers(tester).length, numbers(tester).first == before.first, numbers(tester).last],
        [2, false, before.last],
      );
    });

    testWidgets('still not allowed: it says so as before, and asks once for each return', (tester) async {
      await openAdding(tester, as: () => cameras.fails = CameraOff());
      await tester.scans();
      final asked = cameras.made.length;
      await tester.goesAway(const Duration(seconds: 20));
      expect([find.text(cameraOffSaid).evaluate().length, cameras.made.length - asked], [1, 1]);
      // Only covered by something of the phone's, as its own question about the camera
      await appIs(AppLifecycleState.inactive);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      expect(cameras.made.length - asked, 1);
    });

    testWidgets('not for a camera that broke, which no setting mends', (tester) async {
      await openAdding(tester, as: () => cameras.fails = PhoneFailed(cameraSaid));
      await tester.scans();
      final asked = cameras.made.length;
      await tester.goesAway(const Duration(seconds: 20));
      expect([find.text(cameraSaid).evaluate().length, cameras.made.length], [1, asked]);
    });
  });

  testWidgets('the camera taken away once there are pages: they stay, and can be saved', (tester) async {
    await openAdding(tester);
    await tester.hasPages(1);
    cameras.fails = CameraOff();
    await tester.addsPage();
    // At the top, which it goes to, and not over the pages: only Save stays at the bottom
    expect(find.text(cameraOffSaid).hitTestable(), findsOneWidget);
    expect(find.text("Open the phone's settings"), findsOneWidget);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    expect(world.scans.found.single, [1]);
  });

  testWidgets('a camera that breaks, a picture that does not come out, and no light: each in words', (tester) async {
    await openAdding(tester, as: () => cameras.fails = PhoneFailed(cameraSaid));
    await tester.scans();
    expect(find.text(cameraSaid), findsOneWidget);
    expect(find.text("Open the phone's settings"), findsNothing);
    cameras
      ..fails = null
      ..noPhoto = cameras.noLight = true;
    await tester.tap(find.text('Try again'));
    await tester.moves();
    await tester.takes();
    expect(find.text(photoSaid), findsOneWidget);
    await tester.tap(find.byTooltip('Turn the light on'));
    await tester.moves();
    expect(find.text(noLightSaid), findsOneWidget);
    cameras
      ..noPhoto = false
      ..noLight = false;
    await tester.takes();
    expect(find.text('Hold the page inside the frame'), findsOneWidget);
    await tester.tap(find.byTooltip('Turn the light on'));
    await tester.moves();
    await tester.tap(find.byTooltip('Turn the light off'));
    await tester.moves();
    expect(cameras.lights, [true, false]);
  });

  testWidgets(
    'locked in the middle of several pages: the camera is off, nothing is drawn, and they are there after it',
    (tester) async {
      await openAdding(tester);
      await tester.scans();
      await tester.takes(2);
      asker.answer = Asked.no;
      await tester.goesAway(const Duration(hours: 1));
      expect([lock.state, cameras.on], [LockState.locked, 0]);
      expect(find.byType(Image).hitTestable(), findsNothing);
      expect(kept(), hasLength(2));
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.moves();
      expect(cameras.on, 1);
      await tester.takes();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(numbers(tester), [1, 2, 3]);
      // Away for a moment: it isn't locked, but the camera isn't on while nobody looks
      await tester.addsPage();
      await tester.moves();
      await appIs(AppLifecycleState.paused);
      await tester.pump();
      expect(cameras.on, 0);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      expect(cameras.on, 1);
    },
  );

  testWidgets('after the app ended the pages are gone, and it says so once', (tester) async {
    await openAdding(tester);
    await tester.hasPages(2);
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.text(goneSaid), findsOneWidget);
    expect(kept(), isEmpty);
    await tester.tapOn(find.text('OK'));
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.text(goneSaid), findsNothing);
  });

  testWidgets('a reminder tapped over that notice leaves it unread: it comes again, until OK or a tap beside it', (
    tester,
  ) async {
    final note = File('${(await _left(tester)).path}/scan-lost');
    reminderPhone
      ..tap = (profile: 1, at: null)
      ..tapped();
    await tester.pumpAndSettle();
    expect(tester.place.spot, RecordsPage.meds);
    expect(find.text(goneSaid), findsOneWidget);
    expect(note.existsSync(), isTrue);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text(goneSaid), findsNothing);
    expect(note.existsSync(), isFalse);
  });

  testWidgets('the person it was for is gone when the records open anew: it says that the pages were not saved', (
    tester,
  ) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    await tester.hasPages(2);
    world.data!.ids = [2];
    world.data!.names.removeAt(0);
    world
      ..openKey = null
      ..tellAgain();
    await tester.moves();
    expect(find.byType(PagesScreen), findsNothing);
    expect(find.text("The pages you scanned weren't saved"), findsOneWidget);
    expect(kept(), isEmpty);
  });

  testWidgets('what the engine says of a scan it does not take, and the pages are still there', (tester) async {
    await openAdding(tester, as: () => world.scans.comes.addAll(['full', 'lost!']));
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    expect(find.text(recordedScans['full']!['answer']['detail'] as String), findsOneWidget);
    expect(numbers(tester), [1]);
    // Its answer got lost, but it took the pages: there's no number to open it by
    await tester.tapOn(find.text('Save'));
    expect(find.text('Saved'), findsWidgets);
    expect(find.text('See it'), findsNothing);
    await tester.tapOn(find.text('Done'));
    expect(find.byType(PagesScreen), findsNothing);
  });

  testWidgets("one that may be saved: the engine's words, and leaving it does not say that it isn't", (tester) async {
    await openAdding(tester, as: () => world.scans.comes.add(FakeScans.maybe));
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    expect(find.text(maybeSaid), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.moves();
    expect(find.text('Throw this page away?'), findsOneWidget);
    expect(find.textContaining('This scan may be saved.'), findsOneWidget);
    expect(find.text("It isn't saved yet."), findsNothing);
  });

  testWidgets("one that may be saved, and is here already: only that is said, and leaving asks nothing", (
    tester,
  ) async {
    await openAdding(tester, as: () => world.scans.comes.addAll([FakeScans.maybe, 'again']));
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    await tester.tapOn(find.text('Save'));
    expect([find.text(maybeSaid).evaluate(), find.text(hereAlreadySaid).evaluate().length], [isEmpty, 1]);
    await tester.binding.handlePopRoute();
    await tester.moves();
    expect([find.byType(Question).evaluate(), find.byType(PagesScreen).evaluate()], [isEmpty, isEmpty]);
  });

  testWidgets('one that may be saved, and its page is turned: it still says so, and asks before it saves another', (
    tester,
  ) async {
    await openAdding(tester, as: () => world.scans.comes.add(FakeScans.maybe));
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    await tester.pressed('Turn, page 1');
    expect(find.text(maybeSaid, skipOffstage: false), findsOneWidget);
    await tester.tapOn(find.text('Save'));
    expect(find.text(againAsked), findsOneWidget);
    await tester.tapOn(find.text('Cancel'));
    expect(world.scans.sent, hasLength(1));
    await tester.tapOn(find.text('Save'));
    await tester.tapOn(find.text(again));
    expect(world.scans.sent, hasLength(2));
    expect(find.text('Saved'), findsWidgets);
  });

  testWidgets('its person gone as the records open anew, after one that may be saved: it says so', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada'], as: () => world.scans.comes.add(FakeScans.maybe));
    await tester.hasPages(1);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    world.data!.ids = [2];
    world.data!.names.removeAt(0);
    world
      ..openKey = null
      ..tellAgain();
    await tester.moves();
    expect(find.text('The pages you scanned may not have been saved'), findsOneWidget);
  });

  testWidgets("while it's being saved nothing can be changed, and Back waits", (tester) async {
    await openAdding(tester);
    await tester.hasPages(2);
    world.scans.saving = Completer();
    await tester.tap(find.text('Save'));
    await tester.undated();
    await tester.moves();
    expect(find.text('Saving…'), findsOneWidget);
    await tester.tap(saying('Delete, page 1').first, warnIfMissed: false);
    await tester.binding.handlePopRoute();
    await tester.moves();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(PagesScreen), findsOneWidget);
    world.scans.saving!.complete();
    await tester.moves();
    expect(find.text('See it'), findsOneWidget);
  });

  testWidgets('it is for the person whose records were open, and says so', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    await tester.hasPages(1);
    expect(find.descendant(of: find.byType(PagesScreen), matching: find.textContaining('Ben')), findsWidgets);
    await tester.tapOn(find.text('Save'));
    await tester.undated();
    expect(find.textContaining("In Ben's papers now."), findsOneWidget);
  });

  testWidgets("an iPhone's own page: its pages, one of them again, and hidden while it's locked", (tester) async {
    final up = Completer<List<Uint8List>?>();
    await openAdding(
      tester,
      as: () => world
        ..scansItself = true
        ..scanned.addAll([
          up,
          <Uint8List>[photoOf(9)],
          null,
        ]),
    );
    await tester.scans();
    expect([world.scansAsked, cameras.made], [1, isEmpty]);
    asker.answer = Asked.no;
    await tester.goesAway(const Duration(hours: 1));
    expect(world.isHidden, isTrue);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.moves();
    expect(world.isHidden, isFalse);
    up.complete([photoOf(1), photoOf(2)]);
    await tester.pumpAndSettle();
    await tester.pressed('Take again, page 1');
    expect(numbers(tester), [9, 2]);
    await tester.addsPage();
    expect(numbers(tester), [9, 2]);
  });

  group("a reminder tapped while the iPhone's own page is open", () {
    late Completer<List<Uint8List>?> up;
    Future<void> tapped(WidgetTester tester) async {
      up = Completer();
      await openAdding(
        tester,
        as: () => world
          ..scansItself = true
          ..scanned.add(up),
      );
      await tester.scans();
      reminderPhone
        ..tap = (profile: 1, at: null)
        ..tapped();
      await tester.moves();
      expect(find.byType(PagesScreen), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    }

    testWidgets('waits, and the pages stay', (tester) async {
      await tapped(tester);
      up.complete([photoOf(1), photoOf(2)]);
      await tester.pumpAndSettle();
      expect(numbers(tester), [1, 2]);
      expect(find.text('Throw these 2 pages away?'), findsOneWidget);
      await tester.tapOn(find.text('Cancel'));
      expect(numbers(tester), [1, 2]);
      await tester.tapOn(find.text('Save'));
      await tester.undated();
      expect(world.scans.found.single, [1, 2]);
    });

    testWidgets('opens its page once that was left without any', (tester) async {
      await tapped(tester);
      up.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(PagesScreen), findsNothing);
      expect(tester.place.spot, RecordsPage.meds);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('opens its page once that broke, and says so', (tester) async {
      await tapped(tester);
      up.completeError(PhoneFailed(noRoomForPhotoSaid));
      await tester.pumpAndSettle();
      expect(find.byType(PagesScreen), findsNothing);
      expect(find.text(noRoomForPhotoSaid), findsOneWidget);
    });
  });

  testWidgets("its person gone while the iPhone's own page is open: said once, and the pages go", (tester) async {
    final up = Completer<List<Uint8List>?>();
    await openAdding(
      tester,
      names: ['Ben', 'Ada'],
      as: () => world
        ..scansItself = true
        ..scanned.add(up),
    );
    await tester.scans();
    world.data!.ids = [2];
    world.data!.names.removeAt(0);
    world
      ..openKey = null
      ..tellAgain();
    await tester.moves();
    expect(find.text("The pages you scanned weren't saved"), findsOneWidget);
    up.complete([photoOf(1)]);
    await tester.moves();
    await tester.tapOn(find.text('OK'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(kept(), isEmpty);
  });

  testWidgets('a photo still being made as the person leaves: it says that it was not kept', (tester) async {
    await openAdding(tester);
    await tester.scans();
    world.cutting = Completer();
    await tester.takes();
    await tester.back();
    expect(find.byType(PagesScreen), findsNothing);
    world.cutting!.complete();
    await tester.pumpAndSettle();
    expect(find.text(notKeptSaid), findsOneWidget);
    expect(kept(), isEmpty);
  });

  testWidgets("a phone that's full says so where the camera's own photo fails, and the keyboard learns no title", (
    tester,
  ) async {
    await openAdding(tester);
    await tester.scans();
    await tester.takes();
    cameras.noPhoto = true;
    world.roomForPage = false;
    File('${cameras.folder}/CameraX1.jpg').writeAsBytesSync([1]);
    await tester.takes();
    expect(find.text(noRoomForPhotoSaid), findsOneWidget);
    expect(File('${cameras.folder}/CameraX1.jpg').existsSync(), isFalse);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final title = tester.widget<TextField>(find.byType(TextField));
    expect([title.enableIMEPersonalizedLearning, title.autofillHints], [false, null]);
  });

  testWidgets('for a screen reader the camera says what was taken, and a page says which one it is', (tester) async {
    final semantics = tester.ensureSemantics();
    await openAdding(tester);
    await tester.hasPages(2);
    expect(find.bySemanticsLabel('How page 1 came out'), findsOneWidget);
    expect(tester.getSemantics(saying('Move up, page 1')), isNot(matchesSemantics(hasTapAction: true)));
    expect(
      tester.takeAnnouncements().map((it) => it.message),
      containsAllInOrder(['Page 1 is there', 'Page 2 is there']),
    );
    semantics.dispose();
  });

  testWidgets('with large letters a long title is all in sight, and one line', (tester) async {
    smallPhone(tester, text: 2);
    await openAdding(tester);
    await tester.hasPages(1);
    final title = find.byType(TextField), low = tester.getSize(title).height;
    await tester.enterText(title, 'Letter of the outpatient clinic\nabout the left knee');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(title).controller!.text, isNot(contains('\n')));
    expect(tester.getSize(title).height, greaterThan(low * 1.5));
  });

  for (final (name, pages) in [('one page', 1), ('several pages', 3)]) {
    everyoneCanUse(
      '$name of a scan',
      last: 'Add a page',
      show: (tester) async {
        await openAdding(tester);
        await tester.hasPages(pages);
        await tester.enterText(
          find.byType(TextField),
          'A letter with a very long title, of the clinic to the practice',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.toTheEnd();
      },
    );
  }
  everyoneCanUse(
    'the camera refused',
    last: "Open the phone's settings",
    show: (tester) async {
      await openAdding(tester, as: () => cameras.fails = CameraOff());
      await tester.scans();
    },
  );
  everyoneCanUse(
    'a scan that is saved',
    last: 'See it',
    show: (tester) async {
      await openAdding(tester);
      await tester.hasPages(1);
      await tester.tapOn(find.text('Save'));
      await tester.undated();
    },
  );

  for (final size in const [Size(360, 640), Size(640, 360)]) {
    testWidgets(
      'the camera at ${size.width.round()} by ${size.height.round()}, text at 200%: it fits and can be tapped',
      (tester) async {
        final semantics = tester.ensureSemantics();
        smallPhone(tester, text: 2);
        tester.view.physicalSize = size;
        await openAdding(tester);
        await tester.scans();
        await tester.takes(2);
        expect(tester.takeException(), isNull);
        expect(await tooSmall(tester), isEmpty);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      },
    );
  }
}
