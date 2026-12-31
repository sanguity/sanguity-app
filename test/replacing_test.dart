import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_backups.dart' show recordedBackups;
import 'fake_world.dart' show backupSaid;
import 'openings.dart';

/// Removing somebody, and a backup in the place of what's on the phone: the parts of an opening that take records away.
void main() {
  eachOnANewPhone();

  /// Damaged as they open, by the engine's word.
  Future<CouldntOpen> opensDamaged({int times = 1}) async {
    holds(['Ben']);
    world.opensFail.addAll(['damaged!', for (var n = 1; n < times; n++) 'damaged!']);
    return await opens() as CouldntOpen;
  }

  /// The page is up; it ends as [leaves] completes. What each try came to is in [came].
  late Future<bool> Function(String?) use;
  late Future<String?> Function(String?) look;
  late Completer<void> leaves;
  Future<void> replaces() async {
    leaves = Completer();
    unawaited(
      opening.replaceWith((it, says) {
        use = it;
        look = says;
        return leaves.future;
      }),
    );
    await pumpEventQueue();
  }

  Future<Object> tries([String? password]) async {
    Object came = 'waits';
    unawaited(use(password).then((it) => came = it, onError: (Object e) => came = e));
    await pumpEventQueue();
    return came;
  }

  Future<Stage> left() async {
    leaves.complete();
    await pumpEventQueue();
    return opening.stage;
  }

  void picks({List<String> names = const ['Zoë'], List<String>? keys}) {
    world
      ..incoming = true
      ..fileNames = names
      ..fileKeys = keys ?? [other];
  }

  group('records that are damaged', () {
    test('are told by their kind, and the way is the one that says that all is replaced', () async {
      final stage = await opensDamaged();
      expect([stage.said, stage.damaged, stage.takesBackup], [damagedSaid, true, false]);
    });

    test('any other failure has no such way', () async {
      holds(['Ben']);
      world.opensFail.add('failed!');
      expect((await opens() as CouldntOpen).damaged, isFalse);
      expect(world.replaces, isEmpty);
    });

    test('and so where the engine opens, but cannot say whose they are', () async {
      holds(['Ben']);
      world.noMe = (409, {'detail': 'Some of it is damaged.', 'damaged': true});
      final stage = await opens() as CouldntOpen;
      expect([stage.said, stage.damaged], ['Some of it is damaged.', true]);
    });

    test('are what Home has to tell, where the engine says so', () async {
      holds(['Ben']);
      world.damaged = 'Some of it is damaged.';
      expect((await opens() as Home).damaged, 'Some of it is damaged.');
    });
  });

  test("what's said of whose a backup is, played here, is as the engine says it", () {
    final said = (recordedBackups['look']!['answer'] as Map)['said'] as String;
    final day = RegExp(r'It was saved on .*\.$'), name = RegExp('“(.*?)”').firstMatch(said)![1]!;
    expect(said.replaceFirst(day, ''), backupSaid([name]).replaceFirst(day, ''));
    expect(said, matches(RegExp(r'It was saved on \w{3}, \w{3} \d+, \d{4}, \d+:\d\d\u00a0[AP]M\.$')));
  });

  group('a backup in the place of what is here', () {
    test('of open records: nothing of them shows meanwhile, and then the backup is there', () async {
      holds(['Ben']);
      await opens();
      picks();
      await replaces();
      expect(opening.stage, isA<StillOpening>());
      expect(await tries(), true);
      expect(opening.stage, isA<StillOpening>()); // until the page has gone
      expect(await left(), home(['Zoë']));
      expect(world.replaces, [true]);
    });

    test('of damaged ones, also one with the same key, which would be kept if it were not said', () async {
      await opensDamaged();
      picks(keys: [key]);
      await replaces();
      expect(await tries(), true);
      expect(await left(), home(['Zoë']));
      expect((opening.stage as Home).kept, isFalse);
    });

    test('while something else goes on it is refused, and says so', () async {
      holds(['Ben']);
      await opens();
      world.saying = Completer();
      unawaited(opening.lookAgain());
      await expectLater(
        opening.replaceWith((_, _) async => fail('The page came')),
        throwsA(isA<EngineRefused>().having((it) => (it.why, it.said), 'why', ('busy', busySaid))),
      );
      world.saying!.complete();
      await pumpEventQueue();
      expect([opening.stage, world.replaces], [isA<Home>(), isEmpty]);
    });

    test('whose it is and when it was saved is known before anything goes, and the records stay open', () async {
      holds(['Ben']);
      final stage = await opens();
      picks(names: ['Zoë', 'Ada']);
      world.filePassword = 'three spoons';
      await replaces();
      await expectLater(look(null), throwsA(isA<EngineRefused>().having((e) => e.why, 'why', 'password')));
      expect(await look('three spoons'), backupSaid(['Zoë', 'Ada']));
      expect([world.replaces, world.openKey, world.incoming], [isEmpty, key, true]);
      expect(await left(), same(stage));
      expect(world.channels, 1); // no engine was opened anew
    });

    test('left without a try: all as it was, and no engine is opened anew', () async {
      holds(['Ben']);
      final stage = await opens();
      await replaces();
      expect(await left(), same(stage));
      expect([world.channels, world.replaces], [1, isEmpty]);
      final damaged = await opensDamaged();
      await replaces();
      expect(await left(), same(damaged));
    });

    test('one that cannot be used: the records are as they were, once the page has gone', () async {
      holds(['Ben']);
      await opens();
      picks();
      world.foreign = true;
      await replaces();
      expect(await tries(), isA<EngineRefused>().having((e) => e.why, 'why', 'file'));
      expect(await left(), home(['Ben']));
      expect(kept(), [key]);
    });

    test('a password, and then the right one', () async {
      holds(['Ben']);
      await opens();
      picks();
      world.filePassword = 'three spoons';
      await replaces();
      expect(await tries(), isA<EngineRefused>().having((e) => e.why, 'why', 'password'));
      expect(await tries('three spoons'), true);
      expect(await left(), home(['Zoë']));
    });

    test('its keys cannot be kept: said, the old ones open, and none of them show under the page', () async {
      holds(['Ben']);
      await opens();
      picks();
      world.keepFailsOnce = true;
      await replaces();
      expect(await tries(), isA<PhoneFailed>());
      expect(opening.stage, isA<StillOpening>());
      picks();
      expect(await tries(), true); // another try from the same page
      expect(await left(), home(['Zoë']));
    });

    test('a key the phone does not give: nothing is asked of the engine', () async {
      holds(['Ben']);
      await opens();
      picks();
      await replaces();
      world.unreadable = true;
      expect(await tries(), isA<PhoneFailed>());
      expect(world.replaces, isEmpty);
      world.unreadable = false;
      expect(await left(), home(['Ben']));
    });

    test('nothing else goes on while its page is up', () async {
      holds(['Ben']);
      await opens();
      await replaces();
      expect(await usesBackup(), busySaid);
      expect(await opening.addProfile('Zoë', once: 'x'), isNull);
      await triesAgain();
      expect(world.channels, 1);
      await left();
    });

    test('it waits until the app is in front', () async {
      holds(['Ben']);
      await opens();
      picks();
      await replaces();
      await appIs(AppLifecycleState.inactive);
      expect(await tries(), 'waits');
      expect(world.replaces, isEmpty);
      await appIs(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(world.replaces, [true]);
      expect(await left(), home(['Zoë']));
    });

    test('from nowhere else: not where the key is gone, or not given, nor at the first opening', () async {
      var asked = 0;
      Future<void> page(Object? _, Object? _) async => asked++;
      world.keys = KeyNone();
      expect(await opens(), isA<Welcome>());
      await opening.replaceWith(page);
      holds(['Ben'], read: KeyThere([other]));
      expect(await opens(), isA<NoKey>());
      await opening.replaceWith(page);
      holds(['Ben'], read: KeyUnreadable());
      expect(await opens(), isA<KeyUnread>());
      await opening.replaceWith(page);
      holds(['Ben']);
      world.opensFail.add('failed!');
      expect(await opens(), isA<CouldntOpen>());
      await opening.replaceWith(page);
      expect(asked, 0);
    });

    test('and none of the others says that anything is to be replaced', () async {
      holds(['Ben'], read: KeyThere([other]));
      expect(await opens(), isA<NoKey>());
      picks(keys: [key]);
      await usesBackup();
      expect(world.replaces, [false]);
      expect((opening.stage as Home).kept, isTrue);
    });
  });

  group('removing somebody', () {
    const isGone = 'Ben is removed from this phone.';

    Future<Object?> removes(String name, {int at = 0}) async {
      Object? came = 'waits';
      final whom = (opening.stage as Home).profiles[at];
      unawaited(opening.removeProfile(whom, name).then((it) => came = it, onError: (Object e) => came = e));
      await pumpEventQueue();
      return came;
    }

    test('the others are there, and what the engine says of it', () async {
      holds(['Ben', 'Zoë']);
      await opens();
      final zoe = (opening.stage as Home).profiles.last;
      world.removedSaid = 'Something was left.';
      expect(await removes('Ben'), 'Something was left.');
      expect(opening.stage, home(['Zoë']));
      expect((opening.stage as Home).profiles.single.person, zoe.person);
    });

    test('the last one: as at the first opening', () async {
      holds(['Ben']);
      await opens();
      expect(await removes('Ben'), isGone);
      expect(opening.stage, isA<Welcome>());
    });

    test('the engine says no: they stay', () async {
      holds(['Ben', 'Zoë']);
      await opens();
      expect(await removes('Bern'), isA<EngineRefused>().having((e) => e.status, 'status', 400));
      expect(opening.stage, home(['Ben', 'Zoë']));
    });

    for (final gone in [true, false]) {
      test('an answer that is an error, and they are ${gone ? 'gone' : 'there'}', () async {
        holds(['Ben', 'Zoë']);
        await opens();
        world
          ..noRemoving = (500, {'detail': brokeSaid})
          ..removesAnyway = gone;
        // (an older copy may still have their records, which the engine would have said)
        expect(await removes('Ben'), gone ? isNull : isA<EngineRefused>());
        expect(opening.stage, home([if (!gone) 'Ben', 'Zoë']));
      });
    }

    test("an answer that can't be read, and they are gone: nobody knows what it said", () async {
      holds(['Ben', 'Zoë']);
      await opens();
      world
        ..noRemoving = (200, 'lost')
        ..removesAnyway = true;
      expect(await removes('Ben'), isNull);
      expect(opening.stage, home(['Zoë']));
    });

    test('the engine ends before it answers: nothing is called removed, and no records show', () async {
      holds(['Ben', 'Zoë']);
      await opens();
      world.removing = Completer();
      Object? came = 'waits';
      final whom = (opening.stage as Home).profiles.first;
      unawaited(opening.removeProfile(whom, 'Ben').then((it) => came = it, onError: (Object e) => came = e));
      await pumpEventQueue();
      expect(came, 'waits');
      world.fail();
      await pumpEventQueue();
      expect(came, isNull);
      expect(opening.stage, isA<CouldntOpen>());
    });

    test('gone already', () async {
      holds(['Ben', 'Zoë']);
      await opens();
      world.data!.remove(0);
      expect(await removes('Ben'), isGone);
      expect(opening.stage, home(['Zoë']));
    });

    test('nobody can say who is left: no records show', () async {
      holds(['Ben', 'Zoë']);
      await opens();
      world.noNamesOnce = true;
      expect(await removes('Ben'), isGone); // the engine said that it's done
      expect(opening.stage, couldnt(brokeSaid));
      expect(await triesAgain(), home(['Zoë']));
    });

    test('nor whether it is done: nothing is called removed', () async {
      holds(['Ben', 'Zoë']);
      await opens();
      world
        ..noRemoving = (500, {'detail': brokeSaid})
        ..noNamesOnce = true;
      expect(await removes('Ben'), isNull);
      expect(opening.stage, couldnt(brokeSaid));
    });

    test('while something else goes on it says so, and nothing is asked', () async {
      holds(['Ben']);
      await opens();
      await replaces();
      final asked = world.log.length;
      await expectLater(
        opening.removeProfile(Profile(1, 'Ben'), 'Ben'),
        throwsA(isA<EngineRefused>().having((e) => e.why, 'why', 'busy')),
      );
      expect(world.log.length, asked);
      await left();
    });
  });

  test('another name is there once it is asked for, and the same person', () async {
    holds(['Ben']);
    await opens();
    final ben = (opening.stage as Home).profiles.single;
    world.data!.names[0] = 'Benedict';
    await opening.lookAgain();
    expect(opening.stage, home(['Benedict']));
    expect((opening.stage as Home).profiles.single.person, ben.person);
    world.noNamesOnce = true;
    await opening.lookAgain();
    expect(opening.stage, home(['Benedict'])); // as it was
  });
}
