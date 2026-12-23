/// Which screen the person sees at each opening, by the key the phone keeps and by what the engine finds. Nothing else in
/// the app makes a key, keeps one, or has a backup brought back.
///
/// Records sealed with a key the phone doesn't hold are lost for good, so:
///   - A key is made only once a person taps Start, where the phone says that it has none, and the engine that there are
///     no records and no backup that waits. It's kept before the engine gets it.
///   - The first profile is made only after the key was read back from the phone, and is the one the engine has.
///   - "Can't be read" is never taken for "there's none", and what keeping a key came to is never guessed: it's read again.
///   - A backup is brought back only where there are no records, or none that can be opened. Its keys are kept in front of
///     the ones there were, until its records have opened. The engine holds on to the old records just as long.
/// So the app may be stopped at any moment: the next opening goes by what was kept until then.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' hide LockState;

import 'engine/engine.dart';
import 'lock/lock.dart';
import 'phone/phone.dart';

const busySaid = 'Sanguity is still busy with your records. Wait a moment, then try again.';

/// What's to be shown.
sealed class Stage {
  /// Whether a backup may be brought back from here.
  bool get takesBackup => false;
}

class StillOpening extends Stage {}

/// No records yet, or none any more.
class Welcome extends Stage {
  @override
  bool get takesBackup => true;
}

/// The records are open.
class Home extends Stage {
  Home(this.names);
  final List<String> names;
}

/// There are records, and the phone's keys don't open them.
class NoKey extends Stage {
  @override
  bool get takesBackup => true;
}

/// There are records, and the phone doesn't say whether it has their key.
class KeyUnread extends Stage {}

class CouldntOpen extends Stage {
  CouldntOpen(this.said, {this.takesBackup = false});

  /// For the person to read.
  final String said;

  /// Only for a backup's records that open but can't finish a start: any others may well open the next time, and would
  /// then be deleted for the ones brought back.
  @override
  final bool takesBackup;
}

class Opening extends ChangeNotifier with WidgetsBindingObserver {
  /// [_openEngine] starts Python, or joins the one that runs. It's called for each try, the last engine closed first.
  Opening(this._openEngine, this._phone, this._lock) {
    WidgetsBinding.instance.addObserver(this);
  }

  final Engine Function() _openEngine;
  final Phone _phone;
  final Lock _lock;

  Stage _stage = StillOpening();
  Engine? _engine;
  Loaded? _loaded; // what the stage goes by
  List<String>? _openWith; // the keys, once the engine has opened with them
  List<String> _unfit = const []; // the ones that opened nothing
  bool _unasked = false; // the lock is open without having asked, as there was no key
  bool _busy = false; // one thing at a time
  bool _cameBack = false; // to the front, meanwhile
  bool _disposed = false;

  Stage get stage => _stage;

  /// Open while the stage is [Home], for its screens.
  Engine? get engine => _engine;

  /// Once, as the app starts. It starts the lock too, and doesn't wait for it.
  Future<void> begin() => _alone(() async {
    _unasked = await _phone.readKeys() is KeyNone;
    if (_disposed) return;
    unawaited(_lock.start(needed: !_unasked));
    await _openAnew();
  });

  /// From [CouldntOpen] and [KeyUnread]: all of it once more.
  Future<void> tryAgain() => _alone(_openAnew);

  /// From [Welcome]: makes the first profile. Returns why the name wasn't taken, to be said beside it; otherwise the
  /// stage tells the rest.
  Future<String?> start(String name) => _alone<String?>(() async {
    if (_stage is! Welcome) return null;
    try {
      return await _start(name);
    } on EngineFailed catch (e) {
      _show(CouldntOpen(e.said));
      return null;
    }
  });

  /// Brings back the backup at sanguity/tmp/incoming.sanguity with its ten [words]. Throws [EngineRefused] or
  /// [PhoneFailed], with words for the person, if that didn't work. Otherwise the stage tells what came of it: the
  /// backup's records, or the phone's own, if their key was there after all.
  Future<void> useBackup(String words) async {
    if (_busy) throw EngineRefused(409, busySaid, 'busy');
    await _alone(() => _useBackup(words));
  }

  /// An iPhone gives the key only while it's unlocked and the app is in front.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _busy ? _cameBack = true : _readAgain();
  }

  /// null, and nothing done, while something else goes on: a second tap.
  Future<T?> _alone<T>(Future<T> Function() what) async {
    if (_busy || _disposed) return null;
    _busy = true;
    try {
      return await what();
    } finally {
      _busy = false;
      if (_cameBack) {
        _cameBack = false;
        _readAgain();
      }
    }
  }

  void _readAgain() {
    if (_stage is! KeyUnread) return;
    unawaited(
      _alone(() async {
        if (await _phone.readKeys() is! KeyUnreadable) await _decide();
      }),
    );
  }

  Future<void> _openAnew() async {
    _show(StillOpening());
    _engine?.close();
    _engine = _loaded = _openWith = null;
    try {
      await _phone.keepOutOfBackups(); // before Python starts, which writes there
    } on PhoneFailed catch (e) {
      return _show(CouldntOpen(e.said));
    }
    if (_disposed) return;
    _engine = _openEngine()..onLoaded = _heard;
    await _decide();
  }

  /// The engine said anew what's there. While something goes on, that goes by it.
  void _heard(Loaded now) {
    final last = _loaded;
    if (_busy || last == null) return;
    final same = now.records == last.records && now.restored == last.restored;
    if (!same || _openWith != null && !now.open) unawaited(_alone(_decide));
  }

  /// The stage, by the key and by what the engine found. Records are opened, even if they're open since an earlier
  /// screen: the engine then says whether it's with this key.
  Future<void> _decide() async {
    final engine = _engine!;
    _openWith = null;
    try {
      await engine.loaded; // it can take a minute, so the key is read after it
      final read = await _phone.readKeys();
      final loaded = _loaded = await engine.loaded; // it may have said it again
      if (!loaded.records && !loaded.restored) return _show(Welcome());
      switch (read) {
        case KeyNone():
          _show(NoKey());
        case KeyUnreadable():
          _show(KeyUnread());
        case KeyThere(:final keys):
          if (await _opens(keys)) await _showNames(await _names());
      }
    } on EngineFailed catch (e) {
      _show(CouldntOpen(e.said));
    }
  }

  /// Whether [keys] open the engine. If not, the stage says why.
  Future<bool> _opens(List<String> keys) async {
    try {
      await _engine!.open(keys);
      _openWith = keys;
      return true;
    } on EngineRefused catch (e) {
      if (e.why == 'key') _unfit = keys;
      _show(e.why == 'key' ? NoKey() : CouldntOpen(e.said, takesBackup: _loaded!.restored));
      return false;
    }
  }

  Future<List<String>> _names() async {
    try {
      final me = await _engine!.get('/api/me');
      return [for (final profile in (me as Map)['profiles'] as List) (profile as Map)['name'] as String];
    } on EngineRefused catch (e) {
      throw EngineFailed(e.said);
    } on TypeError {
      throw EngineFailed(brokeSaid); // not an answer the app knows
    }
  }

  Future<void> _showNames(List<String> names) async {
    if (names.isEmpty) return _show(Welcome());
    if (_unasked && !await _lock.askAgain()) return _show(CouldntOpen(couldntSaid));
    _unasked = false;
    _show(Home(names));
  }

  Future<String?> _start(String name) async {
    final loaded = _loaded = await _engine!.loaded;
    final read = await _phone.readKeys();
    final List<String> keys;
    switch (read) {
      case KeyThere():
        keys = read.keys;
      case KeyUnreadable():
        return keepSaid;
      case KeyNone() when loaded.records || loaded.restored:
        _show(NoKey());
        return null;
      case KeyNone():
        if (_disposed) return null;
        final kept = await _keep([newKey()]);
        if (kept is! KeyThere) return keepSaid;
        keys = kept.keys;
    }
    if (!await _opens(keys)) return null;
    final now = await _phone.readKeys();
    if (now is! KeyThere || now.keys.first != keys.first) {
      _show(CouldntOpen(failedSaid)); // records made now could never be opened again
      return null;
    }
    var names = await _names();
    if (names.isEmpty) {
      try {
        await _engine!.post('/api/profiles', {'name': name});
      } on EngineRefused catch (e) {
        return e.said;
      }
      _unasked = false; // they're at it themselves
      names = await _names();
    }
    await _showNames(names);
    return null;
  }

  /// What the phone holds after it was to keep [keys]. An iPhone can have them though it says that it failed.
  Future<KeyRead> _keep(List<String> keys) async {
    try {
      await _phone.keepKeys(keys);
      return KeyThere(keys);
    } on PhoneFailed {
      return _phone.readKeys();
    }
  }

  Future<void> _useBackup(String words) async {
    if (!_stage.takesBackup) return;
    final read = await _phone.readKeys();
    final old = read is KeyThere ? read.keys : const <String>[];
    if (_stage is NoKey && (read is KeyUnreadable || old.isNotEmpty && !listEquals(old, _unfit))) {
      return _decide(); // the records' key may be there after all
    }
    if (read is KeyUnreadable) throw PhoneFailed(keepSaid); // it wouldn't keep the backup's either

    final List<String> keys;
    try {
      _openWith = null; // the engine is stopped for it
      keys = await _engine!.restore(words);
    } on EngineFailed catch (e) {
      return _show(CouldntOpen(e.said));
    }
    final both = {...keys, ...old}.take(64).toList(); // more the engine doesn't take
    final kept = await _keep(both);
    final areKept = kept is KeyThere && listEquals(kept.keys, both);
    if (areKept) _unasked = false; // they had its words
    // As at any opening: with its keys kept its records are opened, without them the old ones, if they can be
    await _openAnew();
    if (!areKept) throw PhoneFailed(keepSaid);
    if (_openWith != null && _loaded!.restored && both.length > keys.length) await _keep(keys);
  }

  void _show(Stage stage) {
    if (_disposed) return;
    _stage = stage;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _engine?.close();
    super.dispose();
  }
}
