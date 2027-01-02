/// The app ended at a bad moment, as a phone does without a word, and the phone full at one: this is an app of its own, which
/// scripts/moments.sh opens again and again on a simulated phone, each time for the next of its [steps]. A step first looks at
/// what the last one left: the records are as before or whole, and nothing plain is on the phone. Then it comes to its own
/// moment, and the app kills itself there. With the real engine and the phone's own reader. The files are made up.
///
/// The step's name is in the first file of moments/next/, which goes once it's read: an app that Android opens by itself does
/// nothing. What it says, for the script: "Moment: its name | ok…" or "Moment: its name | FAIL…" as it ends; "Fill: 4" where the
/// phone is to have 4 MB of room and no more, or "Fill: all" for all of it; and "Reader" where the script is to watch the reader.
/// After those two it waits until moments/hold is gone.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';

import 'adds.dart';

const _page = String.fromEnvironment('PAGE');
const _ten = 'Ten years.zip';

/// What's in the files that nobody may be able to read on the phone, by what it's from. "PDF" is how each of a thousand begins. The
/// rest is from the middle of its file, or a word in it. (Not a profile's name, which the database has as it is.)
final _plain = () {
  final zip = File('$samples/$_ten').readAsBytesSync(), page = File(_page).readAsBytesSync();
  String middle(List<int> of) => latin1.decode(of.sublist(of.length ~/ 2, of.length ~/ 2 + 48));
  return {
    'the zip': middle(zip),
    'README.txt': 'ten years of made-up records',
    'data.json': middle(inZip(zip, 'data.json')),
    'watch/daily.json': middle(inZip(zip, 'watch/daily.json')),
    'PDF': '%PDF-',
    "a lab's name": 'Hemoglobin',
    "a doctor's name": 'Dr. Avery Lin',
    'the page': middle(page),
  };
}();

/// One of the files in a zip, unpacked.
List<int> inZip(Uint8List zip, String name) {
  final bytes = ByteData.sublistView(zip);
  int two(int at) => bytes.getUint16(at, Endian.little);
  int four(int at) => bytes.getUint32(at, Endian.little);
  var end = zip.length - 22;
  while (four(end) != 0x06054b50) {
    end--;
  }
  // Its list of files, each with where it is
  for (var at = four(end + 16), left = two(end + 10); left > 0; left--) {
    final length = two(at + 28);
    if (latin1.decode(zip.sublist(at + 46, at + 46 + length)) == name) {
      final its = four(at + 42), from = its + 30 + two(its + 26) + two(its + 28);
      final packed = zip.sublist(from, from + four(at + 20));
      return two(at + 10) == 0 ? packed : ZLibDecoder(raw: true).convert(packed);
    }
    at += 46 + length + two(at + 30) + two(at + 32);
  }
  throw StateError('there is no $name in it');
}

const _stoppedSaid = 'This was stopped before it finished, and nothing was saved. Add the files again.';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await run((await getApplicationSupportDirectory()).path, openEngine, _endAtOnce);
}

/// Ends the app as a phone does it, with no chance to finish anything. Dart's own killPid does nothing on an iPhone.
void _endAtOnce() {
  final kill = DynamicLibrary.process().lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('kill');
  kill(pid, ProcessSignal.sigkill.signalNumber);
}

/// The next step, until [end]. [home] is the app's own folder.
Future<void> run(String home, Engine Function() open, void Function() end) async {
  final next = Directory('$home/moments/next');
  final waiting = next.existsSync() ? (next.listSync().whereType<File>().toList()) : <File>[];
  if (waiting.isEmpty) return;
  waiting.sort((a, b) => a.path.compareTo(b.path));
  final step = waiting.first.readAsStringSync().trim();
  waiting.first.deleteSync();
  final moments = Moments(home, open(), step, end);
  try {
    await moments.steps[step]!().timeout(const Duration(minutes: 10));
  } on Ended {
    return;
  } catch (e, stack) {
    final at = '$stack'.split('\n').where((line) => line.contains('moments.dart')).take(3).join(' < ');
    debugPrintSynchronously(
      'Moment: $step | FAIL: ${e is EngineRefused ? '${e.status} ${e.said}' : e} $at'.replaceAll('\n', ' '),
    );
  }
  end();
}

/// Thrown once the app has ended itself, where it goes on all the same: in a test on a computer.
class Ended implements Exception {}

class Moments {
  Moments(this.home, this.engine, this.step, this._end) : adds = Adds(engine, '$home/sanguity/tmp');
  final String home, step;
  final Engine engine;
  final Adds adds;
  final void Function() _end;

  late final _kept = File('$home/moments/kept.json');

  /// What a step tells the next: the key, whose the records are and what they were, and the import that's under way.
  late final Map<String, Object?> kept = _kept.existsSync()
      ? jsonDecode(_kept.readAsStringSync()) as Map<String, Object?>
      : {};
  void keep(Map<String, Object?> more) => _kept.writeAsStringSync(jsonEncode(kept..addAll(more)), flush: true);

  int get ada => kept['ada']! as int;
  int get ben => kept['ben']! as int;
  String get job => kept['job']! as String;
  final _saw = <String>[];

  /// The steps there are, by their names. scripts/moments.sh has their order.
  late final steps = <String, Future<void> Function()>{
    'begin': begin,
    'unpacking': unpacking,
    'reading': reading,
    'review': review,
    'saving-early': () => saving(100),
    'saving': () => saving(1500),
    'saving-late': () => saving(6000),
    'saved': saved,
    'undone': undone,
    'undoing-early': () => undoing(1000, 0.3),
    'undoing': () => undoing(3000, 0.6),
    'scanning': scanning,
    'words': words,
    'words-again': wordsAgain,
    'full-unpacking': fullUnpacking,
    'full-reading': fullReading,
    'full-saving': fullSaving,
    'full-opening': fullOpening,
    'room-again': roomAgain,
    'full-undoing': fullUndoing,
    'full-scanning': fullScanning,
    'last': last,
  };

  // ---------------------------------------------------------------- the moments

  Future<void> begin() async {
    final random = Random.secure();
    await engine.open(
      [base64.encode(List.generate(32, (_) => random.nextInt(256)))].map((key) {
        keep({'key': key});
        return key;
      }).toList(),
    );
    final ada = await adds.profile('Ada Test'), ben = await adds.profile('Ben Test');
    final its = await adds.add(ben, 'Health summary.zip');
    await adds.save(its, await adds.settled(its));
    keep({'ada': ada, 'ben': ben});
    keep({'none': await _records(ada), 'bens': await _records(ben)});
    // The control: each of what must never be found is found where the plain copies are. The next start clears them away
    final copies = await adds.laid('$samples/$_ten'), zip = File('$samples/$_ten').readAsBytesSync();
    final files = {
      'README.txt': inZip(zip, 'README.txt'),
      'data.json': inZip(zip, 'data.json'),
      'watch/daily.json': inZip(zip, 'watch/daily.json'),
      'PDF': inZip(zip, 'files/big/doc-1000.pdf'),
      "a lab's name": latin1.encode('Hemoglobin,13.1'),
      "a doctor's name": latin1.encode('Seen by Dr. Avery Lin'),
      'the page': File(_page).readAsBytesSync(),
    };
    for (final (n, MapEntry(:key, :value)) in files.entries.indexed) {
      File('${copies.path}/${n + 1}').writeAsBytesSync(value);
      final found = _plainFiles().where((it) => it.endsWith('/${n + 1}'));
      _expect(found.length == 1, 'nothing finds $key where it is');
    }
    _expect(_plainFiles().any((it) => it.endsWith('/0')), 'nothing finds the zip where it is');
    _ends('with records, and ${files.length + 1} plain copies that are found');
  }

  Future<void> unpacking() async {
    _is(await _looked(copies: true), 'none'); // the control's
    await adds.laid('$samples/$_ten');
    var answered = false;
    unawaited(adds.post(ada, _ten).then((_) => answered = true));
    final uploads = Directory('$home/sanguity/data/profiles/$ada/uploads'), waited = Stopwatch()..start();
    var files = 0;
    while (files < 20) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      if (uploads.existsSync()) files = uploads.listSync(recursive: true).whereType<File>().length;
      _expect(!answered && waited.elapsed.inSeconds < 60, 'the moment was missed: $files files');
    }
    _ends('$files files unpacked');
  }

  /// Its reader is asked for as the file is taken in, and takes a while to begin. How long, and how long it's at it, goes by the
  /// phone, so the script watches it from before the file is there, and takes moments/reading away once it's in the middle.
  Future<void> reading() async {
    _is(await _looked(), 'none');
    await _held('Reader'); // until it's watching
    await _added();
    final waited = Stopwatch()..start(), reading = File('$home/moments/reading')..writeAsStringSync('');
    while (reading.existsSync()) {
      _expect(waited.elapsed.inSeconds < 60, "the reader wasn't seen at the file");
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    _is(await _stands(), 'reading');
    _ends('${waited.elapsedMilliseconds} ms after the file was taken in, while it was read');
  }

  Future<void> review() async {
    _is(await _looked(), 'none');
    final stopped = await ask(engine.get('$job/review'));
    _is(stopped['state'], 'failed');
    _expect(jsonEncode(stopped).contains(_stoppedSaid), "it doesn't say that it was stopped");
    await _reviewed();
    _ends('at the review');
  }

  /// Ended so many milliseconds after the engine said that it's saving.
  Future<void> saving(int after) async {
    await _toReview();
    final before = _written();
    await _begun();
    final waited = Stopwatch()..start();
    var state = 'saving';
    while (waited.elapsedMilliseconds < after) {
      await Future<void>.delayed(Duration(milliseconds: min(100, after - waited.elapsedMilliseconds)));
      if (after > 1500) state = await _stands(); // (an answer can take a while)
    }
    _ends('${waited.elapsedMilliseconds} ms into saving, when it was $state and had written ${_written() - before} KB');
  }

  /// The tap that adds it, until the engine says that it's saving.
  Future<void> _begun() async {
    await engine.post('$job/add', {'mark': (await _waiting())['mark']});
    _is(await _stands(), 'saving');
  }

  Future<String> _stands() async => (await ask(engine.get('$job/review')))['state']! as String;

  Future<void> saved() async {
    await _toReview();
    final waited = Stopwatch()..start();
    await _save();
    _ends('just after it was saved, in ${seconds(waited.elapsed)} s');
  }

  Future<void> undone() async {
    await _toSaved();
    final waited = Stopwatch()..start();
    await _undo();
    keep({'undone in': waited.elapsedMilliseconds});
    _is(await _state(), 'none');
    _ends('just after it was undone, in ${waited.elapsedMilliseconds} ms');
  }

  /// Ended so many milliseconds after the tap, or, where the phone is fast, that [part] of what an undo took it before.
  Future<void> undoing(int after, double part) async {
    await _toSaved();
    final undo = await _undoes(), before = _written();
    final wait = Duration(milliseconds: min(after, ((kept['undone in']! as int) * part).round()));
    var answered = false;
    unawaited(undo().whenComplete(() => answered = true));
    final waited = Stopwatch()..start();
    await Future<void>.delayed(wait);
    _expect(!answered, 'the moment was missed: it was undone by then');
    _ends(
      '${waited.elapsedMilliseconds} ms after the tap, not answered, when it had written ${_written() - before} KB',
    );
  }

  Future<void> scanning() async {
    await _toNone();
    await _laidPage();
    unawaited(_scan().then((_) {}));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _ends('30 ms after the tap');
  }

  Future<void> words() async {
    await _looked(records: false, copies: true); // the page, where it wasn't taken in yet
    final documents = await _documents(); // it's there, or it isn't
    _saw.add('$documents documents');
    if (documents > 0) await _undo(); // the engine may have begun to read its words, and then puts them off
    await _laidPage();
    await _scan();
    _is(await _documents(), 1);
    final waited = Stopwatch()..start();
    while (await _wordsSaid() == null) {
      _expect(waited.elapsed.inSeconds < 60, 'no words are being read');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _ends('while its words are read');
  }

  /// The engine doesn't know what ended the reading, so it lets a while go by before it reads them again (its phone_words.py).
  Future<void> wordsAgain() async {
    await _looked(records: false);
    _is(await _documents(of: 'letter'), 1);
    _saw.add(await _wordsSaid() == null ? 'its words are put off' : 'its words are being read');
    await _undo();
    _is(await _state(), 'none');
    _ends('the scan is there, and undone');
  }

  // ---------------------------------------------------------------- the phone full

  Future<void> fullUnpacking() async {
    _is(await _looked(), 'none');
    for (final room in [4, 0]) {
      var taken = '';
      await _untilRefused(
        () async {
          await adds.laid('$samples/$_ten');
          await _fill(room);
          try {
            taken = await adds.post(ada, _ten);
            return true;
          } on EngineRefused catch (e) {
            _saw.add('with $room MB: ${_why(e)}');
            return false;
          }
        },
        () async {
          // (taken in, it may still have met the full phone as it was read)
          final its = await adds.settled(taken);
          if (its['state'] == 'review') {
            await engine.post('$taken/discard', const <String, Object?>{});
          } else {
            _expect('$its'.contains(_room), 'it ended otherwise: ${its['state']}');
          }
          _is(await _state(), 'none');
        },
      );
      _nothingPlain('after it was refused');
      await _fill();
      _is(await _state(), 'none');
    }
    _ends('refused both times');
  }

  Future<void> fullReading() async {
    _is(await _looked(), 'none');
    for (var n = 1; ; n++) {
      final before = _saw.length;
      await _added();
      await _fill(0);
      await _asks(() async => adds.settled(job));
      await _asks(() async => _expect(await _state() == 'none', 'something was added'));
      if (_saw.skip(before).any(_isNo)) break;
      // The phone had made room in between, or it was never full
      _expect(n < 3, 'nothing was refused, on a full phone, $n times');
      await _fill();
    }
    _ends('while it was read');
  }

  /// There's room for the save to begin, and not for all it writes: it fails in the middle. The sign of that is what's said of the
  /// save ([_metIt]), and not how much the database had by then: the engine first tries it all in a copy, a file without a name,
  /// and writes photos and others of its own, so the disk can be full before the database has much. scripts/moments.sh looks for
  /// the disk's own error in the phone's log.
  Future<void> fullSaving() async {
    _is(await _looked(), 'none');
    await _reviewed();
    var most = 0;
    await _untilRefused(
      () async {
        most = await _savedFull();
        return _saw.last == 'saved';
      },
      () async {
        _is(await _state(), 'whole');
        await _undo();
        _is(await _state(), 'none');
        await _reviewed();
      },
    );
    _ends('not saved, as it met the full phone, with $most KB ahead of the database');
  }

  /// A save with 3 MB of room: how many KB it wrote at most.
  Future<int> _savedFull() async {
    for (var again = 0; ; again++) {
      await _fill(3);
      final before = _written();
      try {
        await _begun();
      } on EngineRefused catch (e) {
        _saw.add('refused before it began: ${_why(e)}');
        _expect(again < 3, 'it never began');
        await _fill();
        // (it may have begun all the same, and only the look at it was refused)
        final state = (await adds.settled(job))['state'];
        if (state == 'saved') {
          _saw.add('saved');
          return 0;
        }
        if (state != 'review') await _reviewed();
        continue;
      }
      var most = 0;
      Object? said;
      final waited = Stopwatch()..start();
      await _asks(() async {
        while (true) {
          most = max(most, _written() - before);
          try {
            final its = await ask(engine.get('$job/review'));
            if (its['state'] != 'saving') {
              said = its['said'];
              return its;
            }
          } on EngineRefused catch (e) {
            _why(e);
            if (waited.elapsed > patience) rethrow; // until then the save may still be under way
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      most = max(most, _written() - before);
      if (_saw.last == '507') {
        // Too full to keep even that it failed, and of what: it says so once there's room
        await _fill();
        final its = await adds.settled(job);
        said = its['said'];
        _saw.add('${its['state']}');
        await _fill(0); // for the next step
      }
      if (_saw.last == 'saved') return most;
      // Back at its review it would say nothing of why
      _expect(_saw.last == 'failed', "it's at ${_saw.last}, and doesn't say that it failed");
      _expect('$said'.startsWith(_metIt), 'nothing says that it met the full disk: $said');
      return most;
    }
  }

  /// The phone is as full as the last step left it.
  Future<void> fullOpening() async {
    _nothingPlain('before the engine starts');
    try {
      await engine.open([kept['key']! as String]);
    } on EngineRefused catch (e) {
      _expect(e.said == noSpaceSaid, "it doesn't say that there's no room: ${e.status} ${e.said}");
      _ends("not opened, and it says that there's no room");
    }
    await _asks(() async => _expect(await _state() == 'none', 'some of it was added'));
    _ends(_isNo(_saw.last) ? 'opened with no room' : 'opened, but NOTHING WAS REFUSED: no proof of a full phone');
  }

  Future<void> roomAgain() async {
    _is(await _looked(), 'none'); // of the save that failed
    final its = await adds.settled(job);
    _saw.add('${its['state']}');
    if (its['state'] != 'review') await _reviewed();
    await _save();
    _ends('added');
  }

  Future<void> fullUndoing() async {
    _is(await _looked(), 'whole');
    var wrote = 0;
    await _untilRefused(
      () async {
        final undo = await _undoes(), before = _written();
        await _fill(3);
        await _asks(undo);
        wrote = _written() - before;
        return _saw.last == 'undone';
      },
      () async {
        _is(await _state(), 'none');
        await _reviewed();
        await _save();
      },
    );
    _ends('not undone, after $wrote KB');
  }

  Future<void> fullScanning() async {
    _is(await _looked(), 'whole'); // of the undo that failed
    await _undo();
    late File page;
    await _untilRefused(
      () async {
        page = await _laidPage();
        await _fill(0);
        await _asks(_scan);
        return _saw.last == 'done';
      },
      () async {
        _is(await _documents(), 1);
        await _undo();
        _is(await _state(), 'none');
      },
    );
    _expect(page.existsSync(), "the page isn't there for another try");
    await _fill();
    _is(await _state(), 'none');
    await _scan();
    _is(await _documents(), 1);
    _ends('refused before it began, and saved once there was room');
  }

  Future<void> last() async {
    await _looked(records: false);
    _is(await _documents(), 1);
    _ends('all there');
  }

  // ---------------------------------------------------------------- what they share

  static const _room = "There isn't enough space on this phone";

  /// What the engine says of a save only once a write of it failed for want of room (_explain in its jobs.py). Where it has only
  /// reckoned that there won't be enough, it says how much it needs.
  static const _metIt = '$_room to add this. Nothing was saved.';

  /// How long a full phone may say nothing of a save but that it's full.
  static var patience = const Duration(minutes: 1);

  Never _ends(String how) {
    debugPrintSynchronously('Moment: $step | ok: ${[..._saw, how].join(', ')}');
    _end();
    throw Ended();
  }

  static void _expect(bool so, String otherwise) {
    if (!so) throw StateError(otherwise);
  }

  static void _is(Object? it, Object? due) {
    if (it == due) return;
    // Of long ones only where they part: a log is no place for records
    final (a, b) = ('$it', '$due');
    var at = 0;
    while (at < a.length && at < b.length && a[at] == b[at]) {
      at++;
    }
    throw StateError(
      a.length + b.length < 40 ? 'it is $a, not $b' : 'they part at $at, of ${a.length} and ${b.length} characters',
    );
  }

  /// Opened again: nothing plain is on the phone, neither before the engine starts, which clears some of it away, nor after, but
  /// for [copies] that weren't taken in yet; Ben's records are the same, and Ada's are the [_state] returned, one of the two she may
  /// have ([records]).
  Future<String> _looked({bool records = true, bool copies = false}) async {
    if (!copies) _nothingPlain('before the engine starts');
    await engine.open([kept['key']! as String]);
    _nothingPlain('once the engine is open');
    final tmp = Directory('$home/sanguity/tmp').listSync();
    _expect(tmp.isEmpty, '${tmp.length} left in the temporary folder');
    _is(await _records(ben), kept['bens']);
    final now = await _state();
    if (records) _expect(now == 'none' || now == 'whole', 'the records are $now');
    return now;
  }

  void _nothingPlain(String when) {
    final found = _plainFiles();
    if (found.isEmpty) return;
    final text = _textOf(File(found.first));
    final what = _plain.keys.where((name) => text.contains(_plain[name]!));
    throw StateError('${found.length} files are plain $when, the first with ${what.join(' and ')}');
  }

  /// The files on the phone that can be read by anyone who gets to them.
  List<String> _plainFiles() => [
    for (final it in Directory('$home/sanguity').listSync(recursive: true, followLinks: false))
      if (it is File)
        if (_textOf(it) case final text when _plain.values.any(text.contains)) it.path,
  ];

  static String _textOf(File it) {
    try {
      return latin1.decode(it.readAsBytesSync());
    } on PathNotFoundException {
      return ''; // the database's own, which come and go
    }
  }

  /// All that the lists show of them, to their ends, but for their numbers, as a record saved again has another, and how many
  /// pages a document has: they're counted one by one after it's saved.
  Future<String> _records(int profile) async {
    final all = <Object?>[];
    // (each with how the next of its pages is asked for, and what that one's answer calls it)
    for (final (what, asks, next) in [
      ('timeline', 'after', 'next'),
      ('labs', 'after', 'next'),
      ('documents', 'after', 'next'),
      ('medications', 'now', 'now_next'),
      ('medications', 'ended', 'ended_next'),
    ]) {
      Object? from;
      do {
        final said = await ask(
          engine.get('/api/profiles/$profile/phone/$what', query: {if (from != null) asks: '$from'}),
        );
        // Of the medications not what's due today, which goes by the hour
        all.add(_unnumbered(what == 'medications' ? [said['now'], said['ended'], said['ended_n']] : said));
        _expect(said.containsKey(next) && (from == null || said[next] != from), "$what doesn't come to its end");
        from = said[next];
      } while (from != null);
    }
    return jsonEncode(all);
  }

  static Object? _unnumbered(Object? it) => switch (it) {
    Map() => {
      for (final MapEntry(:key, :value) in it.entries)
        if (!const ['id', 'key', 'event', 'next', 'doc', 'import', 'newest'].contains(key)) key: _unnumbered(value),
    },
    List() => it.map(_unnumbered).toList(),
    String() => it.replaceFirst(RegExp(r', [0-9]+ pages?$'), ''),
    _ => it,
  };

  /// Ada's records: 'none' of them, 'whole', as they were each time it was all saved, or 'neither'.
  Future<String> _state() async {
    final now = await _records(ada);
    if (now == kept['none']) return 'none';
    return now == kept['whole'] ? 'whole' : 'neither';
  }

  /// How many KB the engine has written ahead of its database: what isn't kept yet is there too, so it grows while a save or an
  /// undo is in the middle of its work. It's kept, and it starts anew, once all of it is in.
  /// (An undo shows there only at its end: until then SQLite has it in memory.)
  int _written() {
    final log = File('$home/sanguity/data/sanguity.db-wal');
    return log.existsSync() ? log.lengthSync() ~/ 1024 : 0;
  }

  Future<void> _added() async => keep({'job': await adds.add(ada, _ten)});

  Future<void> _reviewed() async {
    await _added();
    final its = await adds.settled(job);
    _is(its['state'], 'review');
    keep({'review': jsonEncode(its)});
  }

  /// The review that waits: the one there was before the app ended.
  Future<Map<String, Object?>> _waiting() async {
    final its = await adds.settled(job);
    _is(its['state'], 'review');
    _is(jsonEncode(its), kept['review']);
    return its;
  }

  Future<void> _save() async {
    await adds.save(job, await _waiting());
    if (!kept.containsKey('whole')) keep({'whole': await _records(ada)});
    _is(await _records(ada), kept['whole']);
    _expect(kept['whole'] != kept['none'], 'nothing was added');
  }

  /// At the review, whatever became of the save that was cut short: that is all there, or nothing of it.
  Future<void> _toReview() async {
    _nothingPlain('before the engine starts');
    await engine.open([kept['key']! as String]);
    final state = (await adds.settled(job))['state'];
    // (the first that was saved whole is what the others have to be)
    if (state == 'saved' && !kept.containsKey('whole')) keep({'whole': await _records(ada)});
    final now = await _looked();
    _saw.add(state == 'saved' ? 'it had been saved' : 'back at the review');
    if (state == 'saved') {
      _is(now, 'whole');
      await _undo();
      return _reviewed();
    }
    _is(now, 'none');
    await _waiting();
  }

  /// All of it saved, whatever became of the undo that was cut short.
  Future<void> _toSaved() async {
    final now = await _looked();
    _saw.add(now);
    if (now == 'whole') return;
    await _reviewed();
    await _save();
  }

  /// None of it, whatever became of the undo that was cut short.
  Future<void> _toNone() async {
    final now = await _looked();
    _saw.add(now);
    if (now == 'whole') await _undo();
  }

  Future<void> _undo() async => (await _undoes())();

  /// What undoes the one import there is.
  Future<Future<Object?> Function()> _undoes() async {
    final all = (await ask(engine.get('/api/profiles/$ada/imports')))['imports']! as List<Object?>;
    final its = all.cast<Map<String, Object?>>().singleWhere((it) => it['state'] != 'undone');
    return () => engine.post('/api/profiles/$ada/imports/${its['id']}/undo', null);
  }

  Future<File> _laidPage() async {
    final folder = await Directory('$home/sanguity/tmp/scan').create();
    return File(_page).copy('${folder.path}/0');
  }

  Future<Object?> _scan() => engine.post('/api/profiles/$ada/phone/scan', {'pages': 1, 'title': 'Letter', 'day': null});

  Future<Object?> _wordsSaid() async => (await ask(engine.get('/api/profiles/$ada/phone/words')))['said'];

  Future<int> _documents({String of = ''}) async =>
      ((await ask(engine.get('/api/profiles/$ada/phone/documents', query: {'q': of})))['rows']! as List<Object?>)
          .length;

  /// The phone has only so many MB left, or all its room again, once the script has seen to it.
  Future<void> _fill([int? room]) => _held('Fill: ${room ?? 'all'}');

  /// Says so, and waits until the script has done its part.
  Future<void> _held(String what) async {
    final hold = File('$home/moments/hold')..writeAsStringSync('');
    debugPrintSynchronously(what);
    final waited = Stopwatch()..start();
    while (hold.existsSync()) {
      _expect(waited.elapsed.inMinutes < 3, 'nobody saw to it: $what');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// What can't be done without room, [tried] on a full phone until it's refused: whether it was done all the same. Then it was
  /// because the phone, which clears things of its own away when it's full, had made room in between. So with all its room again it
  /// has to be there whole, and is [takenBack] for another try: three at most.
  Future<void> _untilRefused(Future<bool> Function() tried, Future<void> Function() takenBack) async {
    for (var n = 1; await tried(); n++) {
      _expect(n < 3, 'it was done, on a full phone, $n times');
      await _fill();
      await takenBack();
      _saw.add('whole, as the phone had made room, and taken back');
    }
  }

  /// Something asked of the engine on a full phone. It's done, or it isn't and the engine says that there's no room. What became
  /// of the records is the next step's to see, with room again.
  Future<void> _asks(Future<Object?> Function() what) async {
    try {
      final said = await what();
      final state = said is Map ? said['state'] : null;
      _expect(state != 'failed' || '$said'.contains(_room), "it failed, and doesn't say that there's no room");
      _saw.add('${state ?? 'done'}');
    } on EngineRefused catch (e) {
      _saw.add(_why(e));
    }
  }

  /// Whether what [_asks] saw is that there was no room.
  static bool _isNo(String saw) => saw == 'failed' || saw == '507';

  /// On a full phone the engine refuses with one status and says why, whatever it was asked: anything else is a fault.
  static String _why(EngineRefused e) {
    _expect(e.status == 507 && e.said.contains(_room), 'it says something else: ${e.status} ${e.said}');
    return '${e.status}';
  }
}
