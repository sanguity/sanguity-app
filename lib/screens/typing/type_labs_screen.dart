import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../engine/as_written.dart';
import '../../look.dart';
import '../../opening.dart' show Profile;
import '../../typed_number.dart';
import '../../typing.dart';
import '../came_field.dart';
import '../meds/form.dart' show areTheySure, asksToSaveAgain;
import '../page.dart';
import '../whole.dart';
import 'type_form.dart';

/// The results on one paper, typed in.
class TypeLabsScreen extends StatefulWidget {
  const TypeLabsScreen({super.key, required this.profile, required this.kit});
  final Profile profile;
  final TypeKit kit;

  @override
  State<TypeLabsScreen> createState() => _TypeLabsScreenState();
}

/// One result's fields, by the engine's names.
class _Result {
  static const names = ['test', 'value', 'unit', 'low', 'high'];
  final texts = {for (final name in names) name: CameField()};
  final keys = {for (final name in names) name: GlobalKey()};
  final test = FocusNode(), value = FocusNode();

  /// Whether the result is typed in letters, as "Negative" is.
  bool inLetters = false;

  Json get now => {for (final MapEntry(:key, :value) in texts.entries) key: value.sends};
  bool get hasAny => texts.values.any((it) => it.text.isNotEmpty);

  void dispose() {
    for (final text in texts.values) {
      text.dispose();
    }
    test.dispose();
    value.dispose();
  }
}

class _TypeLabsScreenState extends ReadBackState<TypeLabsScreen> {
  final _lab = TextEditingController(), _labAt = GlobalKey();
  final _results = [_Result()];
  late _Result _at = _results.first; // where they were last: only that one offers units

  @override
  TypeKit get kit => widget.kit;
  @override
  Profile get profile => widget.profile;
  @override
  String get kind => 'labs';
  @override
  String get title => 'Type in results';
  @override
  Future<bool> savesAgain(BuildContext context) => asksToSaveAgain(context, 'in Labs', many: true);
  @override
  String get those => 'them';
  @override
  Json get fields => {
    'lab': _lab.text,
    'rows': [for (final it in _results) it.now],
  };
  @override
  bool get hasAny => _lab.text.isNotEmpty || _results.any((it) => it.hasAny);
  @override
  List<Object> get rows => _results;
  @override
  GlobalKey? at(String field, Object? row) => row is _Result
      ? row.keys[field]
      : field == 'lab'
      ? _labAt
      : null;

  @override
  void dispose() {
    _lab.dispose();
    for (final it in _results) {
      it.dispose();
    }
    super.dispose();
  }

  void _add() {
    typedIn(() => _results.add(_at = _Result()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _at.test.requestFocus();
    });
  }

  Future<void> _remove(_Result it) async {
    if (it.hasAny) {
      final title = 'Remove result ${_results.indexOf(it) + 1}?';
      final sure = await areTheySure(context, title: title, about: 'What you typed in it goes too.', yes: 'Remove');
      if (!sure || !mounted || !_results.contains(it)) return;
    }
    typedIn(() {
      _results.remove(it);
      if (_at == it) _at = _results.last;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => it.dispose()); // its fields are gone by then
  }

  @override
  List<Widget> parts(TypeForm form) => [
    TypeField(
      key: _labAt,
      label: 'Laboratory (optional)',
      text: _lab,
      changed: typedIn,
      wrong: wrong('lab'),
      saysAll: saysAll,
    ),
    for (final (index, it) in _results.indexed)
      Focus(
        key: ObjectKey(it),
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (has) {
          if (has && _at != it && _results.contains(it)) setState(() => _at = it);
        },
        child: _ResultCard(
          it,
          number: index + 1,
          form: form,
          isAt: _at == it,
          remove: _results.length > 1 ? () => unawaited(_remove(it)) : null,
          changed: typedIn,
          wrong: (field) => wrong(field, it),
          saysAll: saysAll,
        ),
      ),
    OutlinedButton(onPressed: _add, child: const Text('Add another result')),
  ];
}

class _ResultCard extends StatefulWidget {
  const _ResultCard(
    this.it, {
    required this.number,
    required this.form,
    required this.isAt,
    required this.remove,
    required this.changed,
    required this.wrong,
    required this.saysAll,
  });
  final _Result it;

  /// Its place on the page, from 1, as the engine counts them too.
  final int number;
  final TypeForm form;
  final bool isAt;

  /// null: it's the only one.
  final VoidCallback? remove;
  final VoidCallback changed;
  final String? Function(String field) wrong;
  final bool saysAll;

  @override
  State<_ResultCard> createState() => _ResultCardState();
}

class _ResultCardState extends State<_ResultCard> {
  /// So many labs are offered at once, and so many units at first.
  static const _labsShown = 5, _unitsShown = 8;
  bool _allUnits = false;

  _Result get _it => widget.it;

  @override
  void initState() {
    super.initState();
    _it.test.addListener(_moved);
  }

  @override
  void dispose() {
    _it.test.removeListener(_moved);
    super.dispose();
  }

  void _moved() => setState(() {});

  static String _plain(String name) => asWritten(name).trim().toLowerCase();

  /// Theirs that's called what's typed.
  KnownLab? get _known {
    final typed = _plain(_it.texts['test']!.text);
    return widget.form.yours.where((lab) => _plain(lab.name) == typed).firstOrNull;
  }

  /// The labs with the letters typed so far: theirs first, and those that begin with them.
  List<KnownLab> get _found {
    final typed = _plain(_it.texts['test']!.text);
    if (typed.isEmpty || !_it.test.hasFocus) return const [];
    final all = [
      ...widget.form.yours,
      for (final name in widget.form.labs) (name: name, unit: '', hint: null),
    ].where((lab) => _plain(lab.name).contains(typed)).toList();
    if (all.any((lab) => _plain(lab.name) == typed)) return const [];
    bool begins(KnownLab lab) => _plain(lab.name).startsWith(typed);
    return [...all.where(begins), ...all.where((lab) => !begins(lab))].take(_labsShown).toList();
  }

  void _take(KnownLab lab) {
    _it.texts['test']!.put(lab.name);
    widget.changed();
    _it.value.requestFocus();
  }

  void _setUnit(String unit) {
    _it.texts['unit']!.put(unit);
    widget.changed();
  }

  Widget _field(
    String field,
    String label, {
    TextInputType keyboard = TextInputType.text,
    FocusNode? focus,
    Widget? end,
  }) => TypeField(
    key: _it.keys[field],
    label: label,
    spoken: '$label, number ${widget.number}',
    text: _it.texts[field]!,
    focus: focus,
    changed: widget.changed,
    wrong: widget.wrong(field),
    saysAll: widget.saysAll,
    keyboard: keyboard,
    end: end,
  );

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall, known = _known, found = _found, n = widget.number;
    return Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Look.gap,
        children: [
          Row(
            children: [
              Expanded(child: Heading('Result $n', small: true)),
              if (widget.remove case final remove?)
                TextButton(
                  onPressed: remove,
                  child: Text('Remove', semanticsLabel: 'Remove result $n'),
                ),
            ],
          ),
          _field('test', 'Test', focus: _it.test),
          if (found.isNotEmpty)
            Column(
              children: [
                for (final lab in found)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Whole(asWritten(lab.name)),
                    subtitle: lab.hint == null ? null : Whole(asWritten(lab.hint!)),
                    onTap: () => _take(lab),
                  ),
              ],
            ),
          if (known?.hint case final hint?) Whole(asWritten(hint), style: small),
          _field(
            'value',
            'Result',
            focus: _it.value,
            keyboard: _it.inLetters ? TextInputType.text : numberKeyboard,
            end: TextButton(
              onPressed: () => setState(() => _it.inLetters = !_it.inLetters),
              child: Text(
                _it.inLetters ? '123' : 'ABC',
                semanticsLabel: '${_it.inLetters ? 'Type numbers' : 'Type letters'}, number $n',
              ),
            ),
          ),
          _field('unit', 'Unit'),
          if (widget.isAt) _units(known?.unit ?? ''),
          Text('The normal range on the paper, if it has one', style: small),
          _ends(context),
        ],
      ),
    );
  }

  /// To be tapped instead of typed: a keyboard has no µ. [last] is how their last report wrote it.
  Widget _units(String last) {
    final all = {if (last.isNotEmpty) last, ...widget.form.units}, now = _it.texts['unit']!.text.trim();
    return Wrap(
      spacing: 8,
      children: [
        for (final unit in _allUnits ? all : all.take(_unitsShown))
          ChoiceChip(
            label: Text(asWritten(unit)),
            selected: asWritten(unit) == now,
            onSelected: (on) => _setUnit(on ? unit : ''),
          ),
        if (!_allUnits) ActionChip(label: const Text('More units'), onPressed: () => setState(() => _allUnits = true)),
      ],
    );
  }

  Widget _ends(BuildContext context) {
    final low = _field('low', 'Low end', keyboard: numberKeyboard);
    final high = _field('high', 'High end', keyboard: numberKeyboard);
    return MediaQuery.textScalerOf(context).scale(10) > 10 * sqrt2
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: Look.gap, children: [low, high])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Look.gap,
            children: [
              Expanded(child: low),
              Expanded(child: high),
            ],
          );
  }
}
