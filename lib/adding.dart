/// Files to add to the records, from the picker or from another app, until a screen takes them.
///
///   - Offered once, and only with the lock open and the records there. What it's called isn't told before either.
///   - What another app sends while the app is locked, has no profile yet or is at another lot waits uncopied on the phone's
///     side.
///   - Each lot is in a folder of its own, sanguity/tmp/adding-…, which is renamed to adding, where the engine looks, as a
///     screen takes it. So one's names never go with another's files, whatever else goes on.
///   - A copy is as readable as the file it came from, so none outlives its use, nor the next start of the app.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'lock/lock.dart';
import 'opening.dart';
import 'phone/phone.dart';

/// What came of picking or sending.
sealed class ToAdd {}

class FilesToAdd extends ToAdd {
  FilesToAdd(this._it);
  final Copied _it;

  /// Once taken, the files are at sanguity/tmp/adding/0, 1, … in this order.
  List<String> get names => _it.names;

  /// By the person in the app; else another app sent them.
  bool get picked => _it.picked;
}

/// Nothing is there.
class NotCopied extends ToAdd {
  NotCopied(this.said);

  /// For the person to read.
  final String said;
}

class Adding extends ChangeNotifier {
  /// [folder] is the app's own, and [most] how many bytes may be added at once.
  Adding(this._phone, this._lock, this._opening, {required String folder, required this.most})
    : _tmp = Directory('$folder/sanguity/tmp');

  final Phone _phone;
  final Lock _lock;
  final Opening _opening;
  final Directory _tmp;
  final int most;

  StreamSubscription<Copied>? _sent;
  final _held = <ToAdd>[]; // the next one first
  bool _picking = false;
  int _lots = 0; // that came, or why they didn't
  bool _taken = false; // by a screen, which isn't done with it
  bool _begun = false, _disposed = false;

  /// What a screen may take now.
  ToAdd? get offered => _isOpen && !_taken ? _held.firstOrNull : null;

  /// Whether files are being copied, which takes as long as the app they come from wants.
  bool get copying => _phone.copying.value;

  /// Whether [pick] would open the picker.
  bool get isFree => _isOpen && !_picking && _held.isEmpty && !_taken;

  /// Once, as the app starts, before the [Opening] begins.
  void begin() {
    _begun = true;
    _clear();
    _lock.addListener(_changed);
    _opening.addListener(_changed);
    _phone.copying.addListener(_changed);
    _changed();
  }

  /// Opens the picker, unless something is [offered] or taken already. What came of it is [offered], if anything was picked.
  Future<void> pick() async {
    if (!isFree) return;
    _picking = true;
    _changed();
    ToAdd? came;
    try {
      final copied = await _phone.pickToAdd(most: most);
      if (copied != null) came = FilesToAdd(copied);
    } on PhoneFailed catch (e) {
      came = NotCopied(e.said);
    }
    _picking = false;
    came == null ? _changed() : _came(came);
  }

  /// Ends the copying: whether nothing came of it. It can have been done just then, and is offered all the same.
  Future<bool> stop() {
    final before = _lots, over = Completer<bool>();
    void look() {
      if (copying || _picking) return;
      removeListener(look);
      // (what was copied comes right after the word that it's over)
      Timer.run(() => over.complete(_lots == before));
    }

    addListener(look);
    unawaited(_phone.stopCopying());
    look();
    return over.future;
  }

  /// What's [offered], for a screen to deal with. Files are its own until it says [done].
  ToAdd? take() {
    var it = offered;
    if (it == null) return null;
    _held.removeAt(0);
    if (it case FilesToAdd(:final _it)) {
      try {
        _delete(_place);
        Directory('${_tmp.path}/${_it.folder}').renameSync(_place.path);
        _taken = true;
      } catch (_) {
        it = NotCopied(copySaid); // another screen of the app cleared them, or the phone won't
      }
    }
    _changed();
    return it;
  }

  /// Files that the app fetched itself go to where the engine looks, as the next lot. false: another one is there, or the phone
  /// won't. They're moved, and where that fails in the middle, what's left is still theirs to delete.
  bool put(List<File> files) {
    if (!_isOpen || _taken) return false;
    try {
      _delete(_place);
      _place.createSync(recursive: true);
      for (final (index, file) in files.indexed) {
        final to = '${_place.path}/$index';
        try {
          file.renameSync(to);
        } on FileSystemException {
          file.copySync(to); // the phone's cache can be another disk
        }
      }
    } on FileSystemException {
      _delete(_place);
      return false;
    }
    _taken = true;
    _changed();
    return true;
  }

  /// Whether [put] would find its place free.
  bool get takesPut => _isOpen && !_taken;

  /// The files taken aren't needed any more: the engine has them, or they aren't to be added.
  void done() {
    if (!_taken) return;
    _delete(_place);
    _taken = false;
    _changed();
  }

  bool get _isOpen => _lock.state == LockState.open && _opening.stage is Home;

  void _changed() {
    if (_disposed) return;
    if (!isFree) {
      if (!(_sent?.isPaused ?? true)) _sent!.pause();
    } else if (_sent == null) {
      _sent = _phone
          .sent(most: most)
          .listen((copied) => _came(FilesToAdd(copied)), onError: (Object e) => _came(NotCopied(_saidOf(e))));
    } else if (_sent!.isPaused) {
      _sent!.resume();
    }
    notifyListeners();
  }

  void _came(ToAdd what) {
    _lots++;
    _held.add(what);
    _changed();
  }

  static String _saidOf(Object error) => error is PhoneFailed ? error.said : copySaid; // its own words may hold a path

  /// Every lot there is, and the copies that were never whole.
  void _clear() {
    try {
      for (final it in _tmp.listSync(followLinks: false)) {
        if (it.uri.pathSegments.lastWhere((part) => part.isNotEmpty).startsWith('adding')) _delete(it);
      }
    } catch (_) {} // there's no such folder yet
  }

  late final _place = Directory('${_tmp.path}/adding');

  static void _delete(FileSystemEntity it) {
    try {
      it.deleteSync(recursive: true);
    } catch (_) {} // there's none, or the phone won't: then at the next start
  }

  @override
  void dispose() {
    _disposed = true;
    if (_begun) {
      _lock.removeListener(_changed);
      _opening.removeListener(_changed);
      _phone.copying.removeListener(_changed);
    }
    unawaited(_sent?.cancel());
    super.dispose();
  }
}
