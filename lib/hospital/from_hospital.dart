/// What a hospital's records lack, in words: what it didn't give, and what couldn't be had.
library;

import 'fetching.dart' show Fetched;

/// Where records came from, if that wasn't a file somebody picked: what the hospital is called, and what of it didn't come.
typedef FromHospital = ({String hospital, Fetched fetched});

const _lists = ['allergies', 'medicines'];

/// Where the hospital didn't give allergies or medicines. It belongs on the page itself, never only under Details: an empty list
/// would be read as "no allergies". Null where both came.
String? emptyListsSaid(FromHospital from) {
  final missing = [
    for (final one in _lists)
      if (from.fetched.refused.contains(one)) one,
  ];
  if (missing.isEmpty) return null;
  final (list, all) = missing.length == 1 ? ('list', 'it') : ('lists', 'them');
  return "${from.hospital} didn't give its $list of ${missing.join(' and ')}, or not all of $all. "
      "That none show here doesn't mean that there are none.";
}

/// That [refused] of its kinds weren't given; [hospital] can be "It".
String refusedSaid(String hospital, List<String> refused) =>
    "$hospital didn't give these, or not all of them: ${refused.join(', ')}.";

/// What didn't come, a line for each, for Details.
List<String> missingIn(String hospital, Fetched fetched) {
  final (files: _, :refused, :skipped, :papersLeft, :namesLeft) = fetched;
  return [
    if (refused.isNotEmpty) refusedSaid(hospital, refused),
    if (skipped == 1) "1 record was left out, as it isn't marked as this patient's.",
    if (skipped > 1) "$skipped records were left out, as they aren't marked as this patient's.",
    if (papersLeft > 0) "$papersLeft paper${papersLeft == 1 ? '' : 's'} couldn't be fetched.",
    if (namesLeft == 1) "1 doctor, place or medicine has only the name that's in the record.",
    if (namesLeft > 1) "$namesLeft doctors, places or medicines have only the name that's in the record.",
  ];
}
