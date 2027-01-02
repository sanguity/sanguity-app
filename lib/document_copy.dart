import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'documents.dart';
import 'engine/answer.dart';
import 'lock/lock.dart';
import 'phone/phone.dart';

const copySavedSaid = 'The copy is saved.';
const copyLeftSaid = "No copy was saved, as Sanguity was left before it could ask you where to. Try again.";
const copyUnsureSaid =
    "Sanguity was locked meanwhile, so it can't tell whether the copy was saved. If it isn't where you wanted it, save it "
    'again.';

/// Saving a copy of one document, from the tap to what came of it. The engine makes the copy, plain, and the phone's sheet
/// saves it where the person wants it. The engine is told to delete its own once the sheet is done with it, at the lock, or
/// as the page closes, whichever is first; if that fails, again at the next of these. What's left all the same, as where
/// Android closes the app's screen with the sheet up, goes as the next screen begins ([deleteLeft]).
///
/// The app itself reads a document this way too, where the engine doesn't show it ([read]). There's one copy at a time: the
/// engine has one place for it, and told that one is done with it deletes what's there.
class DocumentCopy extends ChangeNotifier {
  /// Deletes what an earlier screen left, with no need of the engine or the records' key. The sheet it was for has nobody to
  /// answer to any more, and a file that's being copied is open already: that goes on to its end.
  static void deleteLeft(String folder) {
    try {
      Directory(_in(folder)).deleteSync(recursive: true);
    } catch (_) {} // there's none, or the phone won't
  }

  /// Where the engine puts it (phone_documents.py there).
  static String _in(String folder) => '$folder/sanguity/tmp/document';

  /// [folder] is the app's own.
  DocumentCopy(this._documents, this._id, this._phone, this._lock, {required String folder}) : _files = _in(folder) {
    _lock.addListener(_locks);
  }
  final Documents _documents;
  final String _id;
  final Phone _phone;
  final Lock _lock;
  final String _files;

  bool _busy = false, _disposed = false;
  bool _isThere = false; // the engine's copy, or it may be
  bool _isMade = false; // the engine has answered, so that once it's deleted there's none
  Future<void> _going = Future.value(); // its deletion
  Completer<void>? _gone;
  int _leaves = 0;
  String? _said;

  /// Whether none is being saved.
  bool get isFree => !_busy;

  /// How often the app was locked, or left.
  int get leaves => _leaves;

  /// What came of the last one, for the person to read; null: nothing to say.
  String? get said => _said;

  /// "Save a copy".
  Future<void> save() async {
    if (_busy || _disposed) return; // a second tap
    _busy = true;
    _said = null;
    notifyListeners();
    final said = await _save();
    _busy = false;
    _said = said;
    if (!_disposed) notifyListeners();
  }

  /// In its turn, which is over once the copy is gone: a sheet that's still up then has nothing to hold the next one for.
  Future<String?> _save() async {
    Future<String?>? saving;
    await _documents.copies.take(() => !_disposed && _lock.state == LockState.open, () {
      _isMade = false;
      final gone = _gone = Completer<void>();
      return Future.any([saving = _saved(gone), gone.future]);
    });
    return saving ?? copyLeftSaid;
  }

  /// [gone]: once its copy is, which another may have followed by the time the sheet is done.
  Future<String?> _saved(Completer<void> gone) async {
    try {
      _isThere = true; // also if its answer is lost
      final name = await _documents.copy(_id);
      _isThere = _isMade = true; // a lock may have come before it was made
      // The phone shows no sheet behind another app, and none is to open once somebody else may hold it
      if (_disposed || _lock.state != LockState.open) return copyLeftSaid;
      return await _phone.saveFile('$_files/$name', name) ? copySavedSaid : null;
    } on PhoneFailed catch (e) {
      return _isThere && !gone.isCompleted ? e.said : copyUnsureSaid; // it was deleted under the phone's hands
    } catch (e) {
      return Failure(e).said;
    } finally {
      if (!gone.isCompleted) await _delete();
    }
  }

  /// The file's bytes, [most] of them at most, by a copy that's deleted before this ends. An error for a larger one, for any
  /// the engine doesn't copy, and where the app isn't open or the page is closed.
  Future<Uint8List> read({required int most}) async {
    final bytes = await _documents.copies.take(() => !_disposed && _lock.state == LockState.open, () async {
      try {
        _isThere = true;
        final name = await _documents.copy(_id);
        _isThere = true;
        return await bytesOf(File('$_files/$name'), most: most);
      } finally {
        await _delete();
      }
    });
    return bytes ?? (throw StateError('Not now'));
  }

  /// Not as the app is only left: on Android the sheet is another app's.
  void _locks() {
    if (_lock.state != LockState.open) _leaves++;
    if (_lock.state == LockState.locked) unawaited(_delete());
  }

  /// Ends once that's done, also if it was begun before.
  Future<void> _delete() => _isThere ? _going = _deleteIt() : _going;

  Future<void> _deleteIt() async {
    _isThere = false;
    try {
      await _documents.copied(_id);
    } catch (e) {
      _isThere = !Failure(e).isGone; // (it's deleted then too)
    }
    if (!_isThere && _isMade && !(_gone?.isCompleted ?? true)) _gone!.complete();
  }

  @override
  void dispose() {
    _disposed = true;
    _lock.removeListener(_locks);
    unawaited(_delete());
    super.dispose();
  }
}

/// An error for a file of more than [most], before any of it is read.
Future<Uint8List> bytesOf(File file, {required int most}) async =>
    await file.length() > most ? throw const FormatException('Too large') : await file.readAsBytes();
