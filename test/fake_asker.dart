import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/lock/lock.dart';

/// The phone's own lock, played by the test: set what it answers, look at how often it was asked.
class FakeAsker implements Asker {
  bool hasLock = true;

  /// What asking comes to; null is an error.
  Asked? answer = Asked.yes;

  /// While this is set the prompt is up: complete it to answer.
  Completer<Asked>? up;
  int asked = 0, stopped = 0;

  @override
  Future<bool> get phoneHasLock async => hasLock;

  @override
  Future<Asked> ask() async {
    asked++;
    if (up case final up?) return up.future;
    if (!hasLock) return Asked.noLock;
    return answer ?? (throw StateError('/data/user/0'));
  }

  /// The prompt that's up stays unanswered, as on a phone that lost it.
  @override
  Future<void> stop() async => stopped++;
}

/// A lock that's open, for tests of what's under it.
Lock openLock() {
  final lock = Lock(FakeAsker(), () async => Duration.zero, File('/nowhere/lock.json'))..start(needed: false);
  addTearDown(lock.dispose);
  return lock;
}

/// As the phone says it, so the states between are gone through too.
Future<void> appIs(AppLifecycleState state) => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    .handlePlatformMessage('flutter/lifecycle', const StringCodec().encodeMessage('$state'), (_) {});
