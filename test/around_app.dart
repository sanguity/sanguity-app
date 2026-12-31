import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/reminders.dart' show Allowed;
import 'package:sanguity_app/screens/made_up.dart';
import 'package:sanguity_app/screens/welcome_screen.dart' show lookAroundSaid;

import 'fake_asker.dart';
import 'fake_example.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'ways.dart';

// The whole app on a new phone, for the tests and pictures of the made-up records.

late World world;
late FakeAsker asker;
late FakeReminderPhone reminders;
late Lock lock;

/// The app's folder on the phone.
late Directory folder;

/// A phone the app was never on.
Future<void> aNewPhone() async {
  await appIs(AppLifecycleState.resumed);
  asker = FakeAsker();
  reminders = FakeReminderPhone()..answer = Allowed.notAsked;
  final its = folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
  addTearDown(() => its.deleteSync(recursive: true));
  world = World()..home = folder.path;
}

/// Words on the band over every page.
Finder band(String said) => find.descendant(of: find.byType(MadeUpAround), matching: find.text(said)).first;

extension Around on WidgetTester {
  Future<void> opens() async {
    lock = newLock(asker, world.sinceStart);
    await pumpWidget(
      SanguityApp(
        key: UniqueKey(),
        open: world.engine,
        phone: world,
        lock: lock,
        folder: folder.path,
        cache: '/nowhere',
        reminders: reminders,
        now: () => DateTime(2026, 12, 11, 9),
      ),
    );
    await pumpAndSettle();
  }

  Future<void> tapsOn(Finder what) async {
    await ensureVisible(what);
    await pumpAndSettle();
    await tap(what);
    await pumpAndSettle();
  }

  /// The app, with the made-up records there.
  Future<void> looksAround() async {
    playsExample(world);
    await opens();
    await tapsOn(find.text(lookAroundSaid));
  }
}

final aroundPictures = <String, Future<void> Function(WidgetTester)>{
  'around-first-page': (tester) async {
    await aNewPhone();
    await tester.opens();
  },
  'around-making': (tester) async {
    await aNewPhone();
    playsExample(world);
    world.imports!.holds['GET jobs/1/review'] = Completer(); // for as long as the picture takes
    await tester.opens();
    await tester.ensureVisible(find.text(lookAroundSaid));
    await tester.pumpAndSettle();
    await tester.tap(find.text(lookAroundSaid));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  },
  'around-not-made': (tester) async {
    await aNewPhone();
    playsExample(world);
    world.imports!.says['POST phone/add'] = 'lost';
    await tester.opens();
    await tester.tapsOn(find.text(lookAroundSaid));
  },
  'around-today': (tester) async {
    await aNewPhone();
    await tester.looksAround();
  },
  'around-medicine': (tester) async {
    await aNewPhone();
    await tester.looksAround();
    await tester.goes('Medicines');
    await tester.tapsOn(find.text('Lisinopril 10 mg').last);
  },
  'around-sheet': (tester) async {
    await aNewPhone();
    await tester.looksAround();
    await tester.tapsOn(plus);
  },
  'around-refused': (tester) async {
    await aNewPhone();
    await tester.looksAround();
    world.noRemoving = (500, {'detail': stillThereSaid});
    await tester.tapsOn(band(startOwnSaid));
  },
};
