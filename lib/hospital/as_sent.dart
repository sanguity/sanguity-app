/// Reads what a hospital sent, and writes it again with each number as it was: a result of 5.10 isn't one of 5.1, and Dart's
/// own reading makes it that.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

/// The engine reads nothing with more levels than 100, and a record is three deeper in our file than in an answer of its own.
const _deepest = 90;

/// Each thing in it takes memory of its own, however little is sent for it. An ordinary page of 8 MB has fewer.
const _mostThings = 300000;

/// What a number starts with while it's a text here.
const _mark = '\u0001';

final _number = RegExp(r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?');
final _marked = RegExp(r'(?<!\\)"\\u0001(-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)"(?!:)');

/// The object in [bytes], where only [asSent] can write it again. Null for anything else.
Map<String, Object?>? readSent(Uint8List bytes) {
  try {
    final marked = _marking(utf8.decode(bytes));
    final it = marked == null ? null : jsonDecode(marked);
    return it is Map<String, Object?> ? it : null;
  } on FormatException {
    return null;
  }
}

/// As [readSent], away from the screen where it would take long enough to be seen there.
Future<Map<String, Object?>?> readBeside(Uint8List bytes) async =>
    bytes.length < 16 << 10 ? readSent(bytes) : await Isolate.run(() => readSent(bytes));

String asSent(Map<String, Object?> it) => jsonEncode(it).replaceAllMapped(_marked, (one) => one[1]!);

/// The whole number in [it], a part of what [readSent] gave.
int? wholeOf(Object? it) => switch (it) {
  final int whole => whole,
  final String text when text.startsWith(_mark) => int.tryParse(text.substring(1)),
  _ => null,
};

/// [text] with each number that Dart wouldn't keep as a text. Null where it's too deep, or has too much in it.
String? _marking(String text) {
  final out = StringBuffer();
  var depth = 0, things = 0, done = 0, at = 0;
  while (at < text.length) {
    final code = text.codeUnitAt(at);
    if (code == 0x22) {
      for (at++; at < text.length && text.codeUnitAt(at) != 0x22; at++) {
        if (text.codeUnitAt(at) == 0x5c) at++;
      }
    } else if (code == 0x5b || code == 0x7b) {
      if (++depth > _deepest || ++things > _mostThings) return null;
    } else if (code == 0x2c) {
      if (++things > _mostThings) return null;
    } else if (code == 0x5d || code == 0x7d) {
      depth--;
    } else if (code == 0x2d || code >= 0x30 && code <= 0x39) {
      final number = _number.matchAsPrefix(text, at)?[0] ?? '';
      if (number.length > 15 || number.contains(RegExp('[.eE]'))) {
        out
          ..write(text.substring(done, at))
          ..write('"\\u0001$number"');
        done = at + number.length;
      }
      if (number.isNotEmpty) at += number.length - 1;
    }
    at++;
  }
  return (out..write(text.substring(done))).toString();
}
