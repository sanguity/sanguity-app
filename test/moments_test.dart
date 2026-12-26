/// The steps of integration_test/moments.dart on a full phone, with a stand-in for the engine: what they make of a phone that
/// makes room for itself, and of an engine that does half of it, or says something else than that there's no room.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/engine/engine.dart';

import '../integration_test/adds.dart' show samples;
import '../integration_test/moments.dart';

const _full = "There isn't enough space on this phone. Free some space and try again.";
const _met =
    "There isn't enough space on this phone to add this. Nothing was saved. Free some space, then add it again.";
EngineRefused _noRoom() => EngineRefused(507, _full);

/// Records that are there or not, one import after another, and what the phone does while it's full: each try takes the next of
/// [tries].
class _Engine implements Engine {
  _Engine(this.home, this.tries);
  final String home;
  final List<Future<void> Function(_Engine)> tries;

  /// What comes of each reading on a full phone, in turn; without any it's read.
  final readings = <String>[];

  /// Where a save that met the full phone is then: the engine marks it as failed, and says why.
  var afterFull = 'failed', failedSaid = _met;
  var full = false, leavesOut = false, records = 'none', job = 'none', imports = <String>[];

  Future<void> _change(String to) async {
    if (full) await tries.removeAt(0)(this);
    records = leavesOut ? 'some' : to;
  }

  /// What a save has written before it's kept.
  void writes(int kb) => File('$home/sanguity/data/sanguity.db-wal').writeAsBytesSync(List.filled(kb * 1024, 0));

  @override
  Future<void> open(List<String> keys) async {}

  @override
  Future<Object?> get(String path, {Map<String, String> query = const {}}) async {
    if (path.endsWith('/review')) {
      final state = full && readings.isNotEmpty ? readings.removeAt(0) : job;
      if (state == '507') throw _noRoom();
      return {'state': state, 'mark': 'm', if (state == 'failed') 'said': failedSaid};
    }
    if (path.endsWith('/imports')) {
      return {
        'imports': [
          for (final (n, state) in imports.indexed) {'id': n, 'state': state},
        ],
      };
    }
    return path.contains('/1/')
        ? {'rows': records, 'next': null, 'now_next': null, 'ended_next': null, 'now': records}
        : {'rows': 'his', 'next': null, 'now_next': null, 'ended_next': null, 'now': 'his'};
  }

  @override
  Future<Object?> post(String path, Object? json, {String? once, Map<String, String> query = const {}}) async {
    if (path.endsWith('/phone/add')) {
      Directory('$home/sanguity/tmp/adding').deleteSync(recursive: true);
      job = 'review';
      return {'id': 1};
    }
    if (path.endsWith('/undo')) {
      await _change('none');
      imports.last = 'undone';
      return {'id': imports.length - 1, 'state': 'undone'}; // (its entry in the list, as the engine answers)
    }
    job = 'saving';
    unawaited(
      Future(() async {
        try {
          await _change('all');
          imports.add('active');
          job = 'saved';
        } on EngineRefused {
          job = afterFull;
        }
      }),
    );
    return null;
  }

  @override
  Object? noSuchMethod(Invocation it) => super.noSuchMethod(it);
}

/// No sample is made for this: a file of the tests' own is there in its place.
final class _Samples extends IOOverrides {
  @override
  File createFile(String path) => super.createFile(path == '$samples/Ten years.zip' ? 'testdata/page.jpg' : path);
}

void main() {
  /// What the step says at its end. [fills]: what it asked of the phone's room.
  Future<String> says(
    String step,
    List<Future<void> Function(_Engine)> tries, {
    bool saved = false,
    void Function(_Engine)? as,
    List<String>? fills,
  }) async {
    final home = Directory.systemTemp.createTempSync('moments');
    addTearDown(() => home.deleteSync(recursive: true));
    for (final folder in ['moments/next', 'sanguity/data', 'sanguity/tmp']) {
      Directory('${home.path}/$folder').createSync(recursive: true);
    }
    final engine = _Engine(home.path, tries);
    as?.call(engine);
    if (saved) {
      engine
        ..records = 'all'
        ..imports = ['active'];
    }

    /// As the step puts together what the lists show.
    String all(String rows) {
      final list = {'rows': rows, 'now_next': null, 'ended_next': null, 'now': rows}, medications = [rows, null, null];
      return jsonEncode([list, list, list, medications, medications]);
    }

    File('${home.path}/moments/kept.json').writeAsStringSync(
      jsonEncode({
        'key': 'k',
        'ada': 1,
        'ben': 2,
        'job': '/api/profiles/1/jobs/1',
        'none': all('none'),
        'bens': all('his'),
        'whole': all('all'),
        'review': '',
      }),
    );
    File('${home.path}/moments/next/1').writeAsStringSync(step);
    var said = '';
    await runZoned(
      () => IOOverrides.runWithIOOverrides(() => run(home.path, () => engine, () {}), _Samples()),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) {
          if (line.startsWith('Moment: ')) said = line;
          if (!line.startsWith('Fill: ')) return;
          fills?.add(line);
          engine.full = line != 'Fill: all'; // the script's part
          File('${home.path}/moments/hold').deleteSync();
        },
      ),
    );
    return said;
  }

  Future<void> madeRoom(_Engine _) async {}
  Future<void> noRoom(_Engine _) async => throw _noRoom();

  test('an undo that got through, as the phone made room, is taken back and tried again', () async {
    expect(
      await says('full-undoing', [madeRoom, noRoom], saved: true),
      allOf(startsWith('Moment: full-undoing | ok'), contains('as the phone had made room, and taken back')),
    );
  });

  test('one that gets through each time says that the phone was never full', () async {
    expect(
      await says('full-undoing', [madeRoom, madeRoom, madeRoom], saved: true),
      contains('FAIL: Bad state: it was done, on a full phone, 3 times'),
    );
  });

  test('a refusal has to say that there is no room, and by its status', () async {
    for (final refused in [EngineRefused(409, _full), EngineRefused(500, brokeSaid), EngineRefused(507, brokeSaid)]) {
      expect(
        await says('full-undoing', [(_) async => throw refused], saved: true),
        contains('FAIL: Bad state: it says something else: ${refused.status}'),
      );
    }
  });

  test('a save that got through is undone and tried again, until it meets the full disk', () async {
    Future<void> meetsIt(_Engine engine) async {
      engine.writes(3000);
      throw _noRoom();
    }

    final said = await says('full-saving', [madeRoom, meetsIt]);
    expect(
      said,
      allOf(
        startsWith('Moment: full-saving | ok'),
        endsWith('failed, not saved, as it met the full phone, with 3000 KB ahead of the database'),
      ),
    );
  });

  test('a save that got through and left some of it out is a fault', () async {
    expect(
      await says('full-saving', [(engine) async => engine.leavesOut = true]),
      contains('FAIL: Bad state: it is neither, not whole'),
    );
  });

  test("a save that's back at its review, and says nothing of the full phone, is a fault", () async {
    expect(
      await says('full-saving', [
        (engine) async {
          engine.writes(3000);
          throw _noRoom();
        },
      ], as: (engine) => engine.afterFull = 'review'),
      contains("FAIL: Bad state: it's at review, and doesn't say that it failed"),
    );
  });

  test('a reading has to meet the full phone: one that got through is tried again, three times at most', () async {
    Future<String> reads(List<String> readings) =>
        says('full-reading', [], as: (engine) => engine.readings.addAll(readings));
    expect(await reads(['failed']), 'Moment: full-reading | ok: failed, done, while it was read');
    expect(await reads(['review', '507']), endsWith('ok: review, done, 507, done, while it was read'));
    expect(
      await reads(['review', 'review', 'review']),
      contains('FAIL: Bad state: nothing was refused, on a full phone, 3 times'),
    );
  });

  test('an opening that was refused nothing says so', () async {
    expect(await says('full-opening', []), endsWith('NOTHING WAS REFUSED: no proof of a full phone'));
  });

  test('a save that met the full disk before the database had any of it is one that met it', () async {
    expect(
      await says('full-saving', [noRoom]),
      endsWith('failed, not saved, as it met the full phone, with 0 KB ahead of the database'),
    );
  });

  test('one that was only reckoned not to fit, or failed of something else, never met it', () async {
    for (final said in [
      "There isn't enough space on this phone to read this: it needs about 9 MB free, and there's 3 MB. Nothing was saved.",
      _full,
    ]) {
      expect(
        await says('full-saving', [noRoom], as: (engine) => engine.failedSaid = said),
        contains('FAIL: Bad state: nothing says that it met the full disk: $said'),
      );
    }
    expect(
      await says('full-saving', [noRoom], as: (engine) => engine.failedSaid = "They couldn't be saved."),
      contains("FAIL: Bad state: it failed, and doesn't say that there's no room"),
    );
  });

  test(
    'a phone too full to keep that the save failed: it says so with room again, and is full for the next step',
    () async {
      final was = Moments.patience;
      Moments.patience = const Duration(milliseconds: 100);
      addTearDown(() => Moments.patience = was);
      final said = <String>[];
      final how = await says(
        'full-saving',
        [noRoom],
        as: (engine) => engine.readings.addAll(['review', 'saving', ...List.filled(100, '507')]),
        fills: said,
      );
      expect(how, contains('ok: 507, failed, not saved, as it met the full phone'));
      expect(said, ['Fill: 3', 'Fill: all', 'Fill: 0']);
    },
  );
}
