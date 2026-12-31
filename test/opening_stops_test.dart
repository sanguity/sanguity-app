import 'dart:math';

import 'package:flutter/widgets.dart' hide LockState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_world.dart';
import 'openings.dart';

void main() {
  eachOnANewPhone();

  group('the app is stopped', () {
    /// Runs [act] from a phone set up by [set], stopped at each step in turn; [then] looks at the next opening.
    Future<void> atEachStep(
      void Function() set,
      Future<void> Function() act,
      Future<void> Function(String step, List<String> log) then,
    ) async {
      for (var at = 1; ; at++) {
        world = World();
        openings.add(opening = Opening(world.engine, world, lock = newLock(asker), newExample()));
        set();
        await opens();
        world
          ..log.clear()
          ..stopAt = at;
        await act();
        if (!world.stopped) return expect(at, greaterThan(5));
        final log = [...world.log];
        await opens();
        await then(log.last, log);
      }
    }

    test('at any step of Start: next is Welcome, where Start works, or the profile that was made', () async {
      await atEachStep(() {}, starts, (step, log) async {
        if (log.contains('profile')) {
          expect(opening.stage, home(['Zoë']), reason: step);
        } else {
          expect(opening.stage, isA<Welcome>(), reason: step);
          final first = kept();
          expect(await starts('Ann'), isNull, reason: step);
          expect(opening.stage, home(['Ann']), reason: step);
          if (first != null) expect(kept(), first, reason: step);
        }
        expect(kept(), contains(world.data!.key), reason: step);
      });
    });

    test('at any step of a restore on an empty phone: next is the backup, or it can be brought back again', () async {
      await atEachStep(() => world.incoming = true, usesBackup, (step, log) async {
        if (log.contains('kept')) {
          expect(opening.stage, home(['Ben']), reason: step);
        } else {
          expect(opening.stage, isA<Welcome>(), reason: step);
          world.incoming = true;
          expect(await usesBackup(), isNull, reason: step);
          expect(opening.stage, home(['Ben']), reason: step);
        }
        expect(kept(), contains(world.data!.key), reason: step);
      });
    });

    test(
      "at any step of a restore over records whose key is gone: they're there until the backup's have opened",
      () async {
        await atEachStep(
          () => holds(['Zoë'], read: KeyThere([other])),
          () {
            world.incoming = true; // the opening cleared any before
            return usesBackup();
          },
          (step, log) async {
            if (log.contains('kept')) return expect(opening.stage, home(['Ben']), reason: step);
            expect(
              [opening.stage, world.data!.names],
              [
                isA<NoKey>(),
                ['Zoë'],
              ],
              reason: step,
            );
            world.incoming = true;
            expect(await usesBackup(), isNull, reason: step);
            expect(opening.stage, home(['Ben']), reason: step);
          },
        );
      },
    );

    test("at any step of a restore whose keys open the records on the phone: those stay, and open", () async {
      await atEachStep(
        () {
          holds(['Zoë', 'Ann'], read: KeyThere([other]));
          world.fileKeys = [newKey(), key];
        },
        () {
          world.incoming = true;
          return usesBackup();
        },
        (step, log) async {
          expect(world.data!.names, ['Zoë', 'Ann'], reason: step);
          if (!log.contains('kept')) {
            expect(opening.stage, isA<NoKey>(), reason: step);
            world.incoming = true;
            expect(await usesBackup(), isNull, reason: step);
          }
          expect(opening.stage, home(['Zoë', 'Ann']), reason: step);
        },
      );
    });
  });

  test('whatever goes wrong, in any order: records with their key on the phone stay, and always open again', () async {
    for (var seed = 0; seed < 400; seed++) {
      final random = Random(seed);
      final said = <String>[];
      bool one(int of) => random.nextInt(of) == 0;
      world = World();
      if (one(3)) world.keys = KeyThere([old]); // an iPhone the app was on before
      final lost = one(4), fits = one(2); // the backup's keys are those records' too
      if (lost) {
        if (fits) world.fileKeys = [newKey(), key];
        world
          ..data = Kept(key, ['Zoë'])
          ..keys = one(2) ? KeyNone() : KeyThere([other]);
      }
      Kept? mine() => [
        world.data,
        world.replaced,
      ].where((it) => it != null && !it.unopened && it.names.isNotEmpty && (kept() ?? []).contains(it.key)).firstOrNull;
      List<String>? names;
      void look() {
        final now = mine();
        if (lost && fits) expect(world.data?.names, contains('Zoë'), reason: 'seed $seed: $said ${world.log}');
        final reason = 'seed $seed: $said ${world.log}';
        if (names != null) expect(now?.names, names, reason: reason);
        names = now == null ? null : [...now.names];
        // A profile is never made under a key that isn't on the phone
        if (!lost && world.data != null && world.data!.names.isNotEmpty && !world.data!.unopened) {
          expect(kept(), contains(world.data!.key), reason: reason);
        }
      }

      await opens();
      look();
      for (var i = 0; i < 12; i++) {
        world
          ..unreadable = one(5)
          ..keepFailsOnce = one(5)
          ..keepsAnyway = one(2)
          ..backupsFail = one(10);
        world.opensFail.clear();
        if (one(5)) world.opensFail.add(['space', 'failed', 'space!', 'failed!'][random.nextInt(4)]);
        if (one(4)) world.stopAt = 1 + random.nextInt(12);
        if (one(2)) world.incoming = true;
        world.foreign = one(8);
        final act = random.nextInt(5);
        said.add('$act${world.unreadable ? ' unreadable' : ''} at ${world.stopAt}');
        switch (act) {
          case 0:
            await starts('Zoë');
          case 1:
            await usesBackup(one(4) ? 'wrong' : 'right');
          case 2:
            await triesAgain();
          case 3:
            await opens();
          case 4:
            await appIs(AppLifecycleState.inactive);
            await appIs(AppLifecycleState.resumed);
            await pumpEventQueue();
        }
        look();
        if (world.stopped) await opens();
        world.stopAt = null;
        look();
      }

      // Then all is well again
      world
        ..unreadable = world.keepFailsOnce = world.backupsFail = world.foreign = false
        ..opensFail.clear()
        ..incoming = false;
      final had = names;
      var stage = await opens();
      look();
      if (stage is NoKey) {
        expect(had, isNull, reason: 'seed $seed: $said');
        world.incoming = true;
        await usesBackup();
      } else if (stage is Welcome) {
        expect(had, isNull, reason: 'seed $seed: $said');
        await starts();
      }
      stage = opening.stage;
      expect(stage, had == null ? isA<Home>() : home(had), reason: 'seed $seed: $said ${world.log}');
      expect(kept(), contains(world.data!.key));
      look();
    }
  });
}
