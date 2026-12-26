import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart' show failedSaid, tooSlowSaid;
import 'package:sanguity_app/phone/phone.dart';

import 'small_phone.dart' show Stops;

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('sanguity/phone');
  const phone = RealPhone();
  final asked = <MethodCall>[];

  /// The phone's side answers every call with [answer]'s result.
  void answers(Object? Function() answer) {
    asked.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return answer();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Never broken() => throw PlatformException(code: 'failed', message: '/data/user/0');
  Matcher failsSaying(String said) => throwsA(isA<PhoneFailed>().having((e) => e.said, 'said', said));

  final one = newKey(), two = newKey();

  test('a new key is 32 bytes, and never the same', () {
    expect(base64.decode(one), hasLength(32));
    expect(one, isNot(two));
  });

  test('the keys are read in their order', () async {
    answers(() => '$one\n$two');
    expect(await phone.readKeys(), isA<KeyThere>().having((read) => read.keys, 'keys', [one, two]));
  });

  test("only the phone's own word is taken for no key", () async {
    answers(() => null);
    expect(await phone.readKeys(), isA<KeyNone>());
    for (final odd in [
      '',
      'not a key',
      '$one\n',
      base64.encode([1, 2, 3]),
    ]) {
      answers(() => odd);
      expect(await phone.readKeys(), isA<KeyUnreadable>());
    }
    answers(broken);
    expect(await phone.readKeys(), isA<KeyUnreadable>());
    messenger.setMockMethodCallHandler(channel, null); // nobody there at all
    expect(await phone.readKeys(), isA<KeyUnreadable>());
  });

  test("the phone's time zone, or none, and never an error", () async {
    answers(() => 'America/New_York');
    expect(await phone.timeZone(), 'America/New_York');
    expect(asked.single.method, 'timeZone');
    answers(() => null);
    expect(await phone.timeZone(), isNull);
    answers(broken);
    expect(await phone.timeZone(), isNull);
    messenger.setMockMethodCallHandler(channel, null);
    expect(await phone.timeZone(), isNull);
  });

  testWidgets('a phone that never says its time zone does not hold the opening up', (tester) async {
    messenger.setMockMethodCallHandler(channel, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var done = false;
    unawaited(phone.timeZone().then((zone) => done = zone == null));
    await tester.pump(const Duration(seconds: 6));
    expect(done, isTrue);
  });

  test('keys are handed over whole, and what is no key never is', () async {
    answers(() => null);
    await phone.keepKeys([one, two]);
    expect(asked.single.arguments, {'text': '$one\n$two'});
    for (final odd in [
      <String>[],
      [''],
      [one, 'not a key'],
      ['$one\n$two'],
    ]) {
      await expectLater(phone.keepKeys(odd), throwsArgumentError);
    }
    expect(asked, hasLength(1));
  });

  /// What [asked] came to after [wait], while the phone doesn't answer; null is nothing yet.
  Future<List<Object?>> silent(WidgetTester tester, Future<Object?> Function() ask, Duration limit) async {
    messenger.setMockMethodCallHandler(channel, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final came = <Object?>[];
    unawaited(ask().then(came.add, onError: came.add));
    await tester.pump(limit - const Duration(milliseconds: 1));
    expect(came, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    return came;
  }

  testWidgets("a phone that doesn't answer: after 10 seconds the key can't be read, and that isn't none", (
    tester,
  ) async {
    expect(await silent(tester, phone.readKeys, const Duration(seconds: 10)), [isA<KeyUnreadable>()]);
  });

  testWidgets("a phone that doesn't answer: after 20 seconds the keys weren't kept", (tester) async {
    expect(await silent(tester, () => phone.keepKeys([one]), const Duration(seconds: 20)), [
      isA<PhoneFailed>().having((e) => e.said, 'said', keepSaid),
    ]);
  });

  testWidgets("a phone that doesn't answer: after a minute the folder isn't out of its backups, and nothing broke", (
    tester,
  ) async {
    expect(await silent(tester, () => phone.keepOutOfBackups().then((_) => 'done'), const Duration(seconds: 60)), [
      isA<PhoneFailed>().having((e) => e.said, 'said', tooSlowSaid),
    ]);
  });

  testWidgets('the phone stopped the app while it was asked: an answer after that still counts', (tester) async {
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final (what, ask, answer, right) in <(String, Future<Object?> Function(), Object?, Object?)>[
      ('readKey', phone.readKeys, one, isA<KeyThere>()),
      ('keepKey', () => phone.keepKeys([one]).then((_) => 'done'), null, 'done'),
      ('keepOutOfBackups', () => phone.keepOutOfBackups().then((_) => 'done'), null, 'done'),
      ('timeZone', phone.timeZone, 'Asia/Tokyo', 'Asia/Tokyo'),
    ]) {
      final answers = Completer<Object?>(), came = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (_) => answers.future);
      unawaited(ask().then(came.add, onError: came.add));
      await tester.pump(const Duration(seconds: 1));
      tester.stops(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 2));
      expect(came, isEmpty, reason: what);
      answers.complete(answer);
      await tester.pump();
      expect(came, [right], reason: what);
    }
  });

  test('a sheet: done, or cancelled', () async {
    for (final done in [true, false]) {
      answers(() => done);
      expect(await phone.saveFile('/a/b', 'c'), done);
      expect(await phone.pickFile('/a/b'), done);
    }
  });

  test("a page about a test opens in the phone's browser, and nothing else does, by the letters", () async {
    answers(() => null);
    const page = 'https://medlineplus.gov/lab-tests/a-test/?b=c';
    await phone.openPage(page);
    expect(
      [asked.single.method, asked.single.arguments],
      [
        'openPage',
        {'page': page},
      ],
    );
    for (final other in [
      'https://medlineplus.gov.evil.example/',
      'https://medlineplus.gov@evil.example/',
      r'https://medlineplus.gov\@evil.example/',
      r'https:\\medlineplus.gov/',
      'http://medlineplus.gov/',
      'https://medlineplus.gov',
      'https://medlineplus.gov:81/',
      ' https://medlineplus.gov/',
      'HTTPS://medlineplus.gov/',
      'https://evil.example/https://medlineplus.gov/',
      'intent://medlineplus.gov/#Intent;end',
      '',
    ]) {
      await expectLater(phone.openPage(other), failsSaying(browserSaid), reason: other);
    }
    expect(asked, hasLength(1));
    answers(broken);
    await expectLater(phone.openPage(page), failsSaying(browserSaid));
  });

  test("a failure has words for a person, never the phone's own", () async {
    answers(broken);
    await expectLater(phone.keepKeys([one]), failsSaying(keepSaid));
    await expectLater(phone.saveFile('/a/b', 'c'), failsSaying(saveSaid));
    await expectLater(phone.pickFile('/a/b'), failsSaying(pickSaid));
    await expectLater(phone.keepOutOfBackups(), failsSaying(failedSaid));
    answers(() => null); // an answer that says neither
    await expectLater(phone.saveFile('/a/b', 'c'), failsSaying(saveSaid));
    await expectLater(phone.pickFile('/a/b'), failsSaying(pickSaid));
  });

  test('what the app and the phone are, or that the phone did not say', () async {
    answers(() => {'version': '0.1.0', 'phone': 'Google Pixel 7, Android 15'});
    expect(await phone.about(), (version: '0.1.0', phone: 'Google Pixel 7, Android 15'));
    for (final odd in [
      null,
      {'version': null, 'phone': 'Google Pixel 7, Android 15'},
    ]) {
      answers(() => odd);
      await expectLater(phone.about(), failsSaying(failedSaid));
    }
    answers(broken);
    await expectLater(phone.about(), failsSaying(failedSaid));
  });

  test('the page for faults is asked for without an address', () async {
    answers(() => null);
    await phone.openIssues();
    expect([asked.single.method, asked.single.arguments], ['openIssues', null]);
    answers(broken);
    await expectLater(phone.openIssues(), failsSaying(issuesSaid));
  });

  group('files to add:', () {
    const most = 1000;

    /// The phone's side says something by itself.
    Future<void> says(String what) =>
        messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall(what)), (_) {});

    const lot = 'adding-01234567-89ab-cdef-0123-456789abcdef';
    Map<String, Object?> told(List<Object?> names, {Object? folder = lot, Object? picked = false}) => {
      'folder': folder,
      'names': names,
      'picked': picked,
    };
    Matcher copied(List<String> names, {bool picked = false}) => isA<Copied>()
        .having((it) => it.folder, 'folder', lot)
        .having((it) => it.names, 'names', names)
        .having((it) => it.picked, 'picked', picked);

    Never code(String code) => throw PlatformException(code: code, message: '/data/user/0');

    test('the names of what was picked, under the limit asked for; null when nothing was', () async {
      answers(() => told(['MyChart.zip', 'labs.pdf'], picked: true));
      expect(await phone.pickToAdd(most: most), copied(['MyChart.zip', 'labs.pdf'], picked: true));
      expect(
        [asked.single.method, asked.single.arguments],
        [
          'pickToAdd',
          {'most': most},
        ],
      );
      answers(() => null);
      expect(await phone.pickToAdd(most: most), isNull);
    });

    test('stopped: as if nothing was picked', () async {
      answers(() => code('stopped'));
      expect(await phone.pickToAdd(most: most), isNull);
    });

    test("a failure has words for a person, never the phone's own", () async {
      for (final (why, matcher) in [
        ('big', isA<TooBig>().having((e) => e.said, 'said', tooBigSaid)),
        ('many', isA<TooBig>().having((e) => e.said, 'said', tooManySaid)),
        ('room', isA<CopyFailed>().having((e) => e.said, 'said', noRoomSaid)),
        ('none', isA<CopyFailed>().having((e) => e.said, 'said', noFileSaid)),
        ('busy', isA<CopyFailed>().having((e) => e.said, 'said', stillCopyingSaid)),
        ('dropped', isA<CopyFailed>().having((e) => e.said, 'said', droppedSaid)),
        ('failed', isA<CopyFailed>().having((e) => e.said, 'said', copySaid)),
        ('odd', isA<CopyFailed>().having((e) => e.said, 'said', copySaid)),
      ]) {
        answers(() => code(why));
        await expectLater(phone.pickToAdd(most: most), throwsA(matcher));
      }
      for (final odd in [
        'odd',
        <String, Object?>{},
        told(['a'], picked: 'yes'),
        for (final folder in [null, 'adding', 'adding-../../data', '../adding-$lot', '$lot/..'])
          told(['a'], folder: folder),
      ]) {
        answers(() => odd);
        await expectLater(phone.pickToAdd(most: most), throwsA(isA<CopyFailed>()));
      }
      messenger.setMockMethodCallHandler(channel, null); // nobody there at all
      await expectLater(phone.pickToAdd(most: most), throwsA(isA<CopyFailed>()));
    });

    test('a name is only ever a name', () {
      for (final (told, name) in [
        ('MyChart.zip', 'MyChart.zip'),
        ('Befunde Zoë 2026.pdf', 'Befunde Zoë 2026.pdf'),
        ('../../databases/data', 'data'),
        (r'C:\Users\Ben\labs.csv', 'labs.csv'),
        ('/', 'File'),
        ('a/..', 'File'),
        ('.', 'File'),
        ('', 'File'),
        ('  \n', 'File'),
        (null, 'File'),
        (12, 'File'),
        ('labs\u0000\n\u0085\u2028.pdf', 'labs.pdf'),
        ('labs\u202efdp.exe\u2066\u200f\u061c\ufeff', 'labsfdp.exe'),
        ('\ud800labs.pdf', 'labs.pdf'), // half a letter
        ('labs', 'labs'), // an ending isn't guessed
        ('${'a' * 300}.pdf', '${'a' * 196}.pdf'),
        ('a.${'b' * 300}', 'a.${'b' * 198}'),
        ('😀' * 300, '😀' * 200),
      ]) {
        expect(nameOf(told), name);
      }
    });

    test('what was sent before anybody listened, and what comes later, each once', () async {
      final waiting = [
        told(['one.zip']),
        told(['../two.zip', 'three.pdf']),
      ];
      answers(() => waiting.isEmpty ? null : waiting.removeAt(0));
      final came = <Copied>[];
      final sub = phone.sent(most: most).listen(came.add);
      await pumpEventQueue();
      expect(came, [
        copied(['one.zip']),
        copied(['two.zip', 'three.pdf']),
      ]);
      expect(asked.map((call) => (call.method, (call.arguments as Map)['most'])).toSet(), {('takeSent', most)});
      await says('sent'); // nothing new there after all
      await pumpEventQueue();
      expect(came, hasLength(2));
      waiting.add(told(['four.csv']));
      await says('sent');
      await pumpEventQueue();
      expect(came.last, copied(['four.csv']));
      await sub.cancel();
      waiting.add(told(['five.csv']));
      await says('sent');
      await pumpEventQueue();
      expect([came.length, waiting.length], [3, 1]);
    });

    test('while it is paused, nothing is copied: the next one waits on the phone', () async {
      final waiting = [
        told(['one.zip']),
        told(['two.zip']),
      ];
      answers(() => waiting.isEmpty ? null : waiting.removeAt(0));
      final came = <Copied>[];
      late final StreamSubscription<Copied> sub;
      sub = phone.sent(most: most).listen((it) {
        came.add(it);
        sub.pause();
      });
      await pumpEventQueue();
      await says('sent');
      await pumpEventQueue();
      expect([came.length, asked.length], [1, 1]);
      sub.resume();
      await pumpEventQueue();
      expect([came.length, asked.length], [2, 2]);
      await sub.cancel();
    });

    test("one that couldn't be copied is said, one that was stopped isn't, and the next comes all the same", () async {
      final waiting = ['big', 'stopped', 'failed', null];
      answers(() {
        if (waiting.isEmpty) return null;
        final why = waiting.removeAt(0);
        return why == null ? told(['last.pdf']) : code(why);
      });
      final came = <Object>[];
      final sub = phone.sent(most: most).listen(came.add, onError: came.add);
      await pumpEventQueue();
      expect(came, [
        isA<TooBig>(),
        isA<CopyFailed>(),
        copied(['last.pdf']),
      ]);
      await sub.cancel();
    });

    test("while the phone is at something else, it isn't asked again and again", () async {
      var busy = true;
      answers(
        () => busy
            ? code('busy')
            : asked.length == 2
            ? told(['one.zip'])
            : null,
      );
      final came = <Copied>[];
      final sub = phone.sent(most: most).listen(came.add);
      await pumpEventQueue();
      expect([came.length, asked.length], [0, 1]);
      busy = false;
      await says('sent');
      await pumpEventQueue();
      expect(came, [
        copied(['one.zip']),
      ]);
      await sub.cancel();
    });

    test("a phone that never can: it's said once, not for ever", () async {
      messenger.setMockMethodCallHandler(channel, null);
      final came = <Object>[];
      final sub = phone.sent(most: most).listen(came.add, onError: came.add);
      await pumpEventQueue();
      expect(came, [isA<CopyFailed>()]);
      await sub.cancel();
    });

    test('copying shows from when the phone says so until it is over, and can be stopped', () async {
      final answer = Completer<Object?>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'stopCopying') return answer.future;
        answer.completeError(PlatformException(code: 'stopped'));
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final picked = phone.pickToAdd(most: most);
      await pumpEventQueue();
      expect(phone.copying.value, isFalse); // the picker is up
      await says('copying');
      expect(phone.copying.value, isTrue);
      await phone.stopCopying();
      expect(await picked, isNull);
      expect(phone.copying.value, isFalse);
      await says('copying'); // too late to be about anything
      expect(phone.copying.value, isFalse);
    });
  });

  group('pages', () {
    const part = Rect.fromLTRB(.1, .2, .8, .9);

    test('a photo is cut as it is asked, to the size and quality of a page', () async {
      answers(() => null);
      await phone.cutPage('/a/CAP1.jpg', '/b/1', part: part);
      expect(asked.single.method, 'cutPage');
      expect(asked.single.arguments, {
        'photo': '/a/CAP1.jpg',
        'to': '/b/1',
        'part': [.1, .2, .8, .9],
        'side': 3000,
        'quality': 85,
      });
    });

    test("the iPhone's own page: how many came of it, or none", () async {
      answers(() => 3);
      expect(await phone.scanPages('/b/2'), 3);
      expect(asked.single.arguments, {'folder': '/b/2', 'side': 3000, 'quality': 85});
      answers(() => null);
      expect(await phone.scanPages('/b/2'), isNull);
    });

    test('each failure in its own words, and none of the phone\'s', () async {
      Never fails(String code) => throw PlatformException(code: code, message: '/data/user/0');
      answers(() => fails('camera'));
      await expectLater(phone.scanPages('/b'), throwsA(isA<CameraOff>()));
      answers(() => fails('room'));
      await expectLater(phone.scanPages('/b'), failsSaying(noRoomForPhotoSaid));
      await expectLater(phone.cutPage('/a', '/b', part: part), failsSaying(noRoomForPhotoSaid));
      answers(broken);
      await expectLater(phone.scanPages('/b'), failsSaying(cameraSaid));
      await expectLater(phone.cutPage('/a', '/b', part: part), failsSaying(photoSaid));
      await expectLater(phone.openSettings(), failsSaying(settingsSaid));
    });

    test('whether there is room for another page: only a plain no is one', () async {
      answers(() => false);
      expect(await phone.hasRoomForPage(), isFalse);
      expect(asked.single.method, 'hasRoomForPage');
      answers(() => true);
      expect(await phone.hasRoomForPage(), isTrue);
      answers(broken);
      expect(await phone.hasRoomForPage(), isTrue);
    });

    test('hidden, and the settings opened', () async {
      answers(() => null);
      await phone.hideScan(hidden: true);
      await phone.openSettings();
      expect([for (final call in asked) (call.method, call.arguments)], [('hideScan', true), ('openSettings', null)]);
    });
  });
}
