import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';

import 'fake_channel.dart';
import 'small_phone.dart' show Stops;

Matcher failed(String said) => throwsA(isA<EngineFailed>().having((e) => e.said, 'said', said));
Matcher refused(int status, String said, [String? why]) => throwsA(
  isA<EngineRefused>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.said, 'said', said)
      .having((e) => e.why, 'why', why),
);

void main() {
  late FakeChannel channel;
  late Engine engine;

  setUp(() {
    channel = FakeChannel();
    engine = Engine(channel);
  });
  tearDown(() => engine.close());

  /// The engine is ready, and everything asked so far is sent.
  Future<void> opened() async {
    channel.ready();
    await engine.ready;
    await pumpEventQueue();
  }

  group("the phone's time zone", () {
    final asked = <Completer<String?>>[];
    var changes = 0;

    setUp(() {
      asked.clear();
      changes = 0;
      channel = FakeChannel();
      engine = Engine(channel, phoneZone: () => (asked..add(Completer())).last.future)..onZone = () => changes++;
    });

    /// What Python got, in order: a zone's name, or a request's path.
    List<Object?> got() => [
      for (final (head, _) in channel.sent) head['event'] == 'zone' ? head['name'] : head['path'],
    ];

    Future<void> says(String? zone) async {
      asked.last.complete(zone);
      await pumpEventQueue();
    }

    /// Open, on a Python that has New York's, as the phone does.
    Future<void> openedThere() async {
      channel.loaded(records: true, open: true, zone: 'America/New_York');
      channel.say({'event': 'ready', 'engine': 'abc'});
      await pumpEventQueue();
      await says('America/New_York');
      expect([asked.length, got()], [1, isEmpty]);
    }

    test('it is not asked before the engine is loaded', () async {
      engine.checkZone();
      await pumpEventQueue();
      expect(asked, isEmpty);
    });

    test('a new screen on a running Python: another one is handed over before anything else', () async {
      final opening = engine.open(['a2V5']);
      channel.loaded(records: true, open: true, zone: 'America/New_York');
      await pumpEventQueue();
      expect([asked.length, got()], [1, isEmpty]);
      await says('Asia/Tokyo');
      expect(got(), ['Asia/Tokyo', '/host/open']);
      channel.answer(channel.sent.last.$1['id'], 200, {});
      await opening;
    });

    test('at each return it is asked, and handed over only when changed, before the next request', () async {
      await openedThere();
      engine.checkZone();
      engine.get('/one').ignore();
      await says('America/New_York');
      expect(
        [asked.length, got()],
        [
          2,
          ['/one'],
        ],
      );
      engine.checkZone();
      engine.get('/two').ignore();
      await pumpEventQueue();
      expect(got(), ['/one']);
      await says('Asia/Tokyo');
      expect(got(), ['/one', 'Asia/Tokyo', '/two']);
      engine.checkZone();
      await says('Asia/Tokyo');
      expect((asked.length, got().length), (4, 3));
    });

    test('back twice at once: requests wait for the second answer too, and the last one counts', () async {
      await openedThere();
      engine.checkZone();
      engine.get('/one').ignore();
      await pumpEventQueue(); // it waits for the first
      engine.checkZone();
      asked[1].complete('America/New_York');
      await pumpEventQueue();
      expect(got(), isEmpty);
      engine.get('/two').ignore();
      await pumpEventQueue();
      expect(got(), isEmpty);
      await says('Asia/Tokyo');
      expect(got(), ['Asia/Tokyo', '/one', '/two']);
    });

    test('a request under way is answered all the same', () async {
      await openedThere();
      final one = engine.get('/one');
      await pumpEventQueue();
      engine.checkZone();
      channel.answer(channel.sent.last.$1['id'], 200, 'one');
      expect(await one, 'one');
      await says('Asia/Tokyo');
    });

    test("a phone that doesn't say, or a channel that breaks, holds nothing up", () async {
      await openedThere();
      engine.checkZone();
      final one = engine.get('/one');
      await says(null);
      expect(got(), ['/one']);
      channel.answer(channel.sent.last.$1['id'], 200, 'one');
      expect(await one, 'one');
      engine.checkZone();
      asked.last.completeError(StateError('/data/user/0'));
      engine.get('/two').ignore();
      await pumpEventQueue();
      expect(got(), ['/one', '/two']);
      channel.delivers = false;
      engine.checkZone();
      await says('Asia/Tokyo');
      channel.delivers = true;
      engine.checkZone();
      await says('Asia/Tokyo'); // Python didn't get it
      expect(got(), ['/one', '/two', 'Asia/Tokyo']);
    });

    test('closed meanwhile: a request that waited is told, and nothing is sent', () async {
      await openedThere();
      engine.checkZone();
      final one = expectLater(engine.get('/one'), failed(brokeSaid));
      await pumpEventQueue();
      engine.close();
      await says('Asia/Tokyo');
      await one;
      expect(got(), isEmpty);
    });

    test('the pages are told only when Python says that the days changed', () async {
      await openedThere();
      engine.checkZone();
      await says('Asia/Tokyo');
      expect(changes, 0);
      for (var n = 0; n < 2; n++) {
        channel.say({'event': 'zone', 'zone': 'Asia/Tokyo'});
        await pumpEventQueue();
        expect(changes, 1);
      }
    });

    test('one that Python could not set is handed over again at the next return, and so is the one before', () async {
      await openedThere();
      for (final zone in ['Mars/Olympus', 'Mars/Olympus', 'America/New_York']) {
        engine.checkZone();
        await says(zone);
        channel.say({'event': 'zone', 'zone': zone.startsWith('Mars') ? null : zone});
        await pumpEventQueue();
      }
      expect(got(), ['Mars/Olympus', 'Mars/Olympus', 'America/New_York']);
      expect(changes, 2); // the days went by the phone's own word meanwhile
    });
  });

  test("the words are the same as Python's", () {
    final source = File('python/phone_host/__init__.py').readAsStringSync();
    String? python(String name) {
      final strings = RegExp('^$name = \\(?((?:\\s*"[^"]*")+)', multiLine: true).firstMatch(source)?[1];
      return strings == null ? null : RegExp('"([^"]*)"').allMatches(strings).map((m) => m[1]).join();
    }

    expect(python('BROKE_SAID'), brokeSaid);
    expect(python('FAILED_SAID'), failedSaid);
    expect(python('NO_SPACE_SAID'), noSpaceSaid);
    expect(python('NO_KEY_SAID'), noKeySaid);
    expect(python('NEWER_RECORDS_SAID'), newerRecordsSaid);
  });

  /// What [engine]'s futures came to so far, in order.
  List<String> heard() {
    final heard = <String>[];
    engine.loaded.then((it) => heard.add('loaded ${it.records} ${it.restored} ${it.open}'), onError: (_) {});
    engine.ready.then((_) => heard.add('ready'), onError: (_) {});
    return heard;
  }

  test('loaded, then open, then ready; what was asked before waits until then', () async {
    final came = heard();
    final me = engine.get('/api/me');
    final opening = engine.open(['a2V5', 'b2xk']);
    await pumpEventQueue();
    expect([came, channel.sent], [isEmpty, isEmpty]);
    channel.loaded(records: true, restored: true);
    await pumpEventQueue();
    expect(came, ['loaded true true false']);
    final (head, body) = channel.sent.single;
    expect((head['method'], head['path']), ('POST', '/host/open'));
    expect(jsonDecode(utf8.decode(body)), {
      'keys': ['a2V5', 'b2xk'],
    });
    expect(engine.version, isNull);
    channel.say({'event': 'ready', 'engine': 'abc'});
    channel.answer(head['id'], 200, {});
    await opening;
    expect(came, ['loaded true true false', 'ready']);
    expect(engine.version, 'abc');
    await pumpEventQueue();
    expect(channel.sent.last.$1['path'], '/api/me');
    channel.answer(channel.sent.last.$1['id'], 200, 'me');
    expect(await me, 'me');
  });

  test('open refused, with why, can be done again', () async {
    channel.loaded(records: true);
    final came = heard();
    for (final why in ['space', 'key', 'newer', 'failed']) {
      final refusal = expectLater(engine.open(['a2V5']), refused(503, 'No.', why));
      await pumpEventQueue();
      channel.answer(channel.sent.last.$1['id'], 503, {'detail': 'No.', 'why': why});
      await refusal;
    }
    final odd = expectLater(engine.open(['a2V5']), refused(503, 'No.'));
    await pumpEventQueue();
    channel.answer(channel.sent.last.$1['id'], 503, {'detail': 'No.', 'why': 3});
    await odd;
    expect(came, ['loaded true false false']);
    final opening = engine.open(['a2V5']);
    await pumpEventQueue();
    channel.say({'event': 'ready', 'engine': 'abc'});
    channel.answer(channel.sent.last.$1['id'], 200, {});
    await opening;
    await engine.ready;
  });

  test("restore gives the backup's keys, and passes on the password as typed", () async {
    channel.loaded();
    final restoring = engine.restore(password: ' Ten  words ', replace: true);
    await pumpEventQueue();
    final (head, body) = channel.sent.single;
    expect((head['method'], head['path']), ('POST', '/host/restore'));
    expect(jsonDecode(utf8.decode(body)), {'password': ' Ten  words ', 'replace': true});
    channel.answer(head['id'], 200, {
      'keys': ['a2V5', 'b2xk'],
      'kept': true,
      'records': false,
    });
    final (:keys, :kept, :records) = await restoring;
    expect(
      [keys, kept, records],
      [
        ['a2V5', 'b2xk'],
        true,
        false,
      ],
    );
  });

  test('restore without a password says that there is none, and replaces nothing unasked', () async {
    channel.loaded();
    engine.restore().ignore();
    await pumpEventQueue();
    expect(jsonDecode(utf8.decode(channel.sent.single.$2)), {'password': null, 'replace': false});
  });

  test('refused to open: whether a restore is there; not if it does not say', () async {
    channel.loaded(restored: true);
    for (final (restored, expected) in [(true, true), (false, false), (null, false), ('yes', false)]) {
      final opening = expectLater(
        engine.open(['a2V5']),
        throwsA(isA<EngineRefused>().having((e) => e.restored, 'restored', expected)),
      );
      await pumpEventQueue();
      channel.answer(channel.sent.last.$1['id'], 503, {'detail': 'No.', 'why': 'failed', 'restored': ?restored});
      await opening;
    }
  });

  test('restore refused, or answered with no keys', () async {
    channel.loaded();
    for (final (status, answer, refusal) in [
      (400, {'detail': 'Not that.', 'why': 'password'}, refused(400, 'Not that.', 'password')),
      (409, {'detail': 'There are records.'}, refused(409, 'There are records.')),
      (507, {'detail': 'No room.'}, refused(507, 'No room.')),
      (200, {'keys': <String>[], 'kept': false}, refused(200, brokeSaid)),
      (
        200,
        {
          'keys': [3],
          'kept': false,
        },
        refused(200, brokeSaid),
      ),
      (200, null, refused(200, brokeSaid)),
    ]) {
      final asked = expectLater(engine.restore(), refusal, reason: '$answer');
      await pumpEventQueue();
      channel.answer(channel.sent.last.$1['id'], status, answer);
      await asked;
    }
  });

  test('closed for a restore: what is asked waits until it is open again', () async {
    await opened();
    channel.loaded();
    final me = engine.get('/api/me');
    await pumpEventQueue();
    expect((await engine.loaded).open, isFalse);
    expect(channel.sent, isEmpty);
    channel.ready();
    await pumpEventQueue();
    channel.answer(channel.sent.single.$1['id'], 200, 'me');
    expect(await me, 'me');
  });

  test('a request is sent as the host reads it, and its answer comes back', () async {
    final asked = [
      engine.get('/api/é', query: {'q': 'a b&c', 'n': '1'}),
      engine.post('/api/profiles', {'name': 'Zoë 🌻'}),
    ];
    await opened();
    final [(get, nothing), (post, body)] = channel.sent;
    expect(get, {
      'id': get['id'],
      'method': 'GET',
      'path': '/api/é',
      'query': 'q=a+b%26c&n=1',
      'type': 'application/json',
    });
    expect(nothing, isEmpty);
    expect(post, {
      'id': post['id'],
      'method': 'POST',
      'path': '/api/profiles',
      'query': '',
      'type': 'application/json',
    });
    expect(jsonDecode(utf8.decode(body)), {'name': 'Zoë 🌻'});
    channel.answer(get['id'], 200, ['é']);
    channel.say({'id': post['id'], 'status': 204, 'type': ''});
    expect(await Future.wait(asked), [
      ['é'],
      null,
    ]);
  });

  test('delete: no body, and the answer comes back', () async {
    final asked = engine.delete('/api/phone/backup/password');
    await opened();
    final (head, body) = channel.sent.single;
    expect([head['method'], head['path'], body], ['DELETE', '/api/phone/backup/password', isEmpty]);
    channel.answer(head['id'], 200, {'password': false});
    expect(await asked, {'password': false});
  });

  test('put and patch: the JSON is sent, and the answer comes back', () async {
    final asked = [
      engine.put('/api/line', {'was': 'a'}),
      engine.patch('/api/line', {'on': true}),
    ];
    await opened();
    expect(
      [for (final (head, body) in channel.sent) '${head['method']} ${head['path']} ${utf8.decode(body)}'],
      ['PUT /api/line {"was":"a"}', 'PATCH /api/line {"on":true}'],
    );
    for (final (head, _) in channel.sent) {
      channel.answer(head['id'], 200, head['method']);
    }
    expect(await Future.wait(asked), ['PUT', 'PATCH']);
  });

  test('a post is marked where it may be sent again, and only then', () async {
    engine.post('/api/doses', {}, once: 'one tap').ignore();
    engine.post('/api/doses', {}).ignore();
    await opened();
    expect([for (final (head, _) in channel.sent) head['once']], ['one tap', null]);
    expect(channel.sent.last.$1.containsKey('once'), isFalse);
  });

  test("a refusal has the rest of the engine's answer", () async {
    final asked = engine.post('/api/doses', {});
    await opened();
    channel.answer(channel.sent.single.$1['id'], 409, {'detail': 'It is logged already.', 'day': '2026-12-11'});
    await expectLater(
      asked,
      throwsA(isA<EngineRefused>().having((e) => e.answer, 'answer', containsPair('day', '2026-12-11'))),
    );
  });

  test('a picture: its bytes as they came; anything else under a yes is no answer, and a refusal is one', () async {
    final asked = [
      for (var n = 0; n < 4; n++) engine.picture('/api/page', query: {'width': '400'}),
    ];
    final [one, two, three, four] = asked;
    final others = [
      expectLater(two, refused(500, brokeSaid)),
      expectLater(three, refused(409, 'Not now.')),
      expectLater(four, refused(500, brokeSaid)),
    ];
    await opened();
    final ids = [for (final (head, _) in channel.sent) head['id']];
    expect(channel.sent.first.$1['query'], 'width=400');
    channel
      ..say({'id': ids[0], 'status': 200, 'type': 'image/png'}, [1, 255, 0])
      ..answer(ids[1], 200, {'pages': 3})
      ..answer(ids[2], 409, {'detail': 'Not now.', 'busy': true})
      ..say({'id': ids[3], 'status': 200, 'type': 'text/html'}, utf8.encode('<p>'));
    expect(await one, [1, 255, 0]);
    await others.wait;
  });

  test('to forget is asked once the engine is loaded, open or not; before that it has nothing', () async {
    await engine.forget();
    expect(channel.sent, isEmpty);
    channel.loaded(records: true);
    final asked = engine.forget();
    await pumpEventQueue();
    expect([for (final (head, _) in channel.sent) (head['method'], head['path'])], [('POST', '/host/forget')]);
    channel.answer(channel.sent.single.$1['id'], 200, {});
    await asked;
  });

  test('answers reach their own askers in any order', () async {
    await opened();
    final asked = [for (var i = 0; i < 50; i++) engine.get('/api/$i')];
    await pumpEventQueue();
    expect(channel.sent, hasLength(50));
    for (final (head, _) in channel.sent.reversed) {
      channel.answer(head['id'], 200, head['path']);
    }
    expect(await Future.wait(asked), [for (var i = 0; i < 50; i++) '/api/$i']);
  });

  test('a very large answer arrives whole', () async {
    await opened();
    final asked = engine.get('/api/big');
    await pumpEventQueue();
    final big = [for (var i = 0; i < 200000; i++) 'entry $i 🌻'];
    channel.answer(channel.sent.single.$1['id'], 200, big);
    expect(await asked, big);
  });

  test('asked before ready, sent once ready', () async {
    final asked = [engine.get('/api/1'), engine.get('/api/2')];
    await pumpEventQueue();
    expect(channel.sent, isEmpty);
    await opened();
    expect([for (final (head, _) in channel.sent) head['path']], ['/api/1', '/api/2']);
    for (final (head, _) in channel.sent) {
      channel.answer(head['id'], 200, head['path']);
    }
    expect(await Future.wait(asked), ['/api/1', '/api/2']);
  });

  test('ready again changes nothing', () async {
    await opened();
    final asked = engine.get('/api/me');
    await pumpEventQueue();
    await opened();
    expect(channel.sent, hasLength(1));
    channel.answer(channel.sent.single.$1['id'], 200, 'me');
    expect(await asked, 'me');
  });

  test('failed: everything throws what the engine said', () async {
    final asked = [
      for (final future in [
        engine.get('/api/me'),
        engine.loaded,
        engine.ready,
        engine.open(['a2V5']),
        engine.restore(),
      ])
        expectLater(future, failed('No space.')),
    ];
    channel.say({'event': 'failed', 'said': 'No space.'});
    await Future.wait(asked);
    channel.ready(); // too late: the screen has said that it failed
    await expectLater(engine.get('/api/me'), failed('No space.'));
    expect(channel.sent, isEmpty);
  });

  test('failed after loaded: what waits throws it, and so does what is asked after', () async {
    channel.loaded(records: true);
    final early = expectLater(engine.get('/api/early'), failed('No space.')); // still waits for ready
    final opening = expectLater(engine.open(['a2V5']), failed('No space.'));
    final restoring = expectLater(engine.restore(), failed('No space.'));
    await pumpEventQueue();
    channel.say({'event': 'failed', 'said': 'No space.'});
    await Future.wait([early, opening, restoring]);
    channel.answer(channel.sent.first.$1['id'], 200, {}); // too late
    await expectLater(engine.open(['a2V5']), failed('No space.'));
    await expectLater(engine.restore(), failed('No space.'));
    expect(channel.sent, hasLength(2));
  });

  test('failed once open: a request under way may have been done, so it says to look', () async {
    await opened();
    final asked = expectLater(engine.post('/api/profiles', {'name': 'Zoë'}), failed(brokeSaid));
    await pumpEventQueue();
    channel.say({'event': 'failed', 'said': failedSaid});
    await asked;
    await expectLater(engine.get('/api/me'), failed(failedSaid));
  });

  test('failed without words: ready throws failedSaid', () async {
    channel.say({'event': 'failed', 'said': 3});
    await expectLater(engine.ready, failed(failedSaid));
  });

  test('failed with nobody listening to ready is no unhandled error', () async {
    final unhandled = <Object>[];
    await runZonedGuarded(() async {
      final channel = FakeChannel();
      final engine = Engine(channel);
      channel.say({'event': 'failed', 'said': 'No space.'});
      await pumpEventQueue();
      engine.close();
      Engine(FakeChannel()).close();
      await pumpEventQueue();
    }, (error, _) => unhandled.add(error));
    expect(unhandled, isEmpty);
  });

  testWidgets('no word within openWithin: loaded throws, and so does the rest', (tester) async {
    final late = Engine(FakeChannel());
    Object? thrown;
    late.loaded.then<void>(
      (_) {},
      onError: (Object e) {
        thrown = e;
      },
    );
    final asked = expectLater(late.get('/api/me'), failed(tooSlowSaid));
    await tester.pump(const Duration(seconds: 59));
    expect(thrown, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect((thrown! as EngineFailed).said, tooSlowSaid);
    await asked;
    late.close();

    final slow = FakeChannel(), opening = Engine(slow);
    var gaveUp = false;
    opening.ready.catchError((_) => gaveUp = true);
    slow.loaded(records: true);
    await tester.pump(const Duration(hours: 1)); // an update of the records may take long
    expect(gaveUp, isFalse);
    opening.close();
    engine.close(); // setUp's: no timer may be left
  });

  testWidgets('the phone stopped the app as it opened, for however long: only what it ran counts', (tester) async {
    for (final answers in [true, false]) {
      final channel = FakeChannel(), engine = Engine(channel);
      Object? came;
      engine.loaded.then<void>((it) => came = it, onError: (Object e) => came = e);
      await tester.pump(const Duration(seconds: 2));
      tester.stops(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 3));
      expect(came, isNull);
      if (answers) {
        channel.loaded(records: true);
        await tester.pump();
        expect(came, isA<Loaded>());
      } else {
        await tester.pump(const Duration(seconds: 53));
        expect(came, isNull);
        await tester.pump(const Duration(seconds: 1)); // 59 of running, and one for the stop
        expect((came! as EngineFailed).said, tooSlowSaid);
      }
      engine.close();
    }
    engine.close(); // setUp's
  });

  test('409 with a detail throws EngineRefused with it', () async {
    await opened();
    final asked = expectLater(engine.post('/api/profiles', {}), refused(409, 'There is one already.'));
    await pumpEventQueue();
    channel.answer(channel.sent.single.$1['id'], 409, {'detail': 'There is one already.'});
    await asked;
  });

  test('500 with a body that is not JSON throws brokeSaid', () async {
    await opened();
    final asked = expectLater(engine.get('/api/me'), refused(500, brokeSaid));
    await pumpEventQueue();
    channel.say({
      'id': channel.sent.single.$1['id'],
      'status': 500,
      'type': 'text/plain',
    }, utf8.encode('Internal Server Error'));
    await asked;
  });

  test('an answer nobody can read throws brokeSaid', () async {
    await opened();
    for (final (name, status, body, said) in [
      ('a detail that is a list', 422, '{"detail": [{"msg": "x"}]}', 422),
      ('no detail', 404, '{}', 404),
      ('not an object', 400, '[1]', 400),
      ('a redirect', 307, '', 307),
      ('not JSON, though it went well', 200, '<p>', 200),
      ('no status', null, '{}', 500),
    ]) {
      final asked = expectLater(engine.get('/api/me'), refused(said, brokeSaid), reason: name);
      await pumpEventQueue();
      channel.say({'id': channel.sent.last.$1['id'], 'status': status, 'type': 'application/json'}, utf8.encode(body));
      await asked;
    }
  });

  test('a request that cannot be delivered throws brokeSaid', () async {
    await opened();
    channel.delivers = false;
    await expectLater(engine.get('/api/me'), refused(500, brokeSaid));
  });

  test('a send that throws is brokeSaid, and leaves nothing waiting', () async {
    final unhandled = <Object>[];
    await runZonedGuarded(() async {
      final channel = FakeChannel()..breaks = true;
      final engine = Engine(channel);
      channel.ready();
      await expectLater(engine.get('/api/me'), refused(500, brokeSaid));
      engine.close();
      await pumpEventQueue();
    }, (error, _) => unhandled.add(error));
    expect(unhandled, isEmpty);
  });

  test('what cannot be JSON fails through the future', () async {
    await opened();
    late final Future<Object?> asked;
    expect(() => asked = engine.post('/api/profiles', Object()), returnsNormally);
    await expectLater(asked, throwsA(isA<JsonUnsupportedObjectError>()));
    expect(channel.sent, isEmpty);
  });

  group('reading the words in documents', () {
    test('one that has just opened does it without being told, and what was said before it was open holds', () async {
      final opening = engine.open(['a2V5']);
      engine.readsWords(true);
      channel.loaded();
      await pumpEventQueue();
      channel.answer(channel.sent.single.$1['id'], 200, {});
      channel.say({'event': 'ready', 'engine': 'abc'});
      await opening;
      await pumpEventQueue();
      expect(channel.readsWords, isEmpty);
      engine
        ..readsWords(false)
        ..readsWords(false);
      await pumpEventQueue();
      expect(channel.readsWords, [false]);
    });

    test('begun in the background: it is told once it can be', () async {
      engine.readsWords(false);
      await pumpEventQueue();
      expect(channel.readsWords, isEmpty);
      await opened();
      expect(channel.readsWords, [false]);
    });

    test('a new screen finds it as an older one left it, so it is told', () async {
      await opened();
      expect(channel.readsWords, [true]);
    });

    test('one at a time, and the last one said is what holds', () async {
      channel.wordsAsked = [];
      await opened();
      engine
        ..readsWords(false)
        ..readsWords(true)
        ..readsWords(false);
      await pumpEventQueue();
      expect(channel.readsWords, [true]);
      channel.answer(channel.wordsAsked!.last, 200, {});
      await pumpEventQueue();
      expect(channel.readsWords, [true, false]);
      channel.answer(channel.wordsAsked!.last, 500, {'detail': 'x'}); // nobody knows then
      await pumpEventQueue();
      engine.readsWords(false);
      await pumpEventQueue();
      expect(channel.readsWords, [true, false, false]);
    });
  });

  test('close: everything still waiting throws, nothing is sent after', () async {
    await opened();
    final waiting = expectLater(engine.get('/api/1'), failed(brokeSaid));
    await pumpEventQueue();
    final justAsked = expectLater(engine.get('/api/2'), failed(brokeSaid));
    engine.close();
    engine.close();
    await Future.wait([waiting, justAsked]);
    await expectLater(engine.get('/api/3'), failed(brokeSaid));
    expect(channel.sent, hasLength(1));
    expect(channel.closed, isTrue);
  });

  test('close before ready: ready and what was asked throw', () async {
    final asked = expectLater(engine.get('/api/me'), failed(brokeSaid));
    final ready = expectLater(engine.ready, failed(brokeSaid));
    engine.close();
    await Future.wait([asked, ready]);
    expect(channel.sent, isEmpty);
  });

  test('news it does not know is ignored', () async {
    final asked = engine.get('/api/me');
    channel.say({'event': 'news', 'said': 'x'});
    channel.say({});
    channel.say({'event': 'loaded', 'records': 'yes', 'restored': false, 'open': false});
    channel.sayBytes(Uint8List.fromList([1, 2, 3]));
    await pumpEventQueue();
    expect(channel.sent, isEmpty);
    await opened();
    final id = channel.sent.single.$1['id'];
    channel.answer(99, 200, 'not asked');
    channel.answer('$id', 200, 'no id of ours');
    channel.answer(id, 200, 'me');
    channel.answer(id, 200, 'twice');
    expect(await asked, 'me');
  });
}
