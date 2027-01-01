import 'dart:isolate';
import 'dart:typed_data';

import 'document_copy.dart';
import 'html_text.dart';
import 'lock/lock.dart';
import 'shown.dart';

/// Over the words of a note that came as html.
const plainSaid =
    'Shown as plain text. Tables and pictures may look different or be missing. Save a copy has the original.';

/// A note that came as html, which the engine keeps but doesn't show, as plain text made here. [broken] where there's none:
/// its file is too large or has no words, or couldn't be read.
class PlainNote extends Shown<NoteText> {
  PlainNote(this._itsLock, this._copy) : super(_itsLock);
  final Lock _itsLock;
  final DocumentCopy _copy;

  @override
  Future<NoteText> ask() async {
    while (true) {
      final leaves = _copy.leaves;
      try {
        return await _textOf(await _copy.read(most: noteMost)) ?? (throw const FormatException('No words'));
      } catch (_) {
        // A lock took the copy away, and the app is open again already
        if (_copy.leaves == leaves || _itsLock.state != LockState.open) rethrow;
      }
    }
  }

  /// Away from the screen, which a large one would hold up. Static, so that nothing but the file goes along.
  static Future<NoteText?> _textOf(Uint8List file) => Isolate.run(() => textOfNote(file));
}
