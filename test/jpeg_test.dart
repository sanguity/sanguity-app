import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show decodeImageFromList;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/jpeg.dart';

import 'fake_scans.dart';

void main() {
  final letter = photoOf(1);

  /// The letter as a camera writes it, with this Exif block.
  Uint8List withExif(List<int> tiff) => Uint8List.fromList([
    ...letter.take(2),
    ...[0xFF, 0xE1, 0, tiff.length + 8, 0x45, 0x78, 0x69, 0x66, 0, 0],
    ...tiff,
    ...letter.skip(2),
  ]);

  test('how large a picture is, and turning it: only how it is seen changes', () {
    expect(lookOf(letter), (width: 900, height: 1273, turns: 0));
    var now = letter;
    for (final turns in [1, 2, 3, 0, 1]) {
      now = turned(now, turns);
      expect(
        lookOf(now),
        turns.isOdd ? (width: 1273, height: 900, turns: turns) : (width: 900, height: 1273, turns: turns),
      );
      expect(numberOf(now), 1);
      expect(now.sublist(now.length - 40000), letter.sublist(letter.length - 40000)); // the picture itself
    }
    expect(turned(now, 4), letter);
  });

  test("Flutter's own decoder sees it turned", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final image = await decodeImageFromList(turned(letter, 1));
    expect((image.width, image.height), (1273, 900));
    image.dispose();
  });

  test("a camera's own way up counts in either order of bytes, and where it was taken goes as it's turned", () {
    final little = [0x49, 0x49, 42, 0, 8, 0, 0, 0, 1, 0, 0x12, 1, 3, 0, 1, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0];
    final big = [0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0];
    expect(lookOf(withExif(little)).turns, 3);
    expect(lookOf(withExif(big)).turns, 1);
    expect(turned(withExif(big), 0), letter);
  });

  test('odd Exif is passed over, and what is no JPEG is refused', () {
    for (final odd in <List<int>>[
      [0x4D, 0x4D, 0, 42, 0xFF, 0xFF, 0xFF, 0xFF],
      [0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0xFF, 0xFF, 1, 0x12],
      [0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, 99, 0, 0],
    ]) {
      expect(lookOf(withExif(odd)), (width: 900, height: 1273, turns: 0));
    }
    for (final no in <List<int>>[
      [],
      [0xFF, 0xD8],
      letter.sublist(0, 300),
      File('testdata/scans.json').readAsBytesSync(),
    ]) {
      expect(() => lookOf(Uint8List.fromList(no)), throwsFormatException);
    }
  });
}
