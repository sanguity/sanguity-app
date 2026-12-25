/// A text of the records can come out of a file, with characters in it that nobody sees and that turn the letters after them
/// round: "1.5" would be drawn as "5.1". The engine leaves them out where it knows of them. Here they go from every answer, so
/// that what's drawn is the text as it's written.
///
/// What the app sends back stays as it came, or the engine wouldn't know it again. Where such a text is drawn, as in a form,
/// it's to go through [asWritten] there; a field for it is a `CameField` (screens/came_field.dart).
library;

final _turns = RegExp('[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// [text] without them. Right-to-left letters stay.
String asWritten(String text) => text.replaceAll(_turns, '');

/// The engine's names for things, and a password, which has to open what it closed.
const _names = {'id', 'key', 'ref', 'mark', 'next', 'page', 'picked', 'password'};

/// What a form starts with, or is told by, whole, with what it's in: null where that makes no difference.
const _sentBack = {
  (null, 'was'),
  (null, 'times'), // of a schedule's line, with their units
  (null, 'usual'),
  (null, 'yours'), // the person's labs, to type a result of
  ('own', 'fields'), // a medication of the person's own
  ('fields', 'value'), // the profile's
  ('fields', 'labs'),
  ('options', 'value'),
};

/// An answer, just read, as the app takes it; it's changed itself.
Object? answerAsWritten(Object? it, [String? key]) {
  switch (it) {
    case final String text:
      return _names.contains(key) ? text : asWritten(text);
    case final List<Object?> all:
      for (var i = 0; i < all.length; i++) {
        all[i] = answerAsWritten(all[i], key);
      }
    case final Map<String, Object?> all:
      all.updateAll(
        (name, its) =>
            _sentBack.contains((null, name)) || _sentBack.contains((key, name)) ? its : answerAsWritten(its, name),
      );
  }
  return it;
}
