import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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

  void sayBytes(Uint8List frame) => _messages.add(frame);
  void say(Map<String, Object?> head, [List<int> body = const []]) => sayBytes(pack(head, body));
  void loaded({bool records = false, bool restored = false, bool open = false, String? zone}) =>
      say({'event': 'loaded', 'records': records, 'restored': restored, 'open': open, 'zone': zone});

  /// Open, as a new screen is told of an engine that is.
  void ready() {
    loaded(records: true, open: true);
    say({'event': 'ready', 'engine': 'abc'});
  }

  void answer(Object? id, int status, Object? json) =>
      say({'id': id, 'status': status, 'type': 'application/json'}, utf8.encode(jsonEncode(json)));
}
