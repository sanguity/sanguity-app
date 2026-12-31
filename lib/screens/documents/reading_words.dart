import 'dart:async';

import '../../documents.dart';
import '../../engine/answer.dart';
import '../../shown.dart';

/// Of how many documents the engine still reads the words, asked for again and again until there are none: that's the engine's
/// answer for the person, not for one document, as opening a document is written down each time.
class ReadingWords extends Shown<({String? said})> {
  ReadingWords(super.lock, this._documents, {this.isSeen});
  final Documents _documents;

  /// Whether the page it's for shows: else it isn't asked for by itself. null: always.
  final bool Function()? isSeen;
  static const every = Duration(seconds: 5);
  Timer? _next;

  @override
  Future<({String? said})> ask() async => (said: await _documents.reading());

  @override
  void put(({String? said})? now, Failure? broken) {
    _next?.cancel();
    // (while it's locked an answer isn't taken, and it's asked for again once it's open)
    _next = now?.said == null
        ? null
        : Timer(every, () {
            if (isSeen?.call() ?? true) unawaited(again());
          });
    if (this.now != now) super.put(now, broken);
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }
}
