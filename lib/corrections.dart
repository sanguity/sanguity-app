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
import 'records.dart';

/// What came of one.
class Sent {
  const Sent.done([this.undo]) : said = null;
  const Sent.not(String this.said) : undo = null;

  /// Why it isn't saved; null: it is.
  final String? said;

  /// What takes it back. null also where the answer with it got lost.
  final int? undo;
  bool get done => said == null;
}

/// What's said over the tab, as the page it's about is closed.
class ListNote {
  /// The record with this [title] is hidden.
  ListNote.hidden(String title, {required int this.event, required this.undo})
    : word = 'Hidden',
      more = '“$title”',
      said = 'Hidden: “$title”';

  /// What came of a correction.
  ListNote(this.said) : word = 'Correction', more = said, event = null, undo = null;

  /// In sight whatever the room, and the rest as far as there's any.
  final String word, more;

  /// All of it, for a screen reader.
  final String said;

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
  Corrections(this._records, this._changed);
  final Records _records;
  final void Function() _changed;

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
    () => _none(_records.undoEdit(edit.id)),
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
    () => _none(_records.undoSame(link)),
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
    done: (undo) {
      // Without [undo], as that answer got lost, it can only be brought back from a list of what was put right. This version
      // has none yet; the way there goes into this note
      notes.add(ListNote.hidden(it.title, event: it.id, undo: undo));
      close();
    },
  );

  /// Brings back what [note] says is hidden.
  Future<void> unhide(ListNote note) async {
    final sent = await _ask(
      note.event!,
      'unhide ${note.undo}',
      const {},
      () => _none(_records.undoEdit(note.undo!)),
      (now, _) => now != null,
      () async {},
    );
    if (sent == null) return;
    if (sent.done) {
      notes.remove(note);
    } else {
      note.wrong = sent.said;
    }
    _tell();
  }

  /// What came of something whose page is closed already.
  void tell(String said) => _note(ListNote(said));

  void close(ListNote note) {
    notes.remove(note);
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
  static Future<int?> _none(Future<void> asked) async {
    await asked;
    return null;
  }

  Future<Sent?> _send(
    RecordWords it,
    String what,
    Future<int?> Function() ask,
    _IsDone isDone,
    Future<void> Function() shows,
  ) => _ask(it.id, what, _editsOf(it), ask, isDone, shows);

  Future<Sent?> _ask(
    int event,
    String what,
    Set<int> before,
    Future<int?> Function() ask,
    _IsDone isDone,
    Future<void> Function() shows, {
    void Function(int? undo)? done,
  }) async {
    if (!takes) return null;
    _busy = true;
    _tell();
    try {
      final sent = await _sendOnce(event, what, before, ask, isDone);
      if (_disposed) return sent; // the person's records are gone from the screen
      if (sent.done) done?.call(sent.undo);
      _changed(); // also after a no: then what was shown wasn't what's there
      await shows();
      return sent;
    } finally {
      _busy = false;
      if (!_disposed) {
        _held = Timer(_justNow, () {
          _held = null;
          _tell();
        });
        _tell();
      }
    }
  }

  Future<Sent> _sendOnce(int event, String what, Set<int> before, Future<int?> Function() ask, _IsDone isDone) async {
    if (_lost[event] case final lost?) {
      final (failed, now) = await _look(event);
      if (failed != null) return Sent.not(failed);
      _lost.remove(event);
      if (lost.what == what && lost.isDone(now, lost.before)) return const Sent.done();
      before = _editsOf(now);
    }
    try {
      return Sent.done(await ask());
    } catch (error) {
      final failure = Failure(error);
      if (failure.refused) return Sent.not(failure.said);
      final (failed, now) = await _look(event);
      if (failed == null && isDone(now, before)) return const Sent.done();
      if (failed != null) _lost[event] = (what: what, isDone: isDone, before: before);
      return Sent.not(failure.said);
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
