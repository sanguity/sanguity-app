/// The engine as the screens see it: they ask, it answers. How the bytes get there is a [Channel]'s work.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'frames.dart';

const tooSlowSaid = "Sanguity is taking a long time to open. Try again, and if that doesn't help, restart your phone.";

// The same words as BROKE_SAID, FAILED_SAID and NO_SPACE_SAID in python/phone_host/__init__.py.
const brokeSaid =
    "Something went wrong inside the app. If you were saving something, check whether it's there before you try again.";
const failedSaid =
    "Something in the app went wrong as it opened. Your records haven't been changed. Try again, and if that doesn't "
    'help, restart your phone.';
const noSpaceSaid = "This phone is out of space, so Sanguity can't open your records. Free some space, then try again.";

abstract interface class Channel {
  /// Frames from the engine's side.
  Stream<Uint8List> get messages;

  /// Whether the frame was delivered.
  bool send(Uint8List bytes);
  void close();
}

/// The engine couldn't open, or was closed before it answered.
class EngineFailed implements Exception {
  EngineFailed(this.said);

  /// For the person to read.
  final String said;
}

/// The engine said no, or gave no answer that can be used.
class EngineRefused implements Exception {
  EngineRefused(this.status, this.said);
  final int status;

  /// For the person to read.
  final String said;
}

class Engine {
  Engine(this._channel, {Duration openWithin = const Duration(seconds: 60)}) {
    _ready.future.ignore(); // whoever asks for it still gets its error
    _tooSlow = Timer(openWithin, () => _fail(tooSlowSaid));
    _listening = _channel.messages.listen(_take);
  }

  final Channel _channel;
  final _ready = Completer<void>();
  final _waiting = <int, Completer<Object?>>{}; // by the request's id
  late final Timer _tooSlow;
  late final StreamSubscription<Uint8List> _listening;
  int _lastId = 0;
  bool _closed = false;

  /// Completes once the engine is open, or throws [EngineFailed].
  Future<void> get ready => _ready.future;

  /// The answer's JSON, or null when it has no body. Asked before [ready], it waits for it, and throws what it throws.
  /// Once the engine is open, a request has no time limit.
  Future<Object?> get(String path, {Map<String, String> query = const {}}) =>
      _ask('GET', path, query: Uri(queryParameters: query).query);

  /// As [get].
  Future<Object?> post(String path, Object? json) async => _ask('POST', path, body: utf8.encode(jsonEncode(json)));

  void close() {
    if (_closed) return;
    _closed = true;
    _fail(brokeSaid);
    for (final asked in _waiting.values) {
      asked.completeError(EngineFailed(brokeSaid));
    }
    _waiting.clear();
    _listening.cancel();
    _channel.close();
  }

  Future<Object?> _ask(String method, String path, {String query = '', List<int> body = const []}) async {
    await ready;
    if (_closed) throw EngineFailed(brokeSaid);
    final id = ++_lastId;
    final head = {'id': id, 'method': method, 'path': path, 'query': query, 'type': 'application/json'};
    final asked = _waiting[id] = Completer();
    bool sent;
    try {
      sent = _channel.send(pack(head, body));
    } catch (_) {
      sent = false; // its words aren't for a person
    }
    if (!sent) {
      _waiting.remove(id);
      throw EngineRefused(500, brokeSaid);
    }
    return asked.future;
  }

  /// Not open, for good. Once [ready] is settled this changes nothing.
  void _fail(String said) {
    _tooSlow.cancel();
    if (!_ready.isCompleted) _ready.completeError(EngineFailed(said));
  }

  void _take(Uint8List frame) {
    final Map<String, Object?> head;
    final Uint8List body;
    try {
      (head, body) = unpack(frame);
    } on FormatException {
      return; // no telling whose it is
    }
    switch (head) {
      case {'event': 'ready'}:
        _tooSlow.cancel();
        if (!_ready.isCompleted) _ready.complete(); // it's said again when a new screen asks
      case {'event': 'failed'}:
        final said = head['said'];
        _fail(said is String ? said : failedSaid);
      case {'id': final int id}:
        final asked = _waiting.remove(id);
        if (asked != null) _answer(asked, head['status'], body);
    }
  }

  void _answer(Completer<Object?> asked, Object? status, Uint8List body) {
    final code = status is int ? status : 500;
    Object? json;
    var readable = true;
    try {
      json = body.isEmpty ? null : jsonDecode(utf8.decode(body));
    } on FormatException {
      readable = false;
    }
    if (readable && code >= 200 && code < 300) {
      asked.complete(json);
    } else {
      final detail = code >= 400 && json is Map ? json['detail'] : null;
      asked.completeError(EngineRefused(code, detail is String ? detail : brokeSaid));
    }
  }
}
