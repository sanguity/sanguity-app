/// Making a backup, from the tap to what came of it, and the recovery phrase on the way. The engine makes the file and keeps
/// the phrase (server/routes_phone.py); the phone's sheet saves a copy where the person wants it.
///
///   - "Saved" is said only if the phone says that the copy was saved, and then the engine that it noted the day.
///   - The engine is told what came of one file before it's asked for the next: two of one day have the same name.
///   - The save sheet opens only in front and unlocked, one at a time. Until its answer is in, a note is kept that a save
///     was begun, for the next opening to say if the app ends meanwhile.
///   - The ten words are here only while they show, or while two of them are asked for. Once the app is left they're gone.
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
const newWordsSaid = "These words are new. If you wrote down others before, they don't count.";
const oldFilesSaid = 'These are new words. Backups you saved before still open only with the old ones.';

/// What the engine knows of backups.
class BackupStatus {
  const BackupStatus({required this.phrase, required this.saved, required this.asks});

  /// Whether a recovery phrase is kept.
  final bool phrase;

  /// The day the last saved one was made.
  final DateTime? saved;

  /// Whether there are records that call for one.
  final bool asks;
}

/// What's to be shown.
sealed class BackupStep {}

class AtHome extends BackupStep {}

class ShowsPhrase extends BackupStep {
  ShowsPhrase(this.words, {this.positions, this.said});
  final List<String> words;

  /// The two to type back, from 1, of a phrase that isn't kept yet.
  final List<int>? positions;

  /// What's to be known of these words.
  final String? said;
}

class AsksWords extends BackupStep {
  AsksWords(this.positions);
  final List<int> positions;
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
  BackupStatus? _status;
  String? _said;
  DateTime? _justSaved;
  bool _busy = false; // one thing at a time
  bool _disposed = false;

  ShowsPhrase? _unconfirmed; // while its two words are asked for, to be shown again

  (String, bool)? _untold; // the file the engine waits to hear of, and whether it was saved
  bool _saving = false; // until the phone has answered, also after nobody waits for it any more
  Completer<(bool, String?)>? _stopped; // ends the wait for it
  Timer? _waited;
  bool _unfinished = false; // a save from before may have been cut short
  bool _noteSeen = false;

  late bool _inFront, _away; // [_away]: hidden, and not back in front since
  int _leaves = 0;
  Future<Duration?>? _leftAt; // the first time since the phone was asked for the words
  Completer<void>? _change;

  BackupStep get step => _step;

  /// null while the engine hasn't said.
  BackupStatus? get status => _status;

  /// What went wrong, for the person to read.
  String? get said => _said;

  /// The day of the backup that was just saved.
  DateTime? get justSaved => _justSaved;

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
    return _alone(() async => _status = _readStatus(await _engine.get(_path)));
  }

  /// "Make a backup".
  Future<void> make() => _alone(() async {
    if (_saving) return; // the phone has one sheet at a time
    _unfinished = false;
    final now = _status ??= _readStatus(await _engine.get(_path)); // new words aren't shown without it
    if (!now.phrase && await _newPhrase()) return;
    await _makeFile();
  });

  /// "I've written them down".
  void written() {
    if (_step case ShowsPhrase(:final words, :final positions?, :final said)) {
      // Not called new once more: they've just been written down, and would seem not to count
      _unconfirmed = ShowsPhrase(words, positions: positions, said: said == newWordsSaid ? null : said);
      _show(AsksWords(positions));
    }
  }

  /// "Show the words again": the same, unless the app was left since.
  Future<void> showAgain() => _alone(() async {
    if (_step is! AsksWords) return;
    if (_unconfirmed case final phrase?) {
      _unconfirmed = null;
      _step = phrase;
    } else if (!await _newPhrase()) {
      _step = AtHome();
    }
  });

  /// "Check", with the words typed for the two positions.
  Future<void> confirm(String w1, String w2) => _alone(() async {
    if (_step is! AsksWords) return;
    try {
      await _engine.post('$_path/phrase/confirm', {'w1': w1, 'w2': w2});
    } on EngineRefused catch (e) {
      if (e.status != 409) rethrow;
      if (await _newPhrase()) return; // it had forgotten them; else they're kept already
    }
    _unconfirmed = null;
    if (_status case final now?) _status = BackupStatus(phrase: true, saved: now.saved, asks: now.asks);
    await _makeFile();
  });

  /// "Show my recovery phrase".
  Future<void> showPhrase() => _alone(() async {
    final before = _leaves;
    _leftAt = null;
    if (!await _lock.askAgain() || before != _leaves && !await _isBackSoon()) return;
    final leaves = _leaves;
    final words = _readWords(await _engine.get('$_path/phrase'));
    if (!_away && leaves == _leaves) _step = ShowsPhrase(words);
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
    switch (_step) {
      case AsksWords() when _unconfirmed != null:
        final phrase = _unconfirmed!;
        _unconfirmed = null;
        _show(phrase);
      case AsksWords() || ShowsPhrase():
        _show(AtHome());
      case AtHome() || Making():
    }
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
        unawaited(_look());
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
    _unconfirmed = null;
    switch (_step) {
      case ShowsPhrase():
        _show(AtHome());
      case AsksWords(:final positions):
        _show(AsksWords(positions)); // a new one, so what was typed is gone too
      case AtHome() || Making():
    }
  }

  /// Nothing while something else goes on: a second tap. What goes wrong is [said].
  Future<void> _alone(Future<void> Function() what) async {
    if (_busy || _disposed) return;
    _busy = true;
    _said = null;
    _justSaved = null;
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

  /// What the engine says by now, on the return. If it doesn't, what it said last stays.
  Future<void> _look() async {
    final last = _status;
    try {
      final now = _readStatus(await _engine.get(_path));
      if (!identical(last, _status)) return; // there's a newer one
      _status = now;
      _tell();
    } catch (_) {}
  }

  /// Has new words made, and shows them. False if a phrase is kept already.
  Future<bool> _newPhrase() async {
    final leaves = _leaves, hasFiles = _status?.saved != null;
    final Object? answer;
    try {
      answer = await _engine.post('$_path/phrase', const <String, Object?>{});
    } on EngineRefused catch (e) {
      if (e.status == 409) return false;
      rethrow;
    }
    final words = _readWords(answer);
    final positions = switch (answer) {
      {'positions': [final int one, final int two]} when [one, two].every((n) => n >= 1 && n <= words.length) => [
        one,
        two,
      ],
      _ => throw EngineRefused(200, brokeSaid),
    };
    _unconfirmed = null;
    if (_away || leaves != _leaves) {
      _step = AtHome();
      return true;
    }
    _step = ShowsPhrase(
      words,
      positions: positions,
      // Words from before may be on paper, even from before the app was ended. Old files' words are never called useless
      said: hasFiles ? oldFilesSaid : newWordsSaid,
    );
    return true;
  }

  Future<void> _makeFile() async {
    _show(Making());
    await _tellDone();
    final Object? answer;
    try {
      answer = await _engine.post(_path, const <String, Object?>{});
    } on EngineRefused catch (e) {
      if (e.status != 409) rethrow;
      _status = _readStatus(await _engine.get(_path));
      if (_status!.phrase || !await _newPhrase()) rethrow; // another one is being made
      return;
    }
    final name = switch (answer) {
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
    _unconfirmed = null;
    _step = AtHome();
    _lock.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    _changed();
    super.dispose();
  }
}

const _path = '/api/phone/backup';

BackupStatus _readStatus(Object? answer) {
  if (answer case {'phrase': final bool phrase, 'saved': final String? saved, 'ask': final bool asks}) {
    final day = saved == null ? null : DateTime.tryParse(saved);
    if ((saved == null) == (day == null)) return BackupStatus(phrase: phrase, saved: day, asks: asks);
  }
  throw EngineRefused(200, brokeSaid);
}

List<String> _readWords(Object? answer) => switch (answer) {
  {'words': final List<Object?> words} when words.length == 10 && words.every((word) => word is String) => words.cast(),
  _ => throw EngineRefused(200, brokeSaid),
};
