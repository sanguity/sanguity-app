/// What a JPEG says of itself, and turning one without drawing it again: only which way up it's to be seen is written into it,
/// as the engine keeps it for its page.
library;

import 'dart:typed_data';

/// Its size as it's seen, and by how many quarters to the right it's turned for that.
typedef JpegLook = ({int width, int height, int turns});

/// A [FormatException] for what isn't a JPEG, or has no size.
JpegLook lookOf(Uint8List jpeg) {
  int? width, height;
  var turns = 0;
  for (final (:mark, :start, :end) in _parts(jpeg)) {
    if (_isExif(jpeg, mark, start, end)) turns = _turnsOf(ByteData.sublistView(jpeg, start + 6, end));
    if (!_frames.contains(mark) || end - start < 5) continue;
    height ??= jpeg[start + 1] << 8 | jpeg[start + 2];
    width ??= jpeg[start + 3] << 8 | jpeg[start + 4];
  }
  if (width == null || height == null || width == 0 || height == 0) throw const FormatException('No picture');
  return turns.isOdd ? (width: height, height: width, turns: turns) : (width: width, height: height, turns: turns);
}

/// The same picture, turned by so many quarters to the right in all. Nothing else that a camera may write beside a picture,
/// such as where it was taken, stays in it.
Uint8List turned(Uint8List jpeg, int turns) {
  final made = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  if (turns % 4 case final by when by > 0) {
    made.add([
      ...const [0xFF, 0xE1, 0, 34],
      ..._exif, // (34: its length with these two bytes)
      ...const [0x4D, 0x4D, 0, 42, 0, 0, 0, 8], // the most important byte first; the list is at 8
      ...const [0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1], // one entry: the way up, one short number
      ...[
        0,
        const [1, 6, 3, 8][by],
        0,
        0,
        0,
        0,
        0,
        0,
      ],
    ]);
  }
  var from = 2;
  for (final (:mark, :start, :end) in _parts(jpeg)) {
    if (mark != 0xE1) made.add(Uint8List.sublistView(jpeg, start - 4, end));
    from = end;
  }
  made.add(Uint8List.sublistView(jpeg, from));
  return made.takeBytes();
}

const _frames = {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF};
const _exif = [0x45, 0x78, 0x69, 0x66, 0, 0];

/// Those before the picture itself, each without its mark and its length.
Iterable<({int mark, int start, int end})> _parts(Uint8List jpeg) sync* {
  if (jpeg.length < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8) throw const FormatException('Not a JPEG');
  var at = 2;
  while (true) {
    if (at + 4 > jpeg.length || jpeg[at] != 0xFF) throw const FormatException('Not a whole JPEG');
    final mark = jpeg[at + 1];
    if (mark == 0xDA) return;
    final end = at + 2 + (jpeg[at + 2] << 8 | jpeg[at + 3]);
    if (end < at + 4 || end > jpeg.length) throw const FormatException('Not a whole JPEG');
    yield (mark: mark, start: at + 4, end: end);
    at = end;
  }
}

bool _isExif(Uint8List jpeg, int mark, int start, int end) {
  if (mark != 0xE1 || end - start < _exif.length + 8) return false;
  for (final (index, byte) in _exif.indexed) {
    if (jpeg[start + index] != byte) return false;
  }
  return true;
}

/// 0 where it doesn't say, or says something no camera does.
int _turnsOf(ByteData exif) {
  final order = exif.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
  final list = exif.getUint32(4, order);
  if (list + 2 > exif.lengthInBytes) return 0;
  final many = exif.getUint16(list, order);
  for (var at = list + 2; at < list + 2 + many * 12 && at + 12 <= exif.lengthInBytes; at += 12) {
    if (exif.getUint16(at, order) != 0x112) continue;
    return const {6: 1, 3: 2, 8: 3}[exif.getUint16(at + 8, order)] ?? 0;
  }
  return 0;
}
