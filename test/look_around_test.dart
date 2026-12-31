import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/example.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_adding.dart' show FakeAdding;
import 'fake_example.dart';
import 'fake_world.dart';
import 'openings.dart';

final example = isA<Home>()
    .having((it) => it.names, 'names', ['Example'])
    .having((it) => it.isExample, 'isExample', isTrue);
final ordinary = isA<Home>()
    .having((it) => it.names, 'names', ['Example'])
    .having((it) => it.isExample, 'isExample', isFalse);

void main() {
  eachOnANewPhone();

  Future<void> looksAround() async {
    unawaited(opening.lookAround());
    await pumpEventQueue();
  }

  Future<void> leaves() async {
    unawaited(opening.leaveExample().catchError((Object _) {}));
    await pumpEventQueue();
  }

  /// The made-up records, on a new phone.
  Future<void> made() async {
    playsExample(world);
    await opens();
    await looksAround();
    expect(opening.stage, example);
  }

  int removals() => world.log.where(RegExp(r'^/api/profiles/\d+\?$').hasMatch).length;

  test('they are made by one tap, with a key that is kept, and are there at the next opening', () async {
    playsExample(world);
    await opens();
    final stages = <Type>[];
    opening.addListener(() => stages.add(opening.stage.runtimeType));
    await looksAround();
    expect([opening.stage, stages], [example, [MakingUp, Home]]);
    expect(kept(), [world.data!.key]);
    expect(keptOf(folder), '{"profile":1}');
    final asked = world.imports!.asked;
    expect([for (final ask in asked) ask.what], [
      'POST phone/add', 'GET jobs/1/review', 'POST jobs/1/add', //
    ]);
    expect(asked.first.body, {
      'names': ['Made-up records.zip'],
    });
    final line = world.meds!.changes.single;
    expect(line.what, 'POST medications/78c50fa41383eee7/schedule');
    expect(line.body, {
      'times': [
        {'at': '08:00', 'amount': '1', 'unit': 'tablet'},
      ],
      'days': ['mo', 'tu', 'we', 'th', 'fr', 'sa', 'su'],
      'from': '2026-12-11',
      'until': null,
      'asneeded': false,
      'usual': null,
      'on': false,
    });
    expect(Directory('${folder.path}/sanguity/tmp/adding').existsSync(), isFalse);
    expect(await opens(), example);
  });

  test('two taps make one person, and two to start with your own remove one', () async {
    playsExample(world);
    await opens();
    unawaited(opening.lookAround());
    unawaited(opening.lookAround());
    unawaited(opening.start('Zoë'));
    await pumpEventQueue();
    expect([opening.stage, world.log.where((it) => it == 'profile').length], [example, 1]);
    unawaited(opening.leaveExample());
    await expectLater(opening.leaveExample(), throwsA(isA<EngineRefused>().having((it) => it.said, 'said', busySaid)));
    await pumpEventQueue();
    expect([opening.stage, removals(), world.data!.names, keptOf(folder)], [isA<Welcome>(), 1, isEmpty, null]);
    await leaves(); // nobody is there
    expect(removals(), 1);
  });

  /// Runs [act] from what [set] leaves, the app ended at each step in turn; [then] looks at the next opening.
  Future<void> atEachStep(
    Future<void> Function() set,
    Future<void> Function() act,
    Future<void> Function(String step) then, {
    required int most,
  }) async {
    for (var at = 1; ; at++) {
      world = World();
      for (final it in folder.listSync()) {
        it.deleteSync(recursive: true);
      }
      await set();
      world
        ..log.clear()
        ..stopAt = at;
      await act();
      if (!world.stopped) return expect(at, greaterThan(most));
      final step = '$at: ${world.log.last}';
      await opens();
      await then(step);
    }
  }

  test('the app ends at any step of making them: next is the first page, or all of them', () async {
    var whole = 0, none = 0;
    await atEachStep(
      () async {
        playsExample(world);
        await opens();
      },
      looksAround,
      (step) async {
        if (opening.stage is Home) {
          whole++;
          expect(opening.stage, example, reason: step);
          expect(world.meds!.changes, hasLength(1), reason: step);
          return;
        }
        none++;
        expect(opening.stage, isA<Welcome>(), reason: step);
        expect([world.data?.names ?? [], keptOf(folder)], [isEmpty, null], reason: step);
        // And a person of that name is one from there on
        expect(await starts('Example'), isNull, reason: step);
        expect([opening.stage, await opens()], [ordinary, ordinary], reason: step);
      },
      most: 12,
    );
    expect([whole, none], everyElement(greaterThan(0)));
  });

  test('the app ends at any step of removing them: next is all of them, or the first page', () async {
    await atEachStep(made, leaves, (step) async {
      if (opening.stage is Home) {
        expect([opening.stage, keptOf(folder)], [example, '{"profile":1}'], reason: step);
      } else {
        expect([opening.stage, world.data!.names, keptOf(folder)], [isA<Welcome>(), isEmpty, null], reason: step);
      }
    }, most: 2);
  });

  test('what goes wrong while they are made: the first page says so, and nobody is left', () async {
    for (final what in ['POST phone/add', 'GET jobs/1/review', 'POST jobs/1/add']) {
      world = World();
      playsExample(world);
      world.imports!.says[what] = FakeAdding.lost;
      await opens();
      await looksAround();
      expect(opening.stage, isA<Welcome>().having((it) => it.said, 'said', notMadeSaid), reason: what);
      expect([world.data!.names, keptOf(folder)], [isEmpty, null], reason: what);
    }
    world = World();
    playsExample(world);
    world.imports!.says['POST phone/add'] = (507, {'detail': noSpaceSaid});
    await opens();
    await looksAround();
    expect(opening.stage, isA<Welcome>().having((it) => it.said, 'said', noSpaceSaid));
    playsExample(world); // and then it works
    await looksAround();
    expect(opening.stage, example);
  });

  test('a file that says nothing can be added, or is asked about: nobody is left', () async {
    playsExample(world);
    world.imports!.says['GET jobs/1/review'] = 'failed.unknown';
    await opens();
    await looksAround();
    expect([opening.stage, world.data!.names], [isA<Welcome>(), isEmpty]);
  });

  test("where the phone can't keep that they are being made, nobody is", () async {
    playsExample(world);
    await opens();
    Directory('${folder.path}/example.json/in the way').createSync(recursive: true);
    await looksAround();
    expect(opening.stage, isA<Welcome>().having((it) => it.said, 'said', notMadeSaid));
    expect(world.log, isNot(contains('profile')));
    // Nor a person who could be taken for them later
    expect(await starts('Example'), notPutAwaySaid);
    expect(world.log, isNot(contains('profile')));
  });

  test("a half-made one that can't be removed is never shown: another try", () async {
    playsExample(world);
    world.imports!.says['POST phone/add'] = FakeAdding.lost;
    world.noRemoving = (500, {'detail': brokeSaid});
    await opens();
    await looksAround();
    expect([opening.stage, keptOf(folder)], [couldnt(brokeSaid), '{"making":true}']);
    world.noRemoving = (500, {'detail': brokeSaid});
    expect(await opens(), couldnt(brokeSaid));
    expect(await triesAgain(), isA<Welcome>());
    expect([world.data!.names, keptOf(folder)], [isEmpty, null]);
  });

  test("the phone doesn't keep the key: it's said, and nobody is made", () async {
    playsExample(world);
    world.keepFailsOnce = true;
    await opens();
    await looksAround();
    expect(opening.stage, isA<Welcome>().having((it) => it.said, 'said', keepSaid));
    expect([world.log.contains('profile'), keptOf(folder)], [false, null]);
  });

  test('refused, they are all there still, and can go the next time', () async {
    await made();
    world.noRemoving = (409, {'detail': 'Not now.'});
    await expectLater(opening.leaveExample(), throwsA(isA<EngineRefused>().having((it) => it.said, 'said', 'Not now.')));
    expect([opening.stage, keptOf(folder)], [example, '{"profile":1}']);
    await leaves();
    expect(opening.stage, isA<Welcome>());
  });

  test('somebody called Example by themselves is an ordinary person, whom that removes nothing of', () async {
    await opens();
    expect(await starts('Example'), isNull);
    expect(opening.stage, ordinary);
    await leaves();
    expect([await opens(), removals()], [ordinary, 0]);
  });

  test('the file is there but the records are others: nothing is removed, and it goes', () async {
    for (final (says, names, ids) in [
      ('{"profile":2}', ['Example'], null),
      ('{"profile":1}', ['Zoë'], null),
      ('{"profile":1}', ['Example', 'Zoë'], null),
      ('{"profile":1}', ['Example'], [4]),
      ('{"making":true}', ['Zoë'], null),
      ('{"making":true}', ['Example', 'Zoë'], null),
    ]) {
      world = World();
      holds(names);
      world.data!.ids = ids;
      File('${folder.path}/example.json').writeAsStringSync(says);
      final reason = '$says $names $ids';
      expect(await opens(), home(names).having((it) => it.isExample, 'isExample', isFalse), reason: reason);
      await leaves();
      expect([world.data!.names, removals(), keptOf(folder)], [names, 0, null], reason: reason);
    }
  });

  test('a backup brought back, whose one person is called Example and has the same number, is ordinary', () async {
    await made();
    world.keys = KeyNone(); // of the made-up records
    expect(await opens(), isA<NoKey>());
    world
      ..incoming = true
      ..fileNames = ['Example']
      ..filePassword = 'right';
    expect(await usesBackup('wrong'), wrongSaid);
    expect(keptOf(folder), '{"profile":1}'); // nothing changed
    expect(await usesBackup('right'), isNull);
    expect([opening.stage, keptOf(folder)], [ordinary, null]);
    await leaves();
    expect([await opens(), removals()], [ordinary, 0]);
  });

  test('the app ends at any step of bringing that back: it is never taken for the made-up one', () async {
    await atEachStep(
      () async {
        await made();
        world.keys = KeyNone();
        await opens();
        world
          ..incoming = true
          ..fileNames = ['Example', 'Zoë']
          ..fileNames.removeLast();
      },
      usesBackup,
      (step) async {
        if (opening.stage case Home(:final isExample)) expect(isExample, isFalse, reason: step);
        expect(removals(), 0, reason: step);
      },
      most: 5,
    );
  });

  test('nobody is made beside them', () async {
    await made();
    expect(await opening.addProfile('Zoë', once: 'a'), isNull);
    expect(world.data!.names, ['Example']);
  });
}
