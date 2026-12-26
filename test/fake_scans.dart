import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/phone/page_camera.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'may_be_saved.dart';

/// What the engine answered about scans, by name (scripts/make_scan_answers.py).
final recordedScans = (jsonDecode(File('testdata/scans.json').readAsStringSync()) as Map).cast<String, Map>();

/// A made-up letter, photographed, as the camera leaves it: with the page's [n] in a remark, which no way of turning it takes
/// out, so that a test knows each one again.
Uint8List photoOf(int n) {
  final jpeg = _letter ??= File('testdata/page.jpg').readAsBytesSync();
  return Uint8List.fromList([...jpeg.take(2), 0xFF, 0xFE, 0, 4, 0x23, n, ...jpeg.skip(2)]);
}

Uint8List? _letter;

/// Which one a page is.
int numberOf(Uint8List jpeg) {
  for (var at = 2; at + 5 < jpeg.length; at++) {
    if (jpeg[at] == 0xFF && jpeg[at + 1] == 0xFE && jpeg[at + 3] == 4 && jpeg[at + 4] == 0x23) return jpeg[at + 5];
  }
  throw StateError('Not a page of these tests');
}

/// The engine's scans and the words it still reads, played with what it answered once.
class FakeScans {
  /// The app's folder, whose scan/ it takes the pages from.
  String home = '/nowhere';

  /// What the next ones come to: the name of an answer, or [lost] with a "!" where it was saved all the same.
  final comes = <String>[];
  static const lost = 'lost';

  /// Of these, one that was saved and couldn't be shown: the pages stay where they are.
  static const maybe = 'maybe';

  /// Until each of these is there, that takes.
  Completer<void>? saving, givingUp, telling;

  /// What it was sent, and the numbers of the pages it found then, in their order.
  final sent = <Map<String, Object?>>[], found = <List<int>>[];
  int done = 0;

  /// Of how many documents the words are being read, by the name of an answer, and how often it was asked.
  String words = 'words.none';
  int asked = 0;

  static bool has(String path) => RegExp(r'/phone/(scan|scan/done|words)$').hasMatch(path);

  Future<(int, Object?)> answer(Map<String, Object?> head, Object? body) async {
    final path = head['path'] as String;
    if (path.endsWith('/words')) {
      asked++;
      await telling?.future;
      return _recorded(words);
    }
    final folder = Directory('$home/sanguity/tmp/scan');
    if (path.endsWith('/done')) {
      done++;
      await givingUp?.future;
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      return _recorded('done');
    }
    sent.add((body as Map).cast<String, Object?>());
    final names = [for (final it in folder.listSync()) int.parse(it.uri.pathSegments.last)]..sort();
    if (names.indexed.any((it) => it.$1 != it.$2)) throw StateError('Not 0, 1, …: $names');
    found.add([for (final n in names) numberOf(File('${folder.path}/$n').readAsBytesSync())]);
    await saving?.future;
    final name = comes.isEmpty ? (names.length == 1 ? 'saved' : 'saved.five') : comes.removeAt(0);
    final saves = name.startsWith('saved') || name == '$lost!';
    if (name == maybe) return (500, {'detail': maybeSaid});
    if (saves) folder.deleteSync(recursive: true);
    return name.startsWith(lost) ? (500, {'detail': brokeSaid}) : _recorded(name);
  }

  static (int, Object?) _recorded(String name) =>
      (recordedScans[name]!['status'] as int, recordedScans[name]!['answer']);
}

/// A camera whose photos are [photoOf] 1, 2 and so on.
class FakeCamera implements PageCamera {
  FakeCamera(this._all);
  final FakeCameras _all;
  bool starts = false, stopped = false;

  @override
  Future<void> start() async {
    await _all.starting?.future;
    if (_all.fails case final why?) throw why;
    starts = true;
  }

  @override
  Widget preview(Widget over) => AspectRatio(
    aspectRatio: 3 / 4,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: const Color(0xFF555555), child: _all.sees),
        over,
      ],
    ),
  );

  @override
  Future<void> light({required bool on}) async {
    if (_all.noLight) throw PhoneFailed(noLightSaid);
    _all.lights.add(on);
  }

  @override
  Future<String> take() async {
    await _all.taking?.future;
    if (_all.noPhoto) throw PhoneFailed(photoSaid);
    final photo = File('${_all.folder}/CAP${++_all.taken}.jpg')..writeAsBytesSync(photoOf(_all.taken));
    return photo.path;
  }

  @override
  Future<void> stop() async => stopped = true;
}

/// Every camera the app made.
class FakeCameras {
  FakeCameras(this.folder);
  final String folder;
  final made = <FakeCamera>[], lights = <bool>[];
  PhoneFailed? fails;
  Completer<void>? starting, taking;
  bool noLight = false, noPhoto = false;

  /// What's in front of it.
  Widget? sees;
  int taken = 0;

  FakeCamera call() {
    final one = FakeCamera(this);
    made.add(one);
    return one;
  }

  /// Those that are on.
  int get on => made.where((it) => it.starts && !it.stopped).length;
}
