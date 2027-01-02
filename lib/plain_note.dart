import 'dart:async';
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
/// its file is too large or has no words, takes too long, or couldn't be read.
class PlainNote extends Shown<NoteText> {
  PlainNote(this._itsLock, this._copy, {this._makes = NoteMaking.new}) : super(_itsLock);
  final Lock _itsLock;
  final DocumentCopy _copy;
  final NoteMaking Function(Uint8List) _makes;
  NoteMaking? _making;
  bool _isLeft = false;

  @override
  Future<NoteText> ask() async {
    while (true) {
      final leaves = _copy.leaves;
      try {
        final file = await _copy.read(most: noteMost);
        if (_isLeft) throw StateError('Left');
        return await (_making = _makes(file)).text ?? (throw const FormatException('No words'));
      } catch (_) {
        // A lock took the copy away, and the app is open again already
        if (_copy.leaves == leaves || _itsLock.state != LockState.open) rethrow;
      }
    }
  }

  @override
  void dispose() {
    _isLeft = true;
    _making?.stop();
    super.dispose();
  }
}

/// A file made into text away from the screen, which a large one would hold up. It's over after [within], whatever the file
/// makes of it, or as it's [stop]ped.
class NoteMaking {
  NoteMaking(
    Uint8List file, {
    NoteText? Function(Uint8List) by = textOfNote,
    this.within = const Duration(seconds: 10),
  }) {
    unawaited(_make(file, by));
  }
  final Duration within;
  final _done = Completer<NoteText?>();

  /// null: there's none.
  Future<NoteText?> get text => _done.future;

  void stop() => _end(null);

  void _end(NoteText? text) {
    if (!_done.isCompleted) _done.complete(text);
  }

  Future<void> _make(Uint8List file, NoteText? Function(Uint8List) by) async {
    final answer = ReceivePort(), late = Timer(within, stop);
    answer.listen((it) => _end(it is NoteText ? it : null)); // (an error, whose words may be the file's, or its end)
    Isolate? its;
    try {
      its = await Isolate.spawn(_run, (file, by, answer.sendPort), onError: answer.sendPort, onExit: answer.sendPort);
      await text;
    } catch (_) {
      stop(); // no room for one
    } finally {
      its?.kill(priority: Isolate.immediate);
      late.cancel();
      answer.close();
    }
  }

  static void _run((Uint8List, NoteText? Function(Uint8List), SendPort) it) => it.$3.send(it.$2(it.$1));
}
