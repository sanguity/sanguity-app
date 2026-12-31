/// What a person types in, from its fields to what came of it.
///
///   - The engine reads the form a moment after each change, and says in its own words what would be saved. Nothing is taken
///     for a number, a range or a lab on this side.
///   - What's sent to be saved is the form as it was read, with the mark of the very answer that's shown. While a newer one is
///     on its way, or has just come, nothing is saved. Where the engine says no, what it says now is shown instead.
///   - Only the last question's answer counts. One that comes while the app is locked is dropped, and asked for again.
///   - The same form sent again after an answer that got lost has the same key, so that never saves it twice. Once a save was
///     answered its key is done with.
///   - While something is typed there's a note of it on the phone, for the next opening to say that it's gone. It has whose it
///     was, as a number, and never what was typed, as it can be read by anyone who gets at the app's folder.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'changes.dart';
import 'doses.dart' show justNow;
import 'engine/answer.dart';
import 'engine/engine.dart';
import 'imports.dart';
import 'labs.dart' show Flagged, flaggedOf;
import 'lock/lock.dart';
import 'may_save.dart';
import 'meds.dart' show Meds, OwnMed;
import 'when.dart';

export 'engine/answer.dart' show Json;

const unsureSaid =
    "That didn't work, and it may be saved already. Tap Save again to find out: the same is never saved twice.";
const savedSaid = 'What you typed is saved.';
const savedMedSaid = 'Saved. To be reminded of it, add a schedule.';
const unsureLateSaid = "What you typed may be saved. Look whether it's there before you type it again.";
const unsureMedSaid = "That didn't work. It may be saved. Look in Medications before you save it again.";
const undoneUnsureSaid =
    "What you typed may still be in the records: its Undo wasn't answered. Tap the initial at the top, then What you added.";

/// Once the page of what was typed, or of its undo, is left, of what nobody knows: the engine's own words, if it had some.
String lateSaid(String said, {bool undoes = false}) => said == brokeSaid || said == unsureSaid || said == unsureMedSaid
    ? (undoes ? undoneUnsureSaid : unsureLateSaid)
    : '${undoes ? 'Is it undone?' : 'Is it saved?'} $said';

/// The engine's own words for what went wrong inside the app speak of saving, and reading saves nothing.
const notReadBackSaid = "What you typed couldn't be read back, so it isn't saved. Tap Save to try again.";

/// The same, where an earlier Save may have done it.
const notReadBackNowSaid = "What you typed couldn't be read back. Tap Save to try again.";
const cantTypeSaid = "This version of the app can't show all that has to be asked about this, so it can't save it.";

/// So long after the last change the engine reads the form.
const readsAfter = Duration(milliseconds: 600);

/// A lab of the person's: its name, how its last report wrote the unit, and what's said of that one.
typedef KnownLab = ({String name, String unit, String? hint});

/// What a form can offer.
class TypeForm {
  TypeForm(Json it)
    : today = When(it['today'] as String).day,
      yours = readAll(
        it['yours'],
        (one) => (name: one['name'] as String, unit: one['unit'] as String, hint: orNone(one, 'hint')),
      ),
      labs = [...(it['labs'] as List).cast<String>()],
      units = [...(it['units'] as List).cast<String>()];

  /// The person's own.
  final DateTime today;

  /// Those they have results of, the latest first; and the others Sanguity knows.
  final List<KnownLab> yours;
  final List<String> labs, units;
}

/// What's wrong with a field, by the engine's name for it. [row] is the result's place, from 0; null: a field of the whole.
typedef Problem = ({int? row, String field, String said});

/// What the engine says of a form.
class ReadBack {
  ReadBack(Json it) : this._(it, [for (final ask in it['asks'] as List) Ask.of((ask as Map).cast<String, Object?>())]);
  ReadBack._(Json it, List<Ask?> asks)
    : problems = readAll(
        it['problems'],
        (one) => (row: one['row'] as int?, field: one['field'] as String, said: one['said'] as String),
      ),
      said = _linesOf(it),
      asks = [...asks.nonNulls],
      hasUnknown = asks.contains(null),
      already = orNone(it, 'already'),
      button = orNone(it, 'button'),
      mark = it['mark'] as String,
      saved = orNone(it, 'import');
  final List<Problem> problems;

  /// What would be saved, or was: the day, then what's of that day. A result outside its range has its flag, from an engine
  /// that tells of it apart from the words.
  final List<({String said, Flagged? flagged})> said;
  static List<({String said, Flagged? flagged})> _linesOf(Json it) {
    final said = (it['said'] as List).cast<String>(), flags = it['flags'] as List?;
    if (flags != null && flags.length != said.length) throw const FormatException('Not a flag for each line');
    return [
      for (final (index, line) in said.indexed)
        (said: line, flagged: flags?[index] == null ? null : flaggedOf((flags![index] as Map).cast())),
    ];
  }

  final List<Ask> asks;

  /// Whether something is asked that this version can't show.
  final bool hasUnknown;

  /// What's in the records already. The question about it is the one for which [isAboutThat] says so.
  final String? already;
  static bool isAboutThat(Ask ask) => ask.id.startsWith('already:');

  /// null: there's nothing to save.
  final String? button;
  final String mark;

  /// The number of the import it's now, once it's saved.
  final int? saved;
}

/// Asks the engine. Each throws what [Engine.get] does; [Failure] reads it.
class Typing {
  Typing(this.engine, int profile) : _at = '/api/profiles/$profile';
  final Engine engine;
  final String _at;

  Future<TypeForm> form() async => readAnswer(await engine.get('$_at/phone/type'), TypeForm.new);

  Future<ReadBack> read(Json form) async => readAnswer(await engine.post('$_at/phone/type', form), ReadBack.new);

  Future<ReadBack> save(Json form, {required String mark, required String once}) async => readAnswer(
    await engine.post('$_at/phone/type', {...form, 'save': true, 'mark': mark}, once: once),
    (it) => ReadBack(it).saved == null ? throw const FormatException('Saved, without its number') : ReadBack(it),
  );

  /// Takes what was saved out of the records again.
  Future<void> undo(int saved) async => readAnswer(
    await engine.post('$_at/imports/$saved/undo', const <String, Object?>{}),
    (it) => it['state'] == 'undone' ? null : throw const FormatException('Not undone'),
  );

  /// Saves a medication of the person's own, by its form's fields. What its page goes by.
  Future<String> addMed(Json fields, {required String once}) async =>
      readAnswer(await engine.post('$_at/medications/own', fields, once: once), (it) => it['page'] as String);

  /// Changes the one there is, if it's still as it was when [it] was read, and ends with what that made of its schedule too.
  Future<({String page, List<String> notes})> changeMed(OwnMed it, Json fields) async => readAnswer(
    await engine.put('$_at/medications/own/${it.id}', {...fields, 'was': it.was}),
    (it) => (page: it['page'] as String, notes: notesIn(it)),
  );
}

/// A form of results or of a visit, as the engine reads it.
class TypedIn extends ChangeNotifier implements Answering {
  /// [form] is what's in its fields now, and [rows] stand for its results: null is a visit's.
  TypedIn(this._typing, this._lock, this._changes, {required this._form, required this._rows, required this._hasAny}) {
    _lock.addListener(_opened);
    _changes.addListener(_anew);
  }
  final Typing _typing;
  final Lock _lock;
  final Changes _changes;
  final Json Function() _form;
  final List<Object> Function() _rows;

  /// Whether anything is typed. Before that there's nothing to read.
  final bool Function() _hasAny;

  final _answers = <String, String>{};
  Timer? _soon, _hold;
  int _asked = 0;
  String? _of, _ofFields; // the form that [now] is about, as it was sent, and without the answers
  List<Object> _rowsOf = const [];
  ReadBack? _now;
  String? _wrong;
  bool _saving = false, _disposed = false;
  final _onces = <String, String>{}; // by the form: each is saved once, however often it's sent

  /// What was sent and may be saved.
  final mayBe = MaySave();

  /// Whether what's shown is something else than what may be saved, and the records don't have that either.
  bool get isAnother => mayBe.isAnother(_said(_whole));

  /// The last answer; null: none yet. It can be about an earlier form: then [isCurrent] is false.
  ReadBack? get now => _now;

  /// Why it couldn't be read, or wasn't saved.
  String? get wrong => _wrong;
  bool get saving => _saving;

  /// Whether [now] is about what's in the fields, with the answers; and without them.
  bool get isCurrent => _now != null && _of == _said(_whole);
  bool get isOfFields => _now != null && _ofFields == _said(_form());

  /// Whether there's nothing to save, as all of it is in the records already and is left out.
  bool get isAllHere => switch (_now) {
    ReadBack(already: _?, button: null, hasUnknown: false, :final problems, :final asks) =>
      isCurrent && problems.isEmpty && !asks.any((ask) => ask.must && ask.picked == null),
    _ => false,
  };

  /// Whether a tap on Save saves what's shown. One in the moment after new words came was meant for what stood there before.
  bool get takes => !_saving && _hold == null && !(_now?.hasUnknown ?? false);

  Json get _whole => {
    ..._form(),
    'answers': {..._answers},
  };
  static String _said(Json form) => jsonEncode(form);

  /// The problem of a field of the result that [row] stands for, or of the whole form.
  String? problem(String field, [Object? row]) {
    final at = row == null ? null : _rowsOf.indexOf(row);
    return _now?.problems.where((it) => it.row == at && it.field == field).firstOrNull?.said;
  }

  /// The result that a problem is about; null: it's the whole form's.
  Object? rowOf(Problem it) => switch (it.row) {
    final at? when at < _rowsOf.length => _rowsOf[at],
    _ => null,
  };

  /// A field has changed. What was wrong with the one before is said until the new one is read.
  void changed() {
    _wrong = null;
    _isToCheck = false;
    _soon?.cancel();
    _soon = Timer(readsAfter, () => unawaited(read()));
    _tell();
  }

  /// Whether a tap on Save only had the form read, as it wasn't yet: that's to be said, or it's taken for saved.
  bool get isToCheck => _isToCheck && !_saving;
  bool _isToCheck = false;

  /// Has the engine read it now. Whether what's shown is about the form as it is.
  Future<bool> read() async {
    _soon?.cancel();
    if (_disposed || _saving || !_isOpen) return false;
    if (!_hasAny()) {
      _asked++;
      _put(null, null, const []);
      return false;
    }
    final mine = ++_asked, form = _whole, rows = [..._rows()];
    try {
      final now = await _typing.read(form);
      if (mine != _asked || !_isOpen || _disposed) return false;
      _put(now, form, rows);
      return true;
    } catch (error) {
      if (mine != _asked || !_isOpen || _disposed) return false;
      final said = Failure(error).said;
      _wrong = said != brokeSaid
          ? said
          : mayBe.holds
          ? notReadBackNowSaid
          : notReadBackSaid;
      _tell();
      return false;
    }
  }

  void _put(ReadBack? now, Json? of, List<Object> rows) {
    if (now != null && now.mark != _now?.mark) _holds();
    _now = now;
    _of = of == null ? null : _said(of);
    _ofFields = of == null ? null : _said({...of}..remove('answers'));
    _rowsOf = rows;
    _wrong = null;
    if (of != null && isAllHere) mayBe.known(_said(of)); // whether by that Save or not, it's in the records
    _tell();
  }

  void _holds() {
    if (_disposed) return; // it was sent, and its page left
    _hold?.cancel();
    _hold = Timer(justNow, () {
      _hold = null;
      _tell();
    });
  }

  /// Whether nobody knows if a save was done.
  bool get isUnsure => mayBe.isUnknown;

  /// Saves what's shown. null: nothing was saved, and what's shown says why, or is new and has to be read first.
  Future<ReadBack?> save() async {
    if (!takes) return null;
    if (!isCurrent && _hasAny()) {
      _isToCheck = true;
      _tell();
      await read();
      return null;
    }
    final form = _whole, said = _said(form), rows = [..._rows()];
    final once = _onces[said] ??= Meds.newOnce();
    _soon?.cancel();
    _asked++; // no answer on its way counts any more
    _saving = true;
    _isToCheck = false;
    _wrong = null;
    mayBe.sends();
    _tell();
    try {
      final saved = await _typing.save(form, mark: _now?.mark ?? '', once: once);
      mayBe.ended(said, null);
      _onces.clear(); // the same once more, after an undo, is another save: with its key nothing would be done
      return saved;
    } catch (error) {
      final failure = Failure(error);
      // The engine's own words of one that may be saved say to look: it answers the same once more with those
      mayBe.ended(said, failure, said: failure.said == brokeSaid ? unsureSaid : null);
      ReadBack? now;
      if (failure.answer.containsKey('mark')) {
        try {
          now = readAnswer(failure.answer, ReadBack.new);
        } on EngineRefused {
          _now = null; // and what's shown isn't how it is
        }
      }
      if (now != null) _put(now, form, rows);
      if (failure.notDone) _wrong = failure.said; // else that's said for as long as nobody knows
      return null;
    } finally {
      _saving = false;
      _tell();
      if (!_isOpen) _dropped = true;
    }
  }

  // the questions

  @override
  bool get canAnswer => !_saving;
  @override
  Object? pickOf(Ask ask) => isCurrent ? ask.picked : _answers[ask.id] ?? (ask.must ? null : ask.picked);
  @override
  String? wrongWith(Ask ask) => null;
  @override
  Ask? askOf(String id) => _now?.asks.where((it) => it.id == id).firstOrNull;
  @override
  void answer(Ask ask, Object? value) {
    if (_saving) return;
    value is String ? _answers[ask.id] = value : _answers.remove(ask.id);
    _wrong = null;
    _isToCheck = false;
    _tell();
    unawaited(read());
  }

  // the lock, and what changes without the form

  bool get _isOpen => _lock.state == LockState.open;
  bool _dropped = false;

  void _opened() {
    if (!_isOpen) {
      _asked++; // what's on its way is dropped
      _dropped = true;
    } else if (_dropped) {
      _dropped = false;
      unawaited(read());
    }
  }

  void _anew() {
    if (_now != null && !isUnsure) unawaited(read()); // that nobody knows whether it's saved stays said
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _soon?.cancel();
    _hold?.cancel();
    _lock.removeListener(_opened);
    _changes.removeListener(_anew);
    super.dispose();
  }
}

/// What was being typed as the app ended.
typedef LostTyping = ({int profile, bool wasSaving});

/// The note of what's typed and isn't saved.
class TypingNote {
  TypingNote(this._file);
  final File _file;
  late LostTyping? _lost = _read();

  /// What the opening before left, until it's [said].
  LostTyping? get lost => _lost;
  void said() {
    _lost = null;
    _delete();
  }

  /// Other records take these ones' place, where the number may be somebody else's.
  void forget() {
    _form = null;
    _sent.clear();
    said();
  }

  LostTyping? _form; // what's typed on the page that's open
  final _sent = <int>[]; // whose is on its way: its page can be left before it's answered
  String? _now; // what's in the file from here

  /// Whether what was typed can be in the records, though nothing said so yet.
  bool get mayBeSaved => _sent.isNotEmpty || (_form?.wasSaving ?? false);

  /// Something of this person's is typed. [saving]: and nobody knows whether it's saved.
  void holds(int profile, {bool saving = false}) {
    _form = (profile: profile, wasSaving: saving);
    _write();
  }

  /// The page has nothing typed any more, or isn't there.
  void clear() {
    _form = null;
    _write();
  }

  /// [save] sends what was typed for this person.
  Future<T> during<T>(int profile, Future<T> Function() save) async {
    _sent.add(profile);
    _write();
    try {
      return await save();
    } finally {
      _sent.remove(profile);
      _write();
    }
  }

  void _write() {
    final whose = _form?.profile ?? _sent.lastOrNull;
    if (whose == null) return _now == null ? null : _delete();
    final now = jsonEncode({'profile': whose, 'saving': mayBeSaved});
    if (now == _now) return; // each letter comes here
    _now = now;
    try {
      // Whole or not at all. At once: it's a few bytes
      File('${_file.path}.new')
        ..writeAsStringSync(now, flush: true)
        ..renameSync(_file.path);
    } catch (_) {} // the phone won't: its end then goes unsaid
  }

  void _delete() {
    _now = null;
    try {
      _file.deleteSync();
    } catch (_) {} // there was none
  }

  LostTyping? _read() {
    try {
      if (jsonDecode(_file.readAsStringSync()) case {'profile': final int profile, 'saving': final bool saving}) {
        return (profile: profile, wasSaving: saving);
      }
    } catch (_) {} // none, or damaged
    return null;
  }
}
