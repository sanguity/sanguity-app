import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/engine/frames.dart';

/// Python's side, played by the test.
class FakeChannel implements Channel {
  final _messages = StreamController<Uint8List>(sync: true);
  final sent = <(Map<String, Object?>, Uint8List)>[];
  bool delivers = true, breaks = false, closed = false;

  @override
  Stream<Uint8List> get messages => _messages.stream;

  @override
  bool send(Uint8List bytes) {
    if (closed) throw StateError('sent after close');
    if (breaks) throw ArgumentError('/data/user/0');
    if (delivers) sent.add(unpack(bytes));
    return delivers;
  }

  @override
  void close() => closed = true;

  void say(Map<String, Object?> head, [List<int> body = const []]) => _messages.add(pack(head, body));
  void ready() => say({'event': 'ready', 'engine': 'abc'});
  void answer(Object? id, int status, Object? json) =>
      say({'id': id, 'status': status, 'type': 'application/json'}, utf8.encode(jsonEncode(json)));
}

Matcher failed(String said) => throwsA(isA<EngineFailed>().having((e) => e.said, 'said', said));
Matcher refused(int status, String said) =>
    throwsA(isA<EngineRefused>().having((e) => e.status, 'status', status).having((e) => e.said, 'said', said));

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

  test("the words are the same as Python's", () {
    final source = File('python/phone_host/__init__.py').readAsStringSync();
    String? python(String name) {
      final strings = RegExp('^$name = \\(?((?:\\s*"[^"]*")+)', multiLine: true).firstMatch(source)?[1];
      return strings == null ? null : RegExp('"([^"]*)"').allMatches(strings).map((m) => m[1]).join();
    }

    expect(python('BROKE_SAID'), brokeSaid);
    expect(python('FAILED_SAID'), failedSaid);
  });

  test('a request is sent as the host reads it, and its answer comes back', () async {
    final asked = [
      engine.get('/api/é', query: {'q': 'a b&c', 'n': '1'}),
      engine.post('/api/profiles', {'name': 'Zoë 🌻'}),
    ];
    await opened();
    final [(get, nothing), (post, body)] = channel.sent;
    expect(get, {'id': get['id'], 'method': 'GET', 'path': '/api/é', 'query': 'q=a+b%26c&n=1', 'type': 'application/json'});
    expect(nothing, isEmpty);
    expect(post, {'id': post['id'], 'method': 'POST', 'path': '/api/profiles', 'query': '', 'type': 'application/json'});
    expect(jsonDecode(utf8.decode(body)), {'name': 'Zoë 🌻'});
    channel.answer(get['id'], 200, ['é']);
    channel.say({'id': post['id'], 'status': 204, 'type': ''});
    expect(await Future.wait(asked), [
      ['é'],
      null,
    ]);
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

  test('failed: ready throws what the engine said', () async {
    final asked = expectLater(engine.get('/api/me'), failed('No space.'));
    final ready = expectLater(engine.ready, failed('No space.'));
    channel.say({'event': 'failed', 'said': 'No space.'});
    await Future.wait([asked, ready]);
    await expectLater(engine.get('/api/me'), failed('No space.'));
    expect(channel.sent, isEmpty);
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

  testWidgets('no word within openWithin: ready throws', (tester) async {
    final late = Engine(FakeChannel());
    Object? thrown;
    late.ready.then((_) {}, onError: (Object e) {
      thrown = e;
    });
    final asked = expectLater(late.get('/api/me'), failed(tooSlowSaid));
    await tester.pump(const Duration(seconds: 59));
    expect(thrown, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect((thrown! as EngineFailed).said, tooSlowSaid);
    await asked;
    late.close();
    engine.close(); // setUp's: no timer may be left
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
    channel.say({'id': channel.sent.single.$1['id'], 'status': 500, 'type': 'text/plain'}, utf8.encode('Internal Server Error'));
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
    channel._messages.add(Uint8List.fromList([1, 2, 3]));
    await pumpEventQueue();
    expect(channel.sent, isEmpty);
    await opened();
    final id = channel.sent.single.$1['id'];
    channel.answer(99, 200, 'not asked');
    channel.answer('$id', 200, 'no id of ours');
    channel.say({'event': 'failed', 'said': 'too late'});
    channel.answer(id, 200, 'me');
    channel.answer(id, 200, 'twice');
    expect(await asked, 'me');
  });
}
