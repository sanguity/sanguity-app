import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/example.dart';
import 'package:sanguity_app/adding.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late World world;
  late FakeAsker asker;
  late Lock lock;
  late Opening opening;
  late Adding adding;
  late Directory folder;
  late Duration now;
  final key = newKey();

  /// With records on the phone or without, and an asker that says yes at once, or not at all yet.
  Future<void> open({bool records = true, bool locked = false}) async {
    await appIs(AppLifecycleState.resumed);
    world = World();
    if (records) {
      world
        ..data = Kept(key, ['Zoë'])
        ..keys = KeyThere([key]);
    }
    now = const Duration(hours: 1);
    asker = FakeAsker()..answer = locked ? Asked.no : Asked.yes;
    lock = newLock(asker, () async => now);
    folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    opening = Opening(world.engine, world, lock, Example(folder.path, DateTime.now));
    world.home = folder.path;
    adding = Adding(world, lock, opening, folder: folder.path, most: 1000);
    addTearDown(() {
      adding.dispose();
      opening.dispose();
    });
  }

  Future<void> begin() async {
    adding.begin();
    await opening.begin();
    await pumpEventQueue();
  }

  Future<void> unlock() async {
    asker.answer = Asked.yes;
    await lock.unlock();
    await pumpEventQueue();
    expect(lock.state, LockState.open);
  }

  /// Away for an hour, and back to a lock that isn't answered.
  Future<void> away() async {
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(lock.state, LockState.locked);
  }

  Matcher files(List<String> names, {bool picked = false}) =>
      isA<FilesToAdd>().having((it) => it.names, 'names', names).having((it) => it.picked, 'picked', picked);
  Matcher failed(String said) => isA<NotCopied>().having((it) => it.said, 'said', said);

  test('picked: there until a screen takes it, once', () async {
    await open();
    await begin();
    var told = 0;
    adding.addListener(() => told++);
    world.toAdd = ['MyChart.zip'];
    await adding.pick();
    expect(world.mosts, everyElement(1000));
    expect(told, greaterThan(0));
    expect(adding.offered, files(['MyChart.zip'], picked: true));
    expect(adding.take(), files(['MyChart.zip'], picked: true));
    expect([adding.offered, adding.take()], [null, null]);
  });

  test("nothing was picked, or it couldn't be copied: that's said once, and holds up nothing", () async {
    await open();
    await begin();
    await adding.pick();
    expect(adding.offered, isNull);
    world.addFails = TooBig(tooBigSaid);
    await adding.pick();
    expect(adding.take(), failed(tooBigSaid));
    expect(adding.offered, isNull);
    world
      ..addFails = null
      ..toAdd = ['a.pdf'];
    await adding.pick();
    expect(adding.take(), files(['a.pdf'], picked: true));
  });

  test('sent before the app was open: nothing is copied or offered while it is locked, then it is, once', () async {
    await open(locked: true);
    world.send(['MyChart.zip']);
    await begin();
    expect([lock.state, opening.stage], [LockState.locked, isA<Home>()]);
    expect([adding.offered, world.unsent.length], [null, 1]);
    await unlock();
    expect(adding.take(), files(['MyChart.zip']));
    adding.done();
    await away();
    await unlock();
    expect(adding.offered, isNull);
  });

  test('copied, and locked before a screen took it: neither offered nor taken until it is open again', () async {
    await open();
    await begin();
    world.send(['MyChart.zip']);
    expect(adding.offered, isNotNull);
    await appIs(AppLifecycleState.inactive);
    await appIs(AppLifecycleState.hidden);
    expect([adding.offered, adding.take()], [null, null]);
    await away();
    expect([adding.offered, adding.take()], [null, null]);
    await unlock();
    expect(adding.take(), files(['MyChart.zip']));
  });

  test('sent to a phone with no profile yet: offered after the first one is made', () async {
    await open(records: false);
    world.send(['MyChart.zip']);
    await begin();
    expect([opening.stage, lock.state], [isA<Welcome>(), LockState.open]);
    expect([adding.offered, world.unsent.length], [null, 1]);
    await opening.start('Zoë');
    await pumpEventQueue();
    expect(adding.take(), files(['MyChart.zip']));
  });

  test('a second one waits, uncopied, until the first is done with', () async {
    await open();
    await begin();
    world
      ..send(['one.zip'])
      ..send(['two.zip'])
      ..send(CopyFailed(copySaid))
      ..send(['three.zip']);
    expect(adding.take(), files(['one.zip']));
    await pumpEventQueue();
    expect([adding.offered, world.unsent.length], [null, 3]);
    adding.done();
    await pumpEventQueue();
    expect(adding.take(), files(['two.zip']));
    adding.done();
    await pumpEventQueue();
    expect(adding.take(), failed(copySaid)); // nothing of it is there, so nothing waits for its end
    await pumpEventQueue();
    expect(adding.take(), files(['three.zip']));
    adding.done();
    await pumpEventQueue();
    expect([adding.offered, world.unsent], [null, isEmpty]);
  });

  test('sent while the picker is up: it waits for what was picked', () async {
    await open();
    await begin();
    world
      ..toAdd = ['picked.pdf']
      ..adding = Completer();
    final picks = adding.pick();
    await pumpEventQueue();
    world.send(['sent.zip']);
    await adding.pick(); // a second tap: one picker
    expect([world.mosts.length, world.unsent.length], [2, 1]); // the listening is one
    world.adding!.complete();
    await picks;
    expect(adding.take(), files(['picked.pdf'], picked: true));
    adding.done();
    await pumpEventQueue();
    expect(adding.take(), files(['sent.zip']));
  });

  test('no picker behind the lock, nor while one is at it', () async {
    await open(locked: true);
    world.toAdd = ['a.pdf'];
    await begin();
    await adding.pick();
    expect(world.mosts, isEmpty);
    await unlock();
    world.send(['b.pdf']);
    final asked = world.mosts.length;
    await adding.pick();
    adding.take();
    await adding.pick();
    expect(world.mosts, hasLength(asked));
  });

  test('locked as the picker answers: kept until it is open', () async {
    await open();
    await begin();
    world
      ..toAdd = ['a.pdf']
      ..adding = Completer();
    final picks = adding.pick();
    await away();
    world.adding!.complete();
    await picks;
    expect(adding.offered, isNull);
    await unlock();
    expect(adding.take(), files(['a.pdf'], picked: true));
  });

  test('it says that something is being copied, and can stop that', () async {
    await open();
    await begin();
    var told = 0;
    adding.addListener(() => told++);
    world.copying.value = true;
    expect([adding.copying, told], [true, 1]);
    adding.stop();
    expect(world.stops, 1);
  });

  /// The files in the temporary folder, and what's in them.
  Map<String, String> left() {
    final tmp = Directory('${folder.path}/sanguity/tmp');
    return {
      for (final file in tmp.listSync(recursive: true).whereType<File>())
        file.path.substring(tmp.path.length + 1): file.readAsStringSync(),
    };
  }

  test('taken: its files are where the engine looks for them, in place of any there, and go once done with', () async {
    await open();
    await begin();
    File('${folder.path}/sanguity/tmp/adding/7').createSync(recursive: true);
    world.send(['a.pdf', 'b.pdf']);
    expect(left().keys, everyElement(anyOf(startsWith('adding-'), 'adding/7')));
    expect(adding.take(), files(['a.pdf', 'b.pdf']));
    expect(left(), {'adding/0': 'a.pdf', 'adding/1': 'b.pdf'});
    adding.done();
    expect(left(), isEmpty);
  });

  test("files that aren't there any more: said, and never another's under their names", () async {
    await open();
    await begin();
    world.send(['a.pdf']);
    // Another screen of the app begins, clears what's there, and takes one of its own
    final other = Adding(world, lock, opening, folder: folder.path, most: 1)..begin();
    addTearDown(other.dispose);
    File('${folder.path}/sanguity/tmp/adding/0')
      ..createSync(recursive: true)
      ..writeAsStringSync("another's");
    expect(adding.take(), failed(copySaid));
    expect(adding.offered, isNull);
  });

  test('what is left of an earlier opening goes at the start', () async {
    await open();
    for (final name in ['adding/0', 'adding-1f/0', 'adding-1f.part/1', 'incoming.sanguity', 'backup/adding', 'sent/0/0']) {
      File('${folder.path}/sanguity/tmp/$name').createSync(recursive: true);
    }
    adding.begin();
    expect(left().keys, unorderedEquals(['backup/adding', 'incoming.sanguity', 'sent/0/0']));
  });

  test("one that can't be deleted doesn't keep the others", () async {
    await open();
    for (final name in ['adding-1/0', 'adding-2/kept/0', 'adding-3/0']) {
      File('${folder.path}/sanguity/tmp/$name').createSync(recursive: true);
    }
    final kept = '${folder.path}/sanguity/tmp/adding-2/kept';
    Process.runSync('chmod', ['500', kept]);
    addTearDown(() => Process.runSync('chmod', ['700', kept]));
    adding.begin();
    expect(left().keys, ['adding-2/kept/0']);
  });

  test('picking while something that was sent is being copied: said, and both are offered', () async {
    await open();
    await begin();
    world.addFails = CopyFailed(stillCopyingSaid);
    await adding.pick();
    world.send(['sent.zip']);
    expect(adding.take(), failed(stillCopyingSaid));
    await pumpEventQueue();
    expect(adding.take(), files(['sent.zip']));
  });

  test("files that weren't kept: said once it's open, and the next file waits until a screen took that", () async {
    await open(locked: true);
    await begin();
    world.send(CopyFailed(droppedSaid));
    await pumpEventQueue();
    expect(adding.offered, isNull);
    await unlock();
    world.send(['next.zip']);
    expect(world.unsent, hasLength(1));
    expect(adding.take(), failed("Some files that were sent to Sanguity weren't kept. Send them again."));
    await pumpEventQueue();
    expect(adding.take(), files(['next.zip']));
  });

  test('the screen goes: nothing is listened to any more', () async {
    await open();
    adding.begin();
    await opening.begin();
    world
      ..toAdd = ['a.pdf']
      ..adding = Completer();
    final picks = adding.pick();
    final gone = Adding(world, lock, opening, folder: folder.path, most: 1)..begin();
    await pumpEventQueue();
    gone.dispose();
    world
      ..send(['b.pdf'])
      ..adding!.complete();
    await picks;
    await pumpEventQueue();
    expect([gone.offered, adding.offered, world.unsent.length], [null, files(['a.pdf'], picked: true), 1]);
  });

  test("what the engine can't open keeps it waiting", () async {
    await open();
    world
      ..opensFail.add('failed')
      ..send(['a.pdf']);
    await begin();
    expect([opening.stage, adding.offered, world.unsent.length], [isA<CouldntOpen>(), null, 1]);
    await opening.tryAgain();
    await pumpEventQueue();
    expect(adding.take(), files(['a.pdf']));
  });
}
