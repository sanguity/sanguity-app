import 'package:material_ui/material_ui.dart';

import '../look.dart';

/// Words after a number that are no unit of it: "Nov 2, 2026 with no end", "1 of 9".
const _others = 'a|an|and|are|at|by|for|from|has|have|in|is|isn|no|of|on|or|to|until|was|were|with';

/// A number and the word after it, which can be its unit, with a space between them.
final _unit = RegExp('(?<=[\\d½¼¾]) (?=[\\p{L}%°]{1,10}(?!\\p{L}))(?!(?:$_others)(?!\\p{L}))', unicode: true);

/// A slash in a unit or a strength after its number, "4 g/dL", "5/325", or in a unit by itself, "mg/dL". Not the one in
/// "12.5 mg/100 mg": the two are too long for one line with large letters, and would be torn in a worse place.
final _slash = RegExp(
  r'(?:(?<=[\d½¼¾])/(?=[\p{L}\d]{1,5}(?![\p{L}\d]))'
  r'|(?<=[\d½¼¾] ?\p{L}{1,5})/(?=(?:\d{0,2}\p{L}{1,5}|\d{1,2})(?![\p{L}\d]))'
  r'|(?<=(?<!\p{L})(?:[mµunpk]?(?:g|mol|IU|U|Eq)|mL))/(?=(?:[dmµ]?L|k?g|h|min)(?![\p{L}\d])))',
  unicode: true,
);

/// The line in a range: "11.7–15.5".
final _to = RegExp(r'(?<=\d)–(?=\d)');

/// [said] with nothing broken off a value: not "10" at a line's end and "mg" on the next, nor "g/" and "dL".
String whole(String said) => said.replaceAll(_slash, '/\u2060').replaceAll(_to, '–\u2060').replaceAll(_unit, '\u00a0');

/// Text that can have a value in it, which stays on one line where that has room for it: "8,769 records" would be torn within
/// the word. It's read out, and found, as it was said.
class Whole extends Text {
  const Whole(super.data, {super.key, super.style, super.textAlign});

  static final _parts = RegExp('[^ \n]*[\u00a0\u2060][^ \n]*');

  @override
  Widget build(BuildContext context) {
    final said = data!, joined = whole(said);
    if (joined == said) return super.build(context);
    final its = DefaultTextStyle.of(context).style.merge(style);
    final drawn = joined.replaceAllMapped(_parts, (it) {
      final part = it[0]!;
      return Look.fits(context, part, its, edges: 4) ? part : part.replaceAll('\u00a0', ' ');
    });
    return Text(drawn, style: style, textAlign: textAlign, semanticsLabel: said).build(context);
  }
}
