import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide LockState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_world.dart';
import 'openings.dart';

void main() {
  eachOnANewPhone();

  group('which screen', () {
    test('the key and records: they are opened with it, and it is the home screen', () async {
      holds(['Zoë', 'Ben']);
      expect(await opens(), home(['Zoë', 'Ben']));
      expect(world.log, ['read', 'keepOut', 'engine', 'read', '/host/open', 'open: 200', '/api/me?']);
      expect(kept(), [key]);
    });

    test('the key and a restore that waits: it is opened', () async {
      world
        ..waiting = Kept(key, ['Ben'], unopened: true)
        ..keys = KeyThere([key]);
      expect(await opens(), home(['Ben']));
    });

    for (final (name, read) in [
      ('none', KeyNone()),
      ('there', KeyThere([key])),
      ('unreadable', KeyUnreadable()),
    ]) {
      test('no records, the key $name: Welcome, and nothing is opened, made or kept', () async {
        world.keys = read;
        world.unreadable = read is KeyUnreadable;
        expect(await opens(), isA<Welcome>());
        expect(world.log, ['read', 'keepOut', 'engine', 'read']);
      });
    }

    for (final (what, set) in [
      ('records', (World world) => world.data = Kept(key, ['Zoë'])),
      ('records moved aside', (World world) => world.replaced = Kept(key, ['Zoë'])),
    ]) {
      test('no key, but $what: No key, and none is made', () async {
        set(world);
        expect(await opens(), isA<NoKey>());
        expect([keeps(), world.log.contains('/host/open')], [0, false]);
      });

      test('a key that cannot be read, and $what: it says so, without a way to a restore', () async {
        set(world);
        world.unreadable = true;
        final stage = await opens();
        expect([stage, stage.takesBackup], [isA<KeyUnread>(), false]);
        expect(world.log, isNot(contains('/host/open')));
        await usesBackup();
        await starts();
        expect([opening.stage, keeps()], [isA<KeyUnread>(), 0]);
        expect(world.log.where((step) => step.startsWith('/')), isEmpty);
      });
    }

    test('a restore that waits, and a key that cannot be read: it says so', () async {
      world
        ..waiting = Kept(key, ['Ben'], unopened: true)
        ..unreadable = true;
      expect(await opens(), isA<KeyUnread>());
    });

    test('a restore that waits without its key, and no records: Welcome, and both ways on work', () async {
      for (final again in [true, false]) {
        world = World()..waiting = Kept(key, ['Ann'], unopened: true);
        expect(await opens(), isA<Welcome>());
        expect(keeps(), 0);
        world.incoming = true;
        expect(again ? await usesBackup() : await starts(), isNull);
        expect(opening.stage, home([again ? 'Ben' : 'Zoë']));
        expect(
          [kept(), world.waiting],
          [
            [world.data!.key],
            null,
          ],
        );
      }
    });

    test("none of the phone's keys fits: No key", () async {
      holds(['Zoë'], read: KeyThere([other, old]));
      expect(await opens(), isA<NoKey>());
      expect(
        [kept(), world.data!.names],
        [
          [other, old],
          ['Zoë'],
        ],
      );
    });

    for (final (why, said) in [('space', noSpaceSaid), ('newer', newerRecordsSaid), ('failed', failedSaid)]) {
      test('"$why": the words, no way to a restore, and Try again opens them', () async {
        holds(['Zoë']);
        world.opensFail.add(why);
        expect(await opens(), couldnt(said));
        world.incoming = true;
        expect(await usesBackup(), isNull);
        expect(world.log, isNot(contains('/host/restore')));
        expect(await triesAgain(), home(['Zoë']));
      });

      test('"$why" of restored records: a backup can be brought back', () async {
        world
          ..waiting = Kept(key, ['Ben'], unopened: true)
          ..keys = KeyThere([key])
          ..opensFail.add('$why!');
        expect(await opens(), couldnt(said, backup: true));
        world
          ..incoming = true
          ..fileNames = ['Ann'];
        expect(await usesBackup(), isNull);
        expect(opening.stage, home(['Ann']));
        expect(kept(), world.fileKeys);
      });

      test('"$why" of restored records, twice: the way to a backup stays', () async {
        world
          ..waiting = Kept(key, ['Ben'], unopened: true)
          ..keys = KeyThere([key])
          ..opensFail.addAll(['$why!', '$why!']);
        await opens();
        expect(await triesAgain(), couldnt(said, backup: true));
      });

      test('"$why" of the own records, as the restore was dropped: no way to a backup', () async {
        world
          ..waiting = Kept(other, ['Ben'], unopened: true)
          ..opensFail.add('$why!');
        holds(['Zoë']);
        expect(await opens(), couldnt(said));
        world.incoming = true;
        await usesBackup();
        expect(world.log, isNot(contains('/host/restore')));
        expect(await triesAgain(), home(['Zoë']));
      });
    }

    test("a full phone: no backup is brought back where that can't be noted first, and it's said", () async {
      final told = <bool>[];
      opening = Opening(
        world.engine,
        world,
        lock = newLock(asker),
        newExample(),
        mayBring: (may) {
          told.add(may);
          throw const FileSystemException('', '', OSError('', 28));
        },
      );
      openings.add(opening);
      await opening.begin();
      world.incoming = true;
      await expectLater(opening.useBackup(null), throwsA(isA<PhoneFailed>().having((it) => it.said, 'said', noRoomSaid)));
      expect(told, [true]);
      expect(world.log, isNot(contains('/host/restore')));
      expect(opening.stage, isA<Welcome>());
    });

    test("the engine couldn't even be loaded: its words, and Try again has a new one", () async {
      final channels = [];
      opening = Opening(
        () {
          final engine = world.engine();
          channels.add(engine);
          return engine;
        },
        world,
        locks.isEmpty ? lock = newLock(asker) : lock,
        newExample(),
      );
      openings.add(opening);
      holds(['Zoë']);
      unawaited(opening.begin());
      await Future<void>.value();
      while (channels.isEmpty) {
        await Future<void>.value();
      }
      (channels.single as Engine).close();
      await pumpEventQueue();
      expect(opening.stage, couldnt(brokeSaid));
      expect(await triesAgain(), home(['Zoë']));
      expect(channels, hasLength(2));
    });

    test('the key there, records, and no profile in them: Welcome, and Start uses that key', () async {
      holds([]);
      world.leftovers = true;
      expect(await opens(), isA<Welcome>());
      expect(await starts(), isNull);
      expect(
        [opening.stage, kept(), keeps()],
        [
          home(['Zoë']),
          [key],
          0,
        ],
      );
    });

    test('names that are not an answer', () async {
      holds(['Zoë']);
      world.noNames = true;
      expect(await opens(), couldnt(brokeSaid));
    });
  });

  group('the engine is open already', () {
    test('the key is handed over all the same, and only then are the names shown', () async {
      holds(['Zoë']);
      await opens();
      world.log.clear();
      expect(await triesAgain(), home(['Zoë']));
      expect(world.log, ['keepOut', 'engine', 'read', '/host/open', 'open: 200', '/api/me?']);
    });

    test('with another key: nobody is let in', () async {
      holds(['Zoë']);
      await opens();
      world.keys = KeyThere([other, key]);
      expect(await triesAgain(), couldnt(failedSaid));
    });

    test('the key is gone, or cannot be read: nobody is let in', () async {
      holds(['Zoë']);
      await opens();
      world.keys = KeyNone();
      expect(await triesAgain(), isA<NoKey>());
      world.unreadable = true;
      expect(await triesAgain(), isA<KeyUnread>());
      expect(keeps(), 0);
    });
  });

  group("out of the phone's backups", () {
    test('that fails: its words, Python is not started, and Try again starts it', () async {
      holds(['Zoë']);
      world.backupsFail = true;
      expect(await opens(), couldnt('It went wrong.'));
      expect(world.channels, 0);
      world.backupsFail = false;
      expect(await triesAgain(), home(['Zoë']));
      expect(world.channels, 1);
    });
  });

  group('Start', () {
    test('a new phone: a key is made and kept, then it opens, the key is read back, and the profile is made', () async {
      await opens();
      world.log.clear();
      expect(await starts(), isNull);
      expect(opening.stage, home(['Zoë']));
      expect(world.log, [
        'read',
        'keep 1',
        'kept',
        '/host/open',
        'open: 200',
        'read',
        '/api/me?',
        '/api/profiles',
        'profile',
        '/api/me?',
      ]);
      expect(
        [kept(), world.data!.key],
        [
          [world.openKey],
          world.openKey,
        ],
      );
    });

    test('two at once: one key, one profile', () async {
      await opens();
      unawaited(opening.start('Zoë'));
      expect(await starts(), isNull);
      expect(
        [opening.stage, keeps()],
        [
          home(['Zoë']),
          1,
        ],
      );
    });

    test('a key that cannot be kept: the words, and nothing is opened', () async {
      await opens();
      world.keepFailsOnce = true;
      expect(await starts(), keepSaid);
      expect([opening.stage, kept(), world.log.contains('/host/open')], [isA<Welcome>(), null, false]);
      expect(await starts(), isNull);
      expect(opening.stage, home(['Zoë']));
    });

    test('it could not be kept, but is there: that one is used, and no second is made', () async {
      await opens();
      world
        ..keepFailsOnce = true
        ..keepsAnyway = true;
      expect(await starts(), isNull);
      expect(
        [opening.stage, keeps(), kept()],
        [
          home(['Zoë']),
          1,
          [world.data!.key],
        ],
      );
    });

    test('the key is read again: there by now, it is used', () async {
      await opens();
      world.keys = KeyThere([key]);
      expect(await starts(), isNull);
      expect(
        [opening.stage, keeps(), world.data!.key],
        [
          home(['Zoë']),
          0,
          key,
        ],
      );
    });

    test('still unreadable: keepSaid, and none is made; readable, it goes on', () async {
      world
        ..keys = KeyThere([key])
        ..unreadable = true;
      await opens();
      expect(await starts(), keepSaid);
      expect([opening.stage, keeps(), world.log.contains('/host/open')], [isA<Welcome>(), 0, false]);
      world.unreadable = false;
      expect(await starts(), isNull);
      expect(
        [opening.stage, kept()],
        [
          home(['Zoë']),
          [key],
        ],
      );
    });

    for (final (what, read, shown) in [
      ('another', KeyThere([other, key]), couldnt(failedSaid)),
      ('none', KeyNone(), couldnt(failedSaid)),
      ('one that cannot be read', KeyUnreadable(), isA<KeyUnread>()), // a slow phone too
    ]) {
      test('opened, but the phone now has $what: no profile is made', () async {
        world.keys = KeyThere([key]);
        await opens();
        world.readsAs.addAll([
          KeyThere([key]),
          read,
        ]);
        expect(await starts(), isNull);
        expect(opening.stage, shown);
        expect([world.data!.names, keeps()], [isEmpty, 0]);
        expect(await triesAgain(), isA<Welcome>());
      });
    }

    test('the key is gone since Welcome, and there are records now: No key, and none is made', () async {
      world
        ..keys = KeyThere([key])
        ..noProfile = (400, {'detail': 'No.'});
      await opens();
      unawaited(opening.start('Zoë'));
      world.leftovers = true;
      world.tellAgain(); // while it's busy, so the screen stays
      await pumpEventQueue();
      expect(opening.stage, isA<Welcome>());
      world.keys = KeyNone();
      expect(await starts(), isNull);
      expect([opening.stage, keeps()], [isA<NoKey>(), 0]);
    });

    for (final (what, said) in [('space', noSpaceSaid), ('failed', failedSaid)]) {
      test('it does not open ("$what"): the words, and Try again leads back to Welcome with the same key', () async {
        await opens();
        world.opensFail.add(what);
        expect(await starts(), isNull);
        expect(opening.stage, couldnt(said));
        final first = kept();
        expect(await triesAgain(), isA<Welcome>());
        await starts();
        expect(
          [opening.stage, kept(), keeps()],
          [
            home(['Zoë']),
            first,
            1,
          ],
        );
      });
    }

    test('a refused name: its words, and it can be tried again with the same key', () async {
      await opens();
      world.noProfile = (400, {'detail': 'Type a name.'});
      expect(await starts(''), 'Type a name.');
      expect(opening.stage, isA<Welcome>());
      expect(await starts(), isNull);
      expect(
        [opening.stage, keeps()],
        [
          home(['Zoë']),
          1,
        ],
      );
    });

    test('a profile that was made though the answer was an error: Start again shows it, and makes no second', () async {
      await opens();
      world.noProfile = (500, {'detail': brokeSaid});
      expect(await starts(), brokeSaid);
      world.data!.names.add('Zoë');
      expect(await starts(), isNull);
      expect(opening.stage, home(['Zoë']));
    });
  });

  group('a key that cannot be read', () {
    test('Try again, once it can: the records are opened', () async {
      holds(['Zoë']);
      world.unreadable = true;
      expect(await opens(), isA<KeyUnread>());
      expect(await triesAgain(), isA<KeyUnread>());
      world.unreadable = false;
      expect(await triesAgain(), home(['Zoë']));
      expect(
        [kept(), keeps()],
        [
          [key],
          0,
        ],
      );
    });

    test('it is read again by itself each time the app comes to the front', () async {
      holds(['Zoë']);
      world.unreadable = true;
      await opens();
      final before = world.channels;
      for (var i = 0; i < 2; i++) {
        final reads = world.log.length;
        await appIs(AppLifecycleState.inactive);
        await appIs(AppLifecycleState.resumed);
        await pumpEventQueue();
        expect([opening.stage, world.log.length], [isA<KeyUnread>(), reads + 1]);
      }
      world.unreadable = false;
      await appIs(AppLifecycleState.inactive);
      await appIs(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(
        [opening.stage, world.channels],
        [
          home(['Zoë']),
          before,
        ],
      );
    });

    test('the app came to the front while it was being read: it is read once more', () async {
      holds(['Zoë']);
      await appIs(AppLifecycleState.inactive);
      world.readsAs.addAll([KeyUnreadable(), KeyUnreadable()]);
      locks.add(lock = Lock(asker, () async => Duration.zero, noFile));
      openings.add(opening = Opening(world.engine, world, lock, newExample()));
      unawaited(opening.begin());
      await appIs(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(opening.stage, home(['Zoë']));
    });
  });

  group('a backup', () {
    test('on an empty phone: brought back, kept, opened, in that order', () async {
      await opens();
      world
        ..log.clear()
        ..incoming = true;
      expect(await usesBackup(), isNull);
      expect(opening.stage, home(['Ben']));
      expect(world.log, [
        'read',
        '/host/restore',
        'restore: 200',
        'keep 1',
        'kept',
        'keepOut',
        'engine',
        'read',
        '/host/open',
        'open: 200',
        '/api/me?',
      ]);
      expect(kept(), world.fileKeys);
    });

    test("over records that can't be opened: both keys until the backup's records have opened, then its own", () async {
      holds(['Zoë'], read: KeyThere([other]));
      expect(await opens(), isA<NoKey>());
      world
        ..log.clear()
        ..fileKeys = [newKey(), old]
        ..incoming = true;
      expect(await usesBackup(), isNull);
      expect(opening.stage, home(['Ben']));
      expect(world.log.where((step) => step.startsWith('keep ') || step.startsWith('open')), [
        'keep 3',
        'open: 200',
        'keep 2',
      ]);
      expect([kept(), world.replaced], [world.fileKeys, null]);
    });

    test('the keys that are kept: each once, and 64 at most', () async {
      final many = [for (var i = 0; i < 63; i++) newKey()];
      world.keys = KeyThere([many[0], other, old]);
      await opens();
      world
        ..fileKeys = many
        ..opensFail.add('space')
        ..incoming = true;
      expect(await usesBackup(), isNull);
      expect(kept(), [...many, other]);
    });

    test('a password: asked for, a wrong one said, the file stays, and the right one works', () async {
      holds(['Zoë'], read: KeyNone());
      await opens();
      world
        ..incoming = true
        ..filePassword = 'right';
      for (final (typed, said) in [(null, needsSaid), ('', needsSaid), ('wrong', wrongSaid)]) {
        expect(await usesBackup(typed), said);
        expect([opening.stage, world.incoming, keeps()], [isA<NoKey>(), true, 0]);
      }
      expect(await usesBackup('right'), isNull);
      expect(opening.stage, home(['Ben']));
    });

    for (final then in ['Start', 'the right one']) {
      test('over an open engine with no profile, a wrong password: $then still works', () async {
        await opens();
        world.noProfile = (400, {'detail': 'No.'});
        await starts('');
        expect(world.openKey, isNotNull);
        world
          ..incoming = true
          ..filePassword = 'right';
        expect(await usesBackup('wrong'), wrongSaid);
        expect([world.openKey, opening.stage, world.incoming], [null, isA<Welcome>(), true]);
        expect(then == 'Start' ? await starts() : await usesBackup('right'), isNull);
        expect(opening.stage, home(then == 'Start' ? ['Zoë'] : ['Ben']));
        expect(kept(), [world.data!.key]);
      });
    }

    test(
      'a wrong password, then the engine says again what is there: it stays closed, as opening it clears the file',
      () async {
        holds([]);
        world.leftovers = true;
        await opens();
        world
          ..incoming = true
          ..filePassword = 'right';
        expect(await usesBackup('wrong'), wrongSaid);
        world.tellAgain();
        await pumpEventQueue();
        expect([world.openKey, world.incoming], [null, true]);
      },
    );

    test('its keys cannot be kept: the words, and a second restore works without a restart', () async {
      holds(['Zoë'], read: KeyThere([other]));
      await opens();
      world
        ..incoming = true
        ..keepFailsOnce = true;
      expect(await usesBackup(), keepSaid);
      expect(
        [opening.stage, kept(), world.data!.names],
        [
          isA<NoKey>(),
          [other],
          ['Zoë'],
        ],
      );
      world.incoming = true;
      expect(await usesBackup(), isNull);
      expect(opening.stage, home(['Ben']));
    });

    test('its keys cannot be kept on an empty phone: Welcome, where both ways on work', () async {
      for (final again in [true, false]) {
        world = World();
        await opens();
        world
          ..incoming = true
          ..keepFailsOnce = true;
        expect(await usesBackup(), keepSaid);
        expect([opening.stage, kept()], [isA<Welcome>(), null]);
        world.incoming = true;
        expect(again ? await usesBackup() : await starts(), isNull);
        expect(opening.stage, home([again ? 'Ben' : 'Zoë']));
        expect(kept(), [world.data!.key]);
      }
    });

    test('its keys cannot be kept on an empty phone with a key: Start works', () async {
      world.keys = KeyThere([key]);
      await opens();
      world
        ..incoming = true
        ..keepFailsOnce = true;
      expect(await usesBackup(), keepSaid);
      expect([opening.stage, world.waiting], [isA<Welcome>(), null]);
      expect(await starts(), isNull);
      expect(
        [opening.stage, kept()],
        [
          home(['Zoë']),
          [key],
        ],
      );
    });

    test('keeping them failed, but they are there: the backup is opened', () async {
      await opens();
      world
        ..incoming = true
        ..keepFailsOnce = true
        ..keepsAnyway = true;
      expect(await usesBackup(), isNull);
      expect(
        [opening.stage, kept()],
        [
          home(['Ben']),
          world.fileKeys,
        ],
      );
    });

    test('keeping them failed, and now the key cannot be read: that is said, not that nothing was changed', () async {
      await opens();
      world
        ..incoming = true
        ..keepFailsOnce = true
        ..keepsAnyway = true
        ..readsAs.addAll([KeyNone(), KeyUnreadable()]);
      expect(await usesBackup(), isNull);
      expect(opening.stage, isA<KeyUnread>());
      expect(await triesAgain(), home(['Ben']));
    });

    group('whose keys open the records on the phone', () {
      setUp(() {
        world.fileKeys = [newKey(), key];
        holds(['Zoë', 'Ann'], read: KeyThere([other]));
      });

      test('they stay and are opened, Home says so once, and the keys are kept', () async {
        expect(await opens(), isA<NoKey>());
        world.incoming = true;
        expect(await usesBackup(), isNull);
        expect(brought, isTrue); // it opened with what was typed
        expect(opening.stage, home(['Zoë', 'Ann']).having((home) => home.kept, 'kept', true));
        expect(kept(), [...world.fileKeys, other]);
        expect(await triesAgain(), home(['Zoë', 'Ann']).having((home) => home.kept, 'kept', false));
        expect(await opens(), home(['Zoë', 'Ann']).having((home) => home.kept, 'kept', false));
      });

      test('its keys were not kept, and then their own is there again: nothing is said of the backup', () async {
        await opens();
        world
          ..incoming = true
          ..keepFailsOnce = true;
        await usesBackup();
        world.keys = KeyThere([key]);
        await usesBackup();
        expect(opening.stage, home(['Zoë', 'Ann']).having((home) => home.kept, 'kept', false));
      });

      test('they stay too where another backup has taken their place and does not open', () async {
        final keys = world.fileKeys;
        await opens();
        world
          ..incoming = true
          ..fileKeys = [newKey()]
          ..opensFail.add('failed!');
        await usesBackup();
        expect(
          [opening.stage, world.replaced!.names],
          [
            couldnt(failedSaid, backup: true),
            ['Zoë', 'Ann'],
          ],
        );
        world
          ..incoming = true
          ..fileKeys = keys;
        await usesBackup();
        expect(opening.stage, home(['Zoë', 'Ann']).having((home) => home.kept, 'kept', true));
      });

      test('not opened after it: as at any opening, without a way to a backup, and Try again opens them', () async {
        await opens();
        world
          ..incoming = true
          ..opensFail.add('space');
        expect(await usesBackup(), isNull);
        expect(opening.stage, couldnt(noSpaceSaid));
        expect(await triesAgain(), home(['Zoë', 'Ann']));
      });

      test('its keys cannot be kept: the words, and the records stay', () async {
        await opens();
        world
          ..incoming = true
          ..keepFailsOnce = true;
        expect(await usesBackup(), keepSaid);
        expect(
          [opening.stage, world.data!.names],
          [
            isA<NoKey>(),
            ['Zoë', 'Ann'],
          ],
        );
        world.incoming = true;
        await usesBackup();
        expect(opening.stage, home(['Zoë', 'Ann']));
      });
    });

    test('a replaced one says nothing of records that stayed', () async {
      holds(['Zoë'], read: KeyNone());
      await opens();
      world.incoming = true;
      await usesBackup();
      expect(opening.stage, home(['Ben']).having((home) => home.kept, 'kept', false));
    });

    test('the key cannot be read on an empty phone: nothing is brought back, and the file stays', () async {
      world.unreadable = true;
      await opens();
      world.incoming = true;
      expect(await usesBackup(), keepSaid);
      expect([world.incoming, world.log.contains('/host/restore')], [true, false]);
    });

    test('the key is there again: the records are opened instead', () async {
      holds(['Zoë']);
      world.readsAs.addAll([KeyNone(), KeyNone()]);
      expect(await opens(), isA<NoKey>());
      world.incoming = true;
      expect(await usesBackup(), isNull);
      expect(brought, isFalse);
      expect(opening.stage, home(['Zoë']));
      expect(
        [kept(), world.log.contains('/host/restore')],
        [
          [key],
          false,
        ],
      );
    });

    test('the key cannot be read just now: it says so, and nothing is brought back', () async {
      holds(['Zoë']);
      world.readsAs.addAll([KeyNone(), KeyNone()]);
      await opens();
      world
        ..incoming = true
        ..unreadable = true;
      expect(await usesBackup(), isNull);
      expect(brought, isFalse);
      expect([opening.stage, world.log.contains('/host/restore')], [isA<KeyUnread>(), false]);
    });

    test('the engine fails: the stage says so, and the backup was not brought back', () async {
      await opens();
      world.incoming = true;
      opening.engine!.close();
      expect(await usesBackup(), isNull);
      expect([opening.stage, brought], [isA<CouldntOpen>(), false]);
    });

    test('never over records that are open', () async {
      holds(['Zoë']);
      await opens();
      world.incoming = true;
      expect(await usesBackup(), isNull);
      expect(brought, isFalse);
      expect(
        [opening.stage, world.log.contains('/host/restore')],
        [
          home(['Zoë']),
          false,
        ],
      );
    });

    test('two at once: the second is told to wait, and it is brought back once', () async {
      await opens();
      world.incoming = true;
      unawaited(opening.useBackup());
      expect(await usesBackup(), busySaid);
      expect(opening.stage, home(['Ben']));
      expect(world.log.where((step) => step == '/host/restore'), hasLength(1));
    });

    for (final how in ['the lock is over it', 'it is not in front yet']) {
      test('picked while $how: brought back once it is open, and nothing is said to be wrong', () async {
        await opens();
        world.incoming = true;
        // An iPhone gives no key to an app that isn't in front
        asker.answer = Asked.no;
        await appIs(AppLifecycleState.paused);
        world.unreadable = true;
        String? said;
        final using = opening.useBackup().then<void>((_) {}, onError: (Object e) => said = '$e');
        await pumpEventQueue();
        if (how == 'the lock is over it') {
          world.now += const Duration(hours: 1);
          await appIs(AppLifecycleState.resumed);
          await pumpEventQueue();
          expect(lock.state, LockState.locked);
        }
        expect([world.log.contains('/host/restore'), said, opening.stage], [false, null, isA<Welcome>()]);
        expect(await usesBackup(), busySaid); // a second one starts nothing
        world.unreadable = false;
        asker.answer = Asked.yes;
        await appIs(AppLifecycleState.resumed);
        await pumpEventQueue();
        await lock.unlock();
        await using;
        expect(
          [said, opening.stage, keeps()],
          [
            null,
            home(['Ben']),
            1,
          ],
        );
      });
    }

    test('the key is there again, and the lock is over it: the records are opened once it is open', () async {
      holds(['Zoë']);
      world.readsAs.addAll([KeyNone(), KeyNone()]);
      expect(await opens(), isA<NoKey>());
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await pumpEventQueue();
      final using = opening.useBackup();
      await pumpEventQueue();
      expect([lock.state, opening.stage], [LockState.locked, isA<NoKey>()]);
      asker.answer = Asked.yes;
      await lock.unlock();
      await using;
      expect(opening.stage, home(['Zoë']));
    });

    test('closed while it waits for the lock: it ends, and brings nothing back', () async {
      await opens();
      world.incoming = true;
      await appIs(AppLifecycleState.paused);
      final using = opening.useBackup();
      await pumpEventQueue();
      openings.remove(opening);
      opening.dispose();
      await using;
      expect(world.log.contains('/host/restore'), isFalse);
    });

    test('brought back, but it does not open at first: Try again opens it', () async {
      await opens();
      world
        ..incoming = true
        ..opensFail.add('space');
      expect(await usesBackup(), isNull);
      expect(brought, isTrue);
      expect(opening.stage, couldnt(noSpaceSaid, backup: true));
      expect(await triesAgain(), home(['Ben']));
    });
  });

  test('the engine says anew what is there: the screen follows it', () async {
    world.keys = KeyThere([key]);
    expect(await opens(), isA<Welcome>());
    world.data = Kept(key, ['Zoë']);
    world.tellAgain();
    await pumpEventQueue();
    expect(opening.stage, home(['Zoë']));
    world.tellAgain(); // the same as is known: nothing comes of it
    final steps = world.log.length;
    await pumpEventQueue();
    expect(world.log, hasLength(steps));
  });

  group('the lock', () {
    for (final (name, read, asked) in [
      ('there', KeyThere([key]), 1),
      ('unreadable', KeyUnreadable(), 1),
      ('none', KeyNone(), 0),
    ]) {
      test('the key $name: the phone is asked $asked times', () async {
        world.data = Kept(key, ['Zoë']);
        world.readsAs.addAll([read, read]);
        await opens();
        expect([asker.asked, lock.state], [asked, LockState.open]);
      });
    }

    test('opening the records does not wait for it', () async {
      holds(['Zoë']);
      asker.up = Completer();
      expect(await opens(), home(['Zoë']));
      expect(lock.state, LockState.locked);
    });

    test('it was open as there was no key, and then there is one: the phone is asked before the names show', () async {
      holds(['Zoë']);
      world.readsAs.addAll([KeyNone(), KeyNone()]);
      await opens();
      expect([opening.stage, asker.asked], [isA<NoKey>(), 0]);
      asker.answer = Asked.no;
      expect(await triesAgain(), couldnt(couldntSaid));
      expect(asker.asked, 1);
      asker.answer = Asked.yes;
      expect(await triesAgain(), home(['Zoë']));
      expect(asker.asked, 2);
    });

    test('whoever has just started is not asked', () async {
      await opens();
      await starts();
      expect(
        [opening.stage, asker.asked],
        [
          home(['Zoë']),
          0,
        ],
      );
    });
  });

  group('who is who', () {
    Future<List<int>> anew(Kept data) async {
      world
        ..data = data
        ..keys = KeyThere([data.key])
        ..openKey = null
        ..tellAgain();
      await pumpEventQueue();
      return [for (final profile in (opening.stage as Home).profiles) profile.person];
    }

    test('a rename, one more or one less: the others are who they were; a number that comes back is another', () async {
      holds(['Ada', 'Ben']);
      await opens();
      final [ada, ben] = await anew(Kept(key, ['Ada', 'Ben']));
      expect(ada, isNot(ben));
      expect(await anew(Kept(key, ['Zoe', 'Ben'])), [ada, ben]);
      final [_, _, cleo] = await anew(Kept(key, ['Ada', 'Ben', 'Cleo']));
      expect([ada, ben], isNot(contains(cleo)));
      expect(await anew(Kept(key, ['Ben'], ids: [2])), [ben]);
      final [back, same] = await anew(Kept(key, ['Ada', 'Ben']));
      expect([same, back == ada], [ben, false]);
    });

    test('a backup brought back has other people, also with the same key', () async {
      holds(['Ada']);
      await opens();
      final [ada] = await anew(Kept(key, ['Ada']));
      world
        ..data = null
        ..openKey = null
        ..tellAgain();
      await pumpEventQueue();
      expect(opening.stage, isA<Welcome>());
      world
        ..incoming = true
        ..fileNames = ['Cleo']
        ..fileKeys = [key];
      expect(await usesBackup(), isNull);
      expect(opening.stage, home(['Cleo']));
      expect((opening.stage as Home).profiles.single.person, isNot(ada));
    });

    test('records with another key are other people', () async {
      holds(['Ada']);
      await opens();
      final [ada] = await anew(Kept(key, ['Ada']));
      expect(await anew(Kept(other, ['Ada'])), isNot([ada]));
    });
  });

  test('while records show, what fails once is asked again; twice, and it shows', () async {
    holds(['Zoë']);
    await opens();
    void closed() => world
      ..openKey = null
      ..tellAgain();
    world.readsAs.add(KeyUnreadable());
    closed();
    await pumpEventQueue();
    expect(opening.stage, home(['Zoë']));
    world.readsAs.addAll([KeyUnreadable(), KeyUnreadable()]);
    closed();
    await pumpEventQueue();
    expect(opening.stage, isA<KeyUnread>());
  });

  test('words are read only while the app is on the screen, a question of the phone\'s over it or not', () async {
    holds(['Zoë']);
    await opens();
    expect(world.readsWords, isEmpty); // it reads as it opens
    await appIs(AppLifecycleState.inactive);
    await pumpEventQueue();
    expect(world.readsWords, isEmpty);
    await appIs(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(world.readsWords, [false]);
    await appIs(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(world.readsWords, [false, true]);
  });

  test('begun in the background, it reads none until the app is on the screen', () async {
    holds(['Zoë']);
    await appIs(AppLifecycleState.paused);
    await opens();
    expect(world.readsWords, everyElement(isFalse));
    await appIs(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(world.readsWords, anyOf(isEmpty, predicate((List<bool> it) => it.last, "ends as read")));
  });
}
