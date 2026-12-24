/// Making a backup, from the tap to what came of it, and the password a person may give them. The engine makes the file and
/// keeps the password (server/routes_phone.py); the phone's sheet saves a copy where the person wants it.
///
///   - "Saved" is said only if the phone says that the copy was saved, and then the engine that it noted the day.
///   - The engine is told what came of one file before it's asked for the next: two of one day have the same name.
///   - Whether new backups have a password is said before one is made. Where that isn't known, nothing is said of it.
///   - The save sheet opens only in front and unlocked, one at a time. Until its answer is in, a note is kept that a save
///     was begun, for the next opening to say if the app ends meanwhile.
///   - The password is here only while it shows. Once the app is left it's gone. One that's being typed stays in its fields,
///     as the person may be fetching it from another app.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' hide LockState;

import 'engine/engine.dart';
import 'lock/lock.dart';
import 'phone/phone.dart';

const unfinishedSaid =
    'Your last backup may not have been saved. If you find a file from it, delete it and make a new one.';
const stillSavingSaid =
    "Your last save hasn't ended yet. Wait a little. If it doesn't end, close Sanguity and open it again to make another "
    'backup.';
const anyoneSaid = 'Anyone with this file can read your records. Save it where only you can get to it.';
const onlyWithSaid = 'New backups open only with your password.';
const differSaid = "Those two aren't the same.";

/// What the engine knows of backups.
class BackupStatus {
  const BackupStatus({required this.password, required this.saved, required this.asks});

  /// Whether a password is kept, so that each new backup opens only with it. It may be one that can't be read.
  final bool password;

  /// The day the last saved one was made.
  final DateTime? saved;

  /// Whether there are records that call for one.
  final bool asks;
}

/// What's to be shown.
sealed class BackupStep {}

class AtHome extends BackupStep {}

class ShowsPassword extends BackupStep {
  ShowsPassword(this.password);
  final String password;
}

/// Takes a new password, the first or another one.
class SetsPassword extends BackupStep {
  SetsPassword({required this.another});
  final bool another;
}

class Making extends BackupStep {
  Making({this.canStop = false});

  /// Whether the save takes so long that there's a way out.
  final bool canStop;
}

class Backup extends ChangeNotifier with WidgetsBindingObserver {
  /// [folder] is the app's own, where the engine makes the file; the note is kept in [cache], which no phone puts in its
  /// backups. The [_engine] is open.
  Backup(this._engine, this._phone, this._lock, {required String folder, required String cache})
    : _files = '$folder/sanguity/tmp/backup',
      _note = File('$cache/saving') {
    final binding = WidgetsBinding.instance..addObserver(this);
    final state = binding.lifecycleState ?? AppLifecycleState.resumed;
    _inFront = state == AppLifecycleState.resumed;
    _away = _isAway(state);
    _lock.addListener(_changed);
  }

  /// How long a save may take, in front, before there's a way out.
  static const _patience = Duration(seconds: 20);

  /// How long ago the app may have been left for the phone's prompt, where that's a screen of its own.
  static const _promptTakes = Duration(minutes: 1);

  final Engine _engine;
  final Phone _phone;
  final Lock _lock;
  final String _files;
  final File _note;

  BackupStep _step = AtHome();
  BackupStatus? _lastStatus;
  int _statuses = 0; // how many there were, the unknown ones too
  String? _said;
  DateTime? _justSaved;
  bool _openingIsNews = false;
  bool _busy = false; // one thing at a time
  bool _disposed = false;

  (String, bool)? _untold; // the file the engine waits to hear of, and whether it was saved
  bool _saving = false; // until the phone has answered, also after nobody waits for it any more
  Completer<(bool, String?)>? _stopped; // ends the wait for it
  Timer? _waited;
  bool _unfinished = false; // a save from before may have been cut short
  bool _noteSeen = false;

  late bool _inFront, _away; // [_away]: hidden, and not back in front since
  int _leaves = 0;
  Future<Duration?>? _leftAt; // the first time since the phone was asked for the password
  Completer<void>? _change;

  BackupStep get step => _step;

  /// null while the engine hasn't said.
  BackupStatus? get status => _status;

  BackupStatus? get _status => _lastStatus;
  set _status(BackupStatus? status) {
    _lastStatus = status;
    _statuses++;
  }

  /// What went wrong, for the person to read.
  String? get said => _said;

  /// The day of the backup that was just saved.
  DateTime? get justSaved => _justSaved;

  /// Whether who can open a new backup has just changed, or wasn't known before.
  bool get openingIsNews => _openingIsNews;

  /// Whether to say that an earlier opening's save may have been cut short.
  bool get unfinished => _unfinished && _noteSeen;

  /// Whether a save goes on that nobody waits for any more.
  bool get stillSaving => _saving && _step is AtHome;

  /// Whether nothing else goes on, so that a button does something.
  bool get isFree => !_busy;

  /// Once, as Home shows.
  Future<void> load() {
    try {
      if (_note.existsSync()) {
        _unfinished = true;
        _untold = (_note.readAsStringSync(), false); // the engine may be the same one, with that file still there
      }
    } catch (_) {} // its words may hold a path
    _changed();
    return _alone(() async {
      try {
        await _tellDone(); // at once: the file holds the records and their key. Its answer is the status too
      } catch (_) {} // then before the next one
      _status ??= _readStatus(await _engine.get(_path));
    });
  }

  /// "Make a backup".
  Future<void> make() => _alone(() async {
    if (_saving) return; // the phone has one sheet at a time
    if (_status == null) {
      final now = _status = _readStatus(await _engine.get(_path));
      if (!now.password) {
        _openingIsNews = true; // that anyone can: they haven't been told, so the next tap makes it
        return;
      }
    }
    _unfinished = false;
    await _makeFile();
  });

  /// The switch turned on: nothing is set until it's typed.
  void addPassword() => _setPassword(another: false);

  /// "Change it", from the password shown.
  void changePassword() {
    if (_step is ShowsPassword) _setPassword(another: true);
  }

  void _setPassword({required bool another}) {
    if (_busy) return;
    _said = null;
    _justSaved = null;
    _openingIsNews = false;
    _show(SetsPassword(another: another));
  }

  /// "Save", with what was typed in the two fields. [taken] is called once the engine has it, before the page goes.
  Future<void> savePassword(String one, String two, {required void Function() taken}) => _alone(() async {
    if (_step is! SetsPassword) return;
    if (_trimmed(one) != _trimmed(two)) {
      _said = differSaid;
      return;
    }
    await _changePassword(() => _engine.post(_passwordPath, {'password': one}));
    taken();
    _step = AtHome();
  });

  /// The engine leaves these spaces out, so they make no difference.
  static String _trimmed(String typed) => typed.replaceAll(RegExp('^ +| +\$'), '');

  /// "Turn it off".
  Future<void> dropPassword() => _alone(() => _changePassword(() => _engine.delete(_passwordPath)));

  /// The engine makes the change first and its answer after, so an error may follow a change that was made. Only a 400 says
  /// that there was none; after any other the status is asked for, and isn't known if that fails too.
  Future<void> _changePassword(Future<Object?> Function() change) async {
    final before = _status?.password;
    try {
      _status = _readStatus(await change());
      _openingIsNews = true;
    } catch (e) {
      if (e is EngineRefused && e.status == 400) rethrow;
      try {
        final now = _status = _readStatus(await _engine.get(_path));
        _openingIsNews = now.password != before;
      } catch (_) {
        _status = null;
      }
      rethrow;
    }
  }

  /// "Show my password".
  Future<void> showPassword() => _alone(() async {
    final before = _leaves;
    _leftAt = null;
    if (!await _lock.askAgain() || before != _leaves && !await _isBackSoon()) return;
    final leaves = _leaves;
    final password = switch (await _engine.get(_passwordPath)) {
      {'password': final String password} => password,
      _ => throw EngineRefused(200, brokeSaid),
    };
    if (!_away && leaves == _leaves) _step = ShowsPassword(password);
  });

  /// "Stop waiting": the backup counts as not saved, whatever the phone says after this.
  void stopWaiting() {
    if (_step case Making(canStop: true)) {
      if (_stopped case final stopped? when !stopped.isCompleted) stopped.complete((false, null));
    }
  }

  void back() {
    if (_busy) return;
    _said = null;
    if (_step is! Making) _show(AtHome());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasAway = _away;
    _inFront = state == AppLifecycleState.resumed;
    if (_isAway(state)) {
      _away = true;
      if (!wasAway) _left();
    } else if (_inFront) {
      _away = false;
      if (wasAway) {
        if (_stopped != null) _wait();
        unawaited(look());
      }
    }
    _changed();
  }

  static bool _isAway(AppLifecycleState state) =>
      state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;

  void _left() {
    _leaves++;
    _leftAt ??= _lock.clock();
    _waited?.cancel(); // the save sheet may be in front
    if (_step is ShowsPassword) _show(AtHome());
  }

  /// Nothing while something else goes on: a second tap. What goes wrong is [said].
  Future<void> _alone(Future<void> Function() what) async {
    if (_busy || _disposed) return;
    _busy = true;
    _said = null;
    _justSaved = null;
    _openingIsNews = false;
    _tell();
    try {
      await what();
    } catch (e) {
      _said = _saidOf(e);
      if (_step is Making) _step = AtHome();
    }
    _busy = false;
    _tell();
  }

  static String _saidOf(Object error) => switch (error) {
    EngineRefused(:final said) || EngineFailed(:final said) || PhoneFailed(:final said) => said,
    _ => brokeSaid, // its own words may hold anything
  };

  /// What the engine says by now: on the return, or once records were added. If it doesn't, what it said last stays.
  Future<void> look() async {
    final asked = _statuses;
    try {
      final now = _readStatus(await _engine.get(_path));
      if (asked != _statuses) return; // there's a newer one
      if (_status == null) _openingIsNews = true;
      _status = now;
      _tell();
    } catch (_) {}
  }

  Future<void> _makeFile() async {
    _show(Making());
    await _tellDone();
    final name = switch (await _engine.post(_path, const <String, Object?>{})) {
      {'name': final String name} when !name.contains('/') => name,
      _ => throw EngineRefused(200, brokeSaid),
    };
    _untold = (name, false);
    await _untilOpen(); // behind another app or the lock Android shows no sheet, and never answers
    if (_disposed) return;
    final (saved, said) = await _save(name);
    if (_disposed) return;
    _untold = (name, saved);
    try {
      await _tellDone();
    } catch (_) {
      if (said == null) rethrow;
    }
    if (said != null) throw PhoneFailed(said);
    if (saved) _justSaved = _status!.saved ?? (throw EngineRefused(200, brokeSaid));
    _step = AtHome();
  }

  /// Before the engine is asked for another file. If it can't be told, there's no other yet.
  Future<void> _tellDone() async {
    if (_untold case (final name, final saved)) {
      _status = _readStatus(await _engine.post('$_path/done', {'name': name, 'saved': saved}));
      _untold = null;
    }
  }

  /// Whether it was saved, or why not. From here on nothing writes to the file; the engine may delete it.
  Future<(bool, String?)> _save(String name) async {
    try {
      _note.writeAsStringSync(name, flush: true);
    } catch (_) {} // a full phone needs its backup all the same
    _saving = true;
    final stopped = _stopped = Completer();
    _wait();
    final came = await Future.any([_answer(name), stopped.future]);
    _stopped = null;
    _waited?.cancel();
    return came;
  }

  Future<(bool, String?)> _answer(String name) async {
    (bool, String?) came;
    try {
      came = (await _phone.saveFile('$_files/$name', name), null);
    } catch (e) {
      came = (false, e is PhoneFailed ? e.said : saveSaid);
    }
    _saving = false;
    if (!_disposed) _dropNote();
    _tell();
    return came;
  }

  void _dropNote() {
    try {
      _note.deleteSync();
    } catch (_) {} // there's none
  }

  void _wait() {
    _waited?.cancel();
    if (_away) return; // from the return on
    _waited = Timer(_patience, () => _show(Making(canStop: true)));
  }

  Future<void> _untilOpen() async {
    while (!_disposed && !_isOpen) {
      await (_change ??= Completer()).future;
    }
  }

  bool get _isOpen => _inFront && _lock.state == LockState.open;

  /// Whether the app, left while the phone was asked, is in front again within [_promptTakes] of that. Until Android 11 the
  /// passcode is asked for on a screen of its own, which counts as leaving. The time isn't taken from the yes: Android holds
  /// that back until the return, so it may be an old one, and the phone in other hands by now.
  Future<bool> _isBackSoon() async {
    await _untilOpen();
    final left = await _leftAt, now = await _lock.clock();
    return !_disposed && left != null && now != null && now >= left && now - left < _promptTakes;
  }

  /// The app or its lock isn't as it was.
  void _changed() {
    if (_unfinished && !_noteSeen && _isOpen) {
      _noteSeen = true;
      _dropNote();
      _tell();
    }
    _change?.complete();
    _change = null;
  }

  void _show(BackupStep step) {
    _step = step;
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _waited?.cancel();
    _step = AtHome();
    _lock.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    _changed();
    super.dispose();
  }
}

const _path = '/api/phone/backup', _passwordPath = '$_path/password';

BackupStatus _readStatus(Object? answer) {
  if (answer case {'password': final bool password, 'saved': final String? saved, 'ask': final bool asks}) {
    final day = saved == null ? null : DateTime.tryParse('${saved}T00:00Z'); // as When has it
    if ((saved == null) == (day == null)) return BackupStatus(password: password, saved: day, asks: asks);
  }
  throw EngineRefused(200, brokeSaid);
}
