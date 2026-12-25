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

import 'adds.dart';

const zone = 'America/St_Johns'; // scripts/samples.py's

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final expected = jsonDecode(File('$samples/expected.json').readAsStringSync()) as Map<String, Object?>;
  late final Engine engine;
  late final Adds adds;

  setUpAll(() async {
    engine = openEngine(phoneZone: () async => zone);
    adds = Adds(engine, '${(await getApplicationSupportDirectory()).path}/sanguity/tmp');
    final random = Random.secure();
    await engine.open([base64.encode(List.generate(32, (_) => random.nextInt(256)))]);
  });

  test('there are files to add', () {
    expect(
      expected.keys,
      containsAll(['MyChart.zip', 'Quest.pdf', 'Apple Health.zip', 'Health summary.zip', 'Ten years.zip']),
    );
  });

  for (final name in expected.keys.where((name) => !name.startsWith('Ten years'))) {
    testWidgets('$name is read as elsewhere, and added', (tester) async {
      final whole = Stopwatch()..start(), job = await adds.add(await adds.profile('Ada Test'), name);
      final review = await adds.settled(job), read = seconds(whole.elapsed);
      expect(words(review), words(expected[name]));
      await adds.save(job, review);
      debugPrintSynchronously('Added: $name | read in $read s | saved after ${seconds(whole.elapsed)} s');
    });
  }

  testWidgets('ten years of records are added, and a dose can be logged meanwhile', (tester) async {
    const name = 'Ten years.zip';
    final ada = await adds.profile('Ada Test');
    final summary = await adds.add(ada, 'Health summary.zip');
    await adds.save(summary, await adds.settled(summary));
    final doses = await adds.doses(ada);
    String held() {
      final (many, longest, refused) = doses.held();
      expect(refused, 0, reason: 'a dose was refused');
      return '$many doses logged and undone meanwhile, the longest wait ${longest.inMilliseconds / 1000} s';
    }

    await doses.log();
    final alone = doses.held().$2.inMilliseconds / 1000, ben = await adds.profile('Ben Test');
    final adding = Stopwatch()..start(), before = ProcessInfo.currentRss;
    final job = await doses.during(adds.add(ben, name));
    final added = seconds(adding.elapsed), addingHeld = held();
    final reading = Stopwatch()..start();
    final review = await doses.during(adds.settled(job)), read = seconds(reading.elapsed), readingHeld = held();
    expect(words(review), wordsFor('Ben Test', expected[name], hasGroup: true));
    final saving = Stopwatch()..start();
    await doses.during(adds.save(job, review));
    final saved = seconds(saving.elapsed), savingHeld = held();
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
        await adds.add(await adds.profile(person), name),
    ];
    final reviews = await Future.wait(jobs.map(adds.settled));
    expect(reviews.map(words), [
      words(expected['MyChart.zip']),
      wordsFor('Ben Test', expected['Quest.pdf'], hasGroup: false),
    ]);
  });
}
