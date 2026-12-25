import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/reminders.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_reminder_phone.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late FakeReminderPhone phone;
  late FakeChannel channel;
  late Engine engine;
  late Reminders reminders;
  const one = '2026-12-12T01:00:00Z', two = '2026-12-12T13:00:00Z';

  FakeChannel openChannel() => FakeChannel()
    ..say({'event': 'loaded', 'records': true, 'restored': false, 'open': true, 'zone': 'America/New_York'})
    ..say({'event': 'ready', 'engine': 'abc'});

  setUp(() async {
    await appIs(AppLifecycleState.resumed);
    phone = FakeReminderPhone();
    engine = Engine(channel = openChannel());
    reminders = Reminders(phone, now: () => DateTime.utc(2026, 12, 11, 17));
    addTearDown(() {
      reminders.dispose();
      engine.close();
    });
  });

  /// What was asked and not yet answered.
  int asked() => channel.sent.length;

  /// The engine's next answer.
  Future<void> answers(Object? body, {int status = 200}) async {
    await pumpEventQueue();
    channel.answer(channel.sent.last.$1['id'], status, body);
    await pumpEventQueue();
  }

  Future<void> opens(Object? body) async {
    reminders.opened(engine);
    await answers(body);
  }

  test('the records open: the engine is asked, and the phone gets each as it is', () async {
    await opens(
      answerOf(
        [due('a', one), due('b', two, name: 'Ada', profile: 2), due('c', two, profile: null)],
        due: [due('z', '2026-12-11T13:00:00Z'), due('y', '2026-12-11T15:00:00Z', profile: null)],
        unsure: [3],
      ),
    );
    expect(channel.sent.single.$1, containsPair('path', '/api/phone/reminders'));
    final (:all, due: come, :unsure, :zone) = phone.told.single;
    expect(
      [for (final it in all) (it.id, it.at, it.said, it.profile)],
      [
        ('a', DateTime.utc(2026, 12, 12, 1), 'Sanguity: a dose is due for Ben', 1),
        ('b', DateTime.utc(2026, 12, 12, 13), 'Sanguity: a dose is due for Ada', 2),
        ('c', DateTime.utc(2026, 12, 12, 13), 'Sanguity: a dose is due for Ben', null),
      ],
    );
    expect(
      [for (final it in come) (it.id, it.at, it.said, it.profile)],
      [
        ('z', DateTime.utc(2026, 12, 11, 13), 'Sanguity: a dose is due for Ben', 1),
        ('y', DateTime.utc(2026, 12, 11, 15), 'Sanguity: a dose is due for Ben', null),
      ],
    );
    expect(
      [unsure, zone],
      [
        {3},
        'America/New_York',
      ],
    );
  });

  // As in a test on a phone, whose messages come outside the zone the app was started in
  test('closed after they were set again from outside: nothing is thrown', () async {
    await opens(answerOf([due('a', one)]));
    final thrown = <Object>[];
    runZonedGuarded(reminders.changed, (error, _) => thrown.add(error));
    await answers(answerOf([due('a', one)]));
    expect(phone.told, hasLength(2));
    reminders.closed();
    await pumpEventQueue();
    expect(thrown, isEmpty);
  });

  test('an answer with none takes them all away; an error, or one that is odd as a whole, touches nothing', () async {
    await opens(answerOf([due('a', one)], notices: ['Not every reminder for Ben could be worked out.']));
    expect(phone.last, ['a']);
    for (final (body, status) in <(Object?, int)>[
      ({'detail': brokeSaid}, 500),
      (null, 200),
      ([], 200),
      ({'reminders': <Object>[]}, 200),
      ({...answerOf([]), 'reminders': 'none'}, 200),
      ({...answerOf([]), 'due': null}, 200), // an engine from before there was one
      (answerOf([], due: ['a']), 200), // an engine that told only which
      (answerOf([], due: [due('a', one), due('b', 'today')]), 200),
      (answerOf([], unsure: ['1']), 200),
      (
        answerOf([
          {'id': 'a'},
        ]),
        200,
      ),
    ]) {
      reminders.changed();
      await answers(body, status: status);
      expect([phone.told.length, reminders.notices.length], [1, 1], reason: '$body');
    }
    reminders.changed();
    await answers(answerOf([]));
    expect([phone.told.length, phone.last, reminders.notices], [2, isEmpty, isEmpty]);
  });

  test('what is odd in an answer is left out, or cut', () async {
    await opens(
      answerOf(
        [
          due('past', '2026-12-11T16:59:59Z'),
          due('now', '2026-12-11T17:00:00Z'),
          due('no day', '2026-02-30T01:00:00Z'),
          due('local', '2027-01-01T01:00:00'),
          due('words', 'tomorrow'),
          due('', one),
          due('a/b', one),
          {...due('whose', one), 'profile': '1'},
          {...due('silent', one), 'said': ' '},
          {'id': 'half', 'at': one},
          null,
          'one',
          due('late', two),
          {...due('long', one), 'said': '🌻' * 300},
          due('late', one),
        ],
        due: [due('z', '2026-12-11T16:00:00Z')],
        notices: ['Said.', 3],
      ),
    );
    expect(phone.last, ['long', 'late']);
    expect(phone.told.single.all.first.said, '🌻' * 200);
    expect(idsOf(phone.told.single.due), ['z', 'past', 'now']); // two came while the answer was on its way
    expect(reminders.notices, ['Said.']);
  });

  test('never more than 64: the next ones', () async {
    final all = [
      for (var n = 0; n < 99; n++) due('n$n', DateTime.utc(2027, 1, 1, n).toIso8601String().replaceFirst('.000', '')),
    ];
    await opens(answerOf([...all.reversed]));
    expect(phone.last, [for (var n = 0; n < 64; n++) 'n$n']);
  });

  test('set again when the app is left and returned to, and when the clock or its zone is another', () async {
    await opens(answerOf([due('a', one)]));
    for (final occasion in <FutureOr<void> Function()>[
      () => appIs(AppLifecycleState.paused),
      () => appIs(AppLifecycleState.resumed),
      () => phone.clock(),
      () => reminders.changed(),
      () => reminders.opened(engine),
    ]) {
      final before = (asked(), phone.told.length);
      await occasion();
      await answers(answerOf([due('a', one)]));
      expect((asked(), phone.told.length), (before.$1 + 1, before.$2 + 1));
    }
  });

  test(
    'a flight east: the phone gets the one that is over there whole, with the zone; else the same zone as before',
    () async {
      await opens(answerOf([due('eight-York', two)]));
      await appIs(AppLifecycleState.paused);
      await answers(answerOf([due('eight-York', two)]));
      final late = answerOf(
        [due('tomorrow', '2026-12-13T08:00:00Z')],
        due: [due('eight-London', '2026-12-11T08:00:00Z')],
      );
      // An answer that was on its way as the zone changed goes by the old one
      reminders.changed();
      await pumpEventQueue();
      final before = channel.sent.last.$1['id'];
      phone.clock();
      channel.answer(before, 200, answerOf([due('eight-York', two)]));
      await pumpEventQueue(); // the engine's messages come one by one
      channel.say({'event': 'zone', 'zone': 'Europe/London'});
      await answers(answerOf([due('eight-York', two)])); // asked for before that too
      await answers(late);
      await appIs(AppLifecycleState.resumed);
      await answers(late);
      const york = 'America/New_York []', london = 'Europe/London [eight-London]';
      expect([for (final it in phone.told) '${it.zone} ${idsOf(it.due)}'], [york, york, york, london, london]);
      expect(phone.told.last.due.single.said, 'Sanguity: a dose is due for Ben');
    },
  );

  test("an answer of the zone before, come after the new zone's word: not set, and asked for again", () async {
    await opens(answerOf([due('eight-York', two)]));
    reminders.changed();
    await pumpEventQueue();
    channel.say({'event': 'zone', 'zone': 'Europe/London'});
    await answers(answerOf([due('eight-York', two)], notices: ['Said.']));
    expect([asked(), phone.told.length, reminders.notices], [3, 1, isEmpty]);
    await answers(answerOf([], due: [due('eight-London', '2026-12-11T08:00:00Z')]));
    expect([asked(), phone.told.length], [3, 2]);
    expect('${phone.told.last.zone} ${idsOf(phone.told.last.due)}', 'Europe/London [eight-London]');
  });

  test('one at a time; what changes meanwhile is asked for once more, after it', () async {
    phone.takes = Completer();
    await opens(answerOf([due('a', one)]));
    reminders
      ..changed()
      ..changed()
      ..changed();
    await pumpEventQueue();
    expect([asked(), phone.told.length], [1, 1]);
    phone.takes!.complete();
    phone.takes = null;
    await answers(answerOf([]));
    expect([asked(), phone.told.length], [2, 2]);
    reminders.changed(); // while the engine is still answering
    await pumpEventQueue();
    reminders.changed();
    await answers(answerOf([]));
    await answers(answerOf([]));
    expect([asked(), phone.told.length], [4, 4]);
  });

  test('closed records: nothing is asked, what is set stays, and an answer still to come sets nothing', () async {
    await opens(answerOf([due('a', one)]));
    reminders.changed();
    await pumpEventQueue();
    reminders.closed();
    await answers(answerOf([]));
    reminders.changed();
    await pumpEventQueue();
    expect([asked(), phone.told.length], [2, 1]);
  });

  test('other records: all goes at once, also while the engine never answers', () async {
    await opens(answerOf([due('a', one)], notices: ['Said.']));
    reminders.changed();
    await pumpEventQueue();
    reminders.closed();
    await reminders.clear();
    expect([phone.told.last.all, phone.told.last.due, reminders.notices], [isEmpty, isEmpty, isEmpty]);
    // One that the phone didn't hear of comes before the next answer
    phone.fails = true;
    await reminders.clear();
    phone.fails = false;
    final before = phone.told.length;
    reminders.opened(engine);
    await answers(answerOf([due('b', one)]));
    expect([for (final it in phone.told.skip(before)) it.all.length], [0, 1]);
  });

  test('other records: a tap on one of the old ones counts no more, whenever it is heard of', () async {
    phone.tap = (profile: 1, at: null);
    phone.tapped();
    await pumpEventQueue();
    expect(reminders.tap, (profile: 1, at: null));
    phone.takes = Completer();
    final cleared = reminders.clear();
    expect(reminders.tap, isNull);
    await pumpEventQueue();
    phone.tap = (profile: 1, at: null); // before the phone has taken them away
    phone.tapped();
    await pumpEventQueue();
    phone.tap = (profile: 1, at: null); // and the app hasn't heard of this one yet
    phone.takes!.complete();
    phone.takes = null;
    await cleared;
    phone.tapped();
    await pumpEventQueue();
    expect(reminders.tap, isNull);
    phone.tap = (profile: 2, at: null); // one of the new ones
    phone.tapped();
    await pumpEventQueue();
    expect(reminders.tap, (profile: 2, at: null));
  });

  testWidgets('a phone that never says it has set them: after 20 seconds the next occasion tries again', (
    tester,
  ) async {
    phone.takes = Completer();
    // Their own, in this test's time
    reminders.dispose();
    engine.close();
    engine = Engine(channel = openChannel());
    reminders = Reminders(phone, now: () => DateTime.utc(2026, 12, 11, 17));
    await tester.pump();
    reminders.opened(engine);
    await tester.pump();
    channel.answer(channel.sent.last.$1['id'], 200, answerOf([due('a', one)]));
    await tester.pump();
    reminders.changed();
    await tester.pump(const Duration(milliseconds: 19900));
    expect([asked(), phone.told.length], [1, 1]);
    phone.takes = null;
    await tester.pump(const Duration(milliseconds: 200));
    channel.answer(channel.sent.last.$1['id'], 200, answerOf([due('a', one)]));
    await tester.pump();
    expect([asked(), phone.told.length], [2, 2]);
  });

  testWidgets('nor does a phone that never says which was tapped keep the new records waiting', (tester) async {
    reminders.dispose();
    engine.close();
    engine = Engine(channel = openChannel());
    reminders = Reminders(phone, now: () => DateTime.utc(2026, 12, 11, 17));
    await tester.pump();
    phone.isSilent = true;
    unawaited(reminders.clear());
    reminders.opened(engine);
    await tester.pump(const Duration(milliseconds: 19900));
    expect([phone.told.length, asked()], [1, 0]);
    await tester.pump(const Duration(milliseconds: 200));
    channel.answer(channel.sent.last.$1['id'], 200, answerOf([due('a', one)]));
    await tester.pump();
    expect(
      [phone.told.length, phone.last],
      [
        2,
        ['a'],
      ],
    );
  });

  test('leave: said to be missing only where there are doses to remind of; given, they are set again', () async {
    phone.answer = Allowed.no;
    await opens(answerOf([due('backup', one, profile: null)]));
    expect([reminders.blockedFor(1), reminders.saysSomethingFor(1)], [null, false]);
    reminders.changed();
    await answers(answerOf([due('a', one)]));
    expect([reminders.blockedFor(1), reminders.saysSomethingFor(1)], [Allowed.no, true]);
    expect([reminders.blockedFor(2), reminders.saysSomethingFor(2)], [null, false], reason: "another person's");
    final before = phone.told.length;
    await appIs(AppLifecycleState.paused);
    phone.answer = Allowed.yes; // in the phone's settings
    await appIs(AppLifecycleState.resumed);
    await answers(answerOf([due('a', one)]));
    expect([reminders.blockedFor(1), phone.told.length > before], [null, true]);
  });

  group('the real phone', () {
    const name = MethodChannel('sanguity/reminders');
    final calls = <MethodCall>[];
    void says(Object? Function(MethodCall) answer) {
      calls.clear();
      messenger.setMockMethodCallHandler(name, (call) async {
        calls.add(call);
        return answer(call);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(name, null));
    }

    const real = RealReminderPhone();

    test('they are handed over as numbers and words', () async {
      says((_) => null);
      await real.set(
        [
          Reminder('a', DateTime.utc(2026, 12, 12, 1), 'Said.', 3),
          Reminder('b', DateTime.utc(2026, 12, 12, 1), 'Said.', null),
        ],
        due: [Reminder('z', DateTime.utc(2026, 12, 12), 'Said.', 3)],
        unsure: {3},
        zone: 'Asia/Tokyo',
      );
      expect(calls.single.arguments, {
        'reminders': [
          {'id': 'a', 'at': 1797037200000, 'said': 'Said.', 'profile': 3},
          {'id': 'b', 'at': 1797037200000, 'said': 'Said.'},
        ],
        'due': [
          {'id': 'z', 'at': 1797033600000, 'said': 'Said.', 'profile': 3},
        ],
        'unsure': [3],
        'zone': 'Asia/Tokyo',
      });
      await real.set(const []);
      expect(calls.last.arguments, {'reminders': <Object>[], 'due': <Object>[], 'unsure': <Object>[]});
    });

    test('a tap, none, and what the phone says of the leave', () async {
      says((_) => {'profile': 3});
      expect(await real.takeTap(), (profile: 3, at: null));
      says((_) => {'profile': 3, 'at': 1797033600000});
      expect(await real.takeTap(), (profile: 3, at: DateTime.fromMillisecondsSinceEpoch(1797033600000, isUtc: true)));
      says((_) => {'profile': null});
      expect(await real.takeTap(), (profile: null, at: null));
      says((_) => null);
      expect(await real.takeTap(), isNull);
      for (final allowed in Allowed.values) {
        says((_) => allowed.name);
        expect([await real.allowed(), await real.ask()], [allowed, allowed]);
      }
      expect(calls.last.arguments, {'quietly': false});
    });

    test('a phone that fails, or has no such side, breaks nothing', () async {
      for (final broken in [true, false]) {
        if (broken) says((_) => throw PlatformException(code: 'failed'));
        if (!broken) messenger.setMockMethodCallHandler(name, null);
        final engine = Engine(channel = openChannel());
        final theirs = Reminders(real, now: () => DateTime.utc(2026))..opened(engine);
        await answers(answerOf([due('a', one)]));
        await theirs.ask();
        await theirs.openSettings();
        expect([theirs.tap, theirs.blockedFor(1)], [null, null]);
        theirs.dispose();
        engine.close();
      }
    });
  });
}
