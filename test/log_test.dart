import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/log.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_channel.dart';
import 'openings.dart';

// What's logged of an opening that fails: enough to find it, and nothing of anyone's.

void main() {
  eachOnANewPhone();
  final log = <String?>[];

  setUp(log.clear);

  /// What's logged meanwhile is in [log]. Put back at once, as a widget test wants it.
  Future<void> logging(Future<void> Function() what) async {
    final before = debugPrint;
    debugPrint = (line, {wrapWidth}) => log.add(line);
    try {
      await what();
    } finally {
      debugPrint = before;
    }
  }

  /// Nothing but our own words, kinds of errors and lines of packages: no path of a file on the phone or the computer.
  final line = matches(RegExp(r"^sanguity: [\w ']+(: \w+)?(, at package:[\w./]+:\d+( < package:[\w./]+:\d+)*)?$"));

  test("an error's kind and the lines it went through, never its words", () async {
    await logging(() async {
      logBroke(
        'a test',
        const FileSystemException('Zoë', '/data/zoe'),
        StackTrace.fromString('#0 f (file:///home/zoe/a.dart:1:2)'),
      );
      logBroke(
        'a test',
        StateError('Zoë'),
        StackTrace.fromString('#0 f (package:a_b/c/d.dart:12:3)\n#1 g (package:e/f.dart:4)'),
      );
    });
    expect(log, [
      'sanguity: a test: FileSystemException',
      'sanguity: a test: StateError, at package:a_b/c/d.dart:12 < package:e/f.dart:4',
    ]);
    expect(log, everyElement(line));
  });

  test("what goes wrong anywhere in the app, also in its drawing: its kind, never the error's words", () async {
    final before = (FlutterError.onError, PlatformDispatcher.instance.onError);
    final stack = StackTrace.fromString('#0 f (package:a_b/c/d.dart:12:3)');
    late final bool isDealtWith;
    try {
      logAllThatBreaks();
      await logging(() async {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: StateError('Zoë'),
            stack: stack,
            context: ErrorDescription('while drawing Zoë'),
            informationCollector: () => [ErrorDescription('Zoë')],
          ),
        );
        FlutterError.reportError(const FlutterErrorDetails(exception: 'Zoë'));
        isDealtWith = PlatformDispatcher.instance.onError!(const FormatException('Zoë'), stack);
      });
    } finally {
      FlutterError.onError = before.$1;
      PlatformDispatcher.instance.onError = before.$2;
    }
    expect(isDealtWith, isTrue); // or the phone's log is given all of it
    expect(log, [
      'sanguity: a screen broke: StateError, at package:a_b/c/d.dart:12',
      'sanguity: a screen broke: String',
      'sanguity: something broke: FormatException, at package:a_b/c/d.dart:12',
    ]);
    expect(log, everyElement(line));
  });

  testWidgets('a phone that never answers: that it took too long, and on what', (tester) async {
    const channel = MethodChannel('sanguity/phone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await logging(() async {
      unawaited(const RealPhone().readKeys());
      unawaited(const RealPhone().keepOutOfBackups().catchError((_) {}));
      await tester.pump(const Duration(minutes: 1));
    });
    expect(log, [
      startsWith('sanguity: readKey: TimeoutException, at package:sanguity_app/phone/phone.dart:'),
      startsWith('sanguity: keepOutOfBackups: TimeoutException, at package:sanguity_app/phone/phone.dart:'),
    ]);
    expect(log, everyElement(line));
  });

  testWidgets('an engine that never says a word', (tester) async {
    final engine = Engine(FakeChannel());
    await logging(() => tester.pump(const Duration(minutes: 1)));
    expect(log, [startsWith('sanguity: the engine said nothing for 60 s')]);
    expect(log, everyElement(line));
    engine.close();
  });

  test("whatever ends in \"couldn't open\": from where", () async {
    world.backupsFail = true;
    await logging(opens);
    expect(log, [startsWith("sanguity: couldn't open, at package:sanguity_app/opening.dart:")]);
    expect(log, everyElement(line));
  });
}
