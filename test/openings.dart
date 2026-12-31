import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide LockState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/example.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_world.dart';

// The app's openings on a phone, for opening_test.dart and opening_stops_test.dart.

late World world;
late FakeAsker asker;
late Lock lock;
late Opening opening;
final openings = <Opening>[], locks = <Lock>[];

/// The app's folder on the phone.
late Directory folder;
Example newExample() => Example(folder.path, () => DateTime(2026, 12, 31));
final key = newKey(), other = newKey(), old = newKey();

/// Before the tests: each has a new phone.
void eachOnANewPhone() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    await appIs(AppLifecycleState.resumed);
    world = World();
    folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    asker = FakeAsker();
  });
  tearDown(() {
    for (final one in openings) {
      one.dispose();
    }
    openings.clear();
    for (final one in locks) {
      one.dispose();
    }
    locks.clear();
    folder.deleteSync(recursive: true);
  });
}

/// Opens the app, in a process of its own if it ran before.
Future<Stage> opens() async {
  if (openings.isNotEmpty) world.restart();
  locks.add(lock = Lock(asker, world.sinceStart, noFile));
  openings.add(opening = Opening(world.engine, world, lock, newExample()));
  unawaited(opening.begin());
  await pumpEventQueue();
  return opening.stage;
}

/// Whether the last [usesBackup] said that the backup was brought back; null if it threw.
bool? brought;

/// What the call threw, for the person to read; null when it came to an end.
Future<String?> usesBackup([String? password]) async {
  String? said;
  brought = null;
  unawaited(
    opening
        .useBackup(password)
        .then(
          (it) => brought = it,
          onError: (Object e) => said = switch (e) {
            EngineRefused() => e.said,
            PhoneFailed() => e.said,
            _ => throw e,
          },
        ),
  );
  await pumpEventQueue();
  return said;
}

Future<String?> starts([String name = 'Zoë']) async {
  String? refused;
  unawaited(opening.start(name).then((said) => refused = said));
  await pumpEventQueue();
  return refused;
}

Future<Stage> triesAgain() async {
  unawaited(opening.tryAgain());
  await pumpEventQueue();
  return opening.stage;
}

List<String>? kept() => switch (world.keys) {
  KeyThere(:final keys) => keys,
  _ => null,
};
int keeps() => world.log.where((step) => step.startsWith('keep ')).length;
TypeMatcher<Home> home(List<String> names) => isA<Home>().having((home) => home.names, 'names', names);
Matcher couldnt(String said, {bool backup = false}) => isA<CouldntOpen>()
    .having((stage) => stage.said, 'said', said)
    .having((stage) => stage.takesBackup, 'takesBackup', backup);

/// Records with the key they need, or what the phone says instead.
void holds(List<String> names, {KeyRead? read}) {
  world.data = Kept(key, [...names]);
  world.keys = read ?? KeyThere([key]);
}
