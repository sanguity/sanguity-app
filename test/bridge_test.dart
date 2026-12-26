import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/engine/frames.dart';

import 'small_phone.dart' show Stops;

/// The bridge and serious_python, played by the test.
class FakePython implements Python {
  FakePython({this.isRunning = false});

  final _messages = StreamController<Uint8List>.broadcast(sync: true);
  final started = Completer<String?>();
  int starts = 0, signals = 0, unpacksAgain = 0;
  bool throwsAtOnce = false;
  final sent = <(Map<String, Object?>, Uint8List)>[];
  bool closed = false;

  @override
  final bool isRunning;

  @override
  Stream<Uint8List> get messages => _messages.stream;

  @override
  Future<String?> start() {
    starts++;
    if (throwsAtOnce) throw Exception('x');
    return started.future;
  }

  @override
  void signal() => signals++;

  @override
  Future<void> unpackAgain() async {
    unpacksAgain++;
    throw const FileSystemException('x');
  }

  @override
  bool send(Uint8List bytes) {
    sent.add(unpack(bytes));
    return true;
  }

  @override
  void close() => closed = true;

  void say(Map<String, Object?> head, [List<int> body = const []]) => _messages.add(pack(head, body));
  void ready() {
    say({'event': 'loaded', 'records': true, 'restored': false, 'open': true});
    say({'event': 'ready', 'engine': 'abc'});
  }
}

const second = Duration(seconds: 1);

void main() {
  /// What [engine]'s ready came to: null for now, 'ready', or the words of its failure.
  String? Function() outcome(Engine engine) {
    String? came;
    engine.ready.then((_) => came = 'ready', onError: (Object e) => came = (e as EngineFailed).said);
    return () => came;
  }

  testWidgets('a running Python is told the new port every second until it answers', (tester) async {
    final python = FakePython(isRunning: true);
    final engine = Engine(PythonChannel(() => python, Starts()));
    final came = outcome(engine);
    await tester.pump();
    expect((python.starts, python.signals), (0, 1));
    await tester.pump(second);
    await tester.pump(second);
    expect((python.starts, python.signals), (0, 3));
    python.ready();
    await tester.pump(second * 5);
    expect((came(), python.signals), ('ready', 3));
    engine.close();
  });

  testWidgets('closed before it answers: it is told no more', (tester) async {
    final python = FakePython(isRunning: true);
    final engine = Engine(PythonChannel(() => python, Starts()));
    await tester.pump();
    engine.close();
    await tester.pump(second * 5);
    expect((python.signals, python.closed), (1, true));
  });

  testWidgets('Python is started once, and its thread being up is not yet ready', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python, Starts()));
    final came = outcome(engine);
    await tester.pump(second);
    expect((python.starts, python.signals), (1, 0));
    python.started.complete(null);
    await tester.pump();
    await tester.pump(second);
    // told the port as well: the Python that's up may be one an earlier screen started
    expect((came(), python.signals), (null, 2));
    python.ready();
    await tester.pump(second * 5);
    expect((came(), python.starts, python.signals), ('ready', 1, 2));
    engine.close();
  });

  testWidgets('a start that throws fails at once, in our words', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python, Starts()));
    final came = outcome(engine);
    await tester.pump();
    python.started.completeError(Exception('/data/user/0 is full'));
    await tester.pump();
    expect(came(), failedSaid);
    await tester.pump(second * 5);
    expect(python.signals, 0);
    engine.close();
  });

  testWidgets('a start that fails for lack of space says so, in our words', (tester) async {
    const full = 'write failed: ENOSPC (No space left on device)', path = '/data/user/0/flet/stdlib.zip';
    final log = <String?>[], before = debugPrint;
    debugPrint = (line, {wrapWidth}) => log.add(line);
    for (final (error, said) in [
      (PlatformException(code: 'extractAsset', message: full), noSpaceSaid), // Android's part, unpacking
      (PlatformException(code: 'unzipAsset', message: '$path: $full'), noSpaceSaid),
      (const FileSystemException('Creation failed', path, OSError('in other words', 28)), noSpaceSaid), // Dart's
      (const FileSystemException('Creation failed', path, OSError('Permission denied', 13)), failedSaid),
      (PlatformException(code: 'extractAsset', message: '$path: open failed: EACCES'), failedSaid),
      (PlatformException(code: 'extractAsset'), failedSaid),
    ]) {
      final python = FakePython();
      final engine = Engine(PythonChannel(() => python, Starts()));
      final came = outcome(engine);
      await tester.pump();
      python.started.completeError(error);
      await tester.pump();
      expect(came(), said, reason: '$error');
      engine.close();
      // The kind of error, and none of its words
      expect(log.single, startsWith("sanguity: Python wasn't started: ${error.runtimeType}"));
      expect(log.single, isNot(matches('ENOSPC|space|/data|extractAsset|EACCES|denied|words')));
      log.clear();
    }
    debugPrint = before;
  });

  testWidgets('a start that says what went wrong fails at once, in our words', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python, Starts()));
    final came = outcome(engine);
    await tester.pump();
    python.started.complete('Python exited with code -1');
    await tester.pump();
    expect(came(), failedSaid);
    engine.close();
  });

  testWidgets('no bridge at all fails at once, in our words', (tester) async {
    final engine = Engine(PythonChannel(() => throw ArgumentError('libdart_bridge.so'), Starts()));
    final came = outcome(engine);
    await tester.pump();
    expect(came(), failedSaid);
    engine.close();
  });

  testWidgets('closed while Python starts: nothing more happens', (tester) async {
    for (final ends in <void Function(FakePython)>[
      (python) => python.started.complete(null),
      (python) => python.started.completeError(Exception('x')),
    ]) {
      final python = FakePython();
      final engine = Engine(PythonChannel(() => python, Starts()));
      await tester.pump();
      engine.close();
      ends(python);
      await tester.pump(second * 60);
      expect((python.signals, python.closed), (0, true));
    }
  });

  testWidgets('a word before the start returns: it is not told again', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python, Starts()));
    await tester.pump();
    python.ready();
    python.started.complete(null);
    await tester.pump(second * 5);
    expect(python.signals, 0);
    engine.close();
  });

  testWidgets('a request goes out over the bridge and its answer comes back', (tester) async {
    final python = FakePython(isRunning: true);
    final engine = Engine(PythonChannel(() => python, Starts()));
    Object? came;
    unawaited(engine.get('/api/me').then((json) => came = json));
    await tester.pump();
    python.ready();
    await tester.pump();
    // (beside what the engine is told of reading words)
    final (head, _) = python.sent.singleWhere((it) => it.$1['path'] != '/host/words');
    expect((head['method'], head['path']), ('GET', '/api/me'));
    python.say({'id': head['id'], 'status': 200, 'type': 'application/json'}, utf8.encode('{"name": "Zoë"}'));
    await tester.pump();
    expect(came, {'name': 'Zoë'});
    engine.close();
  });

  testWidgets('opened again while Python starts: one start, and the new port is told after it', (tester) async {
    final starts = Starts();
    final first = FakePython(), second = FakePython();
    final closed = Engine(PythonChannel(() => first, starts));
    await tester.pump();
    closed.close();
    final engine = Engine(PythonChannel(() => second, starts));
    final came = outcome(engine);
    await tester.pump();
    expect((first.starts, second.starts, second.signals), (1, 0, 0));
    first.started.complete(null);
    await tester.pump();
    expect((second.starts, first.signals, second.signals), (0, 0, 1));
    second.ready();
    await tester.pump();
    expect(came(), 'ready');
    engine.close();

    // its thread is up, though Python may not say it's running yet
    final third = FakePython();
    final again = Engine(PythonChannel(() => third, starts));
    await tester.pump();
    expect((third.starts, third.signals), (0, 1));
    again.close();
  });

  testWidgets('a start that failed is tried again by the next open', (tester) async {
    for (final fails in <void Function(FakePython)?>[
      (python) => python.started.complete('Python exited with code -1'),
      (python) => python.started.completeError(Exception('x')),
      null, // it throws before it returns a future
    ]) {
      final starts = Starts();
      final first = FakePython()..throwsAtOnce = fails == null, next = FakePython();
      final failed = Engine(PythonChannel(() => first, starts));
      final came = outcome(failed);
      await tester.pump();
      fails?.call(first);
      await tester.pump();
      expect(came(), failedSaid);
      failed.close();
      final engine = Engine(PythonChannel(() => next, starts));
      await tester.pump();
      expect(next.starts, 1);
      engine.close();
    }
  });

  testWidgets('a start that says nothing for a minute: Python is unpacked again, once', (tester) async {
    final starts = Starts();
    final first = FakePython()..started.complete(null), next = FakePython();
    final silent = Engine(PythonChannel(() => first, starts));
    final came = outcome(silent);
    await tester.pump(second * 59);
    expect(first.unpacksAgain, 0);
    await tester.pump(second);
    expect((came(), first.unpacksAgain), (tooSlowSaid, 1));
    silent.close();
    final again = Engine(PythonChannel(() => next, starts));
    await tester.pump();
    await tester.pump(second * 120);
    expect((first.unpacksAgain, next.unpacksAgain), (1, 0));
    again.close();
  });

  testWidgets('the phone stopped the app in that minute: that is no silence of Python', (tester) async {
    final python = FakePython()..started.complete(null);
    final engine = Engine(PythonChannel(() => python, Starts()));
    final came = outcome(engine);
    await tester.pump(second * 2);
    tester.stops(const Duration(minutes: 10));
    await tester.pump(second * 3);
    python.ready();
    await tester.pump(second * 120);
    expect((came(), python.unpacksAgain), ('ready', 0));
    engine.close();
  });

  testWidgets('a quick Try again changes nothing of that: the minute is from when it was unpacked', (tester) async {
    final starts = Starts(), first = FakePython(), next = FakePython(isRunning: true);
    final slow = Engine(PythonChannel(() => first, starts));
    final came = outcome(slow);
    await tester.pump(second * 5);
    first.started.complete(null);
    await tester.pump(second * 55);
    expect((came(), first.unpacksAgain), (tooSlowSaid, 0));
    slow.close();
    final again = Engine(PythonChannel(() => next, starts));
    await tester.pump(second * 5);
    expect((first.unpacksAgain, next.unpacksAgain), (1, 0));
    again.close();
  });

  testWidgets('one heard only by the screen of a Try again was whole', (tester) async {
    final starts = Starts(), first = FakePython(), next = FakePython(isRunning: true);
    final slow = Engine(PythonChannel(() => first, starts));
    await tester.pump(second * 30);
    first.started.complete(null);
    await tester.pump(second * 30);
    slow.close();
    final again = Engine(PythonChannel(() => next, starts));
    await tester.pump(second);
    next.ready();
    await tester.pump(second * 120);
    expect((first.unpacksAgain, next.unpacksAgain), (0, 0));
    again.close();
  });

  testWidgets('a start that spoke or is still unpacking: nothing is unpacked again', (tester) async {
    for (final (what, does) in <(String, void Function(FakePython))>[
      ('spoke', (python) => python.ready()),
      ('failed', (python) => python.say({'event': 'failed'})),
      (
        'spoke before the start returned',
        (python) {
          python.ready();
          python.started.complete(null);
        },
      ),
    ]) {
      final python = FakePython(), starts = Starts(), engine = Engine(PythonChannel(() => python, starts));
      if (!what.contains('before')) python.started.complete(null);
      await tester.pump(second);
      does(python);
      await tester.pump(second * 120);
      engine.close();
      expect(python.unpacksAgain, 0, reason: what);
      final silent = FakePython(isRunning: true), later = Engine(PythonChannel(() => silent, starts));
      await tester.pump(second * 120); // it was whole, whatever keeps it quiet now
      later.close();
      expect(silent.unpacksAgain, 0, reason: what);
    }
    final python = FakePython(), engine = Engine(PythonChannel(() => python, Starts()));
    await tester.pump(second * 120);
    engine.close();
    expect(python.unpacksAgain, 0);
  });

  testWidgets('a Python that ran before this Dart session is only busy, however long it is silent', (tester) async {
    final busy = FakePython(isRunning: true), engine = Engine(PythonChannel(() => busy, Starts()));
    await tester.pump(second * 300);
    expect(busy.unpacksAgain, 0);
    engine.close();
  });

  test("unpacking again takes serious_python's mark away, and nothing else", () async {
    final support = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => support.deleteSync(recursive: true));
    await unpackNextTime(support); // an iPhone has none
    Directory('${support.path}/flet/app').createSync(recursive: true);
    File('${support.path}/flet/.key').writeAsStringSync('app:1');
    await unpackNextTime(support);
    expect([for (final it in support.listSync(recursive: true)) it.path.substring(support.path.length)]..sort(), [
      '/flet',
      '/flet/app',
    ]);
  });
}
