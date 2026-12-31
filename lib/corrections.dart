/// What a person puts right in their records.
///
///   - One thing at a time, sent once. A second tap is let go of, also one right after the answer: what it would hit then
///     isn't what the person saw.
///   - Nothing counts as saved before the engine said so. An answer that got lost says nothing of that, so the record is
///     read: it shows whether it was. As long as it can't be read either, nothing about it is sent again.
///   - What takes something back is the engine's number for that very correction.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'engine/answer.dart';
import 'may_save.dart';
import 'records.dart';

/// What came of one.
class Sent {
  const Sent.done({this.undo, this.notes = const []}) : said = null, isKnown = true;
  const Sent.not(String this.said, {this.isKnown = true}) : undo = null, notes = const [];

  /// Why it isn't saved; null: it is.
  final String? said;

  /// What takes it back. null also where the answer with it got lost.
  final int? undo;

  /// What became of the schedules and doses set for a medication, by the engine; also lost with the answer.
  final List<String> notes;
  bool get done => said == null;

  /// Whether it's certain; if not, it may be saved although [said] is all there is of it.
  final bool isKnown;
}

/// What's said over the tab, as the page it's about is closed.
class ListNote {
  /// The record with this [title] is hidden.
  ListNote.hidden(String title, {required int this.event, required Sent sent})
    : word = 'Hidden',
      undo = sent.undo,
      more = [
        // First: a schedule that stopped matters more than the title, and there may be room for little
        ...sent.notes,
        // Without [undo], as that answer got lost, it can only be brought back from the list
        sent.undo == null
            ? '“$title”. To bring it back, tap the initial at the top, then Changes you made.'
            : '“$title”',
      ].join('\n');

  /// What became of a schedule by something that's done, in [Sent.notes].
  ListNote.done(this.word, Sent sent) : more = sent.notes.join('\n'), event = null, undo = null;

  /// A correction that isn't [Sent.done].
  ListNote.not(Sent sent, {bool undoes = false})
    : word = switch ((undoes, sent.isKnown)) {
        (false, true) => 'Not saved',
        (false, false) => 'Is it saved?',
        (true, true) => 'Not undone',
        (true, false) => 'Is it undone?',
      },
      more = sent.said!,
      event = null,
      undo = null;

  /// What's true of it, in sight whatever the room.
  String word;

  /// The rest, as far as there's room.
  final String more;

  /// All of it, for a screen reader.
  String get said => [word.endsWith('?') ? '$word $more' : '$word: $more', ?wrong].join('\n');

  /// The record that was hidden, and what brings it back; null where that isn't known.
  final int? event, undo;

  /// Why it didn't come back.
  String? wrong;

  bool _wasDrawn = false;
}

/// So long a second tap still belongs to the first.
const _justNow = Duration(seconds: 1);

typedef _IsDone = bool Function(RecordWords? now, Set<int> before);

class Corrections extends ChangeNotifier {
  /// [_changed] has everything that shows records ask for them again.
  /// [_tellLate] is told what came of something once the person's tabs are gone, for when they're there again.
  Corrections(this._records, this._changed, this._tellLate);
  final Records _records;
  final void Function() _changed;
  final void Function(String said) _tellLate;

  /// Until the person leaves the tab.
  final notes = <ListNote>[];

  final _lost = <int, ({String what, _IsDone isDone, Set<int> before})>{}; // by the record; nobody knows if it's saved
  bool _busy = false, _disposed = false;
  Timer? _held;

  /// Whether another one may be sent.
  bool get takes => !_busy && _held == null;

  /// Each ends with null if it wasn't taken, and else once [shows], the page it's from, shows what's there now.
  Future<Sent?> rename(RecordWords it, String title, Future<void> Function() shows) =>
      _send(it, 'rename $title', () => _records.rename(it.id, title), _hasNew, shows);

  /// [t] as [Records.move] takes it.
  Future<Sent?> move(RecordWords it, String t, Future<void> Function() shows) =>
      _send(it, 'move $t', () => _records.move(it.id, t), _hasNew, shows);

  Future<Sent?> undoEdit(RecordWords it, Edit edit, Future<void> Function() shows) => _send(
    it,
    'undo ${edit.id}',
    () => _records.undoEdit(edit.id),
    (now, _) => now != null && !now.edits.any((one) => one.id == edit.id),
    shows,
  );

  Future<Sent?> say(RecordWords it, Match match, {required bool same, required Future<void> Function() shows}) => _send(
    it,
    'say ${match.ref} $same',
    () => _records.say(match.ref, same: same),
    (now, _) => now != null && !now.possible.any((one) => one.ref == match.ref),
    shows,
  );

  /// [ref] is what [link] was said of, where that isn't in the record's own list.
  Future<Sent?> undoSame(RecordWords it, int link, Future<void> Function() shows, {String? ref}) => _send(
    it,
    'undo same $link',
    () => _records.undoSame(link),
    (now, _) =>
        now != null &&
        (ref == null ? !now.same.any((one) => one.id == link) : now.possible.any((one) => one.ref == ref)),
    shows,
  );

  /// Once it's hidden there's a note, with its Undo. [close] closes the page it's from, before anything is read again: the
  /// record isn't there to be read any more.
  Future<Sent?> hide(RecordWords it, Future<void> Function() shows, {required void Function() close}) => _ask(
    it.id,
    'hide',
    _editsOf(it),
    () => _records.hide(it.id),
    (now, _) => now == null,
    shows,
    done: (sent) {
      notes.add(ListNote.hidden(it.title, event: it.id, sent: sent));
      close();
    },
  );

  /// Brings back what [note] says is hidden.
  Future<void> unhide(ListNote note) async {
    final sent = await _ask(
      note.event!,
      'unhide ${note.undo}',
      const {},
      () => _records.undoEdit(note.undo!),
      (now, _) => now != null,
      () async {},
    );
    if (sent == null) return;
    // A no doesn't say how the record is: it may be back already
    final (failed, now) = sent.done ? (null, null) : await _look(note.event!);
    if (sent.done || now != null) {
      notes.remove(note);
      if (sent.notes.isNotEmpty) notes.add(ListNote.done('Shown again', sent));
    } else {
      note
        ..word = failed == null ? 'Still hidden' : 'Is it hidden?'
        ..wrong = sent.said;
    }
    _tell();
  }

  /// What came of something whose page is closed already. [undoes]: it was to take something back.
  void tell(Sent sent, {bool undoes = false}) {
    if (!sent.done) return _note(ListNote.not(sent, undoes: undoes));
    if (sent.notes.isNotEmpty) _note(ListNote.done(undoes ? 'Undone' : 'Saved', sent));
  }

  /// Why something wasn't done whose page is closed already.
  /// [mayBe]: what was sent for the same before it.
  void notDone(Failure failure, {bool undoes = false, MaySave? mayBe}) => tell(
    Sent.not(
      mayBe?.and(failure.said).join('\n') ?? failure.said,
      isKnown: failure.notDone && !(mayBe?.isUnknown ?? false),
    ),
    undoes: undoes,
  );

  void close(ListNote note) {
    if (!takes) return;
    notes.remove(note);
    _hold(); // another note's button may be in its place
  }

  /// Takes nothing for a moment, and tells.
  void _hold() {
    _held = Timer(_justNow, () {
      _held = null;
      _tell();
    });
    _tell();
  }

  /// The notes are on the screen.
  void drawn() {
    for (final note in notes) {
      note._wasDrawn = true;
    }
  }

  /// The person left the tab. What was never drawn stays: nobody can have seen it.
  void left() {
    final before = notes.length;
    notes.removeWhere((note) => note._wasDrawn);
    if (notes.length != before) _tell();
  }

  static bool _hasNew(RecordWords? now, Set<int> before) =>
      now != null && now.edits.any((edit) => !before.contains(edit.id));
  static Set<int> _editsOf(RecordWords? it) => {for (final edit in it?.edits ?? const <Edit>[]) edit.id};

  Future<Sent?> _send(
    RecordWords it,
    String what,
    Future<Corrected> Function() ask,
    _IsDone isDone,
    Future<void> Function() shows,
  ) => _ask(it.id, what, _editsOf(it), ask, isDone, shows);

  Future<Sent?> _ask(
    int event,
    String what,
    Set<int> before,
    Future<Corrected> Function() ask,
    _IsDone isDone,
    Future<void> Function() shows, {
    void Function(Sent sent)? done,
  }) async {
    if (!takes) return null;
    _busy = true;
    _tell();
    try {
      final sent = await _sendOnce(event, what, before, ask, isDone);
      if (_disposed) return sent; // the person's records are gone from the screen
      if (sent.done) done?.call(sent);
      _changed(); // also after a no: then what was shown wasn't what's there
      await shows();
      return sent;
    } finally {
      _busy = false;
      if (!_disposed) _hold();
    }
  }

  Future<Sent> _sendOnce(
    int event,
    String what,
    Set<int> before,
    Future<Corrected> Function() ask,
    _IsDone isDone,
  ) async {
    if (_lost[event] case final lost?) {
      final (failed, now) = await _look(event);
      if (failed != null) return Sent.not(failed, isKnown: false);
      _lost.remove(event);
      if (lost.what == what && lost.isDone(now, lost.before)) return const Sent.done();
      before = _editsOf(now);
    }
    try {
      final (:undo, :notes) = await ask();
      return Sent.done(undo: undo, notes: notes);
    } catch (error) {
      final failure = Failure(error);
      if (failure.notDone) return Sent.not(failure.said);
      final (failed, now) = await _look(event);
      if (failed == null && isDone(now, before)) return const Sent.done();
      if (failed != null) _lost[event] = (what: what, isDone: isDone, before: before);
      return Sent.not(failure.said, isKnown: failed == null);
    }
  }

  /// The record as it is, null when it isn't there; or why nobody knows.
  Future<(String?, RecordWords?)> _look(int event) async {
    try {
      return (null, await _records.one(event));
    } catch (error) {
      final failure = Failure(error);
      return (failure.refused ? null : failure.said, null);
    }
  }

  void _note(ListNote note) {
    if (_disposed) return _tellLate(note.said); // another person's tabs are there, or none
    notes.add(note);
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _held?.cancel();
    super.dispose();
  }
}
