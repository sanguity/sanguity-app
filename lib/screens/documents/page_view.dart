import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show BoxHitTestResult, PipelineOwner, RenderAbstractViewport, RenderImage, RenderProxyBox;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../../documents.dart';
import '../../engine/answer.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../page_picture.dart';
import '../page.dart';

/// What stays of a document's pages while they're away from the screen: how large each is shown, and its shape.
class PageLooks {
  static const _sheet = 1.414; // of paper, until one is known
  final _zooms = <int, double>{}, _shapes = <int, double>{};

  double zoomOf(int n) => _zooms[n] ?? 1;

  /// Its height to its width of 1: until it's known, as the first one that is.
  double shapeOf(int n) => _shapes[n] ?? _shapes.values.firstOrNull ?? _sheet;
}

/// One page of a document, as wide as there's room or larger. Its picture is asked for once it's near the screen, and let go
/// when it isn't, when another page of the app is over it, and at the lock.
class PageOnPaper extends StatefulWidget {
  const PageOnPaper({
    super.key,
    required this.id,
    required this.title,
    required this.n,
    required this.of,
    required this.width,
    required this.looks,
    required this.documents,
    required this.lock,
    required this.scroll,
    this.drew,
    this.isGone,
  });

  /// The document's.
  final String id, title;

  /// Which page, from 1, and of how many; null: nobody knows.
  final int n;
  final int? of;
  final double width;
  final PageLooks looks;
  final Documents documents;
  final Lock lock;

  /// The page's that this is in.
  final ScrollController scroll;

  /// Told once it's drawn.
  final void Function(int n)? drew;

  /// Told, instead of it being said here, if the engine has no such page.
  final VoidCallback? isGone;

  @override
  State<PageOnPaper> createState() => _PageOnPaperState();
}

class _PageOnPaperState extends State<PageOnPaper> {
  static const _largest = 4.0;
  final _drawn = GlobalKey(), _paper = GlobalKey();
  final _sideways = ScrollController(keepScrollOffset: false);
  ui.Image? _picture;
  int _asked = 0; // the width that was asked for last; 0: nothing is there or on its way
  int _question = 0; // another number, and an answer on its way isn't wanted any more
  String? _said; // in its place
  bool _tries = false;
  bool _isOnTop = false;

  double get _zoom => widget.looks.zoomOf(widget.n);

  @override
  void initState() {
    super.initState();
    widget.lock.addListener(_locks);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Not under another page of the app, nor under the lock
    _isOnTop = TickerMode.valuesOf(context).enabled;
    _isOnTop ? _ask() : _drop();
  }

  @override
  void didUpdateWidget(PageOnPaper old) {
    super.didUpdateWidget(old);
    if (widget.width != old.width) _ask();
  }

  @override
  void dispose() {
    widget.lock.removeListener(_locks);
    _drop();
    _sideways.dispose();
    super.dispose();
  }

  void _locks() {
    if (widget.lock.state != LockState.open) {
      _drop();
      setState(() {});
    } else if (_isOnTop) {
      _ask();
    }
  }

  /// At once: behind another app nothing is drawn, so the last picture would stay with what's drawn until the return.
  void _drop() {
    _question++;
    _asked = 0;
    final drawn = _drawn.currentContext?.findRenderObject();
    if (drawn is RenderImage) drawn.image = null;
    _picture?.dispose();
    _picture = null;
  }

  /// For one as wide as it's shown, unless that's there or on its way. A sharper one takes the place of the one there.
  void _ask() {
    if (!_isOnTop || widget.lock.state != LockState.open || _said != null) return;
    final width = pixelsFor(widget.width, MediaQuery.devicePixelRatioOf(context), _zoom);
    if (width <= _asked) return;
    _asked = width;
    unawaited(_fetch(++_question, width));
  }

  Future<void> _fetch(int question, int width) async {
    bool isWanted() => mounted && question == _question;
    ui.Image? picture;
    String? said;
    var tries = false, isGone = false;
    try {
      picture = await widget.documents.turns.take(
        isWanted,
        // (decoded within its turn, so that there's never more than one picture's bytes)
        () async => decodePage(await widget.documents.page(widget.id, widget.n, width: width), asked: width),
      );
    } on FormatException {
      said = notShownSaid;
      tries = true;
    } catch (error) {
      final failure = Failure(error);
      said = failure.said;
      tries = !failure.isFinal;
      isGone = failure.isGone;
    }
    if (!isWanted()) return picture?.dispose();
    if (picture == null && _picture != null) return; // the one there is good enough
    if (isGone && widget.isGone != null) return widget.isGone!();
    setState(() {
      _said = said;
      _tries = tries;
      if (picture == null) return;
      _picture?.dispose();
      _picture = picture;
      widget.looks._shapes[widget.n] = picture.height / picture.width;
    });
    if (picture != null) widget.drew?.call(widget.n);
  }

  void _tryAgain() {
    setState(() => _said = null);
    _asked = 0;
    _ask();
  }

  /// Makes it [zoom] times as wide as the screen has room. What was at [from] on the screen, at the time of [then], is at
  /// [to] after it; null: its top stays where it is.
  void _show(double zoom, {Offset? to, _Place? then}) {
    zoom = zoom.clamp(1, _largest);
    then ??= _placeOf(to);
    setState(() => widget.looks._zooms[widget.n] = zoom);
    if (then == null) return;
    if (_sideways.hasClients) {
      final at = _sideways.position;
      final x = then.part.dx * widget.width * zoom - ((to?.dx ?? then.left + widget.width / 2) - then.left);
      at.correctBy(math.max(0, x) - at.pixels);
    }
    if (to == null || !widget.scroll.hasClients) return;
    final at = widget.scroll.position, height = widget.width * widget.looks.shapeOf(widget.n);
    at.correctBy(math.max(0, then.scrolled + then.top + then.part.dy * height * zoom - to.dy) - at.pixels);
  }

  /// Where the paper is now, and which part of the page is at [it] on the screen: from 0 to 1, across and down.
  _Place? _placeOf(Offset? it) {
    final box = _paper.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !widget.scroll.hasClients) return null;
    final corner = box.localToGlobal(Offset.zero),
        size = Size(widget.width, widget.width * widget.looks.shapeOf(widget.n));
    final across = _sideways.hasClients ? _sideways.position.pixels : 0.0;
    final at = it ?? corner + Offset(widget.width / 2, 0);
    return (
      left: corner.dx,
      top: corner.dy,
      scrolled: widget.scroll.position.pixels,
      part: Offset((at.dx - corner.dx + across) / (size.width * _zoom), (at.dy - corner.dy) / (size.height * _zoom)),
    );
  }

  /// What's in the middle of the screen stays there, once the page's top is off it.
  void _step(double by) {
    final paper = _paper.currentContext?.findRenderObject();
    final screen = widget.scroll.position.context.storageContext.findRenderObject();
    Offset? middle;
    if (paper is RenderBox && screen is RenderBox) {
      final its = paper.localToGlobal(Offset.zero) & paper.size, seen = screen.localToGlobal(Offset.zero) & screen.size;
      if (its.top < seen.top) middle = Offset(its.center.dx, math.min(seen.center.dy, its.bottom));
    }
    _show(_zoom + by, to: middle);
    _ask();
  }

  _Place? _pinched; // where it was as two fingers came down, and how large
  double _zoomThen = 1;
  Offset _tapped = Offset.zero;

  void _starts(ScaleStartDetails it) {
    if (it.pointerCount < 2) return;
    _pinched = _placeOf(it.focalPoint);
    _zoomThen = _zoom;
  }

  void _pinches(ScaleUpdateDetails it) {
    final then = _pinched;
    if (then != null && it.pointerCount > 1) _show(_zoomThen * it.scale, to: it.focalPoint, then: then);
  }

  void _pinchEnds(ScaleEndDetails _) {
    if (_pinched == null) return;
    _pinched = null;
    _ask(); // not at each step on the way
  }

  void _tapsTwice() {
    _show(_zoom > 1 ? 1 : 2, to: _tapped);
    _ask();
  }

  String get _name => widget.of == null ? 'Page ${widget.n}' : 'Page ${widget.n} of ${widget.of}';

  @override
  Widget build(BuildContext context) {
    final picture = _picture, said = _said;
    return Padding(
      padding: EdgeInsets.only(top: widget.n == 1 ? 0 : Look.gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        verticalDirection: VerticalDirection.up, // the row comes last, so that it's over the paper
        children: [
          if (said != null)
            Group(child: _tries ? Broken(said, tryAgain: _tryAgain) : Said(said))
          else
            KeyedSubtree(key: _paper, child: picture == null ? _blank() : _larger(picture)),
          _InSight(
            scroll: widget.scroll,
            within: said == null ? _height : 0,
            child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: _bar(context)),
          ),
        ],
      ),
    );
  }

  /// Its number, and what makes it larger and smaller.
  Widget _bar(BuildContext context) {
    final picture = _picture;
    return Row(
      children: [
        Expanded(
          // (the picture says it too)
          child: ExcludeSemantics(
            excluding: picture != null,
            child: Text(_name, style: Theme.of(context).textTheme.bodySmall),
          ),
        ),
        if (picture != null) ...[
          if (_zoom > 1)
            IconButton(
              onPressed: () => _step(-1),
              tooltip: 'Make page ${widget.n} smaller',
              icon: const LucideIcon(Lucide.minus),
            ),
          IconButton(
            onPressed: _zoom < _largest ? () => _step(1) : null,
            tooltip: 'Make page ${widget.n} larger',
            icon: const LucideIcon(Lucide.plus),
          ),
        ] else
          const SizedBox(height: 48), // as high as with them
      ],
    );
  }

  double get _height => widget.width * _zoom * widget.looks.shapeOf(widget.n);

  Widget _blank() => ColoredBox(
    color: Look.paper,
    child: SizedBox(
      height: _height,
      // Nothing that moves: there may be several
      child: Center(child: Text('Loading', style: Look.onPaperOf(context))),
    ),
  );

  Widget _larger(ui.Image picture) => RawGestureDetector(
    gestures: {
      _Pinch: GestureRecognizerFactoryWithHandlers<_Pinch>(
        _Pinch.new,
        (it) => it
          ..onStart = _starts
          ..onUpdate = _pinches
          ..onEnd = _pinchEnds,
      ),
    },
    child: GestureDetector(
      excludeFromSemantics: true, // the buttons do it too
      onDoubleTapDown: (it) => _tapped = it.globalPosition,
      onDoubleTap: _tapsTwice,
      child: SingleChildScrollView(
        controller: _sideways,
        scrollDirection: Axis.horizontal,
        physics: _zoom > 1 ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
        child: Semantics(
          image: true,
          label: '$_name, ${widget.title}',
          child: ColoredBox(
            color: Look.paper,
            child: SizedBox(
              width: widget.width * _zoom,
              height: _height,
              child: RawImage(key: _drawn, image: picture, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Keeps [child] in sight at the screen's top while what's below it, [within] high, is scrolled past.
class _InSight extends SingleChildRenderObjectWidget {
  const _InSight({required this.scroll, required this.within, required super.child});
  final ScrollController scroll;
  final double within;

  @override
  _RenderInSight createRenderObject(BuildContext context) => _RenderInSight(scroll, within);

  @override
  void updateRenderObject(BuildContext context, _RenderInSight it) => it.sets(scroll, within);
}

class _RenderInSight extends RenderProxyBox {
  _RenderInSight(this._scroll, this._within);
  ScrollController _scroll;
  double _within;

  void sets(ScrollController scroll, double within) {
    if (attached && scroll != _scroll) {
      _scroll.removeListener(_scrolled);
      scroll.addListener(_scrolled);
    }
    _scroll = scroll;
    _within = within;
    _scrolled();
  }

  void _scrolled() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll.addListener(_scrolled);
  }

  @override
  void detach() {
    _scroll.removeListener(_scrolled);
    super.detach();
  }

  /// How far down it's moved.
  Offset get _by {
    final screen = RenderAbstractViewport.maybeOf(this);
    if (screen == null) return Offset.zero;
    return Offset(0, (-localToGlobal(Offset.zero, ancestor: screen).dy).clamp(0, _within));
  }

  @override
  void paint(PaintingContext context, Offset offset) => super.paint(context, offset + _by);

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final by = _by;
    transform.translateByDouble(by.dx, by.dy, 0, 1);
  }

  /// Not within its own box alone: it's drawn beside that.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: _by,
    position: position,
    hitTest: (result, position) => child?.hitTest(result, position: position) ?? false,
  );
}

typedef _Place = ({double left, double top, double scrolled, Offset part});

/// Two fingers, and never one: that scrolls. The second takes both from whatever else would have them.
class _Pinch extends ScaleGestureRecognizer {
  _Pinch() {
    gestureSettings = const DeviceGestureSettings(touchSlop: double.maxFinite / 4);
  }
  final _down = <int>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _down.add(event.pointer);
    if (_down.length > 1) resolve(GestureDisposition.accepted);
  }

  @override
  void stopTrackingPointer(int pointer) {
    _down.remove(pointer);
    super.stopTrackingPointer(pointer);
  }
}
