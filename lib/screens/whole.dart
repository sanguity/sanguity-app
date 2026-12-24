import 'package:material_ui/material_ui.dart';

/// Words after a number that are no unit of it: "Nov 2, 2026 with no end", "1 of 9".
const _others = 'a|an|and|are|at|by|for|from|has|have|in|is|isn|no|of|on|or|to|until|was|were|with';

/// A number and the word after it, which can be its unit, with a space between them.
final _unit = RegExp('(?<=[\\d½¼¾]) (?=[\\p{L}%°]{1,10}(?!\\p{L}))(?!(?:$_others)(?!\\p{L}))', unicode: true);

/// A slash in a unit or a strength after its number: "4 g/dL", "5/325".
final _slash = RegExp(r'(?<=[\d½¼¾] ?\p{L}{0,5})/(?=[\p{L}\d]{1,5}(?![\p{L}\d]))', unicode: true);

/// [said] with nothing broken off a value: not "10" at a line's end and "mg" on the next, nor "g/" and "dL".
String whole(String said) => said.replaceAll(_slash, '/\u2060').replaceAll(_unit, '\u00a0');

/// Text that can have a value in it, which stays on one line. It's read out, and found, as it was said.
class Whole extends Text {
  const Whole(super.data, {super.key, super.style, super.textAlign});

  @override
  Widget build(BuildContext context) {
    final said = data!, drawn = whole(said);
    if (drawn == said) return super.build(context);
    return Text(drawn, style: style, textAlign: textAlign, semanticsLabel: said).build(context);
  }
}
