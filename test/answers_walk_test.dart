import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/example.dart';
import 'package:sanguity_app/adding.dart';
import 'package:sanguity_app/changes.dart';
import 'package:sanguity_app/intake.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/opening.dart';
import 'package:sanguity_app/phone/phone.dart' show KeyThere, newKey;

import 'fake_adding.dart';
import 'fake_asker.dart';
import 'fake_world.dart';

// Answers given while anything can happen: the lock, replies that come late or never, and other imports that change what's
// asked. What each walk does goes by its number, so one that fails can be walked again.

const walks = 300, steps = 25;

/// The engine's side of one import with three names to be asked about. It drops an answer once its question is another one.
class Asking {
  Asking(this.random);
  final Random random;
  final options = [
    for (var ask = 0; ask < 3; ask++) ['$ask own', '$ask a'],
  ];
  final answers = <int, String>{};
  int others = 0; // changes that aren't to a question
  String pick(int ask) => answers[ask] ?? options[ask].last;

  Object review() {
    final asks = [
      for (var ask = 0; ask < 3; ask++)
        {
          'id': 'name:$ask',
          'said': 'The question $ask',
          'why': null,
          'must': false,
          'many': false,
          'options': [
            for (final it in options[ask]) {'value': it, 'said': it, 'own': false},
          ],
          'picked': pick(ask),
        },
    ];
    return but('name.review', {'asks': asks, 'already': '$others', 'mark': jsonEncode([asks, others])});
  }

  /// Another import was saved.
  void change() {
    final ask = random.nextInt(5);
    if (ask > 2) {
      others++;
      return;
    }
    options[ask].add('$ask ${options[ask].length}');
    answers.remove(ask);
  }

  /// One in four replies is lost, and half of those say nothing of an answer that was kept.
  Object take(Object? body) {
    final MapEntry(:key, :value) = ((body as Map)['answers'] as Map).entries.single;
    final ask = int.parse((key as String).split(':').last), isLost = random.nextInt(4) == 0;
    if (isLost && random.nextBool()) return FakeAdding.lost;
    if (!options[ask].contains(value)) return 'unit.refused';
    answers[ask] = value as String;
    return isLost ? FakeAdding.lost : review();
  }
}

void main() {
  testWidgets('no answer is gone without a word at its question, and none waits for ever', (tester) async {
    await appIs(AppLifecycleState.resumed);
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final key = newKey(), imports = FakeAdding({'POST jobs/1/discard': 'mychart.discard'}), asker = FakeAsker();
    final world = World()
      ..home = folder.path
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key])
      ..toAdd = ['a.csv']
      ..imports = imports;
    final lock = newLock(asker, world.sinceStart), opening = Opening(world.engine, world, lock, Example(folder.path, DateTime.now)), changes = Changes();
    final adding = Adding(world, lock, opening, folder: folder.path, most: 1000)..begin();
    final intake = Intake(adding, opening, lock, changes, File('${folder.path}/reading.json'), isNewProcess: true)..begin();
    unawaited(opening.begin());

    Future<void> moves([Duration by = const Duration(milliseconds: 10)]) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(by);
      }
    }

    Future<void> unlocks() async {
      asker.answer = Asked.yes;
      if (lock.state != LockState.open) unawaited(lock.unlock());
      await moves();
    }

    await moves();
    final ben = intake.people.single, wrong = <String>[];
    var taps = 0, dropped = 0;
    for (var walk = 0; walk < walks; walk++) {
      final random = Random(walk), engine = Asking(random), log = <String>[];
      const post = 'POST jobs/1/review', get = 'GET jobs/1/review';
      imports.asked.clear();
      imports.says[get] = engine.review;
      imports.says[post] = () => engine.take(imports.asked.last.body);
      intake.pick(ben);
      await moves();
      final one = intake.takePicked()!..shows(() => true);
      final given = <int, String>{};
      void draws() {
        if (intake.isOpen && one.review != null) one.drawn();
      }

      one.addListener(draws);
      await moves(const Duration(milliseconds: 600));
      void releases() {
        for (final held in [post, get]) {
          imports.holds.remove(held)?.complete();
        }
      }

      for (var step = 0; step < steps; step++) {
        switch (random.nextInt(10)) {
          case < 4:
            if (one.review == null || !one.canAnswer) break;
            final ask = random.nextInt(3), its = one.review!.asks[ask];
            given[ask] = its.options[random.nextInt(its.options.length)].value;
            log.add('tap ${given[ask]}');
            taps++;
            one.answer(its, given[ask]);
          case 4:
            log.add('lock');
            asker.answer = Asked.no;
            await appIs(AppLifecycleState.paused);
            world.now += const Duration(hours: 1);
            await appIs(AppLifecycleState.resumed);
          case 5:
            log.add('unlock');
            await unlocks();
          case 6:
            log.add('hold');
            for (final held in [post, get]) {
              imports.holds[held] ??= Completer();
            }
          case 7:
            log.add('release');
            releases();
          case 8:
            log.add('change');
            engine.change();
          case _:
            log.add('wait');
            await tester.pump(const Duration(milliseconds: 1100));
        }
        await moves();
      }
      log.add('end');
      releases();
      await unlocks();
      await moves(const Duration(seconds: 4));
      unawaited(one.again()); // as it is after the last change
      await moves(const Duration(seconds: 1));
      final at = 'walk $walk: ${log.join(', ')}\n ';
      if (!one.takes) wrong.add('$at still waits');
      for (final MapEntry(key: ask, :value) in given.entries) {
        final its = one.review!.asks[ask];
        if (its.picked != engine.pick(ask)) wrong.add('$at $ask is ${engine.pick(ask)}, and shows ${its.picked}');
        if (its.picked == value) continue;
        dropped++;
        if (one.wrongWith(its) == null) wrong.add('$at $ask was answered $value, and is ${its.picked}');
      }
      one.removeListener(draws);
      expect(await one.discard(), isTrue);
    }
    expect(wrong.take(3), isEmpty, reason: '${wrong.length} in $walks walks');
    expect([taps, dropped], [greaterThan(walks), greaterThan(walks ~/ 10)]); // they did meet each other
    intake.dispose();
    adding.dispose();
    opening.dispose();
    changes.dispose();
  });
}
