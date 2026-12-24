import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../../lock/lock.dart';
import '../../look.dart';
import '../../scanning.dart';

/// A scanned page as it's seen now, in [height] or in its own shape. The app's own camera took it a moment ago, so it's
/// decoded here; nothing of it stays in memory once the app is locked.
class PagePhoto extends StatelessWidget {
  const PagePhoto(this.page, {super.key, required this.lock, required this.said});
  final ScannedPage page;
  final Lock lock;

  /// For a screen reader; null: what's around it says it.
  final String? said;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: page.look.width / page.look.height,
    child: ColoredBox(
      color: Look.paper,
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) => lock.state != LockState.open
            ? const SizedBox.expand()
            : LayoutBuilder(
                builder: (context, space) => Image(
                  image: ResizeImage(
                    _Photo(page),
                    width: (space.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil(),
                    policy: ResizeImagePolicy.fit,
                  ),
                  fit: BoxFit.contain,
                  semanticLabel: said,
                  excludeFromSemantics: said == null,
                  errorBuilder: (context, _, _) =>
                      Center(child: Text("This page can't be shown.", style: Look.onPaperOf(context))),
                ),
              ),
      ),
    ),
  );
}

/// Takes every page's picture out of memory.
void forgetPhotos() => PaintingBinding.instance.imageCache
  ..clear()
  ..clearLiveImages();

/// By the page and how it's turned, not by its file's name: another scan's page has the same one.
class _Photo extends ImageProvider<_Photo> {
  _Photo(this.page) : _turns = page.look.turns;
  final ScannedPage page;
  final int _turns;

  @override
  Future<_Photo> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Photo key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decoded(decode), scale: 1);

  Future<ui.Codec> _decoded(ImageDecoderCallback decode) async =>
      decode(await ui.ImmutableBuffer.fromUint8List(page.read()));

  @override
  bool operator ==(Object other) => other is _Photo && identical(other.page, page) && other._turns == _turns;
  @override
  int get hashCode => Object.hash(page, _turns);
}
