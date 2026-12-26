/// What the app logs of what goes wrong: the kind of error and the lines of code it went through, never its words, which can
/// hold a name, a value or a path. The scripts for simulated phones show these lines when a run fails.
library;

import 'package:flutter/foundation.dart';

/// One line. [what] is the app's own words for it.
void logBroke(String what, Object error, StackTrace stack) =>
    debugPrint('sanguity: $what: ${error.runtimeType}${_through(stack)}');

/// As [logBroke], where nothing was thrown: from where it was called.
void logHere(String what) => debugPrint('sanguity: $what${_through(StackTrace.current)}');

/// From here on what nobody caught, in Flutter's drawing or anywhere else, is logged as [logBroke] does. Without this all of the
/// error's words are.
void logAllThatBreaks() {
  FlutterError.onError = (broken) => logBroke('a screen broke', broken.exception, broken.stack ?? StackTrace.empty);
  PlatformDispatcher.instance.onError = (error, stack) {
    logBroke('something broke', error, stack);
    return true;
  };
}

/// The innermost first, without this file's own and those of a limit (running.dart). Only a package's lines: a test's own, for one, come with the path of its file.
String _through(StackTrace stack) {
  final lines = RegExp(r'\((package:[\w./]+:\d+)(?::\d+)?\)')
      .allMatches('$stack')
      .map((line) => line[1]!)
      .where((line) => !line.startsWith(RegExp('package:sanguity_app/(log|running).dart')))
      .take(8);
  return lines.isEmpty ? '' : ', at ${lines.join(' < ')}';
}
