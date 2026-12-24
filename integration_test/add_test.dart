/// Files added on a phone, with the real engine and the phone's own reader (python/phone_host/reading.py): the review of each
/// is the one another computer gave for it (scripts/samples.py, whose folder is SAMPLES), and what it takes is printed.
/// scripts/test_android.sh and scripts/test_iphone.sh run it. The files are made up, and so are the names.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';

const samples = String.fromEnvironment('SAMPLES');
const zone = 'America/St_Johns'; // scripts/samples.py's

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final expected = jsonDecode(File('$samples/expected.json').readAsStringSync()) as Map<String, Object?>;
  late final Engine engine;
  late final String tmp;

  setUpAll(() async {
    tmp = '${(await getApplicationSupportDirectory()).path}/sanguity/tmp';
    engine = openEngine(phoneZone: () async => zone);
    final random = Random.secure();
    await engine.open([base64.encode(List.generate(32, (_) => random.nextInt(256)))]);
  });

  Future<Map<String, Object?>> ask(Future<Object?> answer) async => (await answer)! as Map<String, Object?>;

  /// All a review says but what the app itself goes by: its mark, another for each import, and the options' values, which
  /// may be made with this app's own key. An option goes by its place here.
  Map<String, Object?> words(Object? review) {
    final said = jsonDecode(jsonEncode(review)) as Map<String, Object?>..remove('mark');
    for (final asked in (said['asks'] as List<Object?>? ?? []).cast<Map<String, Object?>>()) {
      final options = (asked['options']! as List<Object?>).cast<Map<String, Object?>>();
      final places = {for (final (place, option) in options.indexed) option['value']: 'option $place'};
      Object? placed(Object? value) => value is List ? value.map(placed).toList() : places[value] ?? value;
      asked['picked'] = placed(asked['picked']);
      for (final option in options) {
        option['value'] = placed(option['value']);
      }
    }
    return said;
  }

  Future<int> profile(String name) async => (await ask(engine.post('/api/profiles', {'name': name})))['id']! as int;

  /// The file left where the engine takes it from, and added: the way to its import.
  Future<String> add(int profile, String name) async {
    final folder = await Directory('$tmp/adding').create();
    await File('${folder.path}/0').writeAsBytes(await File('$samples/$name').readAsBytes());
    final job = await ask(
      engine.post('/api/profiles/$profile/phone/add', {
        'names': [name],
      }),
    );
    expect(folder.existsSync(), isFalse, reason: 'the plain copy is still there');
    return '/api/profiles/$profile/jobs/${job['id']}';
  }

  /// Its review, once it isn't being read or saved.
  Future<Map<String, Object?>> settled(String job) async {
    final waited = Stopwatch()..start();
    while (true) {
      final said = await ask(engine.get('$job/review'));
      if (said['state'] != 'reading' && said['state'] != 'saving') return said;
      if (waited.elapsed > const Duration(minutes: 12)) fail('still ${said['state']} after 12 minutes');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Added as [review] said.
  Future<void> save(String job, Map<String, Object?> review) async {
    await engine.post('$job/add', {'mark': review['mark']}); // an older engine's review has none
    expect((await settled(job))['state'], 'saved');
  }

  String seconds(Stopwatch watch) => (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
  String megabytes(int bytes) => '${bytes ~/ (1 << 20)} MB';

  test('there are files to add', () {
    expect(
      expected.keys,
      containsAll(['MyChart.zip', 'Quest.pdf', 'Apple Health.zip', 'Health summary.zip', 'Ten years.zip']),
    );
  });

  for (final name in expected.keys.where((name) => !name.startsWith('Ten years'))) {
    testWidgets('$name is read as elsewhere, and added', (tester) async {
      final whole = Stopwatch()..start(), job = await add(await profile('Ada Test'), name);
      final review = await settled(job), read = seconds(whole);
      expect(words(review), words(expected[name]));
      await save(job, review);
      debugPrintSynchronously('Added: $name | read in $read s | saved after ${seconds(whole)} s');
    });
  }

  testWidgets('ten years of records are added, and a dose can be logged meanwhile', (tester) async {
    const name = 'Ten years.zip';
    final ada = await profile('Ada Test');
    final summary = await add(ada, 'Health summary.zip');
    await save(summary, await settled(summary));
    final medications = await ask(engine.get('/api/profiles/$ada/phone/medications'));
    final known = [...medications['now']! as List<Object?>, ...medications['ended']! as List<Object?>];
    final key = (known.first! as Map)['key'];
    final schedule = '/api/profiles/$ada/phone/medications/$key/schedule';
    final line = (await ask(engine.get(schedule)))['new']! as Map<String, Object?>;
    final day = await ask(
      engine.post(schedule, {
        ...line,
        'times': [
          {'at': '00:01', 'amount': 1, 'unit': 'tablet'},
        ],
      }),
    );
    final dose = ((day['today']! as List<Object?>).first! as Map)['id'];

    var longest = Duration.zero, doses = 0;
    Future<T> timed<T>(Future<T> write) async {
      final waited = Stopwatch()..start(), answer = await write;
      if (waited.elapsed > longest) longest = waited.elapsed;
      return answer;
    }

    /// Logged and undone: both are written, so either may have to wait.
    Future<void> logDose() async {
      final logged = await timed(
        ask(engine.post('/api/profiles/$ada/phone/doses', {'dose': dose, 'state': 'skipped'})),
      );
      await timed(engine.delete('/api/profiles/$ada/phone/doses/${logged['logged_id']}'));
      doses++;
    }

    /// Doses logged one after the other for as long as [work] takes.
    Future<T> whileLogging<T>(Future<T> work) async {
      var over = false;
      final logging = () async {
        while (!over) {
          await logDose();
        }
      }();
      try {
        return await work;
      } finally {
        over = true;
        await logging;
      }
    }

    String held() {
      final said = '$doses doses logged and undone meanwhile, the longest wait ${longest.inMilliseconds / 1000} s';
      longest = Duration.zero;
      doses = 0;
      return said;
    }

    await logDose();
    final alone = longest.inMilliseconds / 1000, ben = await profile('Ben Test');
    held();
    final adding = Stopwatch()..start(), before = ProcessInfo.currentRss;
    final job = await whileLogging(add(ben, name));
    final added = seconds(adding), addingHeld = held();
    final reading = Stopwatch()..start();
    final review = await whileLogging(settled(job)), read = seconds(reading), readingHeld = held();
    expect(words(review), words(expected[name]));
    final saving = Stopwatch()..start();
    await whileLogging(save(job, review));
    final saved = seconds(saving), savingHeld = held();
    debugPrintSynchronously('Added: $name | taken in and unpacked in $added s | $addingHeld (one alone: $alone s)');
    debugPrintSynchronously('Added: $name | read and tried in $read s | $readingHeld');
    debugPrintSynchronously('Added: $name | saved in $saved s | $savingHeld');
    debugPrintSynchronously(
      "Added: $name | the app's memory ${megabytes(before)} before, ${megabytes(ProcessInfo.maxRss)} at most",
    );
  }, timeout: const Timeout(Duration(minutes: 20)));

  testWidgets('two files at once: the second waits its turn', (tester) async {
    final jobs = [
      for (final (person, name) in [('Ada Test', 'MyChart.zip'), ('Ben Test', 'Quest.pdf')])
        await add(await profile(person), name),
    ];
    final reviews = await Future.wait(jobs.map(settled));
    expect(reviews.map(words), [words(expected['MyChart.zip']), words(expected['Quest.pdf'])]);
  });
}
