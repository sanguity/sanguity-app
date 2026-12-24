/// The camera as the app's own page for scanning uses it, on Android; an iPhone has a page of its own (Phone.scanPages).
library;

import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../log.dart';
import 'phone.dart';

abstract interface class PageCamera {
  /// Asks the person for the camera, if the phone hasn't yet, and starts it. [CameraOff] when it isn't to be used, and
  /// [PhoneFailed] for anything else.
  Future<void> start();

  /// What it sees, all of it, with [over] on it in the same size. Once it has started.
  Widget preview(Widget over);

  /// Its light, on or off. [PhoneFailed] where there's none.
  Future<void> light({required bool on});

  /// Takes a picture: its file, which is whoever's that asked. [PhoneFailed] when that didn't work.
  Future<String> take();

  /// Lets go of it, also while it still starts.
  Future<void> stop();
}

/// Right on what Android's camera package does, as pubspec.yaml says.
class RealPageCamera implements PageCamera {
  /// The package has one camera for the whole app, and closing it closes whichever is on: so each waits for the last one's end.
  static Future<void> _lastClosed = Future.value();

  final _held = ValueNotifier(DeviceOrientation.portraitUp);
  StreamSubscription<DeviceOrientationChangedEvent>? _turns;
  Future<void>? _starting;
  int? _id;
  double _shape = 1; // its width by its height, with the phone on its side
  bool _stopped = false;

  static CameraPlatform get _android => CameraPlatform.instance;

  @override
  Future<void> start() => _starting = _start(_lastClosed);

  Future<void> _start(Future<void> lastClosed) async {
    try {
      await lastClosed;
      if (_stopped) return;
      final all = await _android.availableCameras();
      final back = all.where((it) => it.lensDirection == CameraLensDirection.back).firstOrNull ?? all.firstOrNull;
      if (back == null) throw PhoneFailed(noCameraSaid);
      if (_stopped) return;
      _turns = _android.onDeviceOrientationChanged().listen((it) => _held.value = it.orientation);
      // Without sound, or the phone would be asked for its microphone too
      const how = MediaSettings(resolutionPreset: ResolutionPreset.max, enableAudio: false);
      final id = _id = await _android.createCameraWithSettings(back, how);
      if (_stopped) return;
      final ready = _android.onCameraInitialized(id).first;
      await _android.initializeCamera(id);
      final its = await ready;
      _shape = its.previewWidth / its.previewHeight;
      if (!_stopped) await _android.setFlashMode(id, FlashMode.off); // it would shine back from the paper
    } on PhoneFailed {
      rethrow;
    } catch (e, stack) {
      if (_stopped) return; // that's why
      if (e is CameraException && e.code.startsWith('CameraAccess')) throw CameraOff();
      logBroke('the camera', e, stack);
      throw PhoneFailed(cameraSaid);
    }
  }

  @override
  Widget preview(Widget over) => ValueListenableBuilder(
    valueListenable: _held,
    builder: (context, held, over) {
      // The package turns its picture back by as much, as it counts on this
      final turns = switch (held) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeRight => 1,
        DeviceOrientation.portraitDown => 2,
        DeviceOrientation.landscapeLeft => 3,
      };
      return AspectRatio(
        aspectRatio: turns.isOdd ? _shape : 1 / _shape,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RotatedBox(quarterTurns: turns, child: _android.buildPreview(_id!)),
            over!,
          ],
        ),
      );
    },
    child: over,
  );

  @override
  Future<void> light({required bool on}) async {
    final id = _id!;
    var broke = false;
    // The package doesn't throw where there's none: it only tells of it here
    final errors = _android.onCameraError(id).listen((_) => broke = true);
    try {
      await _android.setFlashMode(id, on ? FlashMode.torch : FlashMode.off);
      await Future<void>(() {}); // so that it's heard
      if (broke && on) await _android.setFlashMode(id, FlashMode.off); // or the package goes on thinking it's lit
    } catch (_) {
      broke = true;
    } finally {
      unawaited(errors.cancel());
    }
    if (broke) throw PhoneFailed(noLightSaid);
  }

  @override
  Future<String> take() async {
    try {
      return (await _android.takePicture(_id!)).path;
    } catch (e, stack) {
      logBroke('a picture', e, stack);
      throw PhoneFailed(photoSaid);
    }
  }

  @override
  Future<void> stop() {
    if (_stopped) return _lastClosed;
    _stopped = true;
    return _starting == null ? Future.value() : _lastClosed = _close();
  }

  Future<void> _close() async {
    try {
      await _starting;
    } catch (_) {} // whoever started it knows
    unawaited(_turns?.cancel());
    try {
      if (_id case final id?) await _android.dispose(id);
    } catch (_) {} // it was gone already
  }
}
