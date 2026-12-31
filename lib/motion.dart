/// How the app moves: the one place with its times. Nothing moves where the phone is set to have less of it.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';

abstract final class Motion {
  /// What answers a finger, a page that comes over another, and a chart that's drawn.
  static const quick = Duration(milliseconds: 180),
      page = Duration(milliseconds: 420),
      chart = Duration(milliseconds: 800);

  /// Fast at first, and then slower for long.
  static const curve = Cubic(.22, .9, .26, 1);

  /// Android says it in one way ("Remove animations"), an iPhone in another ("Reduce Motion").
  static bool isOff(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) || MediaQuery.reduceMotionOf(context);

  static Duration of(BuildContext context, Duration time) => isOff(context) ? Duration.zero : time;

  /// Felt in the hand: something was ticked.
  static Future<void> tick() => _felt(HapticFeedback.lightImpact);

  /// The same, a little longer: all of it is done.
  static Future<void> done() => _felt(HapticFeedback.successNotification);

  static Future<void> _felt(Future<void> Function() it) async {
    try {
      await it();
    } on PlatformException catch (_) {
      // Nothing hangs on it
    }
  }

  /// How a page comes over another.
  static const pages = PageTransitionsTheme(
    builders: {TargetPlatform.android: _AndroidPages(), TargetPlatform.iOS: _ApplePages()},
  );
}

/// Flutter's own for an iPhone, with the swipe from the edge. With less motion a page only follows the finger.
class _ApplePages extends PageTransitionsBuilder {
  const _ApplePages();

  static final _its = const PageTransitionsTheme().builders[TargetPlatform.iOS]!;

  @override
  Duration get transitionDuration => _its.transitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final moves = route.popGestureInProgress || !Motion.isOff(context);
    return _GoneAtOnce(
      !moves,
      animation,
      child: _its.buildTransitions(
        route,
        context,
        moves ? animation : kAlwaysCompleteAnimation,
        moves ? secondaryAnimation : kAlwaysDismissedAnimation,
        child,
      ),
    );
  }
}

/// Slides, and shows what's under a page while a finger goes back, which is Flutter's own part of it.
class _AndroidPages extends PageTransitionsBuilder {
  const _AndroidPages();

  @override
  Duration get transitionDuration => Motion.page;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final held = route.popGestureInProgress, isOff = Motion.isOff(context);
    return _GoneAtOnce(
      !held && isOff,
      animation,
      child: _Slide(
        isOn: !held && !isOff,
        comes: animation,
        goes: secondaryAnimation,
        // Around the page all the time, as it's what hears that finger; it stands still but for then. Within what slides, as it
        // takes the taps of the place it's in
        child: const PredictiveBackPageTransitionsBuilder().buildTransitions(
          route,
          context,
          held ? animation : kAlwaysCompleteAnimation,
          held ? secondaryAnimation : kAlwaysDismissedAnimation,
          child,
        ),
      ),
    );
  }
}

/// A page that doesn't move out would stand there until its time is over: where nothing may move ([isOff]) it goes first.
class _GoneAtOnce extends StatelessWidget {
  const _GoneAtOnce(this.isOff, this.animation, {required this.child});
  final bool isOff;
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Offstage(offstage: isOff && animation.status == AnimationStatus.reverse, child: child);
}

class _Slide extends StatefulWidget {
  const _Slide({required this.isOn, required this.comes, required this.goes, required this.child});
  final bool isOn;

  /// Of this page, and of one that comes over it.
  final Animation<double> comes, goes;
  final Widget child;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> {
  static final _in = Tween(begin: const Offset(1, 0), end: Offset.zero);
  static final _aside = Tween(begin: Offset.zero, end: const Offset(-.22, 0));
  static final _dims = DecorationTween(
    begin: const BoxDecoration(color: Look.notDimmed),
    end: const BoxDecoration(color: Look.dimmed),
  );
  late CurvedAnimation _comes, _goes;

  @override
  void initState() {
    super.initState();
    _curve();
  }

  void _curve() {
    CurvedAnimation of(Animation<double> it) =>
        CurvedAnimation(parent: it, curve: Motion.curve, reverseCurve: Motion.curve.flipped);
    _comes = of(widget.comes);
    _goes = of(widget.goes);
  }

  void _end() {
    _comes.dispose();
    _goes.dispose();
  }

  @override
  void didUpdateWidget(_Slide old) {
    super.didUpdateWidget(old);
    if (widget.comes == old.comes && widget.goes == old.goes) return;
    _end();
    _curve();
  }

  @override
  void dispose() {
    _end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double> comes = widget.isOn ? _comes : kAlwaysCompleteAnimation;
    final Animation<double> goes = widget.isOn ? _goes : kAlwaysDismissedAnimation;
    final direction = Directionality.of(context);
    return SlideTransition(
      position: _in.animate(comes),
      textDirection: direction,
      child: SlideTransition(
        position: _aside.animate(goes),
        textDirection: direction,
        child: DecoratedBoxTransition(
          position: DecorationPosition.foreground,
          decoration: _dims.animate(goes),
          child: widget.child,
        ),
      ),
    );
  }
}
