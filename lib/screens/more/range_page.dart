import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../engine/as_written.dart';
import '../../may_save.dart';
import '../../more.dart';
import '../../opening.dart' show Profile;
import '../../typed_number.dart';
import '../adding/add_sheet.dart' show SheetBody;
import '../came_field.dart';
import '../frame.dart';
import '../meds/form.dart';
import '../over.dart';
import '../page.dart';
import '../question.dart';
import '../whole.dart';

/// One of the person's own ranges, or a new one, by the columns the engine says it's made of. The engine judges it, with all
/// the others beside it, and what was typed stays until it's taken.
class RangePage extends StatefulWidget {
  const RangePage({
    super.key,
    required this.profile,
    required this.field,
    required this.at,
    required this.set,
    required this.notSet,
  });
  final Profile profile;
  final RangesField field;

  /// Which of them it is; null: another one.
  final int? at;

  /// Sends the whole list. null: it's taken.
  final Future<Failure?> Function(List<Json> ranges) set;

  /// Says why it wasn't taken once this page is left.
  final void Function(Failure failure, MaySave mayBe) notSet;

  @override
  State<RangePage> createState() => _RangePageState();
}

class _RangePageState extends FormOnPage<RangePage> {
  late final Json _was = switch (widget.at) {
    final at? => widget.field.ranges[at],
    null => {
      // A new one is for the first choice there is of each
      for (final column in widget.field.columns)
        if (column.options != null || _isKnown(column.key)) column.key: column.options?.firstOrNull?.value,
    },
  };
  late final _typed = {
    for (final column in widget.field.columns)
      if (column.options == null && _isKnown(column.key)) column.key: CameField(_textOf(_was[column.key])),
  };
  late final _chosen = {
    for (final column in widget.field.columns)
      if (column.options != null) column.key: _was[column.key] as String?,
  };
  String? _wrong;

  static const _numbers = {'ageFrom', 'ageTo', 'low', 'high'}, _text = {'lab', 'unit'};

  /// Else it isn't shown, and goes back as it came.
  static bool _isKnown(String key) => _numbers.contains(key) || _text.contains(key);

  final _unread = <String, String>{}; // by field: why what's typed there isn't taken for a number
  late final _at = {for (final key in _numbers) key: GlobalKey()};

  /// 5.0 is a 5 to a person.
  static String _textOf(Object? value) => switch (value) {
    null => '',
    final double number when number == number.truncateToDouble() && number.abs() < 1e15 => '${number.truncate()}',
    _ => '$value',
  };

  @override
  void dispose() {
    for (final one in _typed.values) {
      one.dispose();
    }
    super.dispose();
  }

  @override
  bool get differs =>
      _typed.entries.any((it) => it.value.sends != _textOf(_was[it.key])) ||
      _chosen.entries.any((it) => it.value != _was[it.key]);

  /// As the engine takes them: a number as one, nothing as none, and what isn't one as it was typed, for the engine to say so.
  Json get _now => {
    ..._was, // with what this version doesn't know of
    for (final MapEntry(:key, value: field) in _typed.entries)
      key: !_numbers.contains(key)
          ? field.sends
          : field.sends == _textOf(_was[key])
          ? _was[key] // it may be one that nobody types, as 5e-7
          : field.text.trim().isEmpty
          ? null
          : typedNumber(field.text) ?? field.text,
    ..._chosen,
  };

  Future<void> _save() async {
    if (saving) return;
    setState(() {
      _wrong = null;
      for (final key in _numbers) {
        if (twoWaysSaid(_typed[key]?.text ?? '') case final said?) _unread[key] = said;
      }
    });
    if (_typed.keys.where(_unread.containsKey).firstOrNull case final first?) return showAt(_at[first]!);
    await _send([
      for (final (index, range) in widget.field.ranges.indexed) index == widget.at ? _now : range,
      if (widget.at == null) _now,
    ]);
  }

  Future<void> _send(List<Json> ranges) => save(() async {
    setState(() => _wrong = null);
    final notSet = widget.notSet;
    mayBe.sends();
    final failure = await widget.set(ranges);
    mayBe.ended(jsonEncode(ranges), failure);
    if (failure == null) return leave();
    if (!isHere(this)) return notSet(failure, mayBe);
    setState(() => _wrong = failure.said);
  });

  Future<void> _remove() async {
    if (saving) return;
    final sure = await Question.ask(
      context,
      title: 'Remove this range?',
      about: [widget.field.rows[widget.at!]],
      does: 'Remove',
      loses: true,
    );
    if (!sure || !mounted) return;
    await _send([
      for (final (index, range) in widget.field.ranges.indexed)
        if (index != widget.at) range,
    ]);
  }

  Future<void> _chooseLab() async {
    final lab = await openSheet<({String name, String unit})>(
      context,
      builder: (context) => SheetBody(
        'Labs in these records',
        children: [
          for (final it in widget.field.labs)
            ListTile(
              title: Text(asWritten(it.name)),
              subtitle: it.unit.isEmpty ? null : Text(asWritten(it.unit)),
              onTap: () => Navigator.pop(context, it),
            ),
        ],
      ),
    );
    if (lab == null || !mounted) return;
    changed(() {
      _typed['lab']?.put(lab.name);
      _typed['unit']?.put(lab.unit);
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.at == null ? 'Add a range' : 'Change a range';
    return RecordPage(
      profile: widget.profile,
      title: title,
      child: PageBody(
        children: [
          Heading(title),
          if (widget.field.under case final under?) Whole(under),
          if (widget.field.labs.isNotEmpty)
            OutlinedButton(
              onPressed: saving ? null : () => unawaited(_chooseLab()),
              child: const Text('Choose one of the labs in these records'),
            ),
          for (final column in widget.field.columns)
            if (column.options case final options?)
              _choice(column.key, column.label, options)
            else if (_isKnown(column.key))
              TextField(
                key: _at[column.key],
                controller: _typed[column.key],
                readOnly: saving,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autofillHints: null,
                keyboardType: _numbers.contains(column.key) ? numberKeyboard : TextInputType.text,
                textInputAction: TextInputAction.next,
                onChanged: (_) => changed(() => _unread.remove(column.key)),
                decoration: InputDecoration(
                  labelText: column.label,
                  error: switch (_unread[column.key]) {
                    final said? => Wrong(said),
                    null => null,
                  },
                ),
              ),
          if (mayBe.and(_wrong) case final all when all.isNotEmpty) Wrongs(all),
          buttons(() => unawaited(_save())),
          if (widget.at != null)
            OutlinedButton(
              onPressed: saving ? null : () => unawaited(_remove()),
              child: const Text('Remove this range'),
            ),
        ],
      ),
    );
  }

  Widget _choice(String key, String label, List<Option> options) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      Heading(label, small: true),
      Group(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: RadioGroup<String>(
          groupValue: _chosen[key],
          onChanged: (it) {
            if (!saving) changed(() => _chosen[key] = it);
          },
          child: Column(
            children: [for (final it in options) RadioListTile(value: it.value, title: Text(it.said))],
          ),
        ),
      ),
    ],
  );
}
