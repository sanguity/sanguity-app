import 'engine/answer.dart' show Failure;

/// Whether what somebody sent to be saved may be saved. It's a state of its own, never worked out from what's shown: it begins
/// as something is sent, and ends only once it's known what became of that.
class MaySave {
  final _of = <Object>{}; // what was sent, and nobody knows whether it's saved
  bool _isOnItsWay = false;
  String? _said;

  /// Whether it may be saved, also as it's on its way: then nothing says that it isn't.
  bool get holds => _isOnItsWay || isUnknown;

  /// Whether something ended without anyone knowing what became of it.
  bool get isUnknown => _of.isNotEmpty;

  /// What was said of that. It stays in sight as long as nobody knows, whatever else is said.
  String? get said => _said;

  /// That, and what else there is to say. The same isn't said twice.
  Set<String> and(String? other) => {?_said, ?other};

  /// Whether [what] is something else than what may be saved, so that there may be two once it's sent.
  bool isAnother(Object what) => isUnknown && !_of.contains(what);

  void sends() => _isOnItsWay = true;

  /// It's not on its way any more, or was never sent.
  void ends() => _isOnItsWay = false;

  /// What came of [what]; without a [failure] it's saved. A refusal is only about this one: one before it may be saved all the
  /// same. [said] stands for the failure's own words.
  void ended(Object what, Failure? failure, {String? said, bool? isKnown}) {
    ends();
    if (failure == null) return known();
    if (!(isKnown ?? failure.notDone)) unknown(what, said ?? failure.said);
  }

  void unknown(Object what, String said) {
    _of.add(what);
    _said = said;
  }

  /// The records showed what became of [what], or of all of it.
  void known([Object? what]) {
    what == null ? _of.clear() : _of.remove(what);
    if (_of.isEmpty) _said = null;
  }
}
