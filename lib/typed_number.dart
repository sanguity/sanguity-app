import 'package:flutter/services.dart' show TextInputType;

/// Numbers as a person types them, where a region may write 3.5 as 3,5.
///
/// A keyboard with the point and the comma, whatever the phone's region: an iPhone's own one for decimals has only the
/// region's sign, and only a number that may be negative gets the one with both.
const numberKeyboard = TextInputType.numberWithOptions(signed: true, decimal: true);

final _plain = RegExp(r'^[-+]?(\d+\.?\d*|\.\d+)$');
final _oneComma = RegExp(r'^[-+]?\d*,\d+$');
final _twoWays = RegExp(r'^([-+]?)(\d*),(\d{3})$');

/// The number, with a comma for its decimals too. null: it's none, or could be another one ([twoWaysSaid]).
num? typedNumber(String typed) {
  var it = typed.trim();
  if (_twoWays.hasMatch(it)) return null;
  if (_oneComma.hasMatch(it)) it = it.replaceFirst(',', '.');
  final number = _plain.hasMatch(it) ? num.tryParse(it) : null;
  return number != null && number.isFinite ? number : null;
}

/// Why it isn't taken, with what to type instead, where its comma may be for the decimals or for the thousands: 1,500. It's
/// never guessed. null: that isn't what's wrong with it.
String? twoWaysSaid(String typed) {
  final it = typed.trim(), parts = _twoWays.firstMatch(it);
  if (parts == null) return null;
  final sign = parts[1]!, whole = parts[2]!, last = parts[3]!;
  final decimals = last.replaceFirst(RegExp(r'0+$'), '');
  final small = '$sign${whole.isEmpty ? '0' : whole}${decimals.isEmpty ? '' : '.$decimals'}';
  if (whole.isEmpty || whole.startsWith('0')) return "“$it” can't be read for sure. Type $small.";
  return '“$it” can be read two ways. Type $sign$whole$last, or $small.';
}
