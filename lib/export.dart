import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'lock/lock.dart';
import 'more.dart';
import 'phone/phone.dart';
import 'save_sheet.dart';

const exportSavedSaid = 'The file is saved.';
const exportStoppedSaid = 'Stopped. No file was saved.';
const exportLockedSaid = 'Sanguity was locked, so the file was deleted before it was saved. Export again.';
const exportUnsureSaid =
    "Sanguity was locked meanwhile, so it can't tell whether the file was saved. If it isn't where you wanted it, export "
    'again.';
const exportUnwaitedSaid =
    "Sanguity stopped waiting, so it can't tell whether the file was saved. It may still turn up where you wanted it. If "
    "it doesn't, export again.";
const exportOtherSaid = "An earlier file is still being saved. Wait a little, then export again.";

/// Where the engine's own words about it can't be had.
const exportAnyoneSaid = 'Anyone with this file can read these records.';

/// How far it is.
enum ExportStep {
  /// Nothing goes on.
  rest,
  making,

  /// It's made, but [Export.left] has to be read before it's saved.
  made,
  saving,

  /// As [saving], but so long already that there's a way out.
  savingLong,
}

/// A file with all of one person's records, from the tap to what came of it. The engine makes it, plain, and the phone's
/// sheet saves it where the person wants it. The engine is told to delete its own once the sheet is done with it, whatever
/// came of that; at the lock; and as the page closes. If that fails, it's told again at the next of these. What's left all
/// the same goes as the next screen begins ([deleteLeft]).
class Export extends ChangeNotifier {
  /// [folder] is the app's own.
  Export(this._more, Phone phone, this._lock, {required String folder}) : _tmp = _in(folder) {
    _sheet = SaveSheet(phone, _lock, tookLong: () => _show(ExportStep.savingLong));
    _lock.addListener(_locks);
  }

  /// Deletes what an earlier screen left, with no need of the engine or the records' key.
  static void deleteLeft(String folder) {
    try {
      Directory('${_in(folder)}/export').deleteSync(recursive: true);
    } catch (_) {} // there's none, or the phone won't
  }

  /// Where the engine puts files that are passed on (phone_export.py there).
  static String _in(String folder) => '$folder/sanguity/tmp';

  final More _more;
  final Lock _lock;
  final String _tmp;
  late final SaveSheet _sheet;

  ExportStep _step = ExportStep.rest;
  bool _disposed = false;
  bool _isThere = false; // the engine's file, or it may be
  Future<void>? _deleting;
  bool _stops = false, _locked = false; // this one, by the person or the lock
  bool _unwaited = false; // nobody waits for the sheet any more, and the phone may still be saving it
  String? _said, _left;
  Completer<bool>? _goesOn; // whether, once they've read what's left out

  ExportStep get step => _step;
  bool get isFree => _step == ExportStep.rest;

  /// What came of the last one, for the person to read; null: nothing to say.
  String? get said => _said;

  /// What couldn't be read, so isn't in the last file; null: nothing.
  String? get left => _left;

  /// "Export Ben's records".
  Future<void> make() async {
    if (!isFree || _disposed) return; // a second tap
    _said = _left = null;
    _stops = _locked = _unwaited = false;
    _show(ExportStep.making);
    String? said;
    try {
      said = await _make();
    } catch (error) {
      said = _ended ?? Failure(error).said;
    }
    await _delete();
    _said = said;
    _show(ExportStep.rest);
  }

  Future<String?> _make() async {
    if (_sheet.isUp) return exportOtherSaid; // the phone has one at a time
    await _deleting; // else it could stop this one
    _isThere = true; // also if its answer is lost
    final file = await _more.export();
    _isThere = true; // a lock may have come before it was made
    if (_ended case final ended?) return ended; // it was stopped too late to be
    if (file.said case final left?) {
      _left = left;
      final goesOn = _goesOn = Completer();
      _show(ExportStep.made);
      if (!await goesOn.future) return _ended ?? exportStoppedSaid;
    }
    await _sheet.untilOpen();
    if (_disposed || _locked) return exportLockedSaid;
    _show(ExportStep.saving);
    final (saved, wrong) = await _sheet.save('$_tmp/${file.path}', file.name);
    if (_locked) return saved ? exportSavedSaid : exportUnsureSaid; // it was deleted under the phone's hands
    if (_unwaited) return exportUnwaitedSaid;
    return saved ? exportSavedSaid : wrong;
  }

  /// Why it goes no further; null: it does.
  String? get _ended => _locked || _disposed
      ? exportLockedSaid
      : _stops
      ? exportStoppedSaid
      : null;

  /// "Save the file", once [left] has been read.
  void save() => _end(goesOn: true);

  /// "Stop", while it's made or before it's saved; or "Stop waiting" for the sheet.
  void stop() {
    switch (_step) {
      case ExportStep.making:
        if (_stops) return;
        _stops = true;
        _tell();
        unawaited(_delete());
      case ExportStep.made:
        _end(goesOn: false);
      case ExportStep.savingLong:
        _unwaited = true;
        _sheet.stopWaiting();
      case ExportStep.rest || ExportStep.saving:
        return;
    }
  }

  /// Whether "Stop" was tapped, and it hasn't yet.
  bool get isStopping => _step == ExportStep.making && _stops;

  void _end({required bool goesOn}) {
    if (_goesOn case final waits? when !waits.isCompleted) waits.complete(goesOn);
  }

  /// Not as the app is only left: on Android the sheet is another app's.
  void _locks() {
    if (_lock.state != LockState.locked) return;
    if (!isFree) _locked = true;
    _end(goesOn: false);
    unawaited(_delete());
  }

  Future<void> _delete() async {
    if (!_isThere) return;
    _isThere = false;
    final done = _deleting = _tellDeleted();
    await done;
    if (identical(_deleting, done)) _deleting = null;
  }

  Future<void> _tellDeleted() async {
    try {
      await _more.exported();
    } catch (error) {
      if (!Failure(error).isGone) _isThere = true; // (it's deleted then too)
    }
  }

  void _show(ExportStep step) {
    _step = step;
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _lock.removeListener(_locks);
    _end(goesOn: false);
    _sheet.dispose();
    unawaited(_delete());
    super.dispose();
  }
}
