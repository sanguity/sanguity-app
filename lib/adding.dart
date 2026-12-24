/// Files to add to the records, from the picker or from another app, until a screen takes them.
///
///   - Offered once, and only with the lock open and the records there. What it's called isn't told before either.
///   - One lot at a time, as they're all in one folder: the next is copied once [Adding.done] is said of the last. What
///     another app sends meanwhile, or while the app is locked or has no profile yet, waits uncopied on the phone's side.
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
  FilesToAdd(this.names);

  /// The files are at sanguity/tmp/adding/0, 1, … in this order.
  final List<String> names;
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

  StreamSubscription<List<String>>? _sent;
  ToAdd? _held;
  bool _picking = false;
  bool _taken = false; // by a screen, which isn't done with it
  bool _begun = false, _disposed = false;

  /// What a screen may take now.
  ToAdd? get offered => _isOpen ? _held : null;

  /// Whether files are being copied, which takes as long as the app they come from wants.
  bool get copying => _phone.copying.value;

  /// Once, as the app starts, before the [Opening] begins.
  void begin() {
    _begun = true;
    _clear();
    _lock.addListener(_changed);
    _opening.addListener(_changed);
    _phone.copying.addListener(_changed);
    _changed();
  }

  /// Opens the picker. What came of it is [offered], unless nothing was picked.
  Future<void> pick() async {
    if (!_isOpen || _picking || _held != null || _taken) return;
    _picking = true;
    _changed();
    ToAdd? came;
    try {
      final names = await _phone.pickToAdd(most: most);
      if (names != null) came = FilesToAdd(names);
    } on PhoneFailed catch (e) {
      came = NotCopied(e.said);
    }
    _picking = false;
    _held ??= came;
    _changed();
  }

  /// Ends the copying. Nothing is offered then.
  void stop() => unawaited(_phone.stopCopying());

  /// What's [offered], for a screen to deal with. Files are its own until it says [done].
  ToAdd? take() {
    final it = offered;
    if (it == null) return null;
    _held = null;
    _taken = it is FilesToAdd;
    _changed();
    return it;
  }

  /// The files taken aren't needed any more: the engine has them, or they aren't to be added.
  void done() {
    if (!_taken) return;
    _clear();
    _taken = false;
    _changed();
  }

  bool get _isOpen => _lock.state == LockState.open && _opening.stage is Home;

  void _changed() {
    if (_disposed) return;
    final free = _isOpen && !_picking && !_taken && _held == null;
    if (!free) {
      if (!(_sent?.isPaused ?? true)) _sent!.pause();
    } else if (_sent == null) {
      _sent = _phone
          .sent(most: most)
          .listen((names) => _came(FilesToAdd(names)), onError: (Object e) => _came(NotCopied(_saidOf(e))));
    } else if (_sent!.isPaused) {
      _sent!.resume();
    }
    notifyListeners();
  }

  void _came(ToAdd what) {
    _held = what;
    _changed();
  }

  static String _saidOf(Object error) => error is PhoneFailed ? error.said : copySaid; // its own words may hold a path

  /// The folder, and those of copies that were never whole.
  void _clear() {
    try {
      for (final it in _tmp.listSync(followLinks: false)) {
        if (it.uri.pathSegments.lastWhere((part) => part.isNotEmpty).startsWith('adding')) it.deleteSync(recursive: true);
      }
    } catch (_) {} // there's none, or the phone won't: then before the next ones are put there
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
