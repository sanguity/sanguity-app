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
  String? _said;

  /// Whether none is being saved.
  bool get isFree => !_busy;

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

  Future<String?> _save() async {
    try {
      _isThere = true; // also if its answer is lost
      final name = await _documents.copy(_id);
      _isThere = true; // a lock may have come before it was made
      // The phone shows no sheet behind another app, and none is to open once somebody else may hold it
      if (_disposed || _lock.state != LockState.open) return copyLeftSaid;
      return await _phone.saveFile('$_files/$name', name) ? copySavedSaid : null;
    } on PhoneFailed catch (e) {
      return _isThere ? e.said : copyUnsureSaid; // it was deleted under the phone's hands
    } catch (e) {
      return Failure(e).said;
    } finally {
      await _delete();
    }
  }

  /// Not as the app is only left: on Android the sheet is another app's.
  void _locks() {
    if (_lock.state == LockState.locked) unawaited(_delete());
  }

  Future<void> _delete() async {
    if (!_isThere) return;
    _isThere = false;
    try {
      await _documents.copied(_id);
    } catch (e) {
      _isThere = !Failure(e).isGone; // (it's deleted then too)
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _lock.removeListener(_locks);
    unawaited(_delete());
    super.dispose();
  }
}
