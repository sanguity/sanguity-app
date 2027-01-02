/// What a hospital says of whose records they are: how that's shown, and whether it's somebody who is here already.
library;

import 'package:flutter/foundation.dart' show listEquals;

/// What isn't to be seen in a line of text: controls, other kinds of line ends, and marks that turn the writing around.
final _unseen = RegExp('[\\x00-\\x1f\\x7f-\\x9f\u061c\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f\ufeff]');

/// [said] by a hospital, as one short line: what it calls itself, or a person, can be anything.
String oneLine(String said, {int most = 120}) {
  final line = said.replaceAll(_unseen, ' ').split(RegExp(r'\s+')).where((word) => word.isNotEmpty).join(' ');
  if (line.length <= most) return line;
  final letters = StringBuffer();
  for (final rune in line.runes) {
    final letter = String.fromCharCode(rune);
    if (letters.length + letter.length > most - 1) break;
    letters.write(letter);
  }
  return '${letters.toString().trimRight()}…';
}

/// What somebody is greeted by: the first of their given names. Empty where there's none.
String firstNameOf(String name) {
  final parts = oneLine(name).split(',').map((part) => part.trim()).toList();
  final given = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : parts.first; // "Lopez, Camila Maria"
  final words = given.split(' ').where((word) => word.isNotEmpty);
  // (a title or an initial isn't one, unless there's nothing else)
  return words.where((word) => !word.endsWith('.')).firstOrNull ?? words.firstOrNull ?? '';
}

Set<String> _wordsOf(String name) => {
  for (final word in oneLine(name).toLowerCase().split(RegExp(r'[\s,.]+')))
    if (word.isNotEmpty) word,
};

/// Whether these are one whole name: the same words, whatever their order, case and commas.
bool isSameName(String one, String other) {
  List<String> words(String name) =>
      oneLine(name).toLowerCase().split(RegExp(r'[\s,]+')).where((word) => word.isNotEmpty).toList()..sort();
  final its = words(one), others = words(other);
  return its.isNotEmpty && listEquals(its, others);
}

/// Whether both are there, and the same.
bool isSameDay(DateTime? one, DateTime? other) =>
    one != null && other != null && one.year == other.year && one.month == other.month && one.day == other.day;

/// Whether the person here, by their [name] and birth date, may well be the one the hospital means: the name here has to have their
/// first name, and no word that isn't in theirs. They're asked about all the same, as twins can have a first name together.
bool maybeSamePerson({
  required String name,
  required DateTime? born,
  required String atHospital,
  required DateTime? bornAtHospital,
}) {
  if (!isSameDay(born, bornAtHospital)) return false;
  final first = firstNameOf(atHospital).toLowerCase(), here = _wordsOf(name);
  return first.isNotEmpty && here.contains(first) && _wordsOf(atHospital).containsAll(here);
}
