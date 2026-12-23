import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart' hide LockState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late World world;
  late FakeAsker asker;
  late Lock lock;
  late Opening opening;
  final openings = <Opening>[], locks = <Lock>[];
  final key = newKey(), other = newKey(), old = newKey();

  setUp(() async {
    await appIs(AppLifecycleState.resumed);
    world = World();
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
  });

  /// Opens the app, in a process of its own if it ran before.
  Future<Stage> opens() async {
    if (openings.isNotEmpty) world.restart();
    locks.add(lock = Lock(asker, () async => Duration.zero, noFile));
    openings.add(opening = Opening(world.engine, world, lock));
    unawaited(opening.begin());
    await pumpEventQueue();
    return opening.stage;
  }

  /// What the call threw, for the person to read; null when it came to an end.
  Future<String?> usesBackup([String words = 'right']) async {
    String? said;
    unawaited(
      opening
          .useBackup(words)
          .then(
            (_) {},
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
  Matcher home(List<String> names) => isA<Home>().having((home) => home.names, 'names', names);
  Matcher couldnt(String said, {bool backup = false}) => isA<CouldntOpen>()
      .having((stage) => stage.said, 'said', said)
      .having((stage) => stage.takesBackup, 'takesBackup', backup);

  /// Records with the key they need, or what the phone says instead.
  void holds(List<String> names, {KeyRead? read}) {
    world.data = Kept(key, [...names]);
    world.keys = read ?? KeyThere([key]);
  }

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
      ('a restore that waits', (World world) => world.waiting = Kept(key, ['Ben'], unopened: true)),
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

    test("none of the phone's keys fits: No key", () async {
      holds(['Zoë'], read: KeyThere([other, old]));
      expect(await opens(), isA<NoKey>());
      expect([kept(), world.data!.names], [[other, old], ['Zoë']]);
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
    }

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
      expect([opening.stage, kept(), keeps()], [home(['Zoë']), [key], 0]);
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
      expect([kept(), world.data!.key], [[world.openKey], world.openKey]);
    });

    test('two at once: one key, one profile', () async {
      await opens();
      unawaited(opening.start('Zoë'));
      expect(await starts(), isNull);
      expect([opening.stage, keeps()], [home(['Zoë']), 1]);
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
      expect([opening.stage, keeps(), kept()], [home(['Zoë']), 1, [world.data!.key]]);
    });

    test('the key is read again: there by now, it is used', () async {
      await opens();
      world.keys = KeyThere([key]);
      expect(await starts(), isNull);
      expect([opening.stage, keeps(), world.data!.key], [home(['Zoë']), 0, key]);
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
      expect([opening.stage, kept()], [home(['Zoë']), [key]]);
    });

    for (final (what, read) in [
      ('another', KeyThere([other, key])),
      ('none', KeyNone()),
      ('one that cannot be read', KeyUnreadable()),
    ]) {
      test('opened, but the phone now has $what: no profile is made', () async {
        world.keys = KeyThere([key]);
        await opens();
        world.readsAs.addAll([
          KeyThere([key]),
          read,
        ]);
        expect(await starts(), isNull);
        expect(opening.stage, couldnt(failedSaid));
        expect([world.data!.names, keeps()], [isEmpty, 0]);
      });
    }

    for (final (what, set) in [
      ('records', (World world) => world.leftovers = true),
      ('a restore that waits', (World world) => world.waiting = Kept(other, ['Ben'], unopened: true)),
    ]) {
      test('the key is gone since Welcome, and there is $what: No key, and none is made', () async {
        world
          ..keys = KeyThere([key])
          ..noProfile = (400, {'detail': 'No.'});
        await opens();
        unawaited(opening.start(''));
        set(world);
        world.tellAgain(); // while it's busy, so the screen stays
        await pumpEventQueue();
        expect(opening.stage, isA<Welcome>());
        world.keys = KeyNone();
        expect(await starts(), isNull);
        expect([opening.stage, keeps()], [isA<NoKey>(), 0]);
      });
    }

    for (final (what, said) in [('space', noSpaceSaid), ('failed', failedSaid)]) {
      test('it does not open ("$what"): the words, and Try again leads back to Welcome with the same key', () async {
        await opens();
        world.opensFail.add(what);
        expect(await starts(), isNull);
        expect(opening.stage, couldnt(said));
        final first = kept();
        expect(await triesAgain(), isA<Welcome>());
        await starts();
        expect([opening.stage, kept(), keeps()], [home(['Zoë']), first, 1]);
      });
    }

    test('a refused name: its words, and it can be tried again with the same key', () async {
      await opens();
      world.noProfile = (400, {'detail': 'Profile names are 1 to 80 characters.'});
      expect(await starts(''), 'Profile names are 1 to 80 characters.');
      expect(opening.stage, isA<Welcome>());
      expect(await starts(), isNull);
      expect([opening.stage, keeps()], [home(['Zoë']), 1]);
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
      expect([kept(), keeps()], [[key], 0]);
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
      expect([opening.stage, world.channels], [home(['Zoë']), before]);
    });

    test('the app came to the front while it was being read: it is read once more', () async {
      holds(['Zoë']);
      await appIs(AppLifecycleState.inactive);
      world.readsAs.addAll([KeyUnreadable(), KeyUnreadable()]);
      locks.add(lock = Lock(asker, () async => Duration.zero, noFile));
      openings.add(opening = Opening(world.engine, world, lock));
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

    test('wrong words: said, the file stays, and the right ones work', () async {
      holds(['Zoë'], read: KeyNone());
      await opens();
      world.incoming = true;
      expect(await usesBackup('wrong'), 'Word 3 is not one.');
      expect([opening.stage, world.incoming, keeps()], [isA<NoKey>(), true, 0]);
      expect(await usesBackup(), isNull);
      expect(opening.stage, home(['Ben']));
    });

    for (final then in ['Start', 'the right words']) {
      test('over an open engine with no profile, wrong words: $then still works', () async {
        await opens();
        world.noProfile = (400, {'detail': 'No.'});
        await starts('');
        expect(world.openKey, isNotNull);
        world.incoming = true;
        expect(await usesBackup('wrong'), 'Word 3 is not one.');
        expect([world.openKey, opening.stage, world.incoming], [null, isA<Welcome>(), true]);
        expect(then == 'Start' ? await starts() : await usesBackup(), isNull);
        expect(opening.stage, home(then == 'Start' ? ['Zoë'] : ['Ben']));
        expect(kept(), [world.data!.key]);
      });
    }

    test('wrong words, then the engine says again what is there: it stays closed, as opening it clears the file', () async {
      holds([]);
      world.leftovers = true;
      await opens();
      world.incoming = true;
      expect(await usesBackup('wrong'), 'Word 3 is not one.');
      world.tellAgain();
      await pumpEventQueue();
      expect([world.openKey, world.incoming], [null, true]);
    });

    test('its keys cannot be kept: the words, and a second restore works without a restart', () async {
      holds(['Zoë'], read: KeyThere([other]));
      await opens();
      world
        ..incoming = true
        ..keepFailsOnce = true;
      expect(await usesBackup(), keepSaid);
      expect([opening.stage, kept(), world.data!.names], [isA<NoKey>(), [other], ['Zoë']]);
      world.incoming = true;
      expect(await usesBackup(), isNull);
      expect(opening.stage, home(['Ben']));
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
      expect([opening.stage, kept()], [home(['Zoë']), [key]]);
    });

    test('keeping them failed, but they are there: the backup is opened', () async {
      await opens();
      world
        ..incoming = true
        ..keepFailsOnce = true
        ..keepsAnyway = true;
      expect(await usesBackup(), isNull);
      expect([opening.stage, kept()], [home(['Ben']), world.fileKeys]);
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
      expect(opening.stage, home(['Zoë']));
      expect([kept(), world.log.contains('/host/restore')], [[key], false]);
    });

    test('the key cannot be read just now: it says so, and nothing is brought back', () async {
      holds(['Zoë']);
      world.readsAs.addAll([KeyNone(), KeyNone()]);
      await opens();
      world
        ..incoming = true
        ..unreadable = true;
      expect(await usesBackup(), isNull);
      expect([opening.stage, world.log.contains('/host/restore')], [isA<KeyUnread>(), false]);
    });

    test('never over records that are open', () async {
      holds(['Zoë']);
      await opens();
      world.incoming = true;
      expect(await usesBackup(), isNull);
      expect([opening.stage, world.log.contains('/host/restore')], [home(['Zoë']), false]);
    });

    test('two at once: the second is told to wait, and it is brought back once', () async {
      await opens();
      world.incoming = true;
      unawaited(opening.useBackup('right'));
      expect(await usesBackup(), busySaid);
      expect(opening.stage, home(['Ben']));
      expect(world.log.where((step) => step == '/host/restore'), hasLength(1));
    });

    test('brought back, but it does not open at first: Try again opens it', () async {
      await opens();
      world
        ..incoming = true
        ..opensFail.add('space');
      expect(await usesBackup(), isNull);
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
      expect([opening.stage, asker.asked], [home(['Zoë']), 0]);
    });
  });

  group('the app is stopped', () {
    /// Runs [act] from a phone set up by [set], stopped at each step in turn; [then] looks at the next opening.
    Future<void> atEachStep(
      void Function() set,
      Future<void> Function() act,
      Future<void> Function(String step, List<String> log) then,
    ) async {
      for (var at = 1; ; at++) {
        world = World();
        openings.add(opening = Opening(world.engine, world, lock = newLock(asker)));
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
          expect(opening.stage, log.contains('restore: 200') ? isA<NoKey>() : isA<Welcome>(), reason: step);
          world.incoming = true;
          expect(await usesBackup(), isNull, reason: step);
          expect(opening.stage, home(['Ben']), reason: step);
        }
        expect(kept(), contains(world.data!.key), reason: step);
      });
    });

    test("at any step of a restore over records whose key is gone: they're there until the backup's have opened", () async {
      await atEachStep(
        () => holds(['Zoë'], read: KeyThere([other])),
        () {
          world.incoming = true; // the opening cleared any before
          return usesBackup();
        },
        (step, log) async {
          if (log.contains('kept')) return expect(opening.stage, home(['Ben']), reason: step);
          expect([opening.stage, world.data!.names], [isA<NoKey>(), ['Zoë']], reason: step);
          world.incoming = true;
          expect(await usesBackup(), isNull, reason: step);
          expect(opening.stage, home(['Ben']), reason: step);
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
      final lost = one(4);
      if (lost) {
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
        ..unreadable = world.keepFailsOnce = world.backupsFail = false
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
