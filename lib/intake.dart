/// Files on their way into a person's records, from the tap to what came of it.
///
///   - Each lot goes to the one person it was picked for, and stays theirs whatever shows meanwhile.
///   - An export that needs no answer and no look ([Review.goesStraightIn]) is added by itself as it's read, with the
///     mark of that very review: once, and only while the app is in front, open, and the page of this import shows, which has
///     said so. That page then says what of the file wasn't added: the review it was added by is kept for it. If the app ended
///     meanwhile, the next opening says so by what the engine has of it.
///   - Nothing else is added before the person has seen what's in it. What's sent then is the mark of the very review they saw,
///     and a review that has just come takes no tap for a moment, as that tap can be of what was there before it.
///   - An answer that got lost says nothing of whether it was added, so the review is asked for before anything else.
///   - A look that failed is followed by another. Only after several in a row it's said that nobody knows.
///   - An answer that comes once the app was locked isn't shown: it's asked for again. Only the import's number is taken.
///   - Answers go to the engine one at a time, in the order they were given, and only while the app is open. Until the
///     engine has them all nothing is added. What it says after the last one is what shows. One that nobody knows of is
///     looked for in the next review, and it's said if it isn't there. So it is if an earlier one isn't there any more, as
///     the engine lets go of one once its question is another one.
///   - A review that changed by anything but their own answer takes no answers for that moment either, and says that it
///     changed until the next one comes.
///   - While a file is read, or added by itself, there's a note of it on the phone, for the next opening to say that the app
///     stopped meanwhile, or that it was added. What was taken out again since isn't said to be there: neither then, nor by a
///     line that was left, nor by the page it leads to, which waits for the engine's list. The note has numbers
///     only, as it can be read by anyone who gets at the app's folder.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;

import 'adding.dart';
import 'changes.dart';
import 'doses.dart' show justNow;
import 'engine/answer.dart';
import 'engine/engine.dart';
import 'hospital/from_hospital.dart';
import 'imports.dart';
import 'lock/lock.dart';
import 'meds.dart' show Meds;
import 'opening.dart';

const changedSaid = 'This changed while you were looking. Check it again.';
const changedSinceReadSaid = 'This changed just after it was read, so nothing is added yet. Check it first.';
const notHereSaid = "This was read while you weren't looking, so nothing is added yet. Check it first.";
const stoppedSaid = 'You stopped it. Nothing was saved.';
const cantStopSaid = "It's being saved, so it can't be stopped now.";
const notStoppedSaid = "That didn't work, so it's still being read. Try again.";
const notAddedSaid = "That didn't work, and nothing was added. Try again.";
const notKeptSaid = "That didn't work, and nothing was saved. Try again.";
const notAnsweredSaid = "That didn't work, so this isn't answered. Try again.";
const otherPickSaid = "This isn't what was picked before. Check it.";
const notUndoneSaid = "That didn't work, so nothing was taken out. Try again.";
const leftOutSaid = 'Not all of it could be added, or something needs a look.';
const notThereSaid = "This isn't under What you added any more, so there's nothing to undo here.";
const notReadSaid = 'Something went wrong inside the app, so nothing was read and nothing was saved. Try again.';

/// How often the engine is asked how far it is, and after how long it's said that it can take long.
const _soon = Duration(seconds: 1), _later = Duration(seconds: 3), slowAfter = Duration(minutes: 1);

/// So long an answer is waited for; then it counts as lost.
const _patience = Duration(seconds: 30);

/// So long the engine may be at taking files in, before it has a number for them.
const _takesIn = Duration(minutes: 30);

/// So many looks in a row have to fail before it's said.
const _tries = 3;

/// So many questions the engine shows at once: of more, one that's answered leaves, and another one comes.
const _atOnce = 40;

/// As the engine calls files that are added together.
String titleOf(List<String> names) => names.first + (names.length > 1 ? ' and ${names.length - 1} more' : '');

enum AddStep {
  reading,

  /// Read, and to be checked.
  review,

  /// Nothing can be read out of it, and it can be kept as a document.
  keep,
  saving,
  saved,

  /// It ended, and nothing was added.
  nothing,
  failed,
}

/// One lot of files.
class OneImport extends ChangeNotifier implements Answering {
  OneImport._(
    this._in,
    this._imports,
    this.profile,
    this._picked, {
    this._several = false,
    this._job,
    this._isRead = false,
    this.from,
    this._checks = false,
    DateTime? since,
  }) : _since = since ?? DateTime.now() {
    if (!_isRead) _startSlow(DateTime.now().difference(_since));
  }

  void _startSlow(Duration gone) {
    _isSlow = false;
    _slow?.cancel();
    _slow = Timer(slowAfter - gone, () {
      _isSlow = true;
      _tell();
    });
  }

  final Intake _in;
  final Imports _imports;

  /// Whose records it's for.
  final Profile profile;

  /// The file's name. Once it's known what several of them were, only what was read is named, as the engine has it.
  String get title => switch (_review) {
    _ when from != null => from!.hospital,
    final it? when _several && it.keep == null && step != AddStep.reading => it.title,
    _ => _picked,
  };
  final String _picked;

  /// The hospital they were fetched from; null: they're files that somebody picked.
  FromHospital? from;

  /// The engine's number for it; null: it has none yet.
  int? get job => _job;

  /// Whether nobody else's records are on this phone: then they're called "you".
  bool get isOnlyPerson => _in.people.length == 1;

  /// Whether the person threw it away.
  bool get isDiscarded => _isDiscarded;
  bool _isDiscarded = false;
  final bool _several;
  final DateTime _since;
  final _once = Meds.newOnce();
  int? _job;
  final bool _isRead; // it came from the engine's list of those to check, so it was read before

  Review? _review, _added; // the last one, and the one that was to be added
  Failure? _broken;
  int _failed = 0; // looks in a row
  String? _sent, _sentSaid; // the mark of what was to be added, and why that didn't work, until it's known what came of it
  String? _ended, _line;
  bool _isBackup = false;
  KeptAs? _kept;
  bool _toKeep = false; // as a document
  Added? _undone;
  bool _undoing = false;
  String? _undoSaid; // why it wasn't undone
  String? _keepSaid; // why they weren't kept, until it's known whether they were
  bool _isSlow = false;
  bool _stopping = false, _wasStopped = false, _discarding = false;
  bool _sending = false; // to be added
  bool _unsure = false; // whether it was added
  bool _held = false; // the review isn't added yet
  bool _waits = false; // nor takes answers, as it's another one by something else than an answer
  int _openedAt = 0; // which opening of the lock the review is from
  bool _shows = false;
  bool _isThere = true; // of what's added: whether it still is, as far as anybody here knows
  bool Function()? _inSight; // whether its page is what's on the screen
  bool _checks = false; // it's for the person to check: it was at that already, or they tried to stop it
  bool _byItself = false; // it goes in, or went, without a tap
  final _given = <String, Object?>{}; // answers by question that the engine may not have yet, the first one first
  final _unheard = <String, (Object?, String)>{}; // those nobody knows of, and what's said if the next review hasn't them
  final _known = <String, Object?>{}; // what's picked by question, as last told, also of those that left a long list
  final _wrong = <String, String>{}; // why one wasn't taken, or isn't there any more
  bool _answering = false;
  bool _isOurs = false; // the next review can be another one because of what was answered or sent here
  int _asked = 0;
  Timer? _next, _slow, _hold;
  bool _disposed = false;

  /// As last told; null: not yet.
  Review? get review => _review;

  /// What was added, as its review had it before; null: it isn't yet, or that was in an earlier run of the app.
  Review? get added => step == AddStep.saved ? _added : null;

  /// Whether nobody here knows what kinds of records came.
  bool get isBlind => step == AddStep.saved && _added == null && !_toKeep;

  /// What was added, once it was taken out again.
  Added? get undone => _undone;
  bool get undoing => _undoing;

  /// Whether what was added is known to be still there: a line leads to it long after.
  bool get isThere => _isThere;

  /// Why it wasn't taken out again.
  String? get notUndone => _undoSaid;

  /// Why nobody knows how far it is.
  Failure? get broken => _broken;

  /// Why it ended, where that's not in the [review].
  String? get ended => _ended;

  /// Whether it's no file to add but a backup, which would take the place of all that's here.
  bool get isBackup => _isBackup;

  /// The documents it became; null: none, or nobody here has heard of them.
  KeptAs? get kept => _kept;

  /// Something to say over it.
  String? get line => _line;
  bool get isSlow => _isSlow;
  bool get stopping => _stopping;

  /// Whether it ended because the person stopped it.
  bool get wasStopped => _wasStopped && step != AddStep.saved;

  AddStep get step {
    if (_ended != null) return AddStep.failed;
    if (_kept != null) return AddStep.saved;
    if (_review case Review(keep: _?, canAdd: false, state: != ReviewState.saved && != ReviewState.reading)) {
      return AddStep.keep;
    }
    if (_unsure) return AddStep.saving;
    return switch (_review?.state) {
      null => _isRead ? AddStep.review : AddStep.reading,
      ReviewState.reading => AddStep.reading,
      ReviewState.review => _review!.isEmpty ? AddStep.nothing : AddStep.review,
      ReviewState.saving => AddStep.saving,
      ReviewState.saved => AddStep.saved,
      ReviewState.nothing => AddStep.nothing,
      ReviewState.failed => AddStep.failed,
    };
  }

  bool get isOver => switch (step) {
    AddStep.saved || AddStep.nothing || AddStep.failed => true,
    _ => false,
  };

  /// Whether it's added by itself once it's read, unless there's something to look at.
  bool get goesIn => !_isRead && !_checks;

  /// Whether it's being added so.
  bool get isGoingIn => _byItself && step == AddStep.saving;

  bool get _isInFront => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Whether the button adds it.
  bool get takes => canAnswer && _review!.canAdd && !_review!.hasUnknown && !_held && !_answering && _given.isEmpty;

  @override
  bool get canAnswer => _canSend && !_waits;

  bool get _canSend => step == AddStep.review && _review != null && _isFree;

  /// Whether it can be kept or thrown away now.
  bool get takesKeep => step == AddStep.keep && !_unsure && _isFree;
  bool get _isFree => _broken == null && !_sending && !_discarding && !_stopping && _in._isOpen;

  /// Whether it's on its way to be a document, or nobody knows yet whether it is one.
  bool get isKeeping => step == AddStep.keep && _unsure;

  @override
  Ask? askOf(String id) => step == AddStep.review ? _review?.asks.where((it) => it.id == id).firstOrNull : null;

  @override
  Object? pickOf(Ask ask) => _given.containsKey(ask.id) ? _given[ask.id] : ask.picked;

  /// The question that was answered last; null: the review has changed by something else since.
  String? get lastAnswered => _lastAnswered;
  String? _lastAnswered;

  @override
  String? wrongWith(Ask ask) => _wrong[ask.id];

  /// Its page is there, and is what's on the screen as long as [inSight] says so.
  void shows(bool Function() inSight) {
    _shows = true;
    _inSight = inSight;
    if (step == AddStep.saved) _isThere = false; // it can have been undone since
    unawaited(again());
  }

  Future<void> _send(List<String> names) async {
    try {
      _job = await _imports.add(names, once: _once);
    } catch (error) {
      final failure = Failure(error);
      if (_stopping && failure.refused) {
        _end(stoppedSaid);
      } else if (failure.refused) {
        _isBackup = failure.answer['backup'] == true;
        _end(failure.said);
      } else {
        await _find(failure.said == brokeSaid ? notReadSaid : failure.said); // nobody knows whether it has the files
      }
    } finally {
      _in.adding.done();
    }
    _in._told();
    await again();
  }

  /// The import whose number never came, if there is one. Otherwise [said] is why it was never read.
  Future<void> _find(String said) async {
    try {
      _job = await _in._ofLate(_imports, _since);
    } catch (_) {} // then it's as if there were none
    if (_job == null) _end(_stopping ? stoppedSaid : said);
  }

  /// Asks how far it is, or once it's added, whether it's still there.
  Future<void> again() async {
    if (step == AddStep.saved) return _lookThere();
    final job = _job;
    if (job == null || _ended != null || _kept != null || _sending || _answering || _disposed || !_in._isOpen) return;
    // (what waited behind the lock goes to a review that's from after it)
    if (!_canSend || _given.isEmpty || _openedAt != _in._opened) {
      if (!await _look(job)) return;
    }
    if (_given.isNotEmpty) await _sendAnswers();
  }

  /// Whether it's known now.
  Future<bool> _look(int job) async {
    _next?.cancel();
    final mine = ++_asked, opened = _in._opened;
    Review? now;
    Failure? broken;
    try {
      now = await _imports.review(job).timeout(_patience);
    } catch (error) {
      broken = Failure(error);
    }
    if (!_isStill(mine, opened)) return false;
    if (now != null) {
      _put(now);
      return true;
    }
    if (broken!.refused && !broken.damaged && !broken.busy) {
      _end(broken.said);
      return true;
    }
    _failed++;
    if (broken.damaged || _failed >= _tries) {
      _broken = broken;
      _tell();
    }
    if (!broken.damaged) _next = Timer(_later, () => unawaited(again()));
    return false;
  }

  /// Asks whether it was undone in What you added.
  Future<void> _lookThere() async {
    final job = _job;
    if (job == null || _undoing || _undone != null || _disposed || !_in._isOpen) return;
    // (of several documents the engine's list knows only one by this number)
    final isOne = _kept == null || _kept!.docs.length == 1;
    final mine = ++_asked, opened = _in._opened;
    Added? out;
    Failure? broken;
    try {
      if (isOne) out = _undoneOf(await _imports.added().timeout(_patience), job, _review?.import);
    } catch (error) {
      broken = Failure(error);
    }
    if (!_isStill(mine, opened) || _undoing || _undone != null) return;
    if (broken != null) {
      if (_isThere) return; // it was, a moment ago
      _broken = broken;
      return _tell();
    }
    // (one that a notice leads to has its page asked)
    if (out != null && !_shows) return _in._cut.any((it) => it.one == this) ? null : _in._remove(this);
    if (_isThere && out == null) return;
    _broken = null;
    _isThere = true;
    _undone = out;
    _undoSaid = null;
    _tell();
  }

  /// Whether an answer still counts: no later one was asked for, and the app wasn't locked meanwhile.
  bool _isStill(int mine, int opened) => !_disposed && mine == _asked && _in._isOpen && opened == _in._opened;

  /// [isOurs]: it's what came of something done here.
  void _put(Review now, {String? line, bool isOurs = false}) {
    final before = _review;
    isOurs |= _isOurs;
    _isOurs = false;
    if (now.state == ReviewState.review) {
      final just = {..._given.keys, ..._unheard.keys};
      final isLost = _saysLost(now), isOther = _saysOther(now, just);
      if (isLost || isOther) isOurs = false;
    }
    if (!isOurs) _lastAnswered = null;
    final isSameOpening = _openedAt == _in._opened;
    _openedAt = _in._opened;
    _broken = null;
    _failed = 0;
    _unsure = false;
    final sent = _sent, sentSaid = _sentSaid;
    if (now.state != ReviewState.saving) _sent = _sentSaid = null;
    if (now.state == ReviewState.review) {
      if (sent != null) line ??= now.mark == sent ? sentSaid ?? notAddedSaid : isOurs ? null : _changedSaid; // it wasn't added
      if (now.mark != before?.mark) {
        final wasRead = !_waits; // else what it said stays
        _line = line ?? (before?.state != ReviewState.review ? null : !isOurs ? changedSaid : wasRead ? null : _line);
        _held = before != null || !_isRead;
        _waits = _held && (_waits || !isOurs || sent != null || !isSameOpening);
        _hold?.cancel();
      } else if (line != null) {
        _line = line;
      }
    } else if (now.state != before?.state) {
      _line = null;
    }
    if (now.state == ReviewState.reading && before != null && before.state != ReviewState.reading) {
      _startSlow(Duration.zero); // again, with what was answered
    }
    if (now.state != ReviewState.review) {
      _given.clear();
      _unheard.clear();
      _known.clear();
      _wrong.clear();
    }
    _review = now;
    if (step != AddStep.reading) _slow?.cancel();
    _next?.cancel();
    if (_keepSaid case final said? when now.state != ReviewState.saving) {
      _keepSaid = null;
      if (step == AddStep.keep) _line = said;
    }
    if (step != AddStep.reading) {
      final goes = goesIn && now.goesStraightIn;
      _checks = true; // whatever comes of it, it isn't tried again by itself
      if (goes && _shows && (_inSight?.call() ?? false) && _isInFront) {
        _byItself = true;
        return unawaited(_add(now));
      }
      if (goes) _line = notHereSaid;
    }
    if (step == AddStep.reading || step == AddStep.saving) {
      _next = Timer(_isSlow ? _later : _soon, () => unawaited(again()));
    }
    _tell();
    if (now.state == ReviewState.saved && before?.state != ReviewState.saved) _in.changed();
  }

  String get _changedSaid => _byItself ? changedSinceReadSaid : changedSaid;

  /// Whether an answer that nobody knew of isn't in this review. It's said at its question.
  bool _saysLost(Review now) {
    var isOne = false;
    for (final MapEntry(key: ask, value: (value, said)) in _unheard.entries) {
      if (_given.containsKey(ask) && !identical(_given[ask], value)) continue; // there's a newer one
      final has = now.asks.where((it) => it.id == ask).firstOrNull;
      if (has != null && _isSame(has.picked, value)) continue;
      if (has == null && _review!.asks.length >= _atOnce) {
        _known[ask] = value; // it left the list, as one does that's kept
        continue;
      }
      isOne = true;
      _wrong[ask] = said;
    }
    _unheard.clear();
    return isOne;
  }

  /// Whether something else is picked now at a question that wasn't [just] answered. It's said there.
  bool _saysOther(Review now, Set<String> just) {
    var isOne = false;
    for (final ask in now.asks) {
      if (!just.contains(ask.id) && _known.containsKey(ask.id) && !_isSame(ask.picked, _known[ask.id])) {
        isOne = true;
        if (_known[ask.id] != null) _wrong[ask.id] = otherPickSaid;
      }
      _known[ask.id] = ask.picked;
    }
    return isOne;
  }

  void _end(String said) {
    if (_disposed) return;
    _ended = said;
    _broken = null;
    _asked++;
    _next?.cancel();
    _slow?.cancel();
    _tell();
  }

  /// The review is on the screen: from now on it takes taps, but not one that was meant for what was there before.
  void drawn() {
    if (!_held || (_hold?.isActive ?? false)) return;
    _hold = Timer(justNow, () {
      _held = _waits = false;
      _tell();
    });
  }

  /// Ends the reading.
  Future<void> stop() async {
    if (_stopping || step != AddStep.reading) return;
    _stopping = _wasStopped = _checks = true;
    _line = null;
    _tell();
    // Between two of its readings, and before it has its turn, there may be nothing to stop: so until it's over
    String? line;
    while (!_disposed && !isOver) {
      try {
        await _imports.stop(job: _job, once: _once).timeout(_patience);
      } catch (error) {
        final said = Failure(error).said;
        line = said == brokeSaid ? notStoppedSaid : said;
        break;
      }
      await again();
      if (step == AddStep.saving || step == AddStep.saved) {
        line = cantStopSaid;
        break;
      }
      if (step == AddStep.review || step == AddStep.keep) {
        await discard(because: stoppedSaid); // it was just read
        break;
      }
      if (!isOver) await Future<void>.delayed(_soon);
    }
    if (_disposed) return;
    _stopping = false;
    if (!isOver) {
      _wasStopped = false;
      _line = line ?? _line;
    }
    _tell();
    if (step == AddStep.reading) unawaited(again());
  }

  @override
  void answer(Ask ask, Object? value) {
    if (!canAnswer) return;
    _given.remove(ask.id); // the newest goes last
    _given[ask.id] = value;
    _lastAnswered = ask.id;
    _wrong.remove(ask.id);
    _tell();
    // (what's here may be from before the lock: then how it is now comes first)
    unawaited(_openedAt == _in._opened ? _sendAnswers() : again());
  }

  Future<void> _sendAnswers() async {
    if (_answering) return;
    _answering = true;
    while (_canSend && _given.isNotEmpty) {
      final MapEntry(key: ask, :value) = _given.entries.first;
      final mine = ++_asked, opened = _in._opened;
      _next?.cancel();
      Review? now;
      Failure? failure;
      try {
        now = await _imports.answer(_job!, ask, value).timeout(_patience);
      } catch (error) {
        failure = Failure(error);
      }
      if (_disposed) return;
      final isStill = _isStill(mine, opened);
      if (now == null || !isStill) {
        final isRefused = failure?.refused ?? false;
        if (!isRefused) {
          _isOurs = true; // it can have been kept
          _unheard[ask] = (value, failure == null || failure.said == brokeSaid ? notAnsweredSaid : failure.said);
        }
        if (isStill) {
          final isKnown = await _look(_job!);
          if (_disposed) return;
          if (!isKnown) {
            _unheard.remove(ask);
            break; // it's sent again with the others, at the next look
          }
        }
        if (isRefused && step == AddStep.review && (!_given.containsKey(ask) || identical(_given[ask], value))) {
          _wrong[ask] = failure!.said;
        }
      }
      if (_given.containsKey(ask) && identical(_given[ask], value)) _given.remove(ask);
      if (!isStill) break; // what it says now isn't known
      if (now != null) {
        _known[ask] = value; // with that it may have left a long list
        _put(now, isOurs: true);
      } else {
        _tell();
      }
    }
    _answering = false;
    _tell();
    if (_openedAt != _in._opened) unawaited(again()); // locked meanwhile
  }

  static bool _isSame(Object? one, Object? other) =>
      one is List && other is List ? setEquals({...one}, {...other}) : one == other;

  /// Adds what the person saw, or has the file read again with what they answered, where that's what's asked.
  Future<void> save() async {
    final it = _review;
    if (it == null || !takes) return;
    _byItself = false;
    await _add(it);
  }

  Future<void> _add(Review it) async {
    _added = it;
    _sending = _unsure = true;
    _line = null;
    _next?.cancel();
    _tell();
    final mine = ++_asked, opened = _in._opened;
    _sent = it.mark;
    _isOurs = it.isReadAgain;
    Review? now;
    Failure? failure;
    try {
      now = await _imports.save(_job!, it.mark);
    } catch (error) {
      failure = Failure(error);
      _sentSaid = failure.said == brokeSaid ? notAddedSaid : failure.said; // a full phone's sentence, for one
    }
    _sending = false;
    if (_disposed) return;
    if (!_isStill(mine, opened)) return again();
    now ??= failure!.review;
    if (now != null) {
      return _put(
        now,
        isOurs: failure == null,
        line: failure == null
            ? null
            : now.mark == it.mark
            ? failure.said
            : _changedSaid,
      );
    }
    await again(); // was it added?
  }

  /// Takes out again what this one added, and nothing else, as the engine undoes an import. What came of it is said here, or
  /// on the tabs where the page is gone.
  Future<void> undo() async {
    final import = _review?.import, job = _job;
    if (import == null || step != AddStep.saved || _undoing || _undone != null || !_in._isOpen) return;
    _undoing = true;
    _undoSaid = null;
    _tell();
    Future<Added?> look() async =>
        (await _imports.added().timeout(_patience)).where((it) => it.id == import && it.job == job).firstOrNull;
    Added? now;
    String? said;
    var wasSent = false, isSure = false; // that nothing was done
    try {
      now = await look();
      if (now == null) {
        said = notThereSaid;
      } else if (now.undoneAt == null && !now.canUndo) {
        said = now.notes.isEmpty ? notUndoneSaid : now.notes.join('\n');
      } else if (now.undoneAt == null) {
        wasSent = true;
        now = await _imports.undo(now);
      }
    } catch (error) {
      final failure = Failure(error);
      isSure = failure.notDone;
      said = failure.said == brokeSaid ? notUndoneSaid : failure.said;
      try {
        if (wasSent) now = await look(); // it may be undone all the same
      } catch (_) {
        if (!isSure) said = brokeSaid; // nobody knows
      }
    }
    final isDone = now?.undoneAt != null;
    if (isDone || wasSent && !isSure) _in.changed(); // it's gone, or nobody knows
    if (_disposed) {
      return _in.tell(profile, isDone ? ['Taken out again: $title', ...now!.notes].join('\n') : '$title: $said');
    }
    _undoing = false;
    isDone ? _undone = now : _undoSaid = said;
    _tell();
  }

  /// Keeps the files as documents: called [title], where it's one, of the paper's [day], and with the pictures as pages of
  /// [one].
  Future<void> keep({required String? title, required String? day, required bool one}) async {
    if (!takesKeep) return;
    _toKeep = true;
    _sending = _unsure = true;
    _line = null;
    _next?.cancel();
    _tell();
    final mine = ++_asked, opened = _in._opened;
    KeptAs? kept;
    try {
      kept = await _imports.keep(_job!, title: title, day: day, one: one);
    } catch (error) {
      final failure = Failure(error);
      _keepSaid = failure.said == brokeSaid ? notKeptSaid : failure.said;
      if (failure.notDone) _unsure = false;
    }
    _sending = false;
    if (_disposed) return;
    if (kept == null || !_isStill(mine, opened)) return again(); // is it there still?
    _unsure = false;
    _kept = kept;
    _tell();
    _in.changed();
  }

  /// Throws it away: whether it's gone. [because]: what's then said of it; else it goes without a word.
  Future<bool> discard({String? because}) async {
    if (_discarding || _sending || _job == null || step != AddStep.review && step != AddStep.keep) return false;
    _discarding = true;
    _tell();
    Failure? failure;
    try {
      await _imports.discard(_job!);
    } catch (error) {
      failure = Failure(error);
    }
    _discarding = false;
    if (_disposed) return false;
    if (failure != null) {
      await again(); // is it there?
      if ((step == AddStep.review || step == AddStep.keep) && _broken == null) _line = failure.said;
      _tell();
      return !_disposed && (step == AddStep.nothing || step == AddStep.failed);
    }
    _isDiscarded = true;
    because == null ? _in._remove(this) : _end(because);
    return true;
  }

  void _tell() {
    if (_disposed) return;
    notifyListeners();
    _in._told();
  }

  @override
  void dispose() {
    _disposed = true;
    _asked++;
    _next?.cancel();
    _slow?.cancel();
    _hold?.cancel();
    super.dispose();
  }
}

/// A reading that a stop of the app cut short, or what was added by itself meanwhile, to be said once.
class CutShort {
  CutShort._(this.profile, this.title, this.said, this._noted, {this.isAdded = false, this.one})
    : isFetched = _noted['fetched'] == true;
  final Profile profile;

  /// The file's name, or the hospital's, where that's still known.
  final String? title;

  /// Whether it was fetched from a hospital.
  final bool isFetched;

  /// The engine's words; null: it doesn't know of it.
  final String? said;

  /// Whether it's among the records.
  final bool isAdded;

  /// What was added, for its page to say what came and what didn't.
  final OneImport? one;
  final Json _noted;
}

/// All of them, for all profiles.
class Intake extends ChangeNotifier {
  /// [_note] is where it's noted that files are read.
  /// [isNewProcess]: Python started with this screen, so what an earlier one was at has ended.
  Intake(this.adding, this._opening, this._lock, this._changes, this._note, {required this._isNewProcess});

  final Adding adding;
  final Opening _opening;
  final Lock _lock;
  final Changes _changes;
  final File _note;
  final bool _isNewProcess;

  Engine? _engine; // that they're with
  final _all = <OneImport>[]; // the first one first
  final _gone = <int>{}; // the numbers of those that are over: a list asked for before that can still have them
  final _cut = <CutShort>[];
  var _ended = const <Json>[]; // of those: with the process it was in
  Timer? _looksLater;
  var _before = <Json>[]; // of the note: what an earlier run was at, until it's known what came of it, or said
  final _news = <({int person, String said, String? taking})>[]; // taking: as [tell] has it
  final _brought = _Teller();
  int _opened = 0; // how often the lock was opened
  bool _wasOpen = false, _disposed = false;

  /// Told once something was added, or taken out again.
  Listenable get brought => _brought;

  /// Once, as the app starts, before the [Opening] begins.
  void begin() {
    _before = _readNote();
    if (_isNewProcess) _ended = [..._before];
    _noted = jsonEncode(_before);
    _lock.addListener(_moved);
    _opening.addListener(_moved);
    adding.addListener(_came);
    _changes.addListener(_again);
    _moved();
  }

  /// Whether there's a screen to show anything on.
  bool get isOpen => _isOpen;
  bool get _isOpen => _lock.state == LockState.open && _opening.stage is Home;

  List<OneImport> of(Profile profile) => [
    for (final one in _all)
      if (one.profile.person == profile.person) one,
  ];

  /// What's to be said once.
  CutShort? get cutShort => _isOpen ? _cut.firstOrNull : null;

  /// The person has read it. [isAll]: there's no more to say of it, so it needs no line on the tabs either.
  void saidCutShort(CutShort it, {bool isAll = true}) {
    _cut.remove(it);
    _before.remove(it._noted);
    if (it.one case final one? when isAll) _remove(one);
    _told();
  }

  /// What came of something of this person's, where its page isn't there any more to say it.
  List<String> newsOf(Profile profile) => [
    for (final it in _news)
      if (it.person == profile.person) it.said,
  ];

  /// [taking]: the medication, by its key, that this says was marked as stopped, or as started again.
  void tell(Profile profile, String said, {String? taking}) {
    _news.add((person: profile.person, said: said, taking: taking));
    _told();
  }

  void closeNews(Profile profile, String said) {
    final at = _news.indexWhere((it) => it.person == profile.person && it.said == said);
    if (at >= 0) _news.removeAt(at);
    _told();
  }

  /// The person's medications that are said to be marked so.
  Set<String> takingsOf(Profile profile) => {
    for (final it in _news)
      if (it.person == profile.person) ?it.taking,
  };

  /// That these were marked so was undone, or may have been.
  void takingUndone(Profile profile, Set<String> keys) {
    _news.removeWhere((it) => it.person == profile.person && keys.contains(it.taking));
    _told();
  }

  Profile? _pickFor;
  OneImport? _picked;

  /// Opens the picker, for this person's records. false: other files are at it.
  bool pick(Profile profile) {
    if (!adding.isFree) return false;
    _pickFor = profile;
    unawaited(adding.pick());
    return true;
  }

  /// What was just picked, for its page to open: told once.
  OneImport? takePicked() {
    final it = _picked;
    _picked = null;
    return it;
  }

  /// What was picked goes to the one it was picked for, whatever shows by now. Of all else that's offered somebody has to say
  /// whose it is.
  void _came() {
    if (adding.offered case FilesToAdd(picked: true)) {
      final person = _pickFor?.person;
      _pickFor = null;
      final profile = _people.where((it) => it.person == person).firstOrNull;
      if (profile != null) _picked = start(profile);
    }
    _told();
  }

  /// What's offered goes to this person's records. null: it wasn't there.
  OneImport? start(Profile profile) {
    final engine = _engine;
    if (engine == null || adding.offered is! FilesToAdd) return null;
    if (_opening.stage case Home(isExample: true)) return null; // nothing of a person's own goes among those
    final it = adding.take();
    if (it is! FilesToAdd) {
      if (it is NotCopied) tell(profile, it.said);
      return null;
    }
    final one = OneImport._(
      this,
      Imports(engine, profile.id),
      profile,
      titleOf(it.names),
      several: it.names.length > 1,
    );
    _all.add(one);
    _told(); // with its note, before the engine has it
    unawaited(one._send(it.names));
    return one;
  }

  /// What the app fetched [from] a hospital goes to this person's records. null: they aren't there any more, or it's not the
  /// moment for it ([Adding.takesPut]). Throws as [Adding.put]. [checks]: it's never added before the person has looked at it.
  OneImport? startFetched(Profile profile, List<File> files, {required FromHospital from, required bool checks}) {
    final engine = _engine;
    if (engine == null || !_isOpen || !_people.any((it) => it.person == profile.person)) return null;
    if (_opening.stage case Home(isExample: true)) return null;
    if (!adding.put(files)) return null;
    final names = [for (final file in files) file.uri.pathSegments.last];
    final one = OneImport._(
      this,
      Imports(engine, profile.id),
      profile,
      titleOf(names),
      several: names.length > 1,
      from: from,
      checks: checks,
    );
    _all.add(one);
    _told();
    unawaited(one._send(names));
    return one;
  }

  /// Whether it's still at it, or has something to say of it.
  bool has(OneImport one) => _all.contains(one);

  /// The hospital that this person's import [job] was fetched from, as far as it's known after a start.
  FromHospital? Function(Profile profile, int job)? fromJob;

  /// What another app sent isn't to be added.
  void refuse() {
    adding
      ..take()
      ..done();
  }

  Profile? _looksAt;

  /// Asks for what of this person's waits to be checked.
  Future<void> look(Profile profile) async {
    _looksAt = profile;
    final engine = _engine;
    if (engine == null) return;
    final List<Job> waiting;
    try {
      waiting = await Imports(engine, profile.id).jobs(waiting: true);
    } catch (_) {
      return; // whatever it is, the tabs say it
    }
    if (_disposed || engine != _engine || !_people.any((it) => it.person == profile.person)) return;
    // (one just sent has no number yet, and may be in the list)
    if (of(profile).any((one) => one._job == null && !one.isOver)) return;
    for (final job in waiting.reversed) {
      if (_gone.contains(job.id) || _all.any((one) => one._job == job.id)) continue;
      _all.add(_one(engine, profile, job));
    }
    _told();
  }

  /// What [isFetched] from a hospital is always looked at then: nobody knows any more whether it had to be.
  OneImport _one(Engine engine, Profile profile, Job job, {DateTime? since, bool isFetched = false}) => OneImport._(
    this,
    Imports(engine, profile.id),
    profile,
    job.title ?? 'File',
    job: job.id,
    isRead: job.state == 'preview',
    from: fromJob?.call(profile, job.id),
    checks: isFetched || fromJob?.call(profile, job.id) != null,
    since: since,
  );

  /// The page of one is closed: what's over needs no line on the tabs any more.
  void left(OneImport one) {
    one._shows = false;
    one._inSight = null;
    if (!one._isThere) return; // nobody has seen yet what came of it
    if (!one.isOver || !_all.contains(one)) return;
    // "Nothing new" would wait at the engine for ever, and nobody can add it. One that was discarded there, as a stop does,
    // has no headline
    if (one.step == AddStep.nothing && one._review?.headline != null) one._imports.discard(one._job!).ignore();
    _remove(one);
  }

  void _remove(OneImport one) {
    if (one._job case final job?) _gone.add(job);
    _drop((it) => it == one);
    _told();
  }

  /// Other records take these ones' place: nothing noted of them holds.
  void forget() {
    _cut.clear();
    _before.clear();
    _told();
  }

  /// Whose records there are now.
  List<Profile> get people => _people;
  List<Profile> get _people => switch (_opening.stage) {
    Home(:final profiles) => profiles,
    _ => const [],
  };

  void _moved() {
    final stage = _opening.stage;
    if (stage is Home) {
      final there = {for (final profile in stage.profiles) profile.person};
      _drop((one) => !there.contains(one.profile.person));
      if (_engine != _opening.engine) {
        // Python goes on with them, whichever engine asks
        _before.addAll(_underWay);
        _drop((_) => true);
        _cut.clear();
        _gone.clear();
        _engine = _opening.engine;
        unawaited(_recover(stage.profiles));
      }
    }
    final isOpen = _isOpen;
    if (isOpen && !_wasOpen) {
      _opened++;
      _again();
    }
    _wasOpen = isOpen;
    _came();
  }

  void _drop(bool Function(OneImport one) which) {
    for (final one in _all.where(which).toList()) {
      _all.remove(one);
      scheduleMicrotask(one.dispose); // who closes it may be its own listener
    }
  }

  void _again() {
    if (!_isOpen) return;
    if (_looksAt case final profile?) unawaited(look(profile));
    for (final one in [..._all]) {
      final isAsked = one._review != null || !one._isRead || one._shows;
      if (one.step == AddStep.saved || !one.isOver && isAsked) unawaited(one.again());
    }
  }

  /// Something is among the records, or isn't any more: every tab asks again, and whatever goes by the records.
  void changed() {
    _changes.told();
    _brought.tell();
  }

  void _told() {
    if (_disposed) return;
    _keepNote();
    notifyListeners();
  }

  // the note

  String _noted = '[]'; // as it's kept

  /// Of those that nobody has to do anything for.
  List<Json> get _underWay => [
    for (final one in _all)
      if (one.step == AddStep.reading || one.isGoingIn) one._noted,
  ];

  void _keepNote() {
    final now = jsonEncode([..._before, ..._underWay]);
    if (now == _noted) return;
    _noted = now;
    try {
      if (now == '[]') return _note.deleteSync();
      // Whole or not at all. At once: it's a few bytes
      File('${_note.path}.new')
        ..writeAsStringSync(now, flush: true)
        ..renameSync(_note.path);
    } catch (_) {} // there was none, or the phone won't: a stop then goes unsaid
  }

  List<Json> _readNote() {
    try {
      return [
        for (final one in jsonDecode(_note.readAsStringSync()) as List)
          if (one case {'profile': int _, 'job': int? _, 'at': int _}) one.cast<String, Object?>(),
      ];
    } catch (_) {
      return []; // none, or damaged
    }
  }

  /// The number of an import made since then that isn't here yet.
  Future<int?> _ofLate(Imports imports, DateTime since) async {
    final from = _seconds(since) - 1;
    for (final job in await imports.jobs()) {
      if (job.created >= from && !_all.any((one) => one._job == job.id)) return job.id;
    }
    return null;
  }

  void _recoverLater(Engine engine) {
    _looksLater?.cancel();
    _looksLater = Timer(_later, () {
      if (engine != _engine) return;
      _isOpen ? unawaited(_recover(_people)) : _recoverLater(engine);
    });
  }

  /// What was being read as the app ended: the engine reads on, where only the screen is another one, or it was cut short.
  Future<void> _recover(List<Profile> profiles) async {
    final engine = _engine!;
    for (final noted in [..._before]) {
      if (_cut.any((it) => it._noted == noted)) continue;
      final profile = profiles.where((it) => it.id == noted['profile']).firstOrNull;
      if (profile == null) {
        _before.remove(noted);
        continue;
      }
      final imports = Imports(engine, profile.id);
      final since = DateTime.fromMillisecondsSinceEpoch((noted['at'] as int) * 1000);
      Job? job;
      Review? saved;
      String? said;
      try {
        final id = noted['job'] as int? ?? await _ofLate(imports, since);
        if (id != null) {
          job = await imports.job(id);
          if (job.state == 'failed') said = (await imports.review(id)).said;
          if (job.state == 'done') {
            saved = await imports.review(id);
            if (_undoneOf(await imports.added(), id, saved.import) != null) {
              _before.remove(noted); // there's nothing to say
              continue;
            }
            said = saved.headline;
          }
        }
      } catch (error) {
        if (!Failure(error).refused) {
          if (_disposed || engine != _engine) return;
          _recoverLater(engine);
          continue;
        }
      }
      if (_disposed || engine != _engine || !_before.contains(noted)) return;
      final from = job == null ? null : fromJob?.call(profile, job.id);
      // (a fetched file's own name says nothing to anybody)
      final title = from?.hospital ?? (noted['fetched'] == true ? null : job?.title);
      switch (job?.state) {
        case 'queued' || 'running' || 'preview':
          _before.remove(noted);
          if (_all.any((one) => one._job == job!.id)) break;
          final one = _one(engine, profile, job!, since: since, isFetched: noted['fetched'] == true).._byItself = true;
          _all.add(one);
          if (!one._isRead) unawaited(one.again());
        case 'done':
          OneImport? one;
          if (saved?.state == ReviewState.saved && !_all.any((one) => one._job == job!.id)) {
            _all.add(one = _one(engine, profile, job!, since: since).._put(saved!));
          }
          _cut.add(CutShort._(profile, title, said, noted, isAdded: true, one: one));
        case 'discarded':
          _before.remove(noted);
        case null when !_ended.contains(noted) && DateTime.now().difference(since) < _takesIn:
          // The engine is still at taking it in, and has no number for it yet
          _recoverLater(engine);
        case _:
          _cut.add(CutShort._(profile, title, said, noted));
      }
    }
    _told();
  }

  @override
  void dispose() {
    _disposed = true;
    _looksLater?.cancel();
    _lock.removeListener(_moved);
    _opening.removeListener(_moved);
    adding.removeListener(_came);
    _changes.removeListener(_again);
    for (final one in _all) {
      one.dispose();
    }
    _brought.dispose();
    super.dispose();
  }
}

/// The import that [job] made, if it was undone. The engine gives the number of one that's undone to another one again, and of
/// one whose own entry can't be read it knows only the number.
Added? _undoneOf(List<Added> all, int job, int? import) {
  final its = all.where((it) => it.job == job || it.job == null && it.id == import && it.undoneAt != null);
  return its.any((it) => it.undoneAt == null) ? null : its.firstOrNull;
}

int _seconds(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

extension on OneImport {
  Json get _noted => {
    'profile': profile.id,
    'job': _job,
    'at': _seconds(_since),
    if (from != null) 'fetched': true,
  };
}

class _Teller extends ChangeNotifier {
  void tell() => notifyListeners();
}
