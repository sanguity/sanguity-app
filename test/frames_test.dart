import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/frames.dart';

void main() {
  test('reads the shared examples', () {
    final examples = jsonDecode(File('testdata/frames.json').readAsStringSync()) as List;
    expect(examples, isNotEmpty);
    for (final example in examples) {
      final name = example['name'] as String;
      final frame = base64Decode(example['frame'] as String);
      final body = base64Decode(example['body'] as String);

      final (head, rest) = unpack(frame);
      expect(head, example['head'], reason: name);
      expect(rest, body, reason: name);

      final made = pack(head, body);
      if (name == 'a head written with spaces and escapes') {
        final (again, same) = unpack(made); // ours is written shorter
        expect(again, head, reason: name);
        expect(same, body, reason: name);
      } else {
        expect(made, frame, reason: name);
      }
    }
  });

  test('a body of 20 MB arrives whole', () {
    final body = Uint8List.fromList(List.generate(20 * 1024 * 1024, (i) => i % 251));
    final (head, rest) = unpack(pack({'id': 1}, body));
    expect(head, {'id': 1});
    expect(rest.length, body.length);
    expect(base64Encode(rest) == base64Encode(body), isTrue);
  });

  test('anything but a whole frame is a FormatException', () {
    for (final (name, bytes) in [
      ('nothing', <int>[]),
      ('half a length', [0, 0]),
      ('a head cut short', [0, 0, 0, 9, 123, 125]),
      ('a length of 4 GB', [255, 255, 255, 255, 123, 125]),
      ('a head that is not JSON', [0, 0, 0, 2, 123, 123]),
      ('a head that is not UTF-8', [0, 0, 0, 2, 255, 254]),
      ('a head that is a list', [0, 0, 0, 2, 91, 93]),
    ]) {
      expect(() => unpack(Uint8List.fromList(bytes)), throwsFormatException, reason: name);
    }
  });
}
