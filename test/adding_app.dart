import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/screens/adding/paper_fields.dart' show noDaySaid, whichDaySaid;
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_adding.dart';
import 'fake_asker.dart';
import 'fake_reminder_phone.dart';
import 'fake_scans.dart';
import 'fake_world.dart';
import 'small_phone.dart';
import 'timeline_app.dart';
import 'ways.dart';

export 'timeline_app.dart' show Taps, asker, called, lock, world;

// The whole app, for the tests of files on their way in.

/// The app's folder on the phone.
late Directory folder;

/// The phone's cameras, which leave their photos in the folder it may empty.
late FakeCameras cameras;
FakeAdding get adding => world.imports!;

/// The phone's side of the reminders.
late FakeReminderPhone reminderPhone;

/// A new phone with these people's records, and [says] of the engine.
Future<void> openAdding(
  WidgetTester tester, {
  List<String> names = const ['Ben'],
  FakeAdding? says,
  void Function()? as,
}) async {
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  final its = folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
  addTearDown(() => its.deleteSync(recursive: true));
  world = World()
    ..home = folder.path
    ..data = Kept(key, [...names])
    ..keys = KeyThere([key])
    ..imports = says ?? FakeAdding();
  asker = FakeAsker();
  newCameras();
  as?.call();
  await openAgain(tester, restarts: false);
}

/// The cameras of a phone whose [world] and [folder] are new.
void newCameras() {
  world.scans.home = folder.path;
  cameras = FakeCameras('${folder.path}/cache');
  Directory(cameras.folder).createSync();
}

/// The app opened on the same phone; its process was ended before, unless it only lost its screen.
Future<void> openAgain(WidgetTester tester, {bool restarts = true}) async {
  await tester.pumpWidget(const SizedBox());
  if (restarts) world.restart();
  lock = newLock(asker, world.sinceStart);
  await tester.pumpWidget(
    SanguityApp(
      key: UniqueKey(),
      open: world.engine,
      phone: world,
      lock: lock,
      folder: folder.path,
      cache: cameras.folder,
      newProcess: restarts,
      reminders: reminderPhone = FakeReminderPhone(),
      camera: cameras.call,
    ),
  );
  await tester.moves();
}

extension AddTaps on WidgetTester {
  /// "+", "A file", and what's chosen there.
  Future<void> pickFile([List<String> names = const ['MyChart.zip']]) async {
    world.toAdd = names;
    await tap(plus);
    await pumpAndSettle();
    await tap(way('A file'));
    await moves();
  }

  /// The next time the engine is asked how far it is.
  Future<void> nextLook() async {
    await pump(const Duration(seconds: 3));
    await moves();
  }

  /// A file as far as its review, which takes taps by then.
  Future<void> toReview([Object? as]) async {
    final review = as ?? stops('mychart.review');
    adding.says['GET jobs/1/review'] = review;
    await pickFile();
    await later();
  }

  /// The files name somebody else, and they're Ben's all the same.
  Future<void> saysTheyreBens() async {
    await pump(const Duration(seconds: 1)); // the question takes no tap at first
    await pushes("Add to Ben's records");
  }

  /// Another app sends these, and the question whose they are is up and takes taps.
  Future<void> sends(List<String> names) async {
    world.send(names);
    await asks();
  }

  /// The question about files is up, and takes taps.
  Future<void> asks() async {
    await pumpAndSettle();
    await later();
  }

  /// The engine is opened anew, and has these people then.
  Future<void> people(List<String> names) async {
    world
      ..data = Kept(world.data!.key, names)
      ..openKey = null
      ..tellAgain();
    await moves();
  }

  /// Asked for the day of the paper that's to be saved: they don't know it.
  Future<void> undated() async {
    await pumpAndSettle();
    expect(find.text(whichDaySaid), findsOneWidget);
    await tap(find.text(noDaySaid));
    await pump(const Duration(milliseconds: 400));
    await moves();
  }

  /// A tap, where something may go round and round.
  Future<void> pushes(String said) async {
    await ensureVisible(find.text(said).last);
    await pump();
    await reads(find.text(said).last);
    await tap(find.text(said).last);
    await moves();
  }
}
