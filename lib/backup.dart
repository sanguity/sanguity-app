/// Making a backup, from the tap to what came of it, and the password a person may give them. The engine makes the file and
/// keeps the password (server/routes_phone.py); the phone's sheet saves a copy where the person wants it.
///
///   - "Saved" is said only if the phone says that the copy was saved, and then the engine that it noted the day.
///   - The engine is told what came of one file before it's asked for the next: two of one day have the same name.
///   - Whether new backups have a password is said before one is made. Where that isn't known, nothing is said of it.
///   - What a file that was made lacks is said before the save sheet opens, and it's saved only if the person says so.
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
import 'save_sheet.dart';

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
  const BackupStatus({required this.password, required this.saved, required this.asks, this.lacks});

  /// Whether a password is kept, so that each new backup opens only with it. It may be one that can't be read.
  final bool password;

  /// The day the last saved one was made.
  final DateTime? saved;

  /// Whether there are records that call for one.
  final bool asks;

  /// What the last saved one lacks, in the engine's words. null: nothing, or an engine that doesn't say.
  final String? lacks;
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
    // (first, so that it knows of a return or the lock before this does)
    _sheet = SaveSheet(
      _phone,
      _lock,
      tookLong: () => _show(Making(canStop: true)),
      answered: () {
        _dropNote();
        _tell();
      },
    );
    final binding = WidgetsBinding.instance..addObserver(this);
    _away = _isAway(binding.lifecycleState ?? AppLifecycleState.resumed);
    _lock.addListener(_changed);
  }

  /// How long ago the app may have been left for the phone's prompt, where that's a screen of its own.
  static const _promptTakes = Duration(minutes: 1);

  final Engine _engine;
  final Phone _phone;
  final Lock _lock;
  late final SaveSheet _sheet;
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
  bool _unfinished = false; // a save from before may have been cut short
  bool _noteSeen = false;

  late bool _away; // hidden, and not back in front since
  int _leaves = 0;
  int _leavesAtYes = 0; // as the phone last said yes to a new password
  int _outOfFront = 0; // how often it was no longer in front, hidden or not
  Future<Duration?>? _leftAt; // the first time since the phone was asked for the password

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
  bool get stillSaving => _sheet.isUp && _step is AtHome;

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

  /// "Make a backup". [saveAnyway] asks whether to save one that lacks something, which it's told in the engine's words.
  Future<void> make({required Future<bool> Function(String said) saveAnyway}) => _alone(() async {
    if (_sheet.isUp) return; // the phone has one sheet at a time
    if (_status == null) {
      final now = _status = _readStatus(await _engine.get(_path));
      if (!now.password) {
        _openingIsNews = true; // that anyone can: they haven't been told, so the next tap makes it
        return;
      }
    }
    _unfinished = false;
    await _makeFile(saveAnyway);
  });

  /// The switch turned on: nothing is set until it's typed. As for turning it off, the phone is asked first: it may be in
  /// someone else's hands. A no changes nothing.
  Future<void> addPassword() => _alone(() async {
    if (!await _lock.askAgainAndReturn() || _disposed) return;
    _leavesAtYes = _leaves;
    _step = SetsPassword(another: false);
  });

  /// "Change it", from the password shown: the phone was asked for that.
  void changePassword() {
    if (_busy || _step is! ShowsPassword) return;
    _said = null;
    _justSaved = null;
    _openingIsNews = false;
    _leavesAtYes = _leaves;
    _show(SetsPassword(another: true));
  }

  /// "Save", with what was typed in the two fields. If the app was left since the phone said yes, it may be in other hands, so
  /// it's asked again. A no leaves the page as it is. [taken] is called once the engine has it, before the page goes.
  Future<void> savePassword(String one, String two, {required void Function() taken}) => _alone(() async {
    if (_step is! SetsPassword) return;
    if (_trimmed(one) != _trimmed(two)) {
      _said = differSaid;
      return;
    }
    if (_leaves != _leavesAtYes) {
      if (!await _lock.askAgainAndReturn() || _disposed) return;
      _leavesAtYes = _leaves;
    }
    await _changePassword(() => _engine.post(_passwordPath, {'password': one}));
    taken();
    _step = AtHome();
  });

  /// The engine leaves these spaces out, so they make no difference.
  static String _trimmed(String typed) => typed.replaceAll(RegExp('^ +| +\$'), '');

  /// "Turn it off".
  Future<void> dropPassword() => _alone(() async {
    if (!await _lock.askAgainAndReturn() || _disposed) return;
    await _changePassword(() => _engine.delete(_passwordPath));
  });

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
    if (!await _lock.askAgain()) return;
    await _sheet.untilOpen(); // the yes can come while the phone's prompt is still in front
    if (_disposed || before != _leaves && !await _isBackSoon()) return;
    final outOfFront = _outOfFront;
    final password = switch (await _engine.get(_passwordPath)) {
      {'password': final String password} => password,
      _ => throw EngineRefused(200, brokeSaid),
    };
    if (_sheet.isOpen && outOfFront == _outOfFront) _step = ShowsPassword(password);
  });

  /// "Stop waiting": the backup counts as not saved, whatever the phone says after this.
  void stopWaiting() {
    if (_step case Making(canStop: true)) _sheet.stopWaiting();
  }

  void back() {
    if (_busy) return;
    _said = null;
    if (_step is! Making) _show(AtHome());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasAway = _away;
    if (state != AppLifecycleState.resumed) {
      // Not only once it's hidden: the app switcher shows it as it is, and a quick return comes before that
      _outOfFront++;
      if (_step is ShowsPassword) _show(AtHome());
    }
    if (_isAway(state)) {
      _away = true;
      if (!wasAway) _left();
    } else if (state == AppLifecycleState.resumed) {
      _away = false;
      if (wasAway) unawaited(look());
    }
    _changed();
  }

  static bool _isAway(AppLifecycleState state) =>
      state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;

  void _left() {
    _leaves++;
    _leftAt ??= _lock.clock();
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

  Future<void> _makeFile(Future<bool> Function(String said) saveAnyway) async {
    _show(Making());
    await _tellDone();
    final (name, lacks) = switch (await _engine.post(_path, const <String, Object?>{})) {
      {'name': final String name} && final Map<Object?, Object?> made when !name.contains('/') => (name, made['said']),
      _ => throw EngineRefused(200, brokeSaid),
    };
    _untold = (name, false);
    // At once, also with the app away: if its screen ends there, the next one has the file deleted
    try {
      _note.writeAsStringSync(name, flush: true);
    } catch (_) {} // a full phone needs its backup all the same
    await _sheet.untilOpen();
    if (_disposed) return;
    if (lacks != null) {
      final saves = lacks is String && await saveAnyway(lacks);
      if (_disposed) return;
      if (!saves) {
        _step = AtHome();
        await _tellDone(); // the engine deletes the file
        _dropNote();
        if (lacks is! String) throw EngineRefused(200, brokeSaid);
        return;
      }
      await _sheet.untilOpen(); // it may have been left, or locked, meanwhile
      if (_disposed) return;
    }
    final (saved, said) = await _sheet.save('$_files/$name', name);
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

  void _dropNote() {
    try {
      _note.deleteSync();
    } catch (_) {} // there's none
  }

  /// Whether the app, left while the phone was asked, is in front again within [_promptTakes] of that. Until Android 11 the
  /// passcode is asked for on a screen of its own, which counts as leaving. The time isn't taken from the yes: Android holds
  /// that back until the return, so it may be an old one, and the phone in other hands by now.
  Future<bool> _isBackSoon() async {
    await _sheet.untilOpen();
    final left = await _leftAt, now = await _lock.clock();
    return !_disposed && left != null && now != null && now >= left && now - left < _promptTakes;
  }

  /// The app or its lock isn't as it was.
  void _changed() {
    if (_unfinished && !_noteSeen && _sheet.isOpen) {
      _noteSeen = true;
      _dropNote();
      _tell();
    }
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
    _sheet.dispose();
    _step = AtHome();
    _lock.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

const _path = '/api/phone/backup', _passwordPath = '$_path/password';

BackupStatus _readStatus(Object? answer) {
  if (answer case {'password': final bool password, 'saved': final String? saved, 'ask': final bool asks}
      when answer['lacks_said'] is String?) {
    final day = saved == null ? null : DateTime.tryParse('${saved}T00:00Z'); // as When has it
    if ((saved == null) == (day == null)) {
      return BackupStatus(password: password, saved: day, asks: asks, lacks: answer['lacks_said'] as String?);
    }
  }
  throw EngineRefused(200, brokeSaid);
}
