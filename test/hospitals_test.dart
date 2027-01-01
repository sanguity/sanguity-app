import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospitals.dart';

/// Brings [bytes] for the list, or nothing, and counts how often it's asked.
class _Brings extends CachingAssetBundle {
  _Brings(this.bytes);
  List<int>? bytes;
  final asked = <String>[];

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    return switch (bytes) {
      null => throw FlutterError('Unable to load asset: $key'),
      final there => ByteData.sublistView(Uint8List.fromList(there)),
    };
  }
}

const _servers = [
  'https://a.example.org/PRD/api/FHIR/R4',
  'https://b.example.org',
  'https://b.example.org/other',
  'https://host.org/fhir/R4',
];

List<int> _list(List<String> rows, {List<String> servers = _servers, String? head}) => gzip.encode(
  utf8.encode([head ?? 'hospitals\t1\t${servers.length}\t${rows.length}', ...servers, ...rows, ''].join('\n')),
);

Hospitals _of(List<String> rows) => Hospitals(_Brings(_list(rows)));

Future<List<String>> _names(Hospitals all, String typed) async => [
  for (final it in (await all.find(typed)).found) it.name,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // As the file has them: the top ones first, then by name
  final some = _of([
    'Nebraska Medicine\tOmaha\tNE\t0',
    'Zeta Health\t\tNE\t3',
    "Children's Nebraska\tOmaha\tNE\t1",
    'NEBRASKA MEDICINE AT SHENANDOAH\tShenandoah\tIA\t0',
    "St. Mary’s “Hope” & Sons\tWinston-Salem\tNC\t2",
    'Peña Clinic\tCañon City\tCO\t1',
    'Peña Clinic\tOmaha\tNE\t1',
  ]);

  test('by its name, its town or its state, short or in full', () async {
    expect(await _names(some, 'nebraska medicine'), ['Nebraska Medicine', 'NEBRASKA MEDICINE AT SHENANDOAH']);
    expect(await _names(some, 'Omaha'), ['Nebraska Medicine', "Children's Nebraska", 'Peña Clinic']);
    expect(await _names(some, 'iowa'), ['NEBRASKA MEDICINE AT SHENANDOAH']);
    expect(await _names(some, 'ia'), ['NEBRASKA MEDICINE AT SHENANDOAH']);
    expect(await _names(some, 'north caro'), hasLength(1));
    expect(await _names(some, 'zeta nebraska'), ['Zeta Health']);
    expect(await _names(some, 'omaha, NE peña'), ['Peña Clinic']);
  });

  test('every word typed has to begin one, in any order', () async {
    expect(await _names(some, 'med neb'), ['Nebraska Medicine', 'NEBRASKA MEDICINE AT SHENANDOAH']);
    expect(await _names(some, 'neb neb neb clin'), ['Peña Clinic']);
    expect(await _names(some, 'edicine'), isEmpty);
    expect(await _names(some, 'nebraska lincoln'), isEmpty);
  });

  test('capitals, accents and marks count for nothing', () async {
    for (final typed in ['childrens', "CHILDREN'S", 'children’s', '"Childrens"']) {
      expect(await _names(some, typed), ["Children's Nebraska"], reason: typed);
    }
    for (final typed in ['pena canon', 'PEÑA CAÑON', 'Pen\u0303a can\u0303on']) {
      expect(await _names(some, typed), ['Peña Clinic'], reason: typed);
    }
    for (final typed in ['st marys hope sons', "ST. MARY'S & SONS", 'winston-salem', 'winston salem', '\u202ehope']) {
      expect(await _names(some, typed), hasLength(1), reason: typed);
    }
  });

  test('first those whose name begins with what was typed, then as the list has them', () async {
    final all = _of(['Big Lake\tOmaha\tNE\t0', 'Lake Top\t\tNE\t0', 'A Lake Site\t\tNE\t0', 'Lake Site\t\tNE\t0']);
    expect(await _names(all, 'lake'), ['Lake Top', 'Lake Site', 'Big Lake', 'A Lake Site']);
    expect(await _names(all, 'lake s'), ['Lake Site', 'A Lake Site']);
  });

  test('each with its town, state and server; the same name in two towns is there twice', () async {
    final (:found, :more) = await some.find('pena');
    expect(found, [
      (name: 'Peña Clinic', city: 'Cañon City', state: 'CO', server: Uri.parse(_servers[1])),
      (name: 'Peña Clinic', city: 'Omaha', state: 'NE', server: Uri.parse(_servers[1])),
    ]);
    expect(more, isFalse);
  });

  test('50 at most, and whether there are more', () async {
    for (final (count, begin) in [(50, true), (51, true), (50, false), (51, false)]) {
      final all = _of([for (var i = 0; i < count; i++) '${begin ? '' : 'The '}Clinic $i\t\tNE\t0']);
      final (:found, :more) = await all.find('clinic');
      expect([found.length, more], [50, count > 50]);
    }
    final both = _of([for (var i = 0; i < 60; i++) '${i.isOdd ? '' : 'The '}Clinic $i\t\tNE\t0']);
    final (:found, :more) = await both.find('clinic');
    expect([found.length, more, found.where((it) => it.name.startsWith('C')).length], [50, true, 30]);
  });

  test('nothing typed finds nothing', () async {
    for (final typed in ['', '    ', '\n\t', '--- & .', "'", '\u202e']) {
      final (:found, :more) = await some.find(typed);
      expect(found, isEmpty, reason: typed);
      expect(more, isFalse, reason: typed);
    }
  });

  test('a server is known by its whole name and the start of its path', () async {
    for (final (address, server) in [
      ('https://host.org/fhir/R4', 3),
      ('https://host.org/fhir/R4/', 3),
      ('https://host.org/fhir/R4/Patient/a?b=https://evil.com', 3),
      ('https://HOST.org:443/fhir/R4/metadata', 3),
      ('https://b.example.org', 1),
      ('https://b.example.org/', 1),
      ('https://b.example.org/others', 1),
      ('https://b.example.org/other/x', 2),
    ]) {
      expect((await some.serverOf(Uri.parse(address))).toString(), _servers[server], reason: address);
      expect(await some.isKnown(Uri.parse(address)), isTrue, reason: address);
    }
  });

  test("what only looks like one isn't known", () async {
    for (final address in [
      'https://host.org.evil.com/fhir/R4',
      'https://host.org@evil.com/fhir/R4',
      'https://evil.com/https://host.org/fhir/R4',
      'https://me@host.org/fhir/R4',
      'https://me:word@host.org/fhir/R4',
      'http://host.org/fhir/R4',
      'http://host.org:443/fhir/R4',
      'https://host.org:8443/fhir/R4',
      'https://host.org:80/fhir/R4',
      'https://host.org./fhir/R4',
      'https://a.host.org/fhir/R4',
      'https://evilhost.org/fhir/R4',
      'https://host.org',
      'https://host.org/fhir',
      'https://host.org/fhir/R45',
      'https://host.org/fhir/r4',
      'https://host.org//fhir/R4',
      'https://host.org/fhir/R4/../other',
      'https://host.org/fhir/R4/%2e%2e/other',
      'https://host.org/fhir/R4/..%2fother',
      'https://host.org/fhir/R4/..%5Cother',
      r'https://host.org/fhir/R4/..\other',
      'https://host.org/fhir/R4/%252e%252e/other',
      'https://host.org/fhir/R4/a%00',
      'wss://host.org/fhir/R4',
      '//host.org/fhir/R4',
      '/fhir/R4',
      'host.org/fhir/R4',
      '',
    ]) {
      expect(await some.isKnown(Uri.parse(address)), isFalse, reason: address);
    }
  });

  test('read once, and only when something is asked', () async {
    final brings = _Brings(_list(['A\t\tNE\t0']));
    final all = Hospitals(brings);
    await Future<void>.delayed(Duration.zero);
    expect(brings.asked, isEmpty);
    await Future.wait([all.find('a'), all.find('b'), all.isKnown(Uri.parse(_servers[0]))]);
    await all.find('a');
    expect(brings.asked, ['assets/hospitals.Z']);
  });

  group("a list that can't be read is said to be, and isn't an empty one:", () {
    const row = 'A\t\tNE\t0';
    final good = _list([for (var i = 0; i < 500; i++) 'Clinic ${i * i}\t\tNE\t0']);
    for (final (what, bytes) in <(String, List<int>?)>[
      ('missing', null),
      ('empty', []),
      ('not packed', utf8.encode('hospitals')),
      ('cut short', good.sublist(0, good.length ~/ 2)),
      ('without its end', good.sublist(0, good.length - 12)),
      ('a byte of it changed', [...good]..[good.length ~/ 2] ^= 4),
      ('another sum at its end', [...good]..[good.length - 7] ^= 1),
      ('nothing in it', gzip.encode([])),
      ('not text', gzip.encode([0xff, 0xfe])),
      ('of another kind', _list([row], head: 'others\t1\t4\t1')),
      ('of a later version', _list([row], head: 'hospitals\t2\t4\t1')),
      ('a row missing', _list([row], head: 'hospitals\t1\t4\t2')),
      ('without rows', _list([])),
      ('a row without its server', _list(['A\t\tNE'])),
      ('a server that is none', _list(['A\t\tNE\t4'])),
      ('a server before the first', _list(['A\t\tNE\t-1'])),
      ('a server not of https', _list([row], servers: ['http://a.example.org'])),
      ('a server without a name', _list([row], servers: ['https:///a'])),
    ]) {
      test(what, () async {
        final all = Hospitals(_Brings(bytes));
        final said = throwsA(isA<NoHospitals>().having((it) => it.said, 'said', noHospitalsSaid));
        await expectLater(all.find('a'), said);
        await expectLater(all.find(''), said);
        await expectLater(all.isKnown(Uri.parse('https://a.example.org')), said);
      });
    }

    test('asked again, it looks again', () async {
      final brings = _Brings(null);
      final all = Hospitals(brings);
      await expectLater(all.find('a'), throwsA(isA<NoHospitals>()));
      brings.bytes = _list([row]);
      expect(await _names(all, 'a'), ['A']);
    });
  });

  group('the list in the app', () {
    final all = Hospitals();

    test('has the hospitals, each where it belongs', () async {
      final medicine = (await all.find('nebraska medicine')).found.first;
      expect([medicine.name, medicine.city, medicine.state], ['Nebraska Medicine', 'Omaha', 'NE']);
      expect(medicine.server.scheme, 'https');
      expect(await all.serverOf(medicine.server.replace(path: '${medicine.server.path}/Patient')), medicine.server);
      final omaha = await all.find('Omaha');
      expect([omaha.found.length, omaha.more], [50, true]);
      expect(omaha.found.where((it) => it.city == 'Omaha'), isNotEmpty);
      expect(await all.isKnown(Uri.parse('https://example.org')), isFalse);
    });

    test('answers in a moment, whatever is typed', () async {
      await all.find('a');
      final many = [for (var i = 0; i < 2000; i++) i.toRadixString(36)].join(' ');
      for (final typed in ['a', 's', ' ', 'x' * 10000, 'a ' * 5000, many, 'é' * 10000, '\u{1F600}' * 5000, '\ud800']) {
        final clock = Stopwatch()..start();
        expect((await all.find(typed)).found.length, lessThanOrEqualTo(50));
        expect(clock.elapsedMilliseconds, lessThan(1000), reason: typed.substring(0, 1));
      }
    });
  });
}
