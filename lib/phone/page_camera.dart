/// The camera as the app's own page for scanning uses it, on Android; an iPhone has a page of its own (Phone.scanPages).
library;

import 'package:camera/camera.dart';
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

class RealPageCamera implements PageCamera {
  CameraController? _camera;
  bool _stopped = false;

  @override
  Future<void> start() async {
    try {
      final all = await availableCameras();
      final back = all.where((it) => it.lensDirection == CameraLensDirection.back).firstOrNull ?? all.firstOrNull;
      if (back == null) throw PhoneFailed(noCameraSaid);
      if (_stopped) return;
      // Without sound, or the phone would be asked for its microphone too
      final camera = _camera = CameraController(back, ResolutionPreset.max, enableAudio: false);
      await camera.initialize();
      if (!_stopped) await camera.setFlashMode(FlashMode.off); // it would shine back from the paper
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
  Widget preview(Widget over) => CameraPreview(_camera!, child: over);

  @override
  Future<void> light({required bool on}) async {
    try {
      await _camera!.setFlashMode(on ? FlashMode.torch : FlashMode.off);
    } catch (_) {
      throw PhoneFailed(noLightSaid);
    }
  }

  @override
  Future<String> take() async {
    try {
      return (await _camera!.takePicture()).path;
    } catch (e, stack) {
      logBroke('a picture', e, stack);
      throw PhoneFailed(photoSaid);
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    try {
      await _camera?.dispose();
    } catch (_) {} // it was gone already
  }
}
