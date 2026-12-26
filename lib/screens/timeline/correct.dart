import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../corrections.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../may_save.dart';
import '../../records.dart';
import '../../when.dart';
import '../choose.dart';
import '../frame.dart';
import '../page.dart';
import '../whole.dart';

/// What this version can put right, by the engine's names for it.
enum Correction { rename, date, hide }

/// As the self-hosted app has it.
const _onlyHere = "Only here. The file it came from isn't changed.";

/// The list behind a record's "...": only what the engine takes for this one. Ends with the one that's tapped.
Future<Correction?> showCorrections(BuildContext context, RecordWords it) => showModalBottomSheet<Correction>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => _Sheet(
    title: 'Correct this record',
    children: [
      for (final what in Correction.values)
        if (it.can.contains(what.name))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Whole(_named(what, it)),
            subtitle: Text(switch (what) {
              Correction.rename => 'Give it a title of your own.',
              Correction.date => 'For one with the wrong date.',
              Correction.hide when it.kind == Kind.lab =>
                'Leaves this lab draw out of the Timeline. Its results stay in Labs.',
              Correction.hide => 'Leaves it out of these records.',
            }),
            trailing: what == Correction.hide ? null : const LucideIcon(Lucide.arrowRight),
            onTap: () => Navigator.pop(context, what),
          ),
    ],
  ),
);

String _named(Correction what, RecordWords it) => switch (what) {
  Correction.rename => 'Rename',
  Correction.date => _dateSaid(it.when),
  Correction.hide => 'Hide',
};
String _dateSaid(When when) => when.hasTime ? 'Change the day or time' : 'Change the day';

/// A sheet with a form. It isn't dragged away, as that wouldn't ask whether what's typed may go.
Future<void> showForm(BuildContext context, WidgetBuilder form) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  builder: form,
);

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Named(
    title,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), // the keyboard
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Look.edge),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [Heading(title, small: true), const Text(_onlyHere), ...children],
          ),
        ),
      ),
    ),
  );
}

/// Sends what the form has. [isHere] says whether the form still shows, and so says itself why it wasn't saved.
typedef Save = Future<Sent?> Function(String value, bool Function() isHere);

/// What the two forms share: whether something in them isn't saved, and one save at a time.
abstract class _Form<T extends StatefulWidget> extends State<T> {
  bool _saving = false;
  String? _wrong;
  final _mayBe = MaySave();

  Corrections get corrections;
  Save get save;

  /// What's sent; null: what's there is what it was, so there's nothing to send.
  String? get value;

  /// To be called with every change of a field.
  void changed([VoidCallback? what]) {
    setState(what ?? () {});
    _mark(value != null);
  }

  void _mark(bool unsaved) => OpenPages.holdsUnsaved(context, 'form', unsaved, mayBeSaved: () => _mayBe.holds);
  bool _isHere() => mounted && (ModalRoute.of(context)?.isActive ?? false);

  Future<void> _save() async {
    if (_saving || !corrections.takes) return;
    final value = this.value;
    if (value == null) return _leave();
    setState(() {
      _saving = true;
      _wrong = null;
    });
    _mayBe.sends();
    final sent = await save(value, _isHere);
    _mayBe.ends();
    if (sent != null) {
      // Corrections looks at the record before it sends another: what it knows is of all of them
      sent.isKnown ? _mayBe.known() : _mayBe.unknown(value, _mayBe.said ?? sent.said!);
    }
    if (!_isHere()) return;
    if (sent?.done ?? false) return _leave();
    setState(() {
      _saving = false;
      _wrong = sent?.said;
    });
  }

  /// With a question that may be over it.
  void _leave() {
    _mark(false);
    OpenPages.close(Navigator.of(context), ModalRoute.of(context)!);
  }

  Widget sheet(String title, List<Widget> fields) => ListenableBuilder(
    listenable: corrections,
    builder: (context, _) => _Sheet(
      title: title,
      children: [
        ...fields,
        if (_saving) const Said('Saving…'),
        if (_mayBe.and(_wrong) case final all when all.isNotEmpty) Wrongs(all),
        FilledButton(onPressed: _saving || !corrections.takes ? null : _save, child: const Text('Save')),
        TextButton(onPressed: () => Navigator.maybePop(context), child: const Text('Cancel')),
      ],
    ),
  );
}

class RenameForm extends StatefulWidget {
  const RenameForm({super.key, required this.title, required this.corrections, required this.save});
  final String title;
  final Corrections corrections;
  final Save save;

  @override
  State<RenameForm> createState() => _RenameFormState();
}

class _RenameFormState extends _Form<RenameForm> {
  /// The engine cuts a very long one: to save that would lose the rest.
  late final _isCut = widget.title.endsWith('…');
  late final _first = _isCut ? '' : widget.title;
  late final _field = TextEditingController(text: _first);

  @override
  Corrections get corrections => widget.corrections;
  @override
  Save get save => widget.save;
  @override
  String? get value => _field.text == _first ? null : _field.text;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => sheet('Rename', [
    if (_isCut) Whole(widget.title),
    TextField(
      controller: _field,
      autofocus: true,
      readOnly: _saving,
      minLines: 1,
      maxLines: 4,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.done,
      textCapitalization: TextCapitalization.sentences,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: null,
      enableIMEPersonalizedLearning: false, // it's of a person's records
      onChanged: (_) => changed(),
      onSubmitted: (_) => unawaited(_save()),
      decoration: const InputDecoration(labelText: 'New title'),
    ),
  ]);
}

class DateForm extends StatefulWidget {
  const DateForm({super.key, required this.when, required this.corrections, required this.save});
  final When when;
  final Corrections corrections;
  final Save save;

  @override
  State<DateForm> createState() => _DateFormState();
}

class _DateFormState extends _Form<DateForm> {
  late DateTime _day = widget.when.day;
  late TimeOfDay _time = widget.when.time;

  @override
  Corrections get corrections => widget.corrections;
  @override
  Save get save => widget.save;

  /// Its day alone where only that is another one: the engine then leaves the time as it is.
  @override
  String? get value => _time != widget.when.time
      ? '${isoDay(_day)}T${isoTime(_time)}'
      : _day != widget.when.day
      ? isoDay(_day)
      : null;

  Future<void> _chooseDay() async {
    final first = DateTime(1900), last = DateTime(2100, 12, 31), now = widget.when.day;
    final day = await chooseDay(
      context,
      _day,
      first: now.isBefore(first) ? now : first,
      last: now.isAfter(last) ? now : last,
    );
    if (day != null && mounted) changed(() => _day = day);
  }

  Future<void> _chooseTime() async {
    final time = await chooseTime(context, _time);
    if (time != null && mounted) changed(() => _time = time);
  }

  @override
  Widget build(BuildContext context) => sheet(_dateSaid(widget.when), [
    Chosen(label: 'Day', value: When.onDay(_day).said(context), choose: _saving ? null : _chooseDay),
    if (widget.when.hasTime) Chosen(label: 'Time', value: _time.format(context), choose: _saving ? null : _chooseTime),
  ]);
}
