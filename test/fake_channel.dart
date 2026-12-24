import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/engine/frames.dart';

/// Python's side, played by the test.
class FakeChannel implements Channel {
  final _messages = StreamController<Uint8List>(sync: true);
  final sent = <(Map<String, Object?>, Uint8List)>[];

  /// Whether the engine was to read words, each time it was told. That's beside all else, so it isn't in [sent]; it's answered
  /// at once, unless the test does it: by its number in [wordsAsked].
  List<bool> readsWords = [];
  List<Object?>? wordsAsked;
  bool delivers = true, breaks = false, closed = false;

  @override
  Stream<Uint8List> get messages => _messages.stream;

  @override
  bool send(Uint8List bytes) {
    if (closed) throw StateError('sent after close');
    if (breaks) throw ArgumentError('/data/user/0');
    if (!delivers) return false;
    final it = unpack(bytes);
    if (it.$1['path'] != '/host/words') {
      sent.add(it);
    } else {
      final id = it.$1['id'];
      readsWords.add((jsonDecode(utf8.decode(it.$2)) as Map)['read'] as bool);
      wordsAsked == null ? scheduleMicrotask(() => closed ? null : answer(id, 200, {})) : wordsAsked!.add(id);
    }
    return true;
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
