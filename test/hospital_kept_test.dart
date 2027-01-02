import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospital/fetching.dart';
import 'package:sanguity_app/hospital/sender.dart';

import 'fake_hospital.dart';

/// What a connection knows of the records that came by it: whose they are, and what the engine has of them.
void main() {
  late FakeHospital hospital;
  late FakeHospitalPhone phone;
  late Directory cache;
  late Connections all;
  Connection one() => all.all.single;

  /// The app, started anew with what the phone has.
  Future<void> starts() async {
    all = Connections(phone, listed(), cache: cache, client: client);
    await all.begin();
  }

  Map<String, Object?> kept() => jsonDecode(phone.storage.values.single) as Map<String, Object?>;

  setUp(() async {
    hospital = FakeHospital();
    phone = FakeHospitalPhone();
    cache = newFolder();
    await hospital.open();
    await starts();
    await all.connect(willowbrook);
  });

  /// Fetched, and the engine has it as its [job].
  Future<Fetched> gives(int job) async {
    final came = await all.fetch(one());
    await all.given(came, job);
    return came;
  }

  test("whose it is stays, also over a start and another sign-in; until it's said it's nobody's", () async {
    expect(one().whose, isNull);
    await all.belongs(one(), 3);
    expect(one().whose, 3);
    await starts();
    expect(one().whose, 3);
    await all.connect(willowbrook);
    expect(one().whose, 3);
    await starts();
    expect(one().whose, 3);
  });

  test(
    'what was sent is listed for each time, by kind alone, over a start and another sign-in, and goes with it',
    () async {
      await starts();
      expect(one().sent.values.single, containsAll(['connect', 'code', 'register', 'access', 'Patient']));
      await gives(5);
      final said = sentSaid((one().sent.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).last.value).join(' ');
      expect(said, startsWith('Asked for name, birth date and contact details, lab results, vitals, '));
      expect(said, isNot(contains('You signed in')));
      hospital.instead['Patient/$camilasId'] = (it) => it.say('', status: 500);
      await expectLater(all.fetch(one()), throwsA(isA<HospitalFault>()));
      await all.connect(willowbrook);
      await starts();
      expect(one().sent, hasLength(4), reason: 'one that failed was sent too');
      expect(jsonEncode(kept()['sent']), isNot(anyOf(contains(camilasId), contains('http'))));
      await all.disconnect(one());
      expect(phone.storage, isEmpty);
    },
  );

  test('of very many times the last ones are listed', () async {
    for (var i = 0; i < sentKept + 1; i++) {
      await all.done(await all.fetch(one()), added: false);
    }
    expect(one().sent, hasLength(sentKept));
    expect(one().sent.values.any((it) => it.contains('code')), isFalse);
  });

  test("what the engine was given is kept at once, and what the hospital didn't let it read", () async {
    hospital.instead['Encounter'] = (it) => it.say('', status: 403);
    await gives(5);
    await starts();
    expect(
      [one().jobs, one().refused, one().lastGood, one().last!.files],
      [
        {5},
        ['visits'],
        isNull,
        isEmpty,
      ],
    );
    hospital.instead.clear();
    await all.done(await gives(6), added: true);
    await starts();
    expect(
      [one().jobs, one().refused, one().lastGood],
      [
        {5, 6},
        isEmpty,
        isNotNull,
      ],
    );
  });

  test('what the person turned down is none of it', () async {
    final came = await gives(5);
    await all.done(came, added: false, job: 5);
    expect([one().jobs, one().lastGood, came.files.first.existsSync()], [isEmpty, isNull, false]);
    await starts();
    expect(one().jobs, isEmpty);
  });

  test('taken out again: it waits for the person, and then asks for everything', () async {
    await all.done(await gives(5), added: true);
    await all.done(await gives(6), added: true);
    expect(kept()['whole'], isNotEmpty);
    final last = one().lastGood;
    await all.compared(one(), there: {5, 9}, out: {});
    expect([one().isPaused, one().lastGood], [false, last]);
    await all.compared(one(), there: {5, 9}, out: {6});
    expect(
      [one().isPaused, one().lastGood, one().jobs, kept()['whole']],
      [
        true,
        last,
        {5},
        isEmpty,
      ],
    );
    await all.compared(one(), there: {9}, out: {5, 6});
    await starts();
    expect([one().isPaused, one().lastGood, one().jobs, one().staysConnected], [true, isNull, isEmpty, true]);
    await all.done(await gives(7), added: true);
    await starts();
    expect([one().isPaused, one().lastGood], [false, isNotNull]);
  });

  test("added, and the app ended before it was told: it's as of when the engine has it from", () async {
    await gives(5);
    await starts();
    final at = DateTime(2026, 12, 29, 18);
    await all.compared(one(), there: {9}, out: {}, at: at);
    expect(one().lastGood, isNull);
    await all.compared(one(), there: {5}, out: {}, at: at);
    await starts();
    expect(one().lastGood, at);
  });

  test('a fetch that is stopped ends at once, leaves nothing, and the connection stays', () async {
    final waits = Completer<void>();
    hospital.instead['Encounter'] = (it) async {
      await it.say('', status: 503, heads: {'retry-after': '60'});
      if (!waits.isCompleted) waits.complete();
    };
    all.stop(one()); // none goes on
    final going = expectLater(
      all.fetch(one()),
      throwsA(isA<HospitalFault>().having((it) => it.said, 'said', stoppedSaid)),
    );
    await waits.future;
    all.stop(one());
    await going.timeout(const Duration(seconds: 5));
    expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);
    hospital.instead.clear();
    expect((await all.fetch(one())).files, isNotEmpty);
  });

  test('of one that was let go of, nothing is kept any more', () async {
    final was = one(), came = await gives(5);
    await all.disconnect(was);
    await all.belongs(was, 2);
    await all.given(came, 6);
    await all.compared(was, there: {5}, out: {});
    await all.done(came, added: true);
    expect([all.all, phone.storage], [isEmpty, isEmpty]);
  });

  test('all that ever came is known by its numbers, but what was turned down', () async {
    await all.done(await gives(5), added: true);
    await all.compared(one(), there: {}, out: {5});
    await all.done(await gives(6), added: false, job: 6);
    await starts();
    await all.connect(willowbrook);
    expect(
      [one().jobs, one().brought],
      [
        isEmpty,
        {5},
      ],
    );
  });

  test("the birth date that the app wrote by it stays with it, and not where it's somebody else's now", () async {
    final day = DateTime(1980, 4, 30);
    await all.belongs(one(), 3);
    await all.bornGiven(one(), day);
    await starts();
    await all.connect(willowbrook);
    await starts();
    expect(one().gaveBorn, day);
    await all.belongs(one(), 3);
    expect(one().gaveBorn, day);
    await all.belongs(one(), 2);
    await starts();
    expect(one().gaveBorn, isNull);
  });

  test("nothing is left of it once all that came was taken out, and then something is again", () async {
    expect(one().hasRecords, isFalse); // nothing came yet
    await all.done(await gives(5), added: true);
    await all.done(await gives(6), added: true);
    await all.compared(one(), there: {6}, out: {5});
    expect(one().hasRecords, isTrue);
    await all.compared(one(), there: {}, out: {5, 6});
    expect(one().hasRecords, isFalse);
    await gives(7);
    expect(one().hasRecords, isTrue);
  });

  test("nobody's again: so it's kept", () async {
    await all.belongs(one(), 3);
    await all.belongs(one(), null);
    await starts();
    expect(one().whose, isNull);
  });

  test("it's told as the person is back from the hospital's page, and not where they came to nothing", () async {
    final asked = <int>[];
    await all.connect(willowbrook, isBack: () => asked.add(hospital.forms.length));
    expect(asked, hasLength(1));
    phone.person = (_) async => null;
    asked.clear();
    expect(await all.connect(willowbrook, isBack: () => asked.add(1)), isNull);
    expect(asked, isEmpty);
  });

  test("that the phone is full is said only where it is", () {
    FileSystemException of(int? code) => FileSystemException('', '', code == null ? null : OSError('', code));
    expect(
      [
        for (final code in [28, 2, null]) notKept(of(code)).said,
      ],
      [noRoomForRecordsSaid, recordsNotKeptSaid, recordsNotKeptSaid],
    );
  });

  test('what an earlier version kept is read, and what makes no sense of it is not', () async {
    final id = phone.storage.keys.single;
    final it = kept()
      ..remove('whose')
      ..remove('last')
      ..remove('jobs')
      ..remove('isPaused');
    for (final odd in [
      const <String, Object?>{},
      const {
        'whose': 'Ben',
        'last': ['x'],
        'jobs': 'many',
        'isPaused': 1,
      },
      const {
        'last': [
          [5],
          'a',
          0,
          0,
        ],
        'jobs': ['a', null],
      },
    ]) {
      phone.storage[id] = jsonEncode({...it, ...odd});
      await starts();
      expect([one().whose, one().last, one().jobs, one().isPaused], [isNull, isNull, isEmpty, false], reason: '$odd');
    }
  });
}
