import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/engine/frames.dart';

/// The bridge and serious_python, played by the test.
class FakePython implements Python {
  FakePython({this.isRunning = false});

  final _messages = StreamController<Uint8List>.broadcast(sync: true);
  final started = Completer<String?>();
  int starts = 0, signals = 0;
  bool closed = false;

  @override
  final bool isRunning;

  @override
  Stream<Uint8List> get messages => _messages.stream;

  @override
  Future<String?> start() {
    starts++;
    return started.future;
  }

  @override
  void signal() => signals++;

  @override
  bool send(Uint8List bytes) => true;

  @override
  void close() => closed = true;

  void ready() => _messages.add(pack({'event': 'ready', 'engine': 'abc'}));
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
    final engine = Engine(PythonChannel(() => python));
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
    final engine = Engine(PythonChannel(() => python));
    await tester.pump();
    engine.close();
    await tester.pump(second * 5);
    expect((python.signals, python.closed), (1, true));
  });

  testWidgets('Python is started once, and its thread being up is not yet ready', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python));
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
    final engine = Engine(PythonChannel(() => python));
    final came = outcome(engine);
    await tester.pump();
    python.started.completeError(Exception('/data/user/0 is full'));
    await tester.pump();
    expect(came(), failedSaid);
    await tester.pump(second * 5);
    expect(python.signals, 0);
    engine.close();
  });

  testWidgets('a start that says what went wrong fails at once, in our words', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python));
    final came = outcome(engine);
    await tester.pump();
    python.started.complete('Python exited with code -1');
    await tester.pump();
    expect(came(), failedSaid);
    engine.close();
  });

  testWidgets('no bridge at all fails at once, in our words', (tester) async {
    final engine = Engine(PythonChannel(() => throw ArgumentError('libdart_bridge.so')));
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
      final engine = Engine(PythonChannel(() => python));
      await tester.pump();
      engine.close();
      ends(python);
      await tester.pump(second * 5);
      expect((python.signals, python.closed), (0, true));
    }
  });

  testWidgets('a word before the start returns: it is not told again', (tester) async {
    final python = FakePython();
    final engine = Engine(PythonChannel(() => python));
    await tester.pump();
    python.ready();
    python.started.complete(null);
    await tester.pump(second * 5);
    expect(python.signals, 0);
    engine.close();
  });
}
