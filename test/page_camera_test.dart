import 'dart:async';
import 'dart:io';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/phone/page_camera.dart';
import 'package:sanguity_app/phone/phone.dart';

const _front = CameraDescription(name: '1', lensDirection: CameraLensDirection.front, sensorOrientation: 270);
const _back = CameraDescription(name: '0', lensDirection: CameraLensDirection.back, sensorOrientation: 90);

/// Android's camera, as its package plays it to the app. There's one for the whole app, as there: [on] is what it has open.
class _Android extends CameraPlatform {
  List<CameraDescription> cameras = [_front, _back];
  final did = <String>[];
  MediaSettings? asked;
  Exception? refuses, noPhoto, noStart;
  bool noTorch = false;
  Completer<void>? asking;
  int made = 0;
  int? on;

  final _ready = StreamController<CameraInitializedEvent>.broadcast();
  final _broke = StreamController<CameraErrorEvent>.broadcast();
  final turned = StreamController<DeviceOrientationChangedEvent>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async => cameras;

  @override
  Future<int> createCameraWithSettings(CameraDescription camera, MediaSettings? settings) async {
    did.add('make ${camera.name}');
    asked = settings;
    await asking?.future;
    if (refuses case final why?) throw why;
    return ++made;
  }

  @override
  Future<void> initializeCamera(int cameraId, {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) async {
    if (noStart case final why?) throw why;
    on = cameraId;
    _ready.add(CameraInitializedEvent(cameraId, 1600, 1200, ExposureMode.auto, true, FocusMode.auto, true));
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) => _ready.stream;

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => _broke.stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() => turned.stream;

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    did.add(mode.name);
    // It doesn't throw then, and only tells of it
    if (noTorch && mode == FlashMode.torch) _broke.add(CameraErrorEvent(cameraId, 'No flash unit'));
  }

  @override
  Future<XFile> takePicture(int cameraId) async {
    if (noPhoto case final why?) throw why;
    return XFile('/cache/CAP1.jpg');
  }

  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand(key: Key('seen'));

  @override
  Future<void> dispose(int cameraId) async {
    did.add('close $cameraId');
    on = null; // whichever it was
  }
}

void main() {
  late _Android android;
  setUp(() => CameraPlatform.instance = android = _Android());

  Matcher says(String words) => throwsA(isA<PhoneFailed>().having((it) => it.said, 'said', words));

  test("the camera at the back starts, sharp, without sound and with its light off", () async {
    await RealPageCamera().start();
    expect(android.did, ['make 0', 'off']);
    expect(android.asked!.enableAudio, isFalse);
    expect(android.asked!.resolutionPreset, ResolutionPreset.max);
  });

  test("a phone with none at the back takes the one it has, and one with none says so", () async {
    android.cameras = [_front];
    await RealPageCamera().start();
    expect(android.did.first, 'make 1');
    android.cameras = [];
    await expectLater(RealPageCamera().start(), says(noCameraSaid));
  });

  test("a camera that isn't to be used is told apart from one that doesn't start", () async {
    android.refuses = CameraException('CameraAccessDenied', 'Camera access permission was denied.');
    await expectLater(RealPageCamera().start(), throwsA(isA<CameraOff>()));
    android.refuses = CameraException('CameraPermissionsRequestOngoing', '');
    await expectLater(RealPageCamera().start(), says(cameraSaid));
    android.refuses = null;
    android.noStart = PlatformException(code: 'IllegalStateException');
    await expectLater(RealPageCamera().start(), says(cameraSaid));
  });

  test("one stopped while Android still asks for it never goes on, and the next waits until it's closed", () async {
    final asking = android.asking = Completer();
    final first = RealPageCamera(), next = RealPageCamera();
    final starts = first.start();
    await pumpEventQueue();
    final stops = first.stop();
    final again = next.start();
    await pumpEventQueue();
    expect(android.did, ['make 0'], reason: 'the next asks nothing meanwhile');
    asking.complete();
    await Future.wait([starts, stops, again]);
    expect(android.did, ['make 0', 'close 1', 'make 0', 'off']);
    expect(android.on, 2);
  });

  test("one that failed is closed too, and keeps no other from starting", () async {
    android.noStart = PlatformException(code: 'IllegalStateException');
    final first = RealPageCamera();
    await expectLater(first.start(), says(cameraSaid));
    await first.stop();
    expect(android.did.last, 'close 1');
    android.noStart = null;
    await RealPageCamera().start();
    expect(android.on, 2);
  });

  test("one never started has nothing to close, and one stopped before its start doesn't start", () async {
    final camera = RealPageCamera();
    await camera.stop();
    await camera.start();
    expect(android.did, isEmpty);
  });

  test("its light, and a phone without one, which can be asked again", () async {
    final camera = RealPageCamera();
    await camera.start();
    await camera.light(on: true);
    await camera.light(on: false);
    expect(android.did.skip(1), ['off', 'torch', 'off']);
    android.noTorch = true;
    await expectLater(camera.light(on: true), says(noLightSaid));
    expect(android.did.last, 'off', reason: 'or its package takes it for on, and says nothing the next time');
    await expectLater(camera.light(on: true), says(noLightSaid));
  });

  test("a photo's file, and a photo that failed", () async {
    final camera = RealPageCamera();
    await camera.start();
    expect(await camera.take(), '/cache/CAP1.jpg');
    android.noPhoto = PlatformException(code: 'ImageCaptureException');
    await expectLater(camera.take(), says(photoSaid));
  });

  testWidgets("what it sees has its shape however the phone is held, turned as its package counts on", (tester) async {
    final camera = RealPageCamera();
    await tester.runAsync(camera.start);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: camera.preview(const SizedBox.expand(key: Key('over')))),
      ),
    );
    for (final (held, turns, shape) in [
      (DeviceOrientation.portraitUp, 0, 3 / 4),
      (DeviceOrientation.landscapeRight, 1, 4 / 3),
      (DeviceOrientation.portraitDown, 2, 3 / 4),
      (DeviceOrientation.landscapeLeft, 3, 4 / 3),
    ]) {
      android.turned.add(DeviceOrientationChangedEvent(held));
      await tester.pumpAndSettle();
      expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, turns);
      expect(tester.getSize(find.byKey(const Key('over'))).aspectRatio, closeTo(shape, 1e-6));
      final over = tester.getRect(find.byKey(const Key('over')));
      expect(tester.getRect(find.byKey(const Key('seen'))), rectMoreOrLessEquals(over, epsilon: 1e-6));
    }
  });

  test("nothing of the iPhone's comes with it: that side can record sound, and has a page of Apple's own instead", () {
    final packages = RegExp(r'^  (\w+):$', multiLine: true).allMatches(File('pubspec.lock').readAsStringSync());
    expect([for (final it in packages) it[1]!].where((it) => it.startsWith('camera')), [
      'camera_android_camerax',
      'camera_platform_interface',
    ]);
  });
}
