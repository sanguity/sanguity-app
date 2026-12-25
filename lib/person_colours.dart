import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Which colour each person on the phone has, so that whose records show is seen at once. As long as there are no more people
/// than colours, no two have the same; and it stays theirs, whoever else comes or goes. The file has their numbers, never a
/// name, as it isn't encrypted.
class PersonColours extends ChangeNotifier {
  PersonColours(this._file);
  final File _file;
  late Map<int, int> _by = _read();

  /// So many there are (Look.people).
  static const many = 6;

  /// The place of the colour among those.
  int of(int person) => _by[person] ?? (person - 1) % many;

  /// These people are here now: each new one gets the first colour that fewest have.
  void keep(Iterable<int> people) {
    final now = {for (final person in people) person: ?_by[person]};
    for (final person in people) {
      if (now.containsKey(person)) continue;
      int have(int colour) => now.values.where((it) => it == colour).length;
      final fewest = [for (var colour = 0; colour < many; colour++) have(colour)].reduce(math.min);
      now[person] = [for (var colour = 0; colour < many; colour++) colour].firstWhere((it) => have(it) == fewest);
    }
    if (now.length == _by.length && now.entries.every((it) => _by[it.key] == it.value)) return;
    _by = now;
    notifyListeners();
    try {
      // Whole or not at all. At once: it's a few bytes
      File('${_file.path}.new')
        ..writeAsStringSync(jsonEncode({for (final MapEntry(:key, :value) in now.entries) '$key': value}), flush: true)
        ..renameSync(_file.path);
    } on FileSystemException {
      return; // it counts until the app ends
    }
  }

  Map<int, int> _read() {
    try {
      if (jsonDecode(_file.readAsStringSync()) case final Map<String, Object?> all) {
        return {
          for (final MapEntry(:key, :value) in all.entries)
            if (value is int && value >= 0 && value < many) int.parse(key): value,
        };
      }
    } catch (_) {} // none yet, or damaged
    return const {};
  }
}

/// Around the whole app, as pages over the tabs show whose they are too.
class PersonColoursScope extends InheritedNotifier<PersonColours> {
  const PersonColoursScope(PersonColours colours, {super.key, required super.child}) : super(notifier: colours);

  static int of(BuildContext context, int person) =>
      context.dependOnInheritedWidgetOfExactType<PersonColoursScope>()?.notifier!.of(person) ??
      (person - 1) % PersonColours.many;
}
