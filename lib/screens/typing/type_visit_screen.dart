import 'package:material_ui/material_ui.dart';

import '../../opening.dart' show Profile;
import '../../typing.dart';
import '../meds/form.dart' show asksToSaveAgain;
import 'type_form.dart';

/// A visit, typed in.
class TypeVisitScreen extends StatefulWidget {
  const TypeVisitScreen({super.key, required this.profile, required this.kit});
  final Profile profile;
  final TypeKit kit;

  @override
  State<TypeVisitScreen> createState() => _TypeVisitScreenState();
}

class _TypeVisitScreenState extends ReadBackState<TypeVisitScreen> {
  /// By the engine's names, each with what it's called here.
  static const _labels = {
    'title': 'What it was for',
    'who': 'Who it was with',
    'where': 'Where',
    'dx': 'Diagnosis',
    'note': 'Note',
  };
  final _texts = {for (final field in _labels.keys) field: TextEditingController()};
  final _keys = {for (final field in _labels.keys) field: GlobalKey()};

  @override
  TypeKit get kit => widget.kit;
  @override
  Profile get profile => widget.profile;
  @override
  String get kind => 'visit';
  @override
  String get title => 'Type in a visit';
  @override
  Future<bool> savesAgain(BuildContext context) => asksToSaveAgain(context, 'in the Timeline');
  @override
  String get those => 'it';
  @override
  Json get fields => {for (final MapEntry(:key, :value) in _texts.entries) key: value.text};
  @override
  bool get hasAny => _texts.values.any((it) => it.text.isNotEmpty);
  @override
  GlobalKey? at(String field, Object? row) => _keys[field];

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  @override
  List<Widget> parts(TypeForm form) => [
    const Text(emptySaid),
    for (final MapEntry(key: field, value: label) in _labels.entries)
      TypeField(
        key: _keys[field],
        label: label,
        text: _texts[field]!,
        changed: typedIn,
        wrong: wrong(field),
        saysAll: saysAll,
        isLong: field == 'note',
      ),
  ];
}
