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

/// Each of a list in an answer, for [readAnswer]'s reader.
List<T> readAll<T>(Object? list, T Function(Json) as) => [
  for (final one in list as List) as((one as Map).cast<String, Object?>()),
];

/// What a request came to that didn't work.
class Failure {
  Failure(Object error)
    : said = switch (error) {
        EngineRefused(:final said) || EngineFailed(:final said) => said,
        _ => brokeSaid,
      },
      refused = error is EngineRefused && error.status >= 400 && error.status < 500,
      busy = error is EngineRefused && error.answer['busy'] == true,
      damaged = error is EngineRefused && error.answer['damaged'] == true,
      answer = error is EngineRefused ? error.answer : const {};

  /// For the person to read.
  final String said;

  /// Whether the engine said no, so that nothing was done. Otherwise nobody knows: it may have been done.
  final bool refused;

  /// Whether the same may work when it's asked for again. Otherwise the app doesn't ask again by itself.
  final bool busy;

  /// Whether this person's records can't be put together any more, whatever is asked of them.
  final bool damaged;

  /// All of a refusal: it can tell what's there now.
  final Map<Object?, Object?> answer;
}
