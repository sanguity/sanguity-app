import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

/// Of a page that's scrolled, for when its parts change by what the person did there: the part they were at stays where it
/// is on the screen. It's put right as the page is laid out, so it's never drawn elsewhere.
class SamePlace extends ScrollController {
  List<(RenderObject, double)> _were = const []; // the first that's still there counts

  /// Before the parts change: keep the one named [id] where it is, or, if it goes, the next one after it, else before it.
  void keep(Map<String, GlobalKey> parts, String id) {
    final all = [
      for (final MapEntry(key: id, value: key) in parts.entries)
        if (key.currentContext?.findRenderObject() case final box?)
          if (_topOf(box) case final top?) (id, box, top),
    ]..sort((one, other) => one.$3.compareTo(other.$3));
    final at = all.indexWhere((it) => it.$1 == id);
    _were = at < 0
        ? const []
        : [
            for (final (_, box, top) in [...all.skip(at), ...all.take(at).toList().reversed]) (box, top),
          ];
  }

  /// From the top of all the parts.
  static double? _topOf(RenderObject box) =>
      box.attached ? RenderAbstractViewport.maybeOf(box)?.getOffsetToReveal(box, 0, rect: Rect.zero).offset : null;

  double _moved() {
    final were = _were;
    _were = const [];
    for (final (box, top) in were) {
      if (_topOf(box) case final now?) return now - top;
    }
    return 0;
  }

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _Position(this, physics: physics, context: context, oldPosition: oldPosition);
}

class _Position extends ScrollPositionWithSingleContext {
  _Position(this._place, {required super.physics, required super.context, super.oldPosition});
  final SamePlace _place;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final moved = _place._moved();
    if (moved != 0 && hasPixels) correctPixels((pixels + moved).clamp(minScrollExtent, maxScrollExtent));
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
