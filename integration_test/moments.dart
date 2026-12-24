/// The app ended at a bad moment, as a phone does without a word, and the phone full at one: this is an app of its own, which
/// scripts/moments.sh opens again and again on a simulated phone, each time for the next of its [steps]. A step first looks at
/// what the last one left: the records are as before or whole, and nothing plain is on the phone. Then it comes to its own
/// moment, and the app kills itself there. With the real engine and the phone's own reader. The files are made up.
///
/// The step's name is in the first file of moments/next/, which goes once it's read: an app that Android opens by itself does
/// nothing. What it says, for the script: "Moment: its name | ok…" or "Moment: its name | FAIL…" as it ends, and "Fill: 4" where the
/// phone is to have 4 MB of room and no more, or "Fill: all" for all of it, by the time moments/hold is gone.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';

import 'adds.dart';

const _page = String.fromEnvironment('PAGE');
const _ten = 'Ten years.zip';

/// What's in the files, and stays as it is until it's sealed: in [_ten], as a zip and unpacked, and in the page.
final _plain = [
  'ten years of made-up records',
  'README.txt',
  latin1.decode(File(_page).readAsBytesSync().sublist(2000, 2064)),
];
const _stoppedSaid = 'This was stopped before it finished, and nothing was saved. Add the files again.';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await run(
    (await getApplicationSupportDirectory()).path,
    openEngine,
    () => Process.killPid(pid, ProcessSignal.sigkill),
  );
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
    'saving-early': () => saving(const Duration(milliseconds: 100)),
    'saving': () => saving(const Duration(milliseconds: 1500)),
    'saving-late': () => saving(const Duration(seconds: 6)),
    'saved': saved,
    'undoing-early': () => undoing(const Duration(milliseconds: 20)),
    'undoing': () => undoing(const Duration(milliseconds: 250)),
    'undone': undone,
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
    // The control: the words that must never be found are found where the plain copy is
    await adds.laid('$samples/$_ten');
    _expect(_plainFiles().isNotEmpty, 'a plain copy is there, and nothing finds it');
    _ends('with records, and a plain copy to be added');
  }

  Future<void> unpacking() async {
    _is(await _looked(), 'none');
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

  Future<void> reading() async {
    _is(await _looked(), 'none');
    final waited = Stopwatch()..start();
    await _added();
    _saw.add('taken in after ${seconds(waited.elapsed)} s');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    _is((await ask(engine.get('$job/review')))['state'], 'reading');
    _ends('0.1 s after its reading began');
  }

  Future<void> review() async {
    _is(await _looked(), 'none');
    final stopped = await ask(engine.get('$job/review'));
    _is(stopped['state'], 'failed');
    _expect(jsonEncode(stopped).contains(_stoppedSaid), "it doesn't say that it was stopped");
    await _reviewed();
    _ends('at the review');
  }

  /// Ended so long after the tap that adds it, answered or not.
  Future<void> saving(Duration after) async {
    await _toReview();
    unawaited(engine.post('$job/add', {'mark': (await _waiting())['mark']}).then((_) {}));
    await Future<void>.delayed(after);
    _ends('${after.inMilliseconds} ms after the tap');
  }

  Future<void> saved() async {
    await _toReview();
    await _save();
    _ends('just after it was saved');
  }

  Future<void> undoing(Duration after) async {
    await _toSaved();
    unawaited(_undo().then((_) {}));
    await Future<void>.delayed(after);
    _ends('${after.inMilliseconds} ms after the tap');
  }

  Future<void> undone() async {
    await _toSaved();
    await _undo();
    _is(await _state(), 'none');
    _ends('just after it was undone');
  }

  Future<void> scanning() async {
    _is(await _looked(), 'none');
    await _laidPage();
    unawaited(_scan().then((_) {}));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _ends('30 ms after the tap');
  }

  Future<void> words() async {
    await _looked(records: false);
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
      await adds.laid('$samples/$_ten');
      await _fill(room);
      _saw.add('with $room MB: ${await _noRoom(adds.post(ada, _ten))}');
      _expect(_plainFiles().isEmpty, 'something plain is left');
      await _fill();
      _is(await _state(), 'none');
    }
    _ends('refused both times');
  }

  Future<void> fullReading() async {
    _is(await _looked(), 'none');
    await _added();
    await _fill(0);
    await _asks(() async => adds.settled(job));
    await _asks(() async => _expect(await _state() == 'none', 'something was added'));
    _ends('while it was read');
  }

  Future<void> fullSaving() async {
    _is(await _looked(), 'none');
    await _reviewed();
    final its = await _waiting();
    await _fill(0);
    await _asks(() async {
      await engine.post('$job/add', {'mark': its['mark']});
      return adds.settled(job);
    });
    _ends('while it was saved');
  }

  /// The phone is as full as the last step left it.
  Future<void> fullOpening() async {
    try {
      await engine.open([kept['key']! as String]);
    } on EngineRefused catch (e) {
      _expect(e.said == noSpaceSaid, "it doesn't say that there's no room: ${e.status} ${e.said}");
      _ends("not opened, and it says that there's no room");
    }
    await _asks(() async => _expect(await _state() != 'neither', 'some of it was added'));
    _ends('opened with no room');
  }

  Future<void> roomAgain() async {
    if (await _looked() == 'none') {
      final its = await adds.settled(job);
      _saw.add('${its['state']}');
      if (its['state'] != 'review') await _reviewed();
      await _save();
    }
    _is(await _state(), 'whole');
    _ends('added');
  }

  Future<void> fullUndoing() async {
    _is(await _looked(), 'whole');
    await _fill(0);
    await _asks(_undo);
    _ends('while it was undone');
  }

  Future<void> fullScanning() async {
    if (await _looked() == 'whole') await _undo();
    final page = await _laidPage();
    await _fill(0);
    _saw.add(await _noRoom(_scan()));
    _expect(page.existsSync(), "the page isn't there for another try");
    await _fill();
    _is(await _state(), 'none');
    await _scan();
    _is(await _documents(), 1);
    _ends('refused, and saved once there was room');
  }

  Future<void> last() async {
    await _looked(records: false);
    _is(await _documents(), 1);
    _ends('all there');
  }

  // ---------------------------------------------------------------- what they share

  static final _room = RegExp('enough (room|space)|out of space');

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
    // Of long ones, only from where they part
    final (a, b) = ('$it', '$due');
    var at = 0;
    while (at < a.length && at < b.length && a[at] == b[at]) {
      at++;
    }
    String from(String text) => text.substring(max(0, at - 60), min(text.length, at + 60));
    throw StateError(a.length + b.length < 200 ? 'it is $a, not $b' : 'it has ${from(a)}, not ${from(b)}');
  }

  /// Opened again: nothing plain is on the phone, Ben's records are the same, and Ada's are the [_state] returned, one of the
  /// two she may have ([records]).
  Future<String> _looked({bool records = true}) async {
    await engine.open([kept['key']! as String]);
    final plain = _plainFiles();
    _expect(plain.isEmpty, 'plain on the phone: ${plain.length} files');
    final tmp = Directory('$home/sanguity/tmp').listSync();
    _expect(tmp.isEmpty, '${tmp.length} left in the temporary folder');
    _is(await _records(ben), kept['bens']);
    final now = await _state();
    if (records) _expect(now == 'none' || now == 'whole', 'the records are $now');
    return now;
  }

  /// The files on the phone that can be read by anyone who gets to them.
  List<String> _plainFiles() => [
    for (final it in Directory('$home/sanguity').listSync(recursive: true, followLinks: false))
      if (it is File && _plain.any(_textOf(it).contains)) it.path,
  ];

  static String _textOf(File it) {
    try {
      return latin1.decode(it.readAsBytesSync());
    } on PathNotFoundException {
      return ''; // the database's own, which come and go
    }
  }

  /// What the screens show of them, but for their numbers, as a record saved again has another, and how many pages a document
  /// has: they're counted one by one after it's saved.
  Future<String> _records(int profile) async => jsonEncode([
    for (final what in ['timeline', 'labs', 'documents'])
      _unnumbered(await engine.get('/api/profiles/$profile/phone/$what')),
  ]);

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

  Future<void> _undo() async {
    final all = (await ask(engine.get('/api/profiles/$ada/imports')))['imports']! as List<Object?>;
    final its = all.cast<Map<String, Object?>>().singleWhere((it) => it['state'] != 'undone');
    await engine.post('/api/profiles/$ada/imports/${its['id']}/undo', null);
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
  Future<void> _fill([int? room]) async {
    final hold = File('$home/moments/hold')..writeAsStringSync('');
    debugPrintSynchronously('Fill: ${room ?? 'all'}');
    final waited = Stopwatch()..start();
    while (hold.existsSync()) {
      _expect(waited.elapsed.inMinutes < 3, "nobody saw to the phone's room");
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Something asked of the engine on a full phone. It's done, or it isn't and the engine says that there's no room; or only that
  /// something went wrong, as where it can't even look at the records for lack of room. What became of them is the next step's to
  /// see, with room again.
  Future<void> _asks(Future<Object?> Function() what) async {
    try {
      final said = await what();
      final failed = said is Map && said['state'] == 'failed';
      _expect(!failed || '$said'.contains(_room), "it doesn't say that there's no room: $said");
      _saw.add(said is Map ? '${said['state']}' : 'done');
    } on EngineRefused catch (e) {
      _saw.add(_why(e));
    }
  }

  static String _why(EngineRefused e) {
    if (e.said.contains(_room)) return '${e.status}';
    _expect(e.said == brokeSaid, 'it says something else: ${e.status} ${e.said}');
    return '${e.status}, without saying why';
  }

  /// As [_asks], for what can't be done without room.
  Future<String> _noRoom(Future<Object?> asked) async {
    try {
      await asked;
    } on EngineRefused catch (e) {
      return _why(e);
    }
    throw StateError('it was taken, on a full phone');
  }
}
