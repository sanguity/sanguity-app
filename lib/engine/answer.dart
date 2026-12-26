/// Reading what the engine answered.
library;

import 'engine.dart';

typedef Json = Map<String, Object?>;

/// An answer that isn't as the app knows it is said as any other fault of the app's.
T readAnswer<T>(Object? answer, T Function(Json) as) {
  try {
    return as((answer as Map).cast<String, Object?>());
  } on TypeError {
    throw EngineRefused(200, brokeSaid);
  } on ArgumentError {
    throw EngineRefused(200, brokeSaid);
  } on FormatException {
    throw EngineRefused(200, brokeSaid);
  }
}

/// What can be null in an answer, but is always in it: one without it isn't as the app knows it.
T? orNone<T extends Object>(Json it, String key) =>
    it.containsKey(key) ? it[key] as T? : throw FormatException('Without $key');

/// A sentence that an engine may leave out, or leave empty: null then, so that nothing stands for it on the screen.
String? wordsOrNone(Object? said) {
  final words = said as String?;
  return words == null || words.trim().isEmpty ? null : words;
}

/// Each of a list in an answer, for [readAnswer]'s reader.
List<T> readAll<T>(Object? list, T Function(Json) as) => [
  for (final one in list as List) as((one as Map).cast<String, Object?>()),
];

/// What an answer to a change says of the schedules and doses it moved, stopped or started, a sentence each. It's left out
/// where there's nothing to say.
List<String> notesIn(Json it) =>
    it['notes'] == null ? const [] : [...readAll(it['notes'], (one) => wordsOrNone(one['said'])).nonNulls];

/// What a request came to that didn't work.
class Failure {
  Failure(Object error)
    : said = switch (error) {
        EngineRefused(:final said) || EngineFailed(:final said) => said,
        _ => brokeSaid,
      },
      status = error is EngineRefused ? error.status : null,
      refused = error is EngineRefused && error.status >= 400 && error.status < 500,
      isGone = error is EngineRefused && error.status == 404,
      busy = error is EngineRefused && error.answer['busy'] == true,
      damaged = error is EngineRefused && error.answer['damaged'] == true,
      answer = error is EngineRefused ? error.answer : const {};

  /// For the person to read.
  final String said;

  /// The engine's number for it (HTTP's); null: it gave no answer.
  final int? status;

  /// Whether the engine said no, so that nothing was done. Otherwise nobody knows: it may have been done.
  final bool refused;

  /// Whether it's certain that nothing was done: also where the phone has no room, which the engine says before it does anything
  /// or once all of it is taken back.
  bool get notDone => refused || status == 507;

  /// What was asked for isn't there, or not any more.
  final bool isGone;

  /// Whether the same may work when it's asked for again. Otherwise the app doesn't ask again by itself.
  final bool busy;

  /// Whether this person's records can't be put together any more, whatever is asked of them.
  final bool damaged;

  /// Whether the engine's no stands: not while it's only busy, nor where something went wrong.
  bool get isFinal => isGone || status == 409 && !busy;

  /// All of a refusal: it can tell what's there now.
  final Map<Object?, Object?> answer;
}
