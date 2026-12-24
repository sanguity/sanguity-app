/// A document's page as a picture: how wide it's asked for, and what's looked at before the phone decodes it. The engine has it
/// drawn from the person's file somewhere else (server/phone_documents.py there); no file of the person's is decoded here.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

const notShownSaid = "This can't be shown.";

/// As the engine has them: the longest side and the most bytes of a picture, and the steps its width goes in.
const _mostSide = 4096, _mostBytes = 12 * 1024 * 1024, _step = 200;

/// Up to twice as large it's as sharp as the screen; larger, it's that one made larger.
const _sharpUpTo = 2.0;

/// The pixels to ask for, for a page [width] wide on a screen of [ratio] pixels to each, shown [zoom] times as large.
int pixelsFor(double width, double ratio, double zoom) =>
    math.min((width * ratio * math.min(zoom, _sharpUpTo) / _step).ceil() * _step, _mostSide);

/// The size a PNG says it has, if it's one of a size that's shown and no wider than was [asked] for.
({int width, int height})? pageSize(Uint8List png, {required int asked}) {
  const start = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]; // up to "IHDR"
  if (png.length <= 33 || png.length > _mostBytes) return null;
  for (final (index, byte) in start.indexed) {
    if (png[index] != byte) return null;
  }
  final head = ByteData.sublistView(png, 16, 24);
  final width = head.getUint32(0), height = head.getUint32(4);
  final fits = width >= 1 && width <= math.min(asked, _mostSide) && height >= 1 && height <= _mostSide;
  return fits ? (width: width, height: height) : null;
}

/// The picture, which whoever asks disposes. A [FormatException] for bytes that aren't one, whatever is wrong with them.
Future<ui.Image> decodePage(Uint8List png, {required int asked}) async {
  final size = pageSize(png, asked: asked);
  if (size == null) throw const FormatException('Not a page');
  try {
    final bytes = await ui.ImmutableBuffer.fromUint8List(png);
    final ui.ImageDescriptor what;
    try {
      what = await ui.ImageDescriptor.encoded(bytes);
    } finally {
      bytes.dispose();
    }
    try {
      if (what.width != size.width || what.height != size.height) throw const FormatException('Not a page');
      final codec = await what.instantiateCodec();
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      what.dispose();
    }
  } catch (_) {
    throw const FormatException('Not a page'); // its own words may be of the file
  }
}
