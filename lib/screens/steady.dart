import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../doses.dart' show justNow;

/// How long a place is remembered. Not longer: whoever ticks one dose after another aims anew at each, and would lose taps they meant.
final _soon = justNow ~/ 2;

/// Around a list whose rows can move by themselves: words come and go, at a row or above the list, and so do whole cards. A tap
/// just after that was meant for what the finger was over before. So a [Placed] button takes none within [_soon] of another
/// one having been in that place, whatever moved them. Where it was there itself all the time, it takes it.
///
/// What a person scrolls moves nothing under their finger that they don't know of. A screen reader's tap is of a button, not of a
/// place, and always counts.
class Steady extends StatefulWidget {
  const Steady({super.key, required this.child});
  final Widget child;

  @override
  State<Steady> createState() => _SteadyState();
}

typedef _Places = Map<Object, Rect>;

class _SteadyState extends State<Steady> {
  final _all = <_PlacedState>{};
  final _before = <_Places, Timer>{}; // where they were until just now
  _Places? _now; // null: there was none yet
  ScrollPosition? _position;
  double _pixels = 0, _scrolled = 0;
  ({double least, double most})? _ends;

  /// Places are those on the page: lines can come above the whole list. The page itself comes in without moving anything on it.
  RenderBox get _page => (Scaffold.maybeOf(context)?.context ?? context).findRenderObject()! as RenderBox;

  void _add(_PlacedState one) {
    _all.add(one);
    if (_now != null) return;
    _now = const {};
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _now = _look();
      _watch();
    });
  }

  /// After each frame there is; it asks for none.
  void _watch() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final was = _now!, now = _look();
    if (!_same(was, now)) {
      _now = now;
      _before[was] = Timer(_soon, () => _before.remove(was));
    }
    _watch();
  });

  static bool _same(_Places one, _Places other) =>
      one.length == other.length &&
      one.entries.every((it) {
        final its = other[it.key];
        return its != null &&
            (its.topLeft - it.value.topLeft).distance < .5 &&
            (its.bottom - it.value.bottom).abs() < .5;
      });

  _Places _look() {
    final around = _page;
    _follow(_all.isEmpty ? null : Scrollable.maybeOf(_all.first.context)?.position);
    return {
      for (final one in _all)
        if (one.context.findRenderObject() case final RenderBox box when box.attached && box.hasSize)
          one.widget.id: (box.localToGlobal(Offset.zero, ancestor: around) & box.size).translate(0, _scrolled),
    };
  }

  /// Adds up what was scrolled. Not where the list has only become shorter, so that its end came up.
  void _follow(ScrollPosition? position) {
    if (position == null || !position.hasPixels || !position.hasContentDimensions) return;
    final ends = (least: position.minScrollExtent, most: position.maxScrollExtent);
    if (position == _position && (ends == _ends || position.isScrollingNotifier.value)) {
      _scrolled += position.pixels - _pixels;
    }
    _position = position;
    _pixels = position.pixels;
    _ends = ends;
  }

  bool _takes(Object id, Offset global) {
    final at = _page.globalToLocal(global).translate(0, _scrolled);
    final top = _now?[Placed.list]?.top;
    return _before.keys.every((were) {
      final its = were[id];
      if (its == null) return false;
      if (its.contains(at)) return true;
      final hadOther = were.entries.any((it) => it.key != Placed.list && it.value.contains(at));
      // All of the list moved: there can have been anything, such as the OK of a note
      return !hadOther && top != null && ((were[Placed.list]?.top ?? double.infinity) - top).abs() < .5;
    });
  }

  @override
  void dispose() {
    for (final timer in _before.values) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A button in a [Steady] list, by an [id] that no other there has; or the [list] itself.
class Placed extends StatefulWidget {
  const Placed(this.id, {super.key, required this.child});
  static const list = #list;
  final Object id;
  final Widget child;

  @override
  State<Placed> createState() => _PlacedState();
}

class _PlacedState extends State<Placed> {
  late final _steady = context.findAncestorStateOfType<_SteadyState>();

  @override
  void initState() {
    super.initState();
    _steady?._add(this);
  }

  @override
  void dispose() {
    _steady?._all.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Gate((global) => widget.id == Placed.list || (_steady?._takes(widget.id, global) ?? true), child: widget.child);
}

class _Gate extends SingleChildRenderObjectWidget {
  const _Gate(this.takes, {super.child});
  final bool Function(Offset global) takes;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGate(takes);
  @override
  void updateRenderObject(BuildContext context, _RenderGate renderObject) => renderObject.takes = takes;
}

class _RenderGate extends RenderProxyBox {
  _RenderGate(this.takes);
  bool Function(Offset global) takes;

  /// What isn't taken goes to nothing behind it either.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    return !takes(localToGlobal(position)) || super.hitTest(result, position: position);
  }
}
