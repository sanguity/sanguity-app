import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/example.dart';
import 'package:sanguity_app/opening.dart' show Profile;

/// The files in a zip whose files are as they are, by its own list of them.
Map<String, Uint8List> filesIn(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  int two(int at) => data.getUint16(at, Endian.little);
  int four(int at) => data.getUint32(at, Endian.little);
  final end = zip.length - 22;
  expect(four(end), 0x06054b50);
  final files = <String, Uint8List>{};
  var at = four(end + 16);
  for (var n = two(end + 10); n > 0; n--) {
    expect([four(at), two(at + 10)], [0x02014b50, 0]);
    final size = four(at + 24), name = two(at + 28), local = four(at + 42);
    expect([four(local), four(local + 14), two(local + 26)], [0x04034b50, four(at + 16), name]);
    final from = local + 30 + name;
    files[ascii.decode(zip.sublist(at + 46, at + 46 + name))] = zip.sublist(from, from + size);
    at += 46 + name;
  }
  expect(at, end);
  return files;
}

void main() {
  group('the records', () {
    late Map<String, Uint8List> files;
    late List<Map<Object?, Object?>> all;
    setUp(() {
      files = filesIn(exampleRecords(DateTime(2026, 12, 31, 23, 59)));
      all = [
        for (final it in (jsonDecode(utf8.decode(files['records.json']!)) as Map)['entry'] as List)
          (it as Map)['resource'] as Map,
      ];
    });

    test('of each kind there are some, all of one person called Example', () {
      final n = <String, int>{};
      for (final it in all) {
        n.update(it['resourceType'] as String, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(n, {
        'Patient': 1,
        'Observation': 58,
        'MedicationRequest': 4,
        'Encounter': 8,
        'Immunization': 3,
        'Condition': 3,
        'DocumentReference': 2,
      });
      expect(all.first['name'], [
        {
          'given': ['Example'],
        },
      ]);
    });

    test('every day is counted back from the one given, over months of every length, and none is ahead', () {
      List<String> daysOf(DateTime today) => [
        for (final it in RegExp(r'"(\d{4}-\d\d-\d\d)[T"]').allMatches(
          utf8.decode(filesIn(exampleRecords(today))['records.json']!),
        ))
          it[1]!,
      ];
      for (final today in [DateTime(2026, 12, 31), DateTime(2028, 3, 1, 0, 1), DateTime(2027, 11, 7, 23)]) {
        final days = daysOf(today), last = DateTime.utc(today.year, today.month, today.day);
        final backs = {for (final day in days) last.difference(DateTime.parse('${day}T00:00:00Z')).inDays};
        expect([days.length, backs.reduce((a, b) => a < b ? a : b), backs.contains(667)], [78, 11, true]);
      }
      expect(daysOf(DateTime(2026, 12, 31)), contains('2026-12-20'));
    });

    test('its papers are there under the names the records give, and say whose they are', () {
      final names = [
        for (final it in all.where((it) => it['resourceType'] == 'DocumentReference'))
          (((it['content'] as List).single as Map)['attachment'] as Map)['url'],
      ];
      expect(files.keys, ['records.json', ...names]);
      for (final name in names) {
        final said = latin1.decode(files[name]!);
        expect(said, startsWith('%PDF-1.4\n'));
        expect(said, contains('Patient: Example'));
        final from = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(said)![1]!);
        expect(said.substring(from), startsWith('xref\n'));
        for (final (n, it) in RegExp(r'(\d{10}) 00000 n').allMatches(said).indexed) {
          expect(said.substring(int.parse(it[1]!)), startsWith('${n + 1} 0 obj'));
        }
      }
      expect(latin1.decode(files[names.first]!), contains('December 20, 2026'));
    });
  });

  group('the file', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('sanguity-app-test-'));
    tearDown(() => folder.deleteSync(recursive: true));
    Example opens() => Example(folder.path, DateTime.now);
    File file() => File('${folder.path}/example.json');
    const its = [Profile(3, 'Example')];

    test('there is none: nobody is', () {
      expect([opens().isMaking, opens().isIt(its), opens().drop()], [false, false, true]);
    });

    test('it has numbers only: that they are being made, then whose they are', () {
      opens().begins();
      expect(file().readAsStringSync(), '{"making":true}');
      expect([opens().isMaking, opens().isIt(its)], [true, false]);
      opens().isMade(3);
      expect(file().readAsStringSync(), '{"profile":3}');
      expect([opens().isMaking, opens().isIt(its)], [false, true]);
    });

    test('another number, another name, somebody beside them, nobody: not them', () {
      opens().isMade(3);
      for (final people in const [
        [Profile(4, 'Example')],
        [Profile(3, 'example')],
        [Profile(3, 'Example'), Profile(4, 'Ann')],
        <Profile>[],
      ]) {
        expect(opens().isIt(people), isFalse);
      }
    });

    test('dropped, it is gone; damaged, it says nothing', () {
      opens().isMade(3);
      expect(opens().drop(), isTrue);
      expect([file().existsSync(), opens().isIt(its)], [false, false]);
      for (final said in ['', '{', '[]', '{"profile":"3"}', '{"making":"yes"}']) {
        file().writeAsStringSync(said);
        expect([opens().isMaking, opens().isIt(its)], [false, false], reason: said);
      }
    });

    test('one that cannot be deleted is told', () {
      Directory('${file().path}/in the way').createSync(recursive: true);
      expect([opens().drop(), opens().putAway()], [false, null]);
    });

    test('put away, and back', () {
      opens().isMade(3);
      final back = opens().putAway()!;
      expect(file().existsSync(), isFalse);
      back();
      expect(opens().isIt(its), isTrue);
    });
  });
}
