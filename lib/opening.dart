/// Which screen the person sees at each opening, by the key the phone keeps and by what the engine finds. Nothing else in
/// the app makes a key, keeps one, or has a backup brought back.
///
/// Records sealed with a key the phone doesn't hold are lost for good, so:
///   - A key is made only once a person has given a first name, where the phone says that it has none, and the engine that
///     there are no records. A backup that waits without its key isn't one: the person has the file. It's kept before the
///     engine gets it.
///   - The first profile is made only after the key was read back from the phone, and is the one the engine has.
///   - "Can't be read" is never taken for "there's none", and what keeping a key came to is never guessed: it's read again.
///   - A backup is brought back only where there are no records, or none that can be opened; or where the person said, on
///     the page about just that, that it's to take the place of what's here ([Opening.replaceWith]). Its keys are kept in front of
///     the ones there were, until its records have opened. The engine holds on to the old records just as long, and for
///     good if the backup's keys open them.
///   - The made-up records to look around in ("Look around first") are one person's, and nobody else is made beside them. That
///     person is removed by one tap, or as the app opens where it had ended while they were made: only by what [Example] keeps,
///     and only where they're alone and still have its name. Where others' records may take the place of what's here, that's
///     dropped first.
/// So the app may be stopped at any moment: the next opening goes by what was kept until then.
library;

import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' hide LockState;

import 'engine/answer.dart';
import 'engine/engine.dart';
import 'example.dart';
import 'lock/lock.dart';
import 'log.dart';
import 'phone/phone.dart';

const notPutAwaySaid = "Sanguity couldn't delete a file of its own, so nothing was saved. Try again.";
const busySaid = 'Sanguity is still busy with your records. Wait a moment, then try again.';

/// In the engine's own words for it (COPY_SAID in its phone_damage.py), which it says only where there's more to say.
String removedSaid(String name) => '$name is removed from this phone.';

/// Someone whose records are kept, by the engine's number for them.
class Profile {
  const Profile(this.id, this.name, {int? person}) : person = person ?? id;
  final int id;
  final String name;

  /// Who it is, as long as the app runs: the same after a rename, another where somebody else has the number now.
  final int person;
}

/// What's to be shown.
sealed class Stage {
  /// Whether a backup may be brought back from here.
  bool get takesBackup => false;
}

class StillOpening extends Stage {}

/// No records yet, or none any more.
class Welcome extends Stage {
  Welcome({this.said});

  /// Why there are no made-up ones to look around in, where they were asked for.
  final String? said;

  @override
  bool get takesBackup => true;
}

/// The records to look around in are being made up.
class MakingUp extends Stage {}

/// The records are open.
class Home extends Stage {
  Home(this.profiles, {this.kept = false, this.damaged, this.isExample = false});

  /// At least one.
  final List<Profile> profiles;
  List<String> get names => [for (final profile in profiles) profile.name];

  /// A backup was to take these records' place, and its keys opened them instead. Said once.
  final bool kept;

  /// What the engine says of records it can't read, for the person; null: it knows of none.
  final String? damaged;

  /// Whether they're the made-up ones to look around in: then nobody else is there, and nothing of a person's own may come in.
  final bool isExample;
}

/// There are records, and the phone's keys don't open them.
class NoKey extends Stage {
  @override
  bool get takesBackup => true;
}

/// There are records, and the phone doesn't say whether it has their key.
class KeyUnread extends Stage {}

class CouldntOpen extends Stage {
  CouldntOpen(this.said, {this.takesBackup = false, this.damaged = false});

  /// For the person to read.
  final String said;

  /// Only for a backup's records that open but can't finish a start: any others may well open the next time, and would
  /// then be deleted for the ones brought back.
  @override
  final bool takesBackup;

  /// Whether the records are damaged, by the engine's own word: they won't open the next time either, so the person may
  /// have a backup take their place ([Opening.replaceWith]).
  final bool damaged;
}

/// The records are open, but damage keeps the engine from saying whose they are.
class _Damaged extends EngineFailed {
  _Damaged(super.said);
}

/// See [Opening.replaceWith].
typedef ReplacingPage = Future<void> Function(
  Future<bool> Function(String? password) use,
  Future<String?> Function(String? password) look,
);

class Opening extends ChangeNotifier with WidgetsBindingObserver {
  /// [_openEngine] starts Python, or joins the one that runs. It's called for each try, the last engine closed first.
  /// [broughtBack] is waited for as soon as a backup's records have taken the place of what was there. [mayBring] is told before
  /// that can happen, and again with false once it's sure that it didn't. Where it throws a [FileSystemException] at the first, no
  /// backup is brought back.
  Opening(this._openEngine, this._phone, this._lock, this._example, {this._broughtBack, this._mayBring}) {
    final binding = WidgetsBinding.instance..addObserver(this);
    _inFront = (binding.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed;
    _lock.addListener(_changed);
  }

  final Engine Function() _openEngine;
  final Phone _phone;
  final Lock _lock;
  final Example _example;
  final Future<void> Function()? _broughtBack;
  final void Function(bool may)? _mayBring;

  Stage _stage = StillOpening();
  Engine? _engine;
  Loaded? _loaded; // what the stage goes by
  List<String>? _openWith; // the keys, once the engine has opened with them
  List<String> _unfit = const []; // the ones that opened nothing
  String? _whoseKey; // the first the records of [_people] were opened with
  Map<int, int> _people = {}; // who has which number, as last told
  int _lastPerson = 0;
  KeyRead? _read; // the key, as the stage goes by it; null until then
  String? _backupKey; // the first of a backup's that was brought back
  bool _kept = false; // and it opens the records that were here: to be said
  bool _unasked = false; // the lock is open without having asked, as there was no key
  bool _busy = false; // one thing at a time
  bool _spares = false, _spared = false; // records show, and what fails first doesn't; it did
  bool _defers = false; // what's to be shown waits, as a backup is on its way in
  Stage? _deferred;
  String? _damaged; // what the engine last said of records it can't read
  bool _asksAgain = false; // for the profiles, once nothing else goes on
  bool _cameBack = false; // to the front, meanwhile
  late bool _inFront;
  Completer<void>? _change;
  bool _disposed = false;

  Stage get stage => _stage;

  /// Told as [Engine.onZone] is, whichever engine it is.
  void Function()? onZone;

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
      _show(_couldnt(e));
      return null;
    }
  });

  /// From [Welcome]: makes the made-up records to look around in. The stage tells what came of it.
  Future<void> lookAround() => _alone<void>(() async {
    if (_stage is! Welcome) return;
    _show(MakingUp());
    try {
      await _lookAround();
    } on EngineFailed catch (e) {
      _show(_couldnt(e));
    }
  });

  Future<void> _lookAround() async {
    final (:isOpen, :said) = await _opensAnew();
    if (!isOpen) return said == null ? null : _show(Welcome(said: said));
    final before = await _profiles();
    if (before.isNotEmpty) return _showProfiles(before);
    if (_disposed) return;
    Object? failure;
    try {
      _example.begins(); // from here on the next opening removes them, unless they're all there
      final engine = _engine!;
      final id = readAnswer(await engine.post('/api/profiles', {'name': exampleName}), (it) => it['id'] as int);
      await _example.fill(engine, id);
      if (_disposed) return;
      _example.isMade(id);
    } catch (error) {
      failure = error;
    }
    if (failure is EngineFailed) throw failure; // it's gone, and the next opening sees to them
    _unasked = false; // they're at it themselves
    final people = await _profiles();
    if (failure == null) return _showProfiles(people);
    final why = Failure(failure).said;
    if (await _removeHalf(people)) _show(Welcome(said: why == brokeSaid ? notMadeSaid : why));
  }

  /// Of made-up records that aren't all there. Whether nobody is left; else they're shown.
  Future<bool> _removeHalf(List<Profile> people) async {
    var left = people;
    if (_example.isMaking && Example.isOne(people)) {
      try {
        await _engine!.delete('/api/profiles/${people.single.id}', {'confirm_name': exampleName});
      } on EngineRefused catch (e) {
        if (e.status != 404) throw EngineFailed(e.said); // still there, for all anybody knows: the next try removes them
      }
      left = await _profiles();
      if (Example.isOne(left)) throw EngineFailed(failedSaid);
    }
    _example.drop();
    if (left.isEmpty) return true;
    await _showProfiles(left);
    return false;
  }

  /// From [Home] with the made-up records: removes them, as [removeProfile] does.
  Future<void> leaveExample() async {
    if (_stage case Home(isExample: true, :final profiles)) await removeProfile(profiles.single, exampleName);
  }

  /// Who was made, by the key it was sent with, as long as the list with them couldn't be read. A number is only good for the
  /// engine that gave it: after a restore it's somebody else's.
  final _made = <String, ({Engine by, int id})>{};

  /// From [Home]: makes another profile. Throws [EngineRefused] or [EngineFailed] if that didn't work, and null comes back
  /// where something else goes on. The same [once] for the same name sent again: it never makes two of them.
  Future<Profile?> addProfile(String name, {required String once}) => _alone<Profile?>(() async {
    final stage = _stage;
    if (stage is! Home || stage.isExample) return null;
    final engine = _engine!, made = _made[once];
    final int id;
    try {
      id = made != null && identical(made.by, engine)
          ? made.id
          : readAnswer(await engine.post('/api/profiles', {'name': name}, once: once), (it) => it['id'] as int);
    } catch (error) {
      if (!Failure(error).notDone) _asksAgain = true; // they may be there all the same, and are shown then
      rethrow;
    }
    _made[once] = (by: engine, id: id);
    final profiles = await _profiles();
    _made.remove(once); // they're shown now, or gone by now, and then another try makes them anew
    if (_disposed || _stage is! Home) return null;
    await _showProfiles(profiles);
    return profiles.where((profile) => profile.id == id).firstOrNull;
  });

  /// From [Home]: removes this one with all that's theirs, once the engine has judged the [name] typed. Returns what's to
  /// be said of it: the engine's words, or that they're gone. null where its answer didn't come or was an error: they can be
  /// gone all the same, but an older copy may still have their records, which only the engine knows. Throws [EngineRefused] or
  /// [EngineFailed] where they're still there; where that can't be told, or nobody is left, the stage says so.
  /// [EngineRefused.why] is "busy" while something else goes on, and nothing was done.
  Future<String?> removeProfile(Profile profile, String name) async {
    if (_busy) throw EngineRefused(409, busySaid, 'busy');
    return _alone<String?>(() async {
      if (_stage is! Home) return null;
      String? said;
      Object? failure;
      try {
        final answer = await _engine!.delete('/api/profiles/${profile.id}', {'confirm_name': name});
        said = readAnswer(answer, (it) => it['said'] as String?);
      } on EngineRefused catch (e) {
        if (e.status >= 400 && e.status < 500 && e.status != 404) rethrow; // it wasn't done
        failure = e;
      } on EngineFailed catch (e) {
        failure = e;
      }
      final isRemoved = failure == null || failure is EngineRefused && failure.status == 404; // (gone before)
      if (isRemoved) said ??= removedSaid(profile.name);
      // It's gone, or nobody knows: from here on none of theirs may show unless the engine says that they're there
      final List<Profile> left;
      try {
        left = await _profiles();
      } on EngineFailed catch (e) {
        _show(_couldnt(e));
        return said;
      }
      if (left.any((it) => it.id == profile.id)) throw failure ?? EngineRefused(500, brokeSaid);
      await _showProfiles(left);
      return said;
    });
  }

  /// From [Home]: a name may be another by now. The last ones stay where the engine doesn't say.
  Future<void> lookAgain() async {
    if (_busy) {
      _asksAgain = true;
      return;
    }
    await _alone(() async {
      if (_stage is! Home) return;
      try {
        await _showProfiles(await _profiles());
      } on EngineFailed {
        return;
      }
    });
  }

  /// From [Home] or from damaged records that don't open, once the person said that a backup is to take the place of what's
  /// here. Nothing of the records shows while the [page] is up, and nothing else goes on. It's given what brings back the
  /// file that was picked, as [useBackup] does, but in the place of whatever is here; and before it what says whose that file is
  /// and when it was saved, or null where the engine is gone. What came of it shows once the page has
  /// ended: the backup's records, or else the ones there were. [EngineRefused], with why "busy", where something else goes
  /// on: the page never came then.
  Future<void> replaceWith(ReplacingPage page) async {
    if (_busy) throw EngineRefused(409, busySaid, 'busy');
    await _alone(() => _replaceWith(page));
  }

  Future<void> _replaceWith(ReplacingPage page) async {
    final was = _stage;
    if (was is! Home && !(was is CouldntOpen && was.damaged)) return;
    _show(StillOpening());
    _defers = true;
    var stopped = false; // the engine, perhaps
    try {
      await page((password) async {
        _deferred = null;
        await _untilOpen();
        if (_disposed) return false;
        final read = await _phone.readKeys();
        if (read is KeyUnreadable) throw PhoneFailed(keepSaid); // it wouldn't keep the backup's either
        stopped = true;
        return _bringBack(password, read is KeyThere ? read.keys : const [], replace: true);
      }, _lookInto);
    } finally {
      _defers = false;
      final now = _deferred;
      _deferred = null;
      if (_disposed) {
        // nobody sees it any more
      } else if (now != null) {
        _show(now);
      } else if (stopped && was is Home) {
        await _openAnew();
      } else {
        _show(was);
      }
    }
  }

  Future<String?> _lookInto(String? password) async {
    await _untilOpen();
    if (_disposed) return null;
    try {
      return await _engine!.look(password: password);
    } on EngineFailed catch (e) {
      _show(CouldntOpen(e.said));
      return null;
    }
  }

  /// Brings back the backup at sanguity/tmp/incoming.sanguity, with the [password] typed if it has one. Throws
  /// [EngineRefused] or [PhoneFailed], with words for the person, if that didn't work. Otherwise the stage tells what came
  /// of it: the backup's records, or the phone's own, if their key was there after all. Returns whether the backup was
  /// opened, so that a [password] was the right one.
  ///
  /// Asked as the app comes back from the file sheet, or behind the lock, it waits until the app is in front and open.
  Future<bool> useBackup([String? password]) async {
    if (_busy) throw EngineRefused(409, busySaid, 'busy');
    final opened = await _alone(() async {
      await _untilOpen();
      return !_disposed && await _useBackup(password);
    });
    return opened ?? false;
  }

  /// Before that an iPhone gives no key, and the lock can't be asked again.
  Future<void> _untilOpen() async {
    while (!_disposed && !(_inFront && _lock.state == LockState.open)) {
      await (_change ??= Completer()).future;
    }
  }

  /// The app or its lock isn't as it was.
  void _changed() {
    _change?.complete();
    _change = null;
  }

  /// An iPhone gives the key only while it's unlocked and the app is in front. The phone may also be in another time zone by
  /// now: first, before a screen asks the engine for anything. The app's screens hear of a return after this.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inFront = state == AppLifecycleState.resumed;
    if (_inFront) _engine?.checkZone();
    _engine?.readsWords(_isShown(state));
    _changed();
    if (state != AppLifecycleState.resumed) return;
    _busy ? _cameBack = true : _readAgain();
  }

  /// Whether the app is on the screen, a question of the phone's over it or not.
  static bool _isShown(AppLifecycleState? state) => switch (state) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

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
      if (_asksAgain) {
        _asksAgain = false;
        unawaited(lookAgain());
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
    _engine = _loaded = _openWith = _read = null;
    try {
      await _phone.keepOutOfBackups(); // before Python starts, which writes there
    } on PhoneFailed catch (e) {
      return _show(CouldntOpen(e.said));
    }
    if (_disposed) return;
    _engine = _openEngine()
      ..onLoaded = _heard
      ..onZone = (() => onZone?.call())
      ..readsWords(_isShown(WidgetsBinding.instance.lifecycleState));
    await _decide();
  }

  /// The engine said anew what's there. While something goes on, that goes by it.
  void _heard(Loaded now) {
    final last = _loaded;
    if (_busy || last == null) return;
    final same = now.records == last.records && now.restored == last.restored;
    if (!same || _openWith != null && !now.open) unawaited(_alone(_stage is Home ? _decideTwice : _decide));
  }

  /// From [Home], as somebody may be in the middle of something there: only what comes of it twice takes that away.
  Future<void> _decideTwice() async {
    _spares = true;
    try {
      await _decide();
    } finally {
      _spares = false;
    }
    if (!_spared) return;
    _spared = false;
    await _untilOpen(); // until then an iPhone would only say the same
    if (!_disposed) await _decide();
  }

  /// The stage, by the key and by what the engine found. Records are opened, even if they're open since an earlier
  /// screen: the engine then says whether it's with this key.
  Future<void> _decide() async {
    final engine = _engine!;
    _openWith = null;
    try {
      await engine.loaded; // it can take a minute, so the key is read after it
      final read = _read = await _phone.readKeys();
      final loaded = _loaded = await engine.loaded; // it may have said it again
      if (!loaded.records && (!loaded.restored || read is KeyNone)) {
        _example.drop();
        return _show(Welcome());
      }
      switch (read) {
        case KeyNone():
          _show(NoKey());
        case KeyUnreadable():
          _show(KeyUnread());
        case KeyThere(:final keys):
          if (await _opens(keys)) await _showProfiles(await _profiles());
      }
    } on EngineFailed catch (e) {
      _show(_couldnt(e));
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
      final damaged = e.why == 'damaged';
      _show(e.why == 'key' ? NoKey() : CouldntOpen(e.said, takesBackup: e.restored && !damaged, damaged: damaged));
      return false;
    }
  }

  static CouldntOpen _couldnt(EngineFailed e) => CouldntOpen(e.said, damaged: e is _Damaged);

  Future<List<Profile>> _profiles() async {
    try {
      final me = await _engine!.get('/api/me');
      final now = [
        for (final profile in ((me as Map)['profiles'] as List).cast<Map<Object?, Object?>>())
          (profile['id'] as int, profile['name'] as String),
      ];
      _damaged = me['damaged'] as String?;
      // The engine never gives a number twice in the same records. Others have another key, or came with a restore. A
      // number that was gone for a while is taken for somebody else's too
      final before = _whoseKey == _openWith!.first ? _people : const <int, int>{};
      _whoseKey = _openWith!.first;
      _people = {for (final (id, _) in now) id: before[id] ?? ++_lastPerson};
      return [for (final (id, name) in now) Profile(id, name, person: _people[id])];
    } on EngineRefused catch (e) {
      throw e.answer['damaged'] == true ? _Damaged(e.said) : EngineFailed(e.said);
    } on TypeError {
      throw EngineFailed(brokeSaid); // not an answer the app knows
    }
  }

  Future<void> _showProfiles(List<Profile> profiles) async {
    final theirs = _openWith!.first == _backupKey, kept = theirs && _kept;
    _kept = false;
    // (the app ended while they were made up: no page of theirs was ever in sight)
    if (_example.isMaking && Example.isOne(profiles)) {
      if (await _removeHalf(profiles)) _show(Welcome());
      return;
    }
    final isExample = _example.isIt(profiles);
    if (!isExample) _example.drop();
    if (profiles.isEmpty) return _show(Welcome());
    if (_unasked && !theirs && !await _lock.askAgain()) return _show(CouldntOpen(couldntSaid));
    _unasked = false;
    _show(Home(profiles, kept: kept, damaged: _damaged, isExample: isExample));
  }

  /// Opens the engine where there are no records, with the key that's there or else a new one. If it isn't open, [said] is why,
  /// or null where the stage says it.
  Future<({bool isOpen, String? said})> _opensAnew() async {
    const shown = (isOpen: false, said: null);
    final loaded = _loaded = await _engine!.loaded;
    var read = await _phone.readKeys();
    if (read is KeyNone) {
      if (loaded.records) {
        _show(NoKey());
        return shown;
      }
      if (_disposed) return shown;
      final made = [newKey()];
      try {
        await _phone.keepKeys(made);
        read = KeyThere(made);
      } on PhoneFailed {
        read = await _phone.readKeys(); // an iPhone can have it though it says that it failed
      }
    }
    if (read is! KeyThere) return (isOpen: false, said: keepSaid);
    final keys = read.keys;
    if (!await _opens(keys)) return shown;
    final now = await _phone.readKeys();
    if (now is! KeyThere || now.keys.first != keys.first) {
      // Records made now could never be opened again. A phone that didn't say, as a slow one doesn't, may have the key
      _show(now is KeyUnreadable ? KeyUnread() : CouldntOpen(failedSaid));
      return shown;
    }
    return (isOpen: true, said: null);
  }

  Future<String?> _start(String name) async {
    final (:isOpen, :said) = await _opensAnew();
    if (!isOpen) return said;
    var profiles = await _profiles();
    if (profiles.isEmpty) {
      if (!_example.drop()) return notPutAwaySaid; // whoever is called Example now is a person
      try {
        await _engine!.post('/api/profiles', {'name': name});
      } on EngineRefused catch (e) {
        return e.said;
      }
      _unasked = false; // they're at it themselves
      profiles = await _profiles();
    }
    await _showProfiles(profiles);
    return null;
  }

  Future<bool> _useBackup(String? password) async {
    if (!_stage.takesBackup) return false;
    final read = await _phone.readKeys();
    final old = read is KeyThere ? read.keys : const <String>[];
    if (_stage is NoKey && (read is KeyUnreadable || old.isNotEmpty && !listEquals(old, _unfit))) {
      await _decide(); // the records' key may be there after all
      return false;
    }
    if (read is KeyUnreadable) throw PhoneFailed(keepSaid); // it wouldn't keep the backup's either
    return _bringBack(password, old);
  }

  /// [old]: the keys the phone has.
  Future<bool> _bringBack(String? password, List<String> old, {bool replace = false}) async {
    final List<String> keys;
    final bool kept;
    final putBack = _example.putAway() ?? (throw PhoneFailed(notPutAwaySaid));
    try {
      _mayBring?.call(true);
    } on FileSystemException catch (e) {
      putBack();
      throw PhoneFailed(e.osError?.errorCode == 28 ? noRoomSaid : brokeSaid); // 28: the phone is full
    }
    try {
      _openWith = null; // the engine is stopped for it
      (:keys, :kept, records: _) = await _engine!.restore(password: password, replace: replace);
    } on EngineRefused catch (e) {
      putBack();
      if (e.status >= 400 && e.status < 500) _mayBring?.call(false); // (any other is no clear no)
      rethrow;
    } on EngineFailed catch (e) {
      _show(CouldntOpen(e.said));
      return false;
    }
    if (kept) {
      putBack();
      _mayBring?.call(false);
    } else {
      await _broughtBack?.call();
    }
    _people = {};
    _backupKey = keys.first;
    _kept = kept;
    final both = {...keys, ...old}.take(64).toList(); // more the engine doesn't take
    PhoneFailed? failed;
    try {
      await _phone.keepKeys(both);
    } on PhoneFailed catch (e) {
      failed = e;
    }
    // As at any opening: with its keys there its records are opened, without them the old ones, if they can be. What
    // keeping them came to is known only from the key it reads, as an iPhone can have them though it says that it failed
    await _openAnew();
    final now = _read;
    final there = now is KeyThere && now.keys.first == keys.first;
    if (failed != null && !there && (now is KeyThere || now is KeyNone)) throw failed; // else the stage says enough
    // Not if the records here were kept, for then none is restored: nothing says that they never need an old key
    if (!there || _openWith == null || !_loaded!.restored || both.length == keys.length) return true;
    try {
      await _phone.keepKeys(keys);
    } on PhoneFailed {
      // It has them all, and those open everything too
    }
    return true;
  }

  void _show(Stage stage) {
    if (_disposed) return;
    if (_spares && stage is! Home) {
      _spared = true;
      return;
    }
    if (_defers) {
      if (stage is! StillOpening) _deferred = stage;
      return;
    }
    if (stage is CouldntOpen) logHere("couldn't open"); // the error itself was logged where it was caught
    _stage = stage;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _lock.removeListener(_changed);
    _changed();
    _engine?.close();
    super.dispose();
  }
}
