import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide LockState;
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart' show PhoneFailed;

import 'fake_asker.dart';

const resumed = AppLifecycleState.resumed, inactive = AppLifecycleState.inactive, paused = AppLifecycleState.paused;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late File settings;
  late FakeAsker asker;
  late Future<Duration> Function() clock;
  late Duration now;
  final locks = <Lock>[];

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('lock');
    settings = File('${folder.path}/lock.json');
    asker = FakeAsker();
    now = const Duration(hours: 1);
    clock = () async => now;
    await appIs(resumed);
  });
  void drop() {
    for (final lock in locks) {
      lock.dispose();
    }
    locks.clear();
  }

  tearDown(() {
    drop();
    folder.deleteSync(recursive: true);
  });

  Lock make() {
    final lock = Lock(asker, () => clock(), settings);
    locks.add(lock);
    return lock;
  }

  Future<Lock> started() async {
    final lock = make();
    await lock.start(needed: true);
    return lock;
  }

  Future<void> goes(AppLifecycleState state) async {
    await appIs(state);
    await pumpEventQueue();
  }

  Future<void> away(Duration time) async {
    await goes(paused);
    now += time;
    await goes(resumed);
  }

  test('opens only on yes', () async {
    for (final (answer, said) in [(Asked.no, null), (Asked.tooMany, tooManySaid), (null, couldntSaid)]) {
      asker.answer = answer;
      final lock = await started();
      expect((lock.state, lock.said), (LockState.locked, said));
      await lock.unlock();
      expect((lock.state, lock.said), (LockState.locked, said));
      asker.answer = Asked.yes;
      await lock.unlock();
      expect((lock.state, lock.said), (LockState.open, null));
    }
  });

  test('no answer: locked, and blank until the phone says whether it has a lock', () async {
    asker.up = Completer();
    final lock = make();
    expect(lock.state, LockState.covered);
    unawaited(lock.start(needed: true));
    expect(lock.state, LockState.covered);
    await pumpEventQueue();
    expect(lock.state, LockState.locked);
    await lock.unlock(); // the prompt is up already
    expect(asker.asked, 1);
  });

  test('not needed: open at once, unasked, and it locks after being away', () async {
    final lock = make();
    unawaited(lock.start(needed: false));
    expect((lock.state, asker.asked), (LockState.open, 0));
    asker.answer = Asked.no;
    await away(const Duration(minutes: 1));
    expect((lock.state, asker.asked), (LockState.locked, 1));
  });

  test('59 s away stays open, 60 s away locks', () async {
    final lock = await started();
    asker.answer = Asked.no;
    await away(const Duration(seconds: 59));
    expect((lock.state, asker.asked), (LockState.open, 1));
    await away(const Duration(seconds: 60));
    expect((lock.state, asker.asked), (LockState.locked, 2));
  });

  test('away counts from hidden, by the clock that runs in sleep', () async {
    final lock = await started();
    asker.answer = Asked.no;
    await goes(inactive); // the notifications are pulled down over it: not away
    now += const Duration(hours: 1);
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.open, 1));

    await goes(paused);
    now += const Duration(seconds: 30);
    await goes(inactive); // seen, but not in front yet
    expect(lock.state, LockState.covered);
    await goes(paused);
    now += const Duration(seconds: 30);
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.locked, 2));
  });

  for (final (what, broken) in <(String, Future<Duration> Function(Duration))>[
    ('fails', (_) async => throw StateError('/data/user/0')),
    ('fails at once', (_) => throw StateError('/data/user/0')),
    ('goes back', (now) async => now - const Duration(hours: 2)),
    ('never answers', (_) => Completer<Duration>().future),
  ]) {
    test('a clock that $what locks it', () async {
      final lock = await started();
      asker.answer = Asked.no;
      await goes(paused);
      clock = () => broken(now);
      await goes(resumed);
      expect(lock.state, isNot(LockState.open));
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect((lock.state, asker.asked), (LockState.locked, 2));
    });
  }

  test('a time of leaving that was read late locks it', () async {
    // The phone may stop the app before its clock answers, and let it answer only on the return
    final lock = await started();
    asker.answer = Asked.no;
    final late = Completer<Duration>();
    clock = () => late.future;
    await goes(paused);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    now += const Duration(hours: 1);
    late.complete(now);
    clock = () async => now;
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.locked, 2));
  });

  test('gone again before the return was decided: decided anew, never by the old time', () async {
    final lock = await started();
    asker.answer = Asked.no;
    await goes(paused);
    final first = Completer<Duration>(), before = now;
    clock = () => first.future;
    await goes(resumed);
    expect(lock.state, LockState.covered);
    clock = () async => now;
    await goes(paused);
    now += const Duration(hours: 1);
    await goes(resumed);
    first.complete(before);
    await pumpEventQueue();
    expect((lock.state, asker.asked), (LockState.locked, 2));
  });

  test('right away: the prompt itself never locks it again', () async {
    final lock = await started();
    await lock.setAfter(Duration.zero);

    // Older Androids show the prompt as a screen of its own. Its answer comes after the return, or just before it
    for (final answerFirst in [false, true]) {
      final up = asker.up = Completer();
      final before = asker.asked;
      await away(Duration.zero);
      expect((lock.state, asker.asked), (LockState.locked, before + 1));
      await goes(paused);
      now += const Duration(minutes: 4);
      if (answerFirst) {
        await goes(inactive);
        up.complete(Asked.yes);
        await pumpEventQueue();
        expect(lock.state, isNot(LockState.open));
        now += const Duration(seconds: 1);
        await goes(resumed);
      } else {
        await goes(resumed);
        expect(lock.state, LockState.locked);
        up.complete(Asked.yes);
        await pumpEventQueue();
      }
      expect((lock.state, asker.asked), (LockState.open, before + 1));
    }

    // One drawn over the app, as on an iPhone
    final up = asker.up = Completer();
    await away(Duration.zero);
    final asked = asker.asked;
    await goes(inactive);
    up.complete(Asked.yes);
    await pumpEventQueue();
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.open, asked));
  });

  test('a yes that comes once the app was left is no pass for later', () async {
    asker.up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    await goes(paused);
    asker.up!.complete(Asked.yes);
    await pumpEventQueue();
    expect(lock.state, isNot(LockState.open));
    asker
      ..up = null
      ..answer = Asked.no;
    now += const Duration(minutes: 1);
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.locked, 2));
  });

  test('asks by itself once per return; after a cancel it waits for Unlock', () async {
    asker.answer = Asked.no;
    final lock = await started();
    expect(asker.asked, 1);
    await goes(inactive);
    await goes(resumed);
    expect(asker.asked, 1);
    await away(const Duration(seconds: 1)); // locked already: however short
    expect((lock.state, asker.asked), (LockState.locked, 2));

    for (final answerFirst in [false, true]) {
      final up = asker.up = Completer();
      unawaited(lock.unlock());
      await pumpEventQueue();
      final asked = asker.asked;
      await goes(paused);
      if (!answerFirst) await goes(resumed);
      up.complete(Asked.no);
      asker.up = null;
      await pumpEventQueue();
      await goes(resumed);
      expect((lock.state, asker.asked), (LockState.locked, asked));
    }
    asker.answer = Asked.yes;
    await lock.unlock();
    expect(lock.state, LockState.open);
  });

  // Android holds an answer back once the app is hidden, until it's seen again: a finger accepted just as they left
  for (final after in [Duration.zero, const Duration(minutes: 1), const Duration(minutes: 15)]) {
    final limit = Duration(minutes: after.inMinutes == 15 ? 15 : 5);
    for (final answer in [Asked.yes, Asked.no]) {
      for (final comes in [resumed, inactive, paused]) {
        test(
          '${answer.name}, held back, comes ${comes.name}, away for ${limit.inMinutes} min, lock after ${after.inMinutes}',
          () async {
            for (final (away, counts) in [(limit - const Duration(milliseconds: 1), true), (limit, false)]) {
              drop();
              final up = asker.up = Completer();
              asker.asked = 0;
              final lock = make();
              await lock.setAfter(after);
              unawaited(lock.start(needed: true));
              await pumpEventQueue();
              await goes(paused);
              now += away;
              await goes(comes);
              asker
                ..up = null
                ..answer = Asked.no;
              up.complete(answer);
              await pumpEventQueue();
              if (!counts && comes != resumed) expect(asker.asked, 1); // only in front
              await goes(resumed);
              final opens = counts && answer == Asked.yes;
              expect((lock.state, asker.asked), (opens ? LockState.open : LockState.locked, counts ? 1 : 2));
            }
          },
        );
      }
    }
  }

  for (final after in [Duration.zero, const Duration(minutes: 1)]) {
    for (final typing in [const Duration(seconds: 70), const Duration(minutes: 4)]) {
      test(
        '${typing.inSeconds} s on the passcode screen, lock after ${after.inMinutes}: in at the first try',
        () async {
          // Android 9 and 10: the screen hides the app, and the answer comes after the return or just before it
          for (final comes in [resumed, inactive]) {
            drop();
            final up = asker.up = Completer();
            asker.asked = 0;
            final lock = make();
            await lock.setAfter(after);
            unawaited(lock.start(needed: true));
            await pumpEventQueue();
            await goes(paused);
            now += typing;
            await goes(comes);
            up.complete(Asked.yes);
            await pumpEventQueue();
            await goes(resumed);
            expect((lock.state, asker.asked), (LockState.open, 1));
          }
        },
      );
    }
  }

  test("an answer after it was hidden doesn't count when the time can't be told", () async {
    final up = asker.up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    clock = () async => throw StateError('/data/user/0');
    await goes(paused);
    clock = () async => now;
    await goes(resumed);
    asker
      ..up = null
      ..answer = Asked.no;
    up.complete(Asked.yes);
    await pumpEventQueue();
    expect((lock.state, asker.asked), (LockState.locked, 2));
  });

  test('asking again: a yes that comes late is none', () async {
    for (final (away, counts) in [
      (const Duration(minutes: 4, seconds: 59), true),
      (const Duration(minutes: 5), false),
    ]) {
      drop();
      asker.answer = Asked.yes;
      final lock = await started();
      asker.asked = 0;
      final up = asker.up = Completer();
      final again = lock.askAgain();
      await goes(paused);
      now += away;
      await goes(resumed);
      asker
        ..up = null
        ..answer = Asked.no;
      up.complete(Asked.yes);
      expect(await again, counts);
      await pumpEventQueue();
      expect((lock.state, asker.asked), (counts ? LockState.open : LockState.locked, counts ? 1 : 2));
    }
  });

  for (final answer in [Asked.yes, Asked.no]) {
    test('${answer.name} while hidden goes for 5 seconds after it', () async {
      for (final (back, counts) in [(const Duration(milliseconds: 4999), true), (const Duration(seconds: 5), false)]) {
        drop();
        final up = asker.up = Completer();
        asker.asked = 0;
        final lock = make();
        await lock.setAfter(Duration.zero);
        unawaited(lock.start(needed: true));
        await pumpEventQueue();
        await goes(paused);
        asker
          ..up = null
          ..answer = Asked.no;
        up.complete(answer);
        await pumpEventQueue();
        now += back;
        await goes(resumed);
        final opens = counts && answer == Asked.yes;
        expect((lock.state, asker.asked), (opens ? LockState.open : LockState.locked, counts ? 1 : 2));
      }
    });
  }

  test('a prompt lost while it was hidden: Unlock stops it and asks again, and its answer is ignored', () async {
    final lost = asker.up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    await goes(paused);
    await lock.unlock(); // hidden: nothing to tap
    await goes(resumed);
    expect((lock.state, asker.asked, asker.stopped), (LockState.locked, 1, 0));
    final up = asker.up = Completer();
    unawaited(lock.unlock());
    await Future<void>.delayed(const Duration(milliseconds: 1100)); // it's given a second to end
    expect((lock.state, lock.said, asker.asked, asker.stopped), (LockState.locked, null, 2, 1));
    lost.complete(Asked.yes);
    await pumpEventQueue();
    expect(lock.state, LockState.locked);
    up.complete(Asked.yes);
    await pumpEventQueue();
    expect((lock.state, lock.said), (LockState.open, null));
  });

  test('the new prompt fails too: it says to close the app, until the phone answers', () async {
    asker.up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    await away(Duration.zero);
    asker
      ..up = null
      ..answer = null;
    await lock.unlock();
    expect((lock.state, lock.said), (LockState.locked, didntAnswerSaid));
    await lock.unlock();
    expect((lock.state, lock.said, asker.asked), (LockState.locked, didntAnswerSaid, 3));
    asker.answer = Asked.no;
    await lock.unlock();
    asker.answer = null;
    await lock.unlock();
    expect((lock.state, lock.said), (LockState.locked, couldntSaid));
  });

  test('the new prompt is lost too: it says to close the app, and still asks', () async {
    asker.up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    await away(Duration.zero);
    await lock.unlock().timeout(const Duration(milliseconds: 1500), onTimeout: () {});
    expect((lock.said, asker.asked), (null, 2));
    await lock.unlock(); // at once, a second tap: the prompt may still be coming
    expect((lock.said, asker.asked), (null, 2));
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    await lock.unlock().timeout(const Duration(milliseconds: 1500), onTimeout: () {});
    expect((lock.state, lock.said, asker.asked), (LockState.locked, didntAnswerSaid, 3));
  });

  test('no lock, says the phone, and then nothing: not blank for long', () async {
    asker
      ..hasLock = false
      ..up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    expect(lock.state, LockState.covered);
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect(lock.state, LockState.locked);
    asker.up = null;
    await lock.unlock();
    expect(lock.state, LockState.open);
  });

  test('asking again, and that prompt is lost: not blank for long, and Unlock asks', () async {
    final lock = await started();
    asker.up = Completer();
    final again = lock.askAgain();
    await away(Duration.zero);
    expect(lock.state, LockState.covered);
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    expect((lock.state, asker.asked), (LockState.locked, 2));
    asker.up = null;
    await lock.unlock();
    expect((lock.state, asker.asked), (LockState.open, 3));
    expect(await again, isFalse);
  });

  test('left with the prompt up, it asks again on the return', () async {
    asker.up = Completer();
    final lock = make();
    unawaited(lock.start(needed: true));
    await pumpEventQueue();
    await goes(paused);
    asker.up!.complete(Asked.no); // the phone takes it away
    asker.up = null;
    await pumpEventQueue();
    now += const Duration(minutes: 1);
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.open, 2));
  });

  test("never asks while the app isn't in front", () async {
    await goes(paused);
    final lock = make();
    await lock.start(needed: true);
    await goes(inactive);
    expect((lock.state, asker.asked), (LockState.covered, 0));
    await goes(resumed);
    expect((lock.state, asker.asked), (LockState.open, 1));
  });

  test('no screen lock: open, and phoneHasLock is false', () async {
    asker.hasLock = false;
    final lock = await started();
    expect((lock.state, lock.phoneHasLock), (LockState.open, false));
    expect(await lock.askAgain(), isTrue);
    await away(const Duration(hours: 1));
    expect((lock.state, lock.phoneHasLock), (LockState.open, false));
  });

  test('a phone that says it has no lock, and then not, stays locked', () async {
    asker
      ..hasLock = false
      ..up = (Completer()..complete(Asked.no));
    final lock = await started();
    expect((lock.state, lock.phoneHasLock), (LockState.locked, true));
  });

  test('a screen lock set up since asks at the next opening', () async {
    asker.hasLock = false;
    final lock = await started();
    asker
      ..hasLock = true
      ..answer = Asked.no;
    await away(
      const Duration(seconds: 10),
    ); // set up in the phone's settings: the home screen no longer says there's none
    expect((lock.state, lock.phoneHasLock), (LockState.open, true));
    expect((await started()).state, LockState.locked);
  });

  test('asking again: only a yes will do, and a no leaves it open', () async {
    final lock = await started();
    expect(await lock.askAgain(), isTrue);
    for (final answer in [Asked.no, Asked.tooMany, null]) {
      asker.answer = answer;
      expect(await lock.askAgain(), isFalse);
      expect((lock.state, lock.said), (LockState.open, null));
    }
    final asked = asker.asked;
    await goes(inactive);
    expect(await lock.askAgain(), isFalse);
    await goes(paused);
    expect(await lock.askAgain(), isFalse);
    now += const Duration(hours: 1);
    await goes(resumed);
    expect(lock.state, LockState.locked);
    expect(await lock.askAgain(), isFalse);
    expect(asker.asked, asked + 1);
  });

  test('asking again, and left for long meanwhile: a no locks it', () async {
    final lock = await started();
    final up = asker.up = Completer();
    final again = lock.askAgain();
    await away(const Duration(minutes: 1));
    expect(lock.state, LockState.covered);
    asker
      ..up = null
      ..answer = Asked.no;
    up.complete(Asked.no);
    expect(await again, isFalse);
    await pumpEventQueue();
    expect((lock.state, asker.asked), (LockState.locked, 3));
  });

  test('the setting is kept, and goes for the next time away', () async {
    final lock = await started();
    expect(lock.after, const Duration(minutes: 1));
    for (final after in lockAfterSaid.keys) {
      await lock.setAfter(after);
      expect((lock.after, make().after), (after, after));
    }
    await away(const Duration(minutes: 14));
    expect((lock.state, asker.asked), (LockState.open, 1));
    await expectLater(lock.setAfter(const Duration(days: 1)), throwsArgumentError);
    expect(lock.after, const Duration(minutes: 15));
  });

  test("a setting that can't be kept isn't taken, and no path is told", () async {
    final lock = await started();
    settings = File('${settings.path}/no/folder');
    File('${folder.path}/lock.json').writeAsStringSync('');
    final other = make();
    await expectLater(
      other.setAfter(Duration.zero),
      throwsA(isA<PhoneFailed>().having((e) => e.said, 'said', keepAfterSaid)),
    );
    expect((other.after, lock.after), (const Duration(minutes: 1), const Duration(minutes: 1)));
  });

  test('a damaged settings file means 1 minute', () {
    for (final text in [
      '',
      '{',
      '[]',
      '{}',
      '{"after": "0"}',
      '{"after": -1}',
      '{"after": 999999}',
      '{"after": null}',
    ]) {
      settings.writeAsStringSync(text);
      expect(make().after, const Duration(minutes: 1), reason: text);
    }
    settings.writeAsBytesSync([0xff, 0xfe, 0]);
    expect(make().after, const Duration(minutes: 1));
    settings.writeAsStringSync('{"after": 300}');
    expect(make().after, const Duration(minutes: 5));
  });

  test("the phone's own answers", () async {
    final phone = FakeAuthentication(), real = PhoneAsker(phone);
    for (final has in [true, false]) {
      phone.supported = has;
      expect(await real.phoneHasLock, has);
    }
    await real.stop();
    expect(phone.stopped, 1);
    phone.answer = () => true;
    expect(await real.ask(), Asked.yes);
    expect(phone.asked, ('Unlock Sanguity', false, false));
    phone.answer = () => false; // an iPhone's, when it wasn't the right person
    await expectLater(real.ask(), throwsA(anything));
    for (final code in LocalAuthExceptionCode.values) {
      phone.answer = () => throw LocalAuthException(code: code);
      final comes = switch (code) {
        LocalAuthExceptionCode.noCredentialsSet => Asked.noLock,
        LocalAuthExceptionCode.temporaryLockout || LocalAuthExceptionCode.biometricLockout => Asked.tooMany,
        LocalAuthExceptionCode.userCanceled || LocalAuthExceptionCode.systemCanceled => Asked.no,
        _ => null, // it went wrong: thrown, so the lock says so
      };
      if (comes == null) {
        await expectLater(real.ask(), throwsA(anything), reason: '$code');
      } else {
        expect(await real.ask(), comes, reason: '$code');
      }
    }
  });
}

class FakeAuthentication implements LocalAuthentication {
  bool supported = true;
  bool Function() answer = () => true;
  Object? asked;
  int stopped = 0;

  @override
  Future<bool> stopAuthentication() async {
    stopped++;
    return true;
  }

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Object? authMessages,
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    asked = (localizedReason, biometricOnly, persistAcrossBackgrounding);
    return answer();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
