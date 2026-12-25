import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/changes.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/scanning.dart';

import 'fake_scans.dart';
import 'fake_world.dart';
import 'may_be_saved.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory home;
  late World world;
  late Engine engine;
  late Scanning scanning;
  late FakeCameras cameras;
  late Changes changes;
  var told = 0;
  const seen = Size(300, 400), frame = Rect.fromLTWH(.1, .1, .8, .8);
  final ben = Profile(1, 'Ben', person: 1);

  /// All of a folder's files, the engine's own temporary folder without [of].
  List<String> files([String of = '']) {
    final folder = Directory('${home.path}/sanguity/tmp$of');
    if (!folder.existsSync()) return [];
    return [
      for (final it in folder.listSync(recursive: true))
        if (it is File) it.path.substring(folder.path.length + 1),
    ]..sort();
  }

  Scanning starts() {
    final its = Scanning(world, changes, folder: home.path, cache: cameras.folder)..begin();
    addTearDown(its.dispose);
    return its;
  }

  setUp(() async {
    home = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => home.deleteSync(recursive: true));
    final key = newKey();
    world = World()
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key]);
    world.scans.home = home.path;
    cameras = FakeCameras('${home.path}/cache');
    Directory(cameras.folder).createSync();
    engine = world.engine();
    addTearDown(engine.close);
    await engine.open([key]);
    told = 0;
    changes = Changes(DateTime.now)..addListener(() => told++);
    addTearDown(changes.dispose);
    scanning = starts();
  });

  Future<void> take(Scan scan, {ScannedPage? at}) async =>
      scan.take(await cameras().take(), seen: seen, frame: frame, at: at);
  Future<Scan> scanOf(int pages) async {
    final scan = scanning.start(engine, ben);
    for (var n = 0; n < pages; n++) {
      await take(scan);
    }
    return scan;
  }

  List<int> numbers(Scan scan) => [for (final page in scan.pages) numberOf(page.read())];

  test('one page: saved as one document, and nothing of it is left on the phone', () async {
    final scan = await scanOf(1);
    expect(files('/scanning'), hasLength(1));
    expect(Directory(cameras.folder).listSync(), isEmpty);
    await scan.save(title: 'Referral letter', day: DateTime(2026, 3, 2));
    expect(world.scans.sent, [
      {'title': 'Referral letter', 'day': '2026-03-02', 'pages': 1},
    ]);
    expect(world.scans.found, [
      [1],
    ]);
    final document = (recordedScans['saved']!['answer'] as Map)['doc'];
    expect([scan.step, scan.title, scan.document], [ScanStep.saved, 'Referral letter', document]);
    expect([files(), scanning.hasPages, told], [isEmpty, false, 1]);
    scan.giveUp();
    await pumpEventQueue();
    expect(world.scans.done, 0);
  });

  test('five pages, one taken again, one turned, one deleted and one moved: saved as they are seen', () async {
    final scan = await scanOf(6);
    await take(scan, at: scan.pages[1]);
    expect(numbers(scan), [1, 7, 3, 4, 5, 6]);
    scan.turn(scan.pages[2]);
    expect((scan.pages[2].look.width, scan.pages[2].look.height), (1273, 900));
    scan.delete(scan.pages[3]);
    scan
      ..move(scan.pages[4], -1)
      ..move(scan.pages.first, -1)
      ..move(scan.pages.last, 1);
    expect(numbers(scan), [1, 7, 3, 6, 5]);
    expect(files('/scanning'), hasLength(5));
    await scan.save(title: ' ');
    expect(world.scans.sent.single, {'title': null, 'day': null, 'pages': 5});
    expect(world.scans.found.single, [1, 7, 3, 6, 5]);
    expect(scan.title, 'Scan of 5 pages');
  });

  test('a refusal keeps every page, in its words; what is changed then is what is sent next', () async {
    final scan = await scanOf(3);
    world.scans.comes.add('full');
    await scan.save(title: '');
    expect([scan.step, scan.said, scan.pages.length], [ScanStep.pages, recordedScans['full']!['answer']['detail'], 3]);
    scan
      ..move(scan.pages.first, 2)
      ..delete(scan.pages.first);
    expect(scan.said, isNull);
    await scan.save(title: '');
    expect(world.scans.found, [
      [1, 2, 3],
      [3, 1],
    ]);
    expect(scan.step, ScanStep.saved);
  });

  test('an answer that got lost: whether the engine took the pages says whether they were saved', () async {
    final scan = await scanOf(1);
    world.scans.comes.addAll(['lost', 'lost!']);
    await scan.save(title: 'A letter');
    expect([scan.step, scan.pages.length, scan.mayBe.said], [ScanStep.pages, 1, brokeSaid]);
    await scan.save(title: 'A letter');
    expect([scan.step, scan.title, scan.document, told], [ScanStep.saved, 'A letter', null, 2]);
  });

  test(
    'one that is saved and cannot be shown: the lists are read again, and it may be saved until it is here already',
    () async {
      final scan = await scanOf(1);
      world.scans.comes.addAll([FakeScans.maybe, 'again']);
      expect(scanning.mayBeSaved, isFalse);
      await scan.save(title: 'A letter');
      expect([scan.step, scan.pages.length, scan.mayBe.said, told], [ScanStep.pages, 1, maybeSaid, 1]);
      expect(scanning.mayBeSaved, isTrue);
      await scan.save(title: 'A letter');
      expect(hereAlreadySaid, recordedScans['again']!['answer']['detail']);
      expect(scan.mayBe.and(scan.said), [hereAlreadySaid]);
      expect(world.scans.found, [
        [1],
        [1],
      ]); // the very same pages, which the engine knows again
      expect([scanning.mayBeSaved, scanning.hasPages, scan.pages.length], [false, false, 1]);
      expect(starts().lost, isNull);
      expect(starts().lost, isNull);
    },
  );

  test('here already, and then changed: that one is gone if the app ends', () async {
    for (final change in [
      (Scan scan) async => scan.turn(scan.pages.first),
      (Scan scan) async => scan.move(scan.pages.first, 1),
      take,
    ]) {
      final scan = await scanOf(2);
      world.scans.comes.addAll([FakeScans.maybe, 'again']);
      await scan.save(title: '');
      await scan.save(title: '');
      expect([scan.isHere, scanning.hasPages], [true, false]);
      await change(scan);
      expect([scan.isHere, scanning.hasPages], [false, true]);
      scanning = starts();
      expect(scanning.lost, goneSaid);
      scanning.saidLost();
    }
  });

  test('here already, with others on the phone next: those are gone if the app ends', () async {
    final scan = await scanOf(1);
    world.scans.comes.add('again');
    await scan.save(title: '');
    await scanOf(1);
    expect(starts().lost, goneSaid);
  });

  for (final (what, does) in [
    ('turned', (Scan scan) async => scan.turn(scan.pages.single)),
    (
      'turned, sent, and refused',
      (Scan scan) {
        scan.turn(scan.pages.single);
        world.scans.comes
          ..clear()
          ..add('full');
        return scan.save(title: 'A letter');
      },
    ),
  ]) {
    test('one that may be saved, $what, and the app ends: the next start says to look', () async {
      final scan = await scanOf(1);
      world.scans.comes.addAll([FakeScans.maybe, 'again']);
      await scan.save(title: 'A letter');
      await does(scan);
      expect([starts().lost, files()], [maybeSavedSaid, isEmpty]);
      expect(starts().lost, maybeSavedSaid, reason: 'nobody has read it yet');
    });
  }

  test('one that may be saved, saved after all or thrown away by who was told: the next start says nothing', () async {
    for (final ends in [(Scan scan) => scan.save(title: ''), (Scan scan) async => scan.giveUp()]) {
      final scan = await scanOf(1);
      world.scans.comes.add(FakeScans.maybe);
      await scan.save(title: '');
      await ends(scan);
      await pumpEventQueue();
      expect(starts().lost, isNull);
    }
  });

  test('another document than the one that may be saved: other pages, but not another title', () async {
    final scan = await scanOf(2);
    world.scans.comes.add(FakeScans.maybe);
    expect(scan.isAnother, isFalse);
    await scan.save(title: '');
    expect(scan.isAnother, isFalse);
    scan.move(scan.pages.first, 1);
    expect(scan.isAnother, isTrue);
    scan.move(scan.pages.first, 1);
    expect(scan.isAnother, isFalse);
    scan.turn(scan.pages.first);
    expect(scan.isAnother, isTrue);
  });

  test('given up: the pages go, and the engine is told before the next ones are saved', () async {
    final scan = await scanOf(2);
    world.scans.givingUp = Completer();
    scan.giveUp();
    expect([files(), scanning.hasPages], [isEmpty, false]);
    final next = await scanOf(1), saves = next.save(title: '');
    await pumpEventQueue();
    expect(world.scans.sent, isEmpty); // the engine would clear these away with the ones before
    world.scans.givingUp!.complete();
    await saves;
    expect(
      [world.scans.done, world.scans.found.single],
      [
        1,
        [3],
      ],
    );
    (await scanOf(0)).giveUp();
    await pumpEventQueue();
    expect(world.scans.done, 1);
  });

  test('left while it is being saved: it is saved, or goes if it was not', () async {
    for (final comes in ['saved', 'full']) {
      final scan = await scanOf(1);
      world.scans
        ..comes.add(comes)
        ..saving = Completer();
      final saves = scan.save(title: '');
      await pumpEventQueue();
      scan.giveUp();
      expect(files('/scan'), ['0']);
      world.scans.saving!.complete();
      await saves;
      await pumpEventQueue();
      expect(files(), isEmpty, reason: comes);
      expect(world.scans.done, comes == 'saved' ? 0 : 1);
    }
  });

  test('a photo that comes after it was given up, or cannot be cut, leaves nothing', () async {
    final scan = await scanOf(0);
    final photo = await cameras().take();
    final takes = scan.take(photo, seen: seen, frame: frame);
    scan.giveUp();
    await takes;
    expect([files(), scan.pages], [isEmpty, isEmpty]);
    final other = await scanOf(1);
    world.cutFails = PhoneFailed(noRoomForPhotoSaid);
    await expectLater(take(other), throwsA(isA<PhoneFailed>()));
    expect([other.pages.length, files('/scanning').length], [1, 1]);
    expect(Directory(cameras.folder).listSync(), isEmpty);
  });

  test("an iPhone's own scanner: several pages at once, in the place of one too, or none", () async {
    final scan = scanning.start(engine, ben);
    world.scanned.addAll([
      [photoOf(1), photoOf(2), photoOf(3)],
      null,
      [photoOf(4), photoOf(5)],
      CameraOff(),
      [
        photoOf(6),
        Uint8List.fromList([1, 2, 3]),
      ],
    ]);
    expect(await scan.takeOwn(), isTrue);
    expect(await scan.takeOwn(), isFalse);
    expect(await scan.takeOwn(at: scan.pages[1]), isTrue);
    expect(numbers(scan), [1, 4, 5, 3]);
    await expectLater(scan.takeOwn(), throwsA(isA<CameraOff>()));
    await expectLater(scan.takeOwn(), throwsA(isA<PhoneFailed>()));
    expect(
      [numbers(scan), files('/scanning').length],
      [
        [1, 4, 5, 3],
        4,
      ],
    );
  });

  test('no more than the engine takes: it says how many were left out, and those that were there stay', () async {
    final scan = scanning.start(engine, ben);
    world.scanned.addAll([
      [for (var n = 0; n < 98; n++) photoOf(n)],
      [for (var n = 98; n < 103; n++) photoOf(n)],
      [photoOf(110), photoOf(111)],
      [photoOf(120)],
    ]);
    await scan.takeOwn();
    expect(scan.said, isNull);
    await scan.takeOwn();
    expect(numbers(scan), [for (var n = 0; n < 100; n++) n]);
    expect([scan.isFull, files('/scanning').length], [true, 100]);
    expect(scan.said, "A scan holds 100 pages. The last 3 weren't added. Save this one, then scan the rest.");
    await scan.takeOwn(at: scan.pages.first);
    expect(numbers(scan), [110, for (var n = 1; n < 100; n++) n]);
    expect(scan.said, "A scan holds 100 pages. The last one wasn't added. Save this one, then scan the rest.");
    await scan.takeOwn(at: scan.pages.first);
    expect([numbers(scan).first, scan.pages.length, scan.said], [120, 100, null]);
  });

  test(
    "the app ended with the iPhone's scanner open: its pages aren't on the phone yet, and it says they're gone",
    () async {
      final up = Completer<List<Uint8List>?>();
      world.scanned.addAll([up, null]);
      unawaited(scanning.start(engine, ben).takeOwn());
      await pumpEventQueue();
      expect(world.hadFolder, isTrue);
      final next = starts();
      expect(next.lost, goneSaid);
      next.saidLost();
      // Left without a page there's nothing to tell of
      await next.start(engine, ben).takeOwn();
      expect(starts().lost, isNull);
      up.complete(null);
    },
  );

  test('pages that come once the scan is over, or is being saved: they go, and it says so', () async {
    final up = Completer<List<Uint8List>?>();
    world.scanned.add(up);
    final scan = scanning.start(engine, ben), takes = scan.takeOwn();
    await pumpEventQueue();
    scan.giveUp();
    up.complete([photoOf(1), photoOf(2)]);
    await takes;
    expect([scanning.lost, files()], [notKeptSaid, isEmpty]);
    expect(starts().lost, notKeptSaid, reason: 'nobody has read it yet');
    scanning.saidLost();
    expect(starts().lost, isNull);

    final other = await scanOf(1);
    world.scans.saving = Completer();
    final photo = await cameras().take(), saves = other.save(title: '');
    await pumpEventQueue();
    await other.take(photo, seen: seen, frame: frame);
    expect(scanning.lost, notKeptSaid);
    world.scans.saving!.complete();
    await saves;
    expect(world.scans.found.single, hasLength(1));
  });

  test("a photo that failed: what the camera left of it goes, but no other's, and no room is told as that", () async {
    final scan = await scanOf(0);
    void leaves() {
      for (final name in ['CAP12.jpg', 'CameraX3f2a.jpg', 'other.jpg']) {
        File('${cameras.folder}/$name').writeAsBytesSync([1]);
      }
    }

    leaves();
    expect((await scan.noPhoto(PhoneFailed(photoSaid))).said, photoSaid);
    expect([for (final it in Directory(cameras.folder).listSync()) it.uri.pathSegments.last], ['other.jpg']);
    world.roomForPage = false;
    expect((await scan.noPhoto(PhoneFailed(photoSaid))).said, noRoomForPhotoSaid);
    world.roomForPage = true;

    final photo = await cameras().take(), cuts = world.cutting = Completer();
    final takes = scan.take(photo, seen: seen, frame: frame);
    await pumpEventQueue();
    await scan.noPhoto(PhoneFailed(photoSaid));
    cuts.complete();
    await takes;
    expect(scan.pages, hasLength(1));
  });

  test('after the app ended nothing of the pages is left, and it says what became of them', () async {
    expect(scanning.lost, isNull);
    await scanOf(2);
    File('${cameras.folder}/CAP12.jpg').writeAsBytesSync([1]);
    File('${cameras.folder}/CameraX0b51c2d4-77aa.jpg').writeAsBytesSync([1]);
    File('${cameras.folder}/other.jpg').writeAsBytesSync([1]);
    final next = starts();
    expect([next.lost, files()], [goneSaid, isEmpty]);
    expect([for (final it in Directory(cameras.folder).listSync()) it.uri.pathSegments.last], ['other.jpg']);
    expect(starts().lost, goneSaid, reason: 'it ended again before anyone could read it');
    next.saidLost();
    expect(next.lost, isNull);
    expect(starts().lost, isNull);
  });

  test("and where it wasn't taken before that, they're gone, and nothing was being saved", () async {
    final scan = await scanOf(2);
    world.scans.comes.add('full');
    await scan.save(title: '');
    expect(
      [files('/scan'), numbers(scan)],
      [
        isEmpty,
        [1, 2],
      ],
    );
    expect(starts().lost, goneSaid);
  });

  test('and where it ended as they were being saved, where to look', () async {
    final scan = await scanOf(1);
    world.scans.saving = Completer();
    unawaited(scan.save(title: ''));
    await pumpEventQueue();
    expect([starts().lost, files()], [maybeSavedSaid, isEmpty]);
  });

  test('the part of a photo that was in the frame: the photo may have more at two sides than was seen', () {
    void near(Rect it, double left, double top, double right, double bottom) {
      for (final (its, should) in [(it.left, left), (it.top, top), (it.right, right), (it.bottom, bottom)]) {
        expect(its, closeTo(should, .0001));
      }
    }

    near(partOf(const Size(3000, 4000), seen: seen, frame: frame), .084, .084, .916, .916);
    // 16:9 seen of a 4:3 photo: a quarter of its width is at its sides
    near(partOf(const Size(3000, 4000), seen: const Size(225, 400), frame: frame), .188, .084, .812, .916);
    near(partOf(const Size(3000, 4000), seen: seen, frame: const Rect.fromLTWH(0, 0, 1, 1)), 0, 0, 1, 1);
  });
}
