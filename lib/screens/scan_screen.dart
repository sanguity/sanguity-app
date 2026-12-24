import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../phone/page_camera.dart';
import '../phone/phone.dart';
import '../scanning.dart';
import 'adding/page_photo.dart';
import 'page.dart';

/// The camera, with a frame to hold a paper in: one page after the other, or one again. It ends with what the phone said if it
/// can't be used, and else with null. The camera is on only while the app is open and in front.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.scan, required this.camera, required this.lock, this.again});
  final Scan scan;
  final PageCamera Function() camera;
  final Lock lock;

  /// The page to take again; null: more pages.
  final ScannedPage? again;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  PageCamera? _camera; // from its start to its stop
  bool _isOn = false, _takes = false, _hasLight = false;
  String? _said;

  Scan get _scan => widget.scan;

  @override
  void initState() {
    super.initState();
    widget.lock.addListener(_look);
    _look();
  }

  @override
  void dispose() {
    widget.lock.removeListener(_look);
    unawaited(_camera?.stop());
    super.dispose();
  }

  void _look() {
    if (widget.lock.state == LockState.open) {
      if (_camera == null) unawaited(_start());
    } else if (_camera case final camera?) {
      _camera = null;
      _isOn = _hasLight = false;
      unawaited(camera.stop());
      forgetPhotos();
      setState(() {});
    }
  }

  Future<void> _start() async {
    final camera = _camera = widget.camera();
    try {
      await camera.start();
      if (camera == _camera && mounted) setState(() => _isOn = true);
    } on PhoneFailed catch (e) {
      if (camera == _camera && mounted) _end(e);
    }
  }

  void _end([PhoneFailed? why]) {
    final route = ModalRoute.of(context);
    route?.isCurrent ?? false ? Navigator.pop(context, why) : setState(() => _said = why?.said);
  }

  Future<void> _light() async {
    final camera = _camera;
    if (camera == null || !_isOn) return;
    final on = !_hasLight;
    try {
      await camera.light(on: on);
      if (camera == _camera && mounted) setState(() => _hasLight = on);
    } on PhoneFailed catch (e) {
      if (mounted) setState(() => _said = e.said);
    }
  }

  /// [seen] is how large the camera's picture is here, and [frame] where in it.
  Future<void> _take(Size seen, Rect frame) async {
    final camera = _camera;
    if (_takes || !_isOn || camera == null) return;
    setState(() {
      _takes = true;
      _said = null;
    });
    String? said;
    try {
      final String photo;
      try {
        photo = await camera.take();
      } on PhoneFailed catch (e) {
        throw await _scan.noPhoto(e);
      }
      await _scan.take(photo, seen: seen, frame: frame, at: widget.again);
    } on PhoneFailed catch (e) {
      said = e.said;
    }
    if (!mounted) return;
    setState(() {
      _takes = false;
      // (a lock in the middle stops the camera, which is no fault to tell of)
      _said = camera == _camera ? said : null;
    });
    if (said != null) return;
    if (widget.again != null || _scan.isFull) return _end();
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        'Page ${_scan.pages.length} is there',
        Directionality.of(context),
      ),
    );
  }

  String get _name => switch (widget.again) {
    null => 'Take photo, page ${_scan.pages.length + 1}',
    final again => 'Take photo, page ${_scan.pages.indexOf(again) + 1}',
  };

  Size _seen = Size.zero;
  Rect _frame = Rect.zero;

  Widget _over() => LayoutBuilder(
    builder: (context, space) {
      _seen = space.biggest;
      final at = _framed(_seen);
      _frame = Rect.fromLTRB(
        at.left / _seen.width,
        at.top / _seen.height,
        at.right / _seen.width,
        at.bottom / _seen.height,
      );
      return CustomPaint(painter: _Frame(at));
    },
  );

  /// A sheet of paper, as large as it fits with some room around it.
  static Rect _framed(Size seen) {
    const sheet = 1.414, room = .92;
    final width = math.min(seen.width, seen.height / sheet) * room;
    return Rect.fromCenter(center: seen.center(Offset.zero), width: width, height: width * sheet);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Look.dark.theme, // it's the picture that's to be seen
    child: Builder(
      builder: (context) => Named(
        widget.again == null ? 'Scan a page' : 'Take the page again',
        child: Scaffold(
          body: SafeArea(
            child: ListenableBuilder(
              listenable: _scan,
              builder: (context, _) => LayoutBuilder(
                builder: (context, space) {
                  final isWide = space.maxWidth > space.maxHeight;
                  final parts = [
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(child: Center(child: _isOn ? _camera!.preview(_over()) : const Waiting())),
                          _words(),
                        ],
                      ),
                    ),
                    if (isWide)
                      SizedBox(
                        width: 160,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [_bar(isWide), _last(), _shutter(), _done()],
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(Look.edge, 4, Look.edge, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Align(alignment: AlignmentDirectional.centerStart, child: _last()),
                            ),
                            _shutter(),
                            Expanded(
                              child: Align(alignment: AlignmentDirectional.centerEnd, child: _done()),
                            ),
                          ],
                        ),
                      ),
                  ];
                  return isWide
                      ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts)
                      : Column(children: [_bar(isWide), ...parts]);
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _bar(bool isWide) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, Look.edge, 4),
    child: Row(
      children: [
        BackArrow(() => Navigator.maybePop(context)),
        const Spacer(),
        IconButton(
          onPressed: _isOn ? () => unawaited(_light()) : null,
          tooltip: _hasLight ? 'Turn the light off' : 'Turn the light on',
          isSelected: _hasLight,
          style: IconButton.styleFrom(backgroundColor: _hasLight ? Look.dark.fill : null),
          icon: LucideIcon(Lucide.flashlight, color: _hasLight ? Look.dark.onFill : Look.dark.ink),
        ),
      ],
    ),
  );

  Widget _words() => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 4),
    child: Semantics(
      liveRegion: _said != null,
      child: Text(_said ?? 'Hold the page inside the frame', textAlign: TextAlign.center),
    ),
  );

  Widget _last() => switch (_scan.pages.lastOrNull) {
    final last? when widget.again == null => SizedBox(
      height: 56,
      child: ClipRRect(
        borderRadius: Look.boxCorner,
        child: PagePhoto(last, lock: widget.lock, said: _count(_scan.pages.length)),
      ),
    ),
    _ => const SizedBox(width: 48, height: 56),
  };

  static String _count(int n) => n == 1 ? '1 page' : '$n pages';

  Widget _shutter() => Semantics(
    button: true,
    enabled: _isOn && !_takes,
    label: _name,
    onTap: _isOn && !_takes ? _shoot : null,
    child: ExcludeSemantics(
      child: SizedBox.square(
        dimension: 72,
        child: FilledButton(
          onPressed: _isOn && !_takes ? _shoot : null,
          style: FilledButton.styleFrom(
            shape: CircleBorder(side: BorderSide(color: Look.dark.field, width: 3)),
            padding: EdgeInsets.zero,
          ),
          child: LucideIcon(Lucide.camera, color: _isOn && !_takes ? Look.dark.onFill : Look.dark.muted),
        ),
      ),
    ),
  );

  void _shoot() => unawaited(_take(_seen, _frame));

  Widget _done() => widget.again != null || _scan.pages.isEmpty
      ? const SizedBox.shrink()
      : TextButton(onPressed: _takes ? null : _end, child: const Text('Done', maxLines: 1, softWrap: false));
}

class _Frame extends CustomPainter {
  _Frame(this.at);
  final Rect at;

  @override
  void paint(Canvas canvas, Size size) {
    final around = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(at);
    canvas
      ..drawPath(around, Paint()..color = Look.light.scrim)
      ..drawRect(
        at,
        Paint()
          ..color = Look.paper
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_Frame old) => at != old.at;
}
