import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/as_sent.dart';
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/running.dart';

import 'fake_hospital.dart';

Matcher fault(String said, [Trouble? trouble]) => throwsA(
  isA<HospitalFault>()
      .having((it) => it.said, 'said', said)
      .having((it) => it.trouble, 'trouble', trouble ?? isA<Trouble>()),
);

void main() {
  final server = willowbrook.server, record = Uri.parse('$server/Patient/abc');
  late List<String> asked;

  Future<void> answers(Answering how) => onLoopback((it) {
    asked.add('${it.method} ${it.uri}');
    return how(it);
  });

  Sender sender({Duration silent = const Duration(seconds: 5), Duration whole = const Duration(seconds: 20)}) {
    final it = Sender(server, silent: silent, whole: whole);
    addTearDown(it.close);
    return it;
  }

  setUp(() => asked = []);

  test('notes what each request was for, and nothing of a strange address', () async {
    await answers((it) => it.say('{}'));
    final it = sender(), access = Uri.parse('https://${server.host}/oauth/token');
    expect(it.sent, isEmpty);
    for (final path in [
      'metadata',
      'Patient/abc',
      'Observation?patient=abc&category=laboratory',
      'Observation?category=Robin%20Example',
      'robin-example/1',
    ]) {
      await it.get(Uri.parse('$server/$path'), most: 10);
    }
    it.allowPost(access);
    const form = 'application/x-www-form-urlencoded';
    await it.post(access, body: 'grant_type=authorization_code&code=abc', type: form);
    await it.post(access, body: 'grant_type=else', type: form);
    await it.post(access, body: '{}', type: 'application/json');
    expect(it.sent, {
      ...{'connect', 'Patient', 'Observation laboratory', 'Observation', 'other', 'code', 'access', 'register'},
    });
  });

  test('what it refuses to send is not noted', () async {
    final it = sender();
    await expectLater(it.get(Uri.parse('https://other.example/Patient/abc'), most: 10), fault(elsewhereSaid));
    await expectLater(it.post(record, body: '', type: 'application/json'), fault(elsewhereSaid));
    expect(it.sent, isEmpty);
  });

  test('asks with the access, and has the whole answer', () async {
    await answers((it) {
      expect(it.headers.value('authorization'), 'Bearer abc');
      expect(it.headers.value('accept'), 'text/html');
      expect(it.headers.value('user-agent'), 'Sanguity');
      expect(it.headers.value('epic-client-id'), isNull);
      return it.say(
        'zoë',
        type: 'Text/HTML; charset=utf-8',
        status: 404,
        heads: {'retry-after': '7', 'date': HttpDate.format(DateTime.now())},
      );
    });
    final answer = await sender().get(record, access: 'abc', accept: 'text/html', most: 4);
    expect((answer.status, answer.type, utf8.decode(answer.bytes)), (404, 'text/html', 'zoë'));
    expect(answer.wait, const Duration(seconds: 7));
    expect(answer.date!.difference(DateTime.now()).abs(), lessThan(const Duration(seconds: 5)));
  });

  test("nothing goes anywhere but below the hospital's own server", () async {
    await answers((it) => it.say('{}'));
    final it = sender();
    for (final no in [
      'http://fhir.willowbrook.example/PRD/api/FHIR/R4/Patient/abc',
      'https://fhir.willowbrook.example/PRD/api/FHIR/R40/Patient/abc',
      'https://fhir.willowbrook.example/PRD/api/FHIR/R4/../Patient/abc',
      'https://fhir.willowbrook.example/PRD/api/FHIR/R4/%2e%2e%2fPatient/abc',
      'https://fhir.willowbrook.example:8443/PRD/api/FHIR/R4/Patient/abc',
      'https://me@fhir.willowbrook.example/PRD/api/FHIR/R4/Patient/abc',
      'https://other.example/api/FHIR/R4/Patient/abc',
      'https://fhir.willowbrook.example.evil.example/PRD/api/FHIR/R4/Patient/abc',
      '/PRD/api/FHIR/R4/Patient/abc',
      'file:///etc/hosts',
    ]) {
      await expectLater(it.get(Uri.parse(no), access: 'abc', most: 9), fault(elsewhereSaid), reason: no);
    }
    expect(asked, isEmpty);
    expect(() => Sender(Uri.parse('http://fhir.willowbrook.example/PRD')), fault(elsewhereSaid));
  });

  test("posts only where it was told that it may, letter for letter", () async {
    await answers((it) async => it.say(await utf8.decodeStream(it)));
    final it = sender(), token = Uri.parse('${FakeHospital.root}/oauth2/token');
    Future<Answer> post(Uri at) => it.post(at, body: 'a=ß', type: 'application/x-www-form-urlencoded');
    await expectLater(post(token), fault(elsewhereSaid));
    expect(() => it.allowPost(Uri.parse('http://fhir.willowbrook.example/PRD/oauth2/token')), fault(elsewhereSaid));
    it.allowPost(token);
    for (final no in ['$token/x', '$token?a=b', '${FakeHospital.root}/oauth2/register', '$server/Patient']) {
      await expectLater(post(Uri.parse(no)), fault(elsewhereSaid), reason: no);
    }
    expect(asked, isEmpty);
    expect(utf8.decode((await post(token)).bytes), 'a=ß');
    await expectLater(it.get(token, most: 9), fault(elsewhereSaid));
  });

  test('follows no redirect, not even to the same server', () async {
    await answers((it) => it.say('', status: 302, heads: {'location': '$server/Patient/xyz'}));
    expect((await sender().get(record, access: 'abc', most: 9)).status, 302);
    final post = sender()..allowPost(Uri.parse('${FakeHospital.root}/token'));
    expect((await post.post(Uri.parse('${FakeHospital.root}/token'), body: '', type: 'a/b')).status, 302);
    expect(asked, ['GET /PRD/api/FHIR/R4/Patient/abc', 'POST /PRD/token']);
  });

  test("a certificate that isn't this machine's ends it", () async {
    await answers((it) => it.say('{}'));
    final wrong = Uri.parse('https://wrong.example/R4');
    await expectLater(Sender(wrong).get(Uri.parse('$wrong/x'), access: 'abc', most: 9), fault(notSureSaid));
    expect(asked, isEmpty);
  });

  test('an answer may be so large and no larger, whatever it says of itself', () async {
    final sizes = [100, 101];
    await answers((it) => it.say(Uint8List(sizes.removeAt(0))));
    expect((await sender().get(record, most: 100)).bytes, hasLength(100));
    await expectLater(sender().get(record, most: 100), throwsA(isA<TooLarge>()));
  });

  test('a small answer that unpacks to a huge one is cut off', () async {
    final packed = gzip.encode(Uint8List(50 << 20));
    expect(packed.length, lessThan(1 << 20));
    await answers((it) => it.say(packed, heads: {'content-encoding': 'gzip'}));
    await expectLater(sender().get(record, most: 1 << 20), throwsA(isA<TooLarge>()));
  });

  test('an answer without end is cut off by its size, and the server is hung up on', () async {
    final over = Completer<void>();
    await answers((it) async {
      it.response.contentLength = -1;
      final socket = await it.response.detachSocket();
      socket.done.ignore();
      socket.listen(null, onDone: over.complete, onError: (_) {});
      final part = '10000\r\n${' ' * 0x10000}\r\n';
      while (!over.isCompleted) {
        socket.write(part);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      socket.destroy();
    });
    await expectLater(sender().get(record, most: 1 << 20), throwsA(isA<TooLarge>()));
    await over.future.timeout(const Duration(seconds: 10));
  });

  test('one that says nothing, or stops halfway, or drips, is given up', () async {
    final how = <Answering>[
      (it) => Completer<void>().future,
      (it) {
        it.response
          ..bufferOutput = false
          ..write('{');
        return it.response.flush();
      },
      (it) async {
        it.response.bufferOutput = false;
        for (var i = 0; i < 100; i++) {
          it.response.write(' ');
          await it.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      },
    ];
    await answers((it) => how.removeAt(0)(it));
    const soon = Duration(milliseconds: 300);
    await expectLater(sender(silent: soon).get(record, most: 999), fault(tooSlowToSaid));
    await expectLater(sender(silent: soon).get(record, most: 999), fault(tooSlowToSaid));
    await expectLater(sender(whole: const Duration(seconds: 1)).get(record, most: 999), fault(tooSlowToSaid));
  });

  test('the app itself gives a silent one a minute, and one that drips five', () async {
    await answers((it) async {
      it.response
        ..bufferOutput = false
        ..contentLength = 1 << 20;
      while (!it.uri.path.endsWith('silent')) {
        it.response.add([65]); // for as long as somebody listens
        await it.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Completer<void>().future;
    });

    /// Given up after [early] and before [late], by the same clock.
    Future<void> endsBetween(Uri at, Duration early, Duration late) =>
        hurried(second: const Duration(milliseconds: 4), () async {
          final it = Sender(server), past = <Duration>{};
          final marks = [
            for (final mark in [early, late]) RunningTimer(mark, () => past.add(mark)),
          ];
          await expectLater(it.get(at, most: 1 << 20), fault(tooSlowToSaid));
          it.close();
          for (final mark in marks) {
            mark.cancel();
          }
          expect(past, {early});
        });

    await endsBetween(Uri.parse('$server/silent'), const Duration(seconds: 45), const Duration(seconds: 100));
    await endsBetween(record, const Duration(minutes: 4), const Duration(minutes: 6, seconds: 30));
  });

  test("what fails on the way says nothing of the address, and isn't a fault of the phone's", () async {
    await answers((it) async => (await it.response.detachSocket(writeHeaders: false)).destroy());
    await expectLater(sender().get(record, most: 9), fault(notThereSaid, Trouble.later));
    try {
      await sender().get(record, most: 9);
    } catch (e) {
      expect('$e', isNot(contains('Patient')));
    }
  });

  test('closed, it ends what goes on and sends nothing more', () async {
    final came = Completer<void>();
    await answers((it) {
      came.complete();
      return Completer<void>().future;
    });
    final it = sender(), going = expectLater(it.get(record, most: 9), fault(stoppedSaid));
    await came.future;
    it.close();
    await going;
    await expectLater(it.get(record, most: 9), fault(stoppedSaid));
    expect(asked, hasLength(1));
  });

  group('as it was sent', () {
    Map<String, Object?>? read(String text) => readSent(utf8.encode(text));

    test('a number stays the one it was, to the last zero', () {
      const text =
          r'{"a":5.10,"b":[7.0,-0.50,1e3,1E-2,12,0,-3,12345678901234567890],"c":"5.10 \"2.0\" \\","d":{"e":null,"f":true}}';
      expect(asSent(read(text)!), text);
      expect(wholeOf(read(text)!['b'] is List ? (read(text)!['b'] as List)[4] : null), 12);
      expect(wholeOf(read('{"a":1234567890123456}')!['a']), 1234567890123456);
      expect(wholeOf('12'), isNull);
    });

    test('a large one is read beside the screen, which goes on meanwhile', () async {
      final bytes = utf8.encode('{"a":[${'"some words of a record",' * 100000}5.10]}');
      var turns = 0;
      final beats = Timer.periodic(const Duration(milliseconds: 1), (_) => turns++);
      final it = await readBeside(bytes);
      beats.cancel();
      expect(asSent(it!), utf8.decode(bytes));
      expect(turns, greaterThan(3));
      expect(await readBeside(utf8.encode('{"a":5.10}')), isNotNull);
    });

    test('one with more in it than fits in the memory is nothing', () {
      for (final each in ['0,', '[],', '{},', '"",', 'null,']) {
        expect(read('{"a":[${each * 140000}0]}'), isNotNull, reason: each);
        expect(read('{"a":[${each * 350000}0]}'), isNull, reason: each);
      }
      expect(read('{"a":"${'[,' * 400000}"}'), isNotNull); // that's one text
    });

    test("a text that looks like our mark of a number can't spoil the file", () {
      for (final text in [
        r'{"a":"\u00015.1"}',
        r'{"\u00015.1":"x"}',
        r'{"a":"\"\u00015.1"}',
        r'{"a":"\u00015.1\"","b":2.50}',
        r'{"a":"\\\u00015.1"}',
      ]) {
        expect(jsonDecode(asSent(read(text)!)), isA<Map<String, Object?>>(), reason: text);
      }
    });

    test('what is no object, cut off or too deep is nothing', () {
      String deep(int n) => '{"a":${'[' * n}${']' * n}}';
      expect(read(deep(89)), isNotNull);
      for (final no in [
        '',
        '<html>',
        '[]',
        '"a"',
        '{"a":',
        '{"a":05.1}',
        '{"a":5.1.2}',
        '{"a":1.5x}',
        deep(90),
        '{"a":"b',
      ]) {
        expect(read(no), isNull, reason: no);
      }
      expect(readSent(Uint8List.fromList([0x7b, 0xff])), isNull);
      expect(readSent(utf8.encode('{"a":"${'["' * 200000}"}'.replaceAll('["', '['))), isNotNull);
    });
  });
}
