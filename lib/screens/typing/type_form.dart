import 'dart:async';

import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../engine/engine.dart';
import '../../imports.dart' show Ask;
import '../../intake.dart';
import '../../labs.dart' show Flagged;
import '../../lock/lock.dart';
import '../../look.dart';
import '../../may_save.dart';
import '../../meds.dart' show Failure, Med;
import '../../opening.dart' show Profile;
import '../../shown.dart';
import '../../typing.dart';
import '../../when.dart';
import '../adding/asks.dart';
import '../choose.dart';
import '../frame.dart';
import '../labs/value.dart';
import '../meds/form.dart';
import '../page.dart';
import '../shape.dart';
import '../whole.dart';

/// What the forms need of the app.
class TypeKit {
  const TypeKit({
    required this.engine,
    required this.lock,
    required this.changes,
    required this.note,
    required this.intake,
    required this.openMed,
  });
  final Engine engine;
  final Lock lock;
  final Changes changes;
  final TypingNote note;

  /// It tells the tabs what came of something whose page is gone.
  final Intake intake;

  /// To the page of a medication that was just typed in, which says that it's saved.
  final void Function(Profile profile, Med med, {required String said}) openMed;
}

const emptySaid = "What you don't know can stay empty.";

/// A form that something is typed in, whose page is gone once the app ends: there's a note of it until it's saved or left.
abstract class TypeState<T extends StatefulWidget> extends FormOnPage<T> {
  TypeKit get kit;
  Profile get profile;

  @override
  void changed(VoidCallback what) {
    super.changed(what);
    keepNote();
  }

  void keepNote() => differs ? kit.note.holds(profile.id, saving: mayBe.holds) : kit.note.clear();

  /// The page isn't there any more to say what came of it, so the tabs do.
  void tellLate(String said) => kit.intake.tell(profile, said);
}

/// Results or a visit: the engine reads back what's typed, and only that is saved.
abstract class ReadBackState<T extends StatefulWidget> extends TypeState<T> {
  late final _typing = Typing(kit.engine, profile.id);
  late final _shown = Shown<TypeForm>(kit.lock, _typing.form);
  late final typed = TypedIn(
    _typing,
    kit.lock,
    kit.changes,
    form: () => {'kind': kind, 'day': _day ?? '', 'time': _time ?? '', ...fields},
    rows: () => rows,
    hasAny: () => _isTyped,
  );
  TypeForm? _form; // as last told: what's typed isn't covered by a word that it can't be told anew

  String? _day, _time;
  ReadBack? _saved;
  bool _undone = false, _undoing = false;
  String? _notUndone;
  final _dayAt = GlobalKey(), _timeAt = GlobalKey(), _backAt = GlobalKey();
  final _asks = <String, GlobalKey>{}; // by the question

  /// Whether every problem is said at its field, and not only at those that were left.
  bool saysAll = false;

  // what a form has of its own

  /// The engine's name for the form, and the title of its page.
  String get kind;
  String get title;

  /// What's in its fields.
  Json get fields;
  bool get hasAny;

  /// What its results are known by, in their order.
  List<Object> get rows => const [];

  /// The field by the engine's name; null: this form has none like that.
  GlobalKey? at(String field, Object? row);
  List<Widget> parts(TypeForm form);

  /// Whether to save, where an earlier one may be saved and this is another.
  Future<bool> savesAgain(BuildContext context);

  /// What its records are called: "it", or "them".
  String get those;

  @override
  MaySave get mayBe => typed.mayBe;
  bool get _isTyped => _saved == null && (_day != null || _time != null || hasAny);

  /// (What's all in the records already is saved, whoever saved it.)
  @override
  bool get differs => _isTyped && !typed.isAllHere;

  @override
  void initState() {
    super.initState();
    kit.changes.addListener(_again);
    _shown.addListener(_told);
    typed.addListener(_readBack);
    _again();
  }

  @override
  void dispose() {
    kit.changes.removeListener(_again);
    _shown.dispose();
    typed.dispose();
    super.dispose();
  }

  void _again() => unawaited(_shown.again()); // today can be another day

  /// What's read back tells whether anything isn't saved.
  void _readBack() {
    if (isHere(this)) changed(() {});
  }

  void _told() => setState(() => _form = _shown.now ?? _form);

  /// To be called with every change of a field.
  void typedIn([VoidCallback? what]) {
    changed(what ?? () {});
    typed.changed();
  }

  /// What's wrong with it, for its field.
  String? wrong(String field, [Object? row]) => typed.problem(field, row);

  Future<void> _save() async {
    if (saving) return;
    if (typed.isCurrent && typed.isAnother && !await savesAgain(context)) return;
    if (mounted) await _send();
  }

  Future<void> _send() => save(() async {
    final who = profile, kit = this.kit;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => saysAll = true);
    final isSent = typed.isCurrent, saved = await (isSent ? kit.note.during(who.id, typed.save) : typed.save());
    if (saved != null) {
      isHere(this) ? changed(() => _saved = saved) : tellLate(savedSaid);
      return kit.intake.changed();
    }
    if (typed.isUnsure) kit.intake.changed(); // it can be there
    if (!isHere(this)) {
      if (!isSent) return; // it was only read
      final all = [if (typed.mayBe.said case final said?) lateSaid(said), ?typed.wrong];
      return all.isEmpty ? null : tellLate(all.join('\n'));
    }
    keepNote();
    _showWhy();
  });

  /// Scrolls to the first thing on the page that's in the way, or else to what's read back.
  void _showWhy() => showFirst(() {
    final marked = [
      for (final it in typed.now?.problems ?? const <Problem>[]) _at(it) ?? _backAt,
      for (final ask in typed.now?.asks ?? const <Ask>[])
        if (ask.must && ask.picked == null) _askAt(ask),
    ];
    return marked.isEmpty ? [_backAt] : marked;
  });

  GlobalKey _askAt(Ask ask) => _asks[ask.id] ??= GlobalKey();

  Future<void> _undo() async {
    if (_undoing) return;
    final kit = this.kit;
    setState(() {
      _undoing = true;
      _notUndone = null;
    });
    try {
      await _typing.undo(_saved!.saved!);
      if (mounted) setState(() => _undone = true);
    } catch (error) {
      final failure = Failure(error);
      if (isHere(this)) {
        setState(() => _notUndone = failure.said);
      } else {
        tellLate(failure.notDone ? failure.said : lateSaid(failure.said, undoes: true));
      }
    }
    kit.intake.changed(); // it can be undone though the answer got lost
    if (mounted) setState(() => _undoing = false);
  }

  /// The form again, as it was saved.
  void _change() => typedIn(() {
    _saved = null;
    _undone = saysAll = false;
  });

  Future<void> _chooseDay(TypeForm form) async {
    final day = await chooseDay(
      context,
      _day == null ? form.today : When(_day!).day,
      first: DateTime(1900),
      last: form.today,
    );
    if (day != null && mounted) typedIn(() => _day = isoDay(day));
  }

  Future<void> _chooseTime() async {
    final time = await chooseTime(context, _time == null ? TimeOfDay.now() : When('2000-01-01T$_time').time);
    if (time != null && mounted) typedIn(() => _time = isoTime(time));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: typed,
    builder: (context, _) => RecordPage(
      profile: profile,
      title: title,
      child: PageBody(
        key: ValueKey(_saved == null),
        children: switch ((_saved, _form, _shown.broken)) {
          (final saved?, _, _) => _done(saved),
          (_, final form?, _) => _fields(form),
          (_, _, final broken?) => [Heading(title), Broken(broken, tryAgain: _again)],
          _ => [Heading(title), const GreyShape(lines: 4, hasCard: false)],
        },
      ),
    ),
  );

  List<Widget> _fields(TypeForm form) => [
    Heading(title),
    AbsorbPointer(
      absorbing: saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Look.gap,
        children: [
          WithWrong(
            key: _dayAt,
            wrong: wrong('day'),
            child: Chosen(
              label: 'Day',
              value: _day == null ? 'Choose a date' : When(_day!).said(context),
              choose: () => unawaited(_chooseDay(form)),
            ),
          ),
          WithWrong(
            key: _timeAt,
            wrong: wrong('time'),
            child: Chosen(
              label: 'Time (optional)',
              value: _time == null ? 'No time' : When('2000-01-01T$_time').time.format(context),
              choose: () => unawaited(_chooseTime()),
              clear: _time == null ? null : () => typedIn(() => _time = null),
              clears: 'No time',
            ),
          ),
          ...parts(form),
          _ReadBack(typed, key: _backAt, others: _unplaced, askAt: _askAt),
        ],
      ),
    ),
    if (saving) const Said('Saving…'),
    if (typed.isAllHere)
      FilledButton(onPressed: typed.takes && !saving ? leave : null, child: const Text('Done'))
    else
      FilledButton(
        onPressed: typed.takes && !saving ? () => unawaited(_save()) : null,
        child: RoomyWords(typed.isOfFields ? typed.now!.button ?? 'Save' : 'Save'),
      ),
    TextButton(onPressed: () => Navigator.maybePop(context), child: const Text('Cancel')),
  ];

  /// What's wrong with something that has no field here.
  List<String> get _unplaced => [
    for (final it in typed.now?.problems ?? const <Problem>[])
      if (_at(it) == null) it.said,
  ];

  GlobalKey? _at(Problem it) => switch (it.field) {
    'day' => _dayAt,
    'time' => _timeAt,
    final field => at(field, typed.rowOf(it)),
  };

  List<Widget> _done(ReadBack saved) => [
    Semantics(liveRegion: true, child: Heading(_undone ? 'Undone' : 'Saved')),
    if (_undone) ...[
      Text("What you typed isn't in ${profile.name}'s records any more."),
      FilledButton(onPressed: () => Navigator.maybePop(context), child: const Text('Done')),
      OutlinedButton(onPressed: _change, child: const RoomyWords('Change it and save it again')),
    ] else ...[
      _Lines(saved.said),
      Text("In ${profile.name}'s records now. To take $those out again: Undo here, or later in $inMoreSaid."),
      if (_notUndone case final said?) Wrong(said),
      FilledButton(onPressed: () => Navigator.maybePop(context), child: const Text('Done')),
      OutlinedButton(onPressed: _undoing ? null : () => unawaited(_undo()), child: const Text('Undo')),
    ],
  ];
}

/// What the engine says would be saved, what it asks, and why it wasn't saved: right above the button.
class _ReadBack extends StatelessWidget {
  const _ReadBack(this.typed, {super.key, required this.others, required this.askAt});
  final TypedIn typed;

  /// The key of a question's card.
  final Key Function(Ask ask) askAt;

  static const _readingSaid = 'Reading what you typed…';
  static const _notYetSaid = 'Nothing is saved yet.';

  /// The same, where something sent before may be.
  static const _notSentSaid = "This change isn't sent yet.";

  /// Problems with no field to be said at.
  final List<String> others;

  @override
  Widget build(BuildContext context) {
    final now = typed.isOfFields ? typed.now : null;
    Widget card(Ask ask) => AskCard(ask, typed, key: askAt(ask));
    final about = now?.asks.where(ReadBack.isAboutThat) ?? const <Ask>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        const Heading('What will be saved', small: true),
        if (now != null && now.said.isNotEmpty)
          _Lines(now.said)
        else if (typed.isToCheck && now == null && typed.wrong == null)
          const Said(_readingSaid)
        else if (now?.already == null && (now != null || typed.wrong == null))
          Text(
            typed.now == null || now != null ? 'What you type is read back here. Check it, then save.' : _readingSaid,
          ),
        if (now != null) ...[
          for (final ask in now.asks)
            if (!ReadBack.isAboutThat(ask)) card(ask),
          if (now.already case final said?) Note(said),
          for (final ask in about) card(ask),
          for (final said in others) Wrong(said),
          if (now.hasUnknown) const Wrong(cantTypeSaid),
        ],
        if (typed.mayBe.and(typed.wrong) case final all when all.isNotEmpty) Wrongs(all),
        // (Of what may be saved as it is, that's said already)
        if (typed.isToCheck &&
            typed.wrong == null &&
            (typed.isAnother || !typed.mayBe.holds) &&
            now != null &&
            now.problems.isEmpty &&
            !now.hasUnknown)
          if (now.button == null || now.asks.any((ask) => ask.must && ask.picked == null))
            Said(typed.isAnother ? _notSentSaid : _notYetSaid)
          else
            Said(
              typed.isAnother
                  ? '$_notSentSaid Tap Save again.'
                  : '$_notYetSaid Check what will be saved, then tap Save again.',
            ),
      ],
    );
  }
}

/// The day, and what's of that day.
class _Lines extends StatelessWidget {
  const _Lines(this.said);
  final List<({String said, Flagged? flagged})> said;

  @override
  Widget build(BuildContext context) => Group(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final (index, (:said, :flagged)) in said.indexed)
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                Whole(said, style: index == 0 ? Theme.of(context).textTheme.titleSmall : null),
                if (flagged case (:final flag, said: final word)?) FlagWord(flag, word),
              ],
            ),
          ),
      ],
    ),
  );
}

/// What's chosen, and below it what's wrong with that.
class WithWrong extends StatelessWidget {
  const WithWrong({super.key, required this.wrong, required this.child});
  final String? wrong;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [child, if (wrong case final said?) Wrong(said)],
  );
}

/// A field that's typed in. What's wrong with it is said once it was left, or [saysAll].
class TypeField extends StatefulWidget {
  const TypeField({
    super.key,
    required this.label,
    this.spoken,
    required this.text,
    this.focus,
    required this.changed,
    this.wrong,
    this.saysAll = true,
    this.keyboard = TextInputType.text,
    this.isLong = false,
    this.end,
    this.help,
  });
  final String label;

  /// For a screen reader, where the label alone could be another field's too.
  final String? spoken;
  final TextEditingController text;
  final FocusNode? focus;
  final VoidCallback changed;
  final String? wrong;
  final bool saysAll;
  final TextInputType keyboard;

  /// Whether it takes several lines. One that doesn't is as high as what's in it all the same: nothing of it is out of sight.
  final bool isLong;
  final Widget? end;

  /// What's meant by it, below it for as long as nothing is wrong with it.
  final String? help;

  @override
  State<TypeField> createState() => _TypeFieldState();
}

class _TypeFieldState extends State<TypeField> {
  bool _left = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (has) {
      if (!has && widget.text.text.isNotEmpty) setState(() => _left = true);
    },
    child: TextField(
      controller: widget.text,
      focusNode: widget.focus,
      onChanged: (_) => widget.changed(),
      // What's typed stays here, as it's typed: the keyboard puts nothing right in it, and learns nothing from it
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: null,
      keyboardType: widget.isLong ? TextInputType.multiline : widget.keyboard,
      textInputAction: widget.isLong ? TextInputAction.newline : TextInputAction.next,
      textCapitalization: widget.isLong ? TextCapitalization.sentences : TextCapitalization.none,
      minLines: widget.isLong ? 3 : null,
      maxLines: null,
      inputFormatters: [if (!widget.isLong) FilteringTextInputFormatter.singleLineFormatter],
      decoration: InputDecoration(
        label: Text(widget.label, semanticsLabel: widget.spoken),
        // (as a widget: an iPhone is told of errorText only once the field is come to again)
        error: switch (widget.wrong) {
          final said? when widget.saysAll || _left => Wrong(said),
          _ => null,
        },
        helper: switch (widget.help) {
          final said? => Text(said, style: Theme.of(context).textTheme.bodySmall),
          null => null,
        },
        suffixIcon: widget.end,
      ),
    ),
  );
}
