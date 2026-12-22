/// A frame, one message over the bridge: 4 bytes, big-endian, the length of the head; the head, a JSON object in
/// UTF-8; the rest is the body, as it is. testdata/frames.json holds examples, which Python's tests read too.
library;

import 'dart:convert';
import 'dart:typed_data';

Uint8List pack(Map<String, Object?> head, [List<int> body = const []]) {
  final raw = utf8.encode(jsonEncode(head));
  final frame = Uint8List(4 + raw.length + body.length);
  ByteData.sublistView(frame).setUint32(0, raw.length);
  return frame
    ..setAll(4, raw)
    ..setAll(4 + raw.length, body);
}

/// The head and the body. A [FormatException] when it isn't a whole frame.
(Map<String, Object?>, Uint8List) unpack(Uint8List frame) {
  final end = frame.length < 4 ? null : 4 + ByteData.sublistView(frame).getUint32(0);
  if (end == null || frame.length < end) throw const FormatException('the frame is cut short');
  final head = jsonDecode(utf8.decode(Uint8List.sublistView(frame, 4, end)));
  if (head is! Map<String, Object?>) throw const FormatException("the frame's head isn't an object");
  return (head, Uint8List.sublistView(frame, end));
}
