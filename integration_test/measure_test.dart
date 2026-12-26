/// How long a phone takes over the biggest files, how much memory, and how long the screen and a dose wait meanwhile: a line for
/// each of the files of scripts/big_samples.py, whose folder is BIG. Run by hand only (scripts/test_android_measure.sh). The
/// reader's memory is the script's to add, by the times each line ends with. The files are made up.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';

import 'adds.dart';

const big = String.fromEnvironment('BIG');

/// The longest the screen stood still since it was last asked: the time between two pictures of something that always moves. And
/// where it was over 0.3 s, what was [doing] then, and what the thread that makes the pictures did meanwhile.
class _Moving extends StatefulWidget {
  const _Moving({super.key});
  static var longest = Duration.zero, doing = '';
  static final stills = <String>[];

  /// How long this thread has worked since it began, and how long it was ready to and had no processor, in ms. The rest it waited
  /// for something else. (0, 0) from a phone that doesn't say.
  static (int, int) worked() {
    try {
      final said = File('/proc/thread-self/schedstat').readAsStringSync().split(' ');
      return (int.parse(said[0]) ~/ 1000000, int.parse(said[1]) ~/ 1000000);
    } on FileSystemException {
      return (0, 0);
    }
  }

  static void now(String what) => doing = what;
  static Duration still() {
    final said = longest;
    longest = Duration.zero;
    return said;
  }

  @override
  State<_Moving> createState() => _MovingState();
}

class _MovingState extends State<_Moving> with SingleTickerProviderStateMixin {
  final _since = Stopwatch()..start(), _all = Stopwatch()..start();
  var _worked = _Moving.worked();
  late final _turning = AnimationController(vsync: this, duration: const Duration(seconds: 1))
    ..addListener(() {
      final now = _Moving.worked(), still = _since.elapsed;
      if (still > _Moving.longest) _Moving.longest = still;
      if (still.inMilliseconds > 300) {
        _Moving.stills.add(
          '${still.inMilliseconds} ms while ${_Moving.doing}, ${seconds(_all.elapsed)} s in: '
          '${now.$1 - _worked.$1} ms of work, ${now.$2 - _worked.$2} ms without a processor',
        );
      }
      _worked = now;
      _since.reset();
    })
    ..repeat();

  @override
  void dispose() {
    _turning.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Center(
      child: RotationTransition(turns: _turning, child: const Icon(Icons.refresh)),
    ),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late final Engine engine;
  late final Adds adds;
  late final Doses doses;

  setUpAll(() async {
    engine = openEngine();
    adds = Adds(engine, '${(await getApplicationSupportDirectory()).path}/sanguity/tmp');
    final random = Random.secure();
    await engine.open([base64.encode(List.generate(32, (_) => random.nextInt(256)))]);
    final ada = await adds.profile('Ada Test'), summary = await adds.add(ada, 'Health summary.zip');
    await adds.save(summary, await adds.settled(summary));
    doses = await adds.doses(ada);
  });

  /// [work], measured: a line that says so.
  Future<void> measured(WidgetTester tester, String name, Future<String> Function() work) async {
    _Moving.now('nothing was added');
    await tester.pumpWidget(_Moving(key: ValueKey(name)));
    await Future<void>.delayed(const Duration(seconds: 2));
    _Moving.still();
    _Moving.stills.clear();
    doses.held();
    await doses.during(Future<void>.delayed(const Duration(seconds: 3)));
    final aloneStill = _Moving.still().inMilliseconds, alone = doses.held().$2.inMilliseconds;
    final before = ProcessInfo.currentRss, from = DateTime.now();
    var most = before;
    final looking = Timer.periodic(const Duration(milliseconds: 100), (_) => most = max(most, ProcessInfo.currentRss));
    try {
      final String said;
      try {
        said = await doses.during(work(), pause: const Duration(milliseconds: 300));
      } on EngineRefused catch (e) {
        fail('$name: ${e.status} ${e.said}'); // its own words don't say
      }
      final (many, longest, refused) = doses.held();
      int second(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;
      debugPrintSynchronously(
        "Measured: $name | $said | the app's memory ${megabytes(before)} before, ${megabytes(most)} at most | the screen "
        'stood still ${_Moving.still().inMilliseconds} ms at most ($aloneStill alone) | $many doses, the longest wait '
        '${longest.inMilliseconds} ms ($alone alone), $refused times refused at first | from ${second(from)} to ${second(DateTime.now())}',
      );
      for (final it in _Moving.stills) {
        debugPrintSynchronously('Stood still: $name | $it');
      }
    } finally {
      looking.cancel();
    }
  }

  final files = Directory(big).listSync().whereType<File>().toList()..sort((a, b) => a.lengthSync() - b.lengthSync());
  test('there are files to measure', () => expect(files, isNotEmpty));

  for (final file in files) {
    final name = file.uri.pathSegments.last;
    testWidgets(name, (tester) async {
      final person = await adds.profile('Ben Test');
      await measured(tester, name, () async {
        _Moving.now('it was laid there');
        await adds.laid(file.path);
        _Moving.now('it was taken in');
        final whole = Stopwatch()..start(), job = await adds.post(person, name), taken = whole.elapsed;
        _Moving.now('it was read');
        final review = await adds.settled(job, within: const Duration(minutes: 25)), read = whole.elapsed;
        if (review['state'] != 'review') {
          return 'taken in after ${seconds(taken)} s, ${review['state']} after ${seconds(read)} s';
        }
        _Moving.now('it was saved');
        await adds.save(job, review);
        return 'taken in after ${seconds(taken)} s, read in ${seconds(read - taken)} s, saved after ${seconds(whole.elapsed)} s';
      });
      await engine.delete('/api/profiles/$person', {'confirm_name': 'Ben Test'}); // so that the next has its room
    }, timeout: const Timeout(Duration(minutes: 40)));
  }

  testWidgets('a scan of 30 pages', (tester) async {
    final pages = Directory('$big/Scan 30 pages').listSync().whereType<File>().toList();
    final person = await adds.profile('Ben Test');
    await measured(tester, 'Scan 30 pages', () async {
      final folder = await Directory('${adds.tmp}/scan').create();
      for (final (n, page) in pages.indexed) {
        await page.copy('${folder.path}/$n');
      }
      final whole = Stopwatch()..start();
      _Moving.now('it was saved');
      await engine.post('/api/profiles/$person/phone/scan', {'pages': pages.length, 'title': 'Letter', 'day': null});
      final saved = whole.elapsed;
      _Moving.now('its words were read');
      // The words are read later, by themselves
      var quiet = 0;
      while (quiet < 20) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        quiet = (await ask(engine.get('/api/profiles/$person/phone/words')))['said'] == null ? quiet + 1 : 0;
      }
      return 'saved after ${seconds(saved)} s, its words read after ${seconds(whole.elapsed - const Duration(seconds: 10))} s';
    });
  }, timeout: const Timeout(Duration(minutes: 40)));
}
