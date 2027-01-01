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

/// An organisation: its name, the number of its server, and its places, each "site, city, state", first its own.
typedef _One = (String, int, List<String>);

List<int> _list(List<_One> all, {List<String> servers = _servers, String? head}) {
  final places = all.fold(0, (sum, it) => sum + it.$3.length);
  return _packed([
    head ?? 'hospitals\t2\t${servers.length}\t${all.length}\t$places',
    ...servers,
    for (final (name, server, its) in all) ...[
      '$name\t$server\t${its.length}',
      for (final it in its) it.split(', ').join('\t'),
    ],
  ]);
}

List<int> _packed(List<String> lines) => gzip.encode(utf8.encode([...lines, ''].join('\n')));

Hospitals _of(List<_One> all) => Hospitals(_Brings(_list(all)));

Future<List<String>> _names(Hospitals all, String typed) async => [
  for (final it in (await all.find(typed)).found) it.name,
];

/// Of the first one: its name, its site, its town and its state.
Future<List<String?>> _first(Hospitals all, String typed) async {
  final it = (await all.find(typed)).found.first;
  return [it.name, it.site, it.city, it.state];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final some = _of([
    (
      'Big Plains Health',
      0,
      [
        ', , NE',
        'Plains Medicine, Omaha, NE',
        'Plains Medicine at Shenandoah, Shenandoah, IA',
        'Plains Eye Clinic, Omaha, NE',
      ],
    ),
    ("Children's Plains", 1, [', , NE', "Children's Plains Hospital, Omaha, NE"]),
    ('Peña Clinic', 1, [', , CO', 'Peña Clinic, Cañon City, CO']),
    ("St. Mary’s “Hope” & Sons", 2, [', , ', 'Front Desk, Winston-Salem, NC']),
    ('Zeta of the Mount', 3, [', , ', 'Fort Hall, Saint Paul, MN']),
  ]);

  test('by its name, or by a name, a town or a state of one of its sites, short or in full', () async {
    expect(await _names(some, 'plains'), ['Big Plains Health', "Children's Plains"]);
    expect(await _names(some, 'eye clinic'), ['Big Plains Health']);
    expect(await _names(some, 'Omaha'), ['Big Plains Health', "Children's Plains"]);
    for (final typed in ['iowa', 'ia', 'shenandoah', 'big ia', 'iowa, plains']) {
      expect(await _first(some, typed), [
        'Big Plains Health',
        'Plains Medicine at Shenandoah',
        'Shenandoah',
        'IA',
      ], reason: typed);
    }
    expect(await _names(some, 'north caro'), ["St. Mary’s “Hope” & Sons"]);
  });

  test('every word typed has to begin one of its name or of one and the same site, in any order', () async {
    expect(await _names(some, 'med big'), ['Big Plains Health']);
    expect(await _names(some, 'big big big'), ['Big Plains Health']);
    expect(await _names(some, 'eye big omaha ne'), ['Big Plains Health']);
    for (final typed in ['lains', 'eye shenandoah', 'eye iowa', 'big zeta']) {
      expect(await _names(some, typed), isEmpty, reason: typed);
    }
  });

  test('capitals, accents and marks count for nothing', () async {
    for (final typed in ['childrens', "CHILDREN'S", 'children’s', '"Childrens"']) {
      expect(await _names(some, typed), ["Children's Plains"], reason: typed);
    }
    for (final typed in ['pena canon', 'PEÑA CAÑON', 'Pen\u0303a can\u0303on']) {
      expect(await _names(some, typed), ['Peña Clinic'], reason: typed);
    }
    for (final typed in ['st marys hope sons', "ST. MARY'S & SONS", 'winston-salem', 'winston salem', '\u202ehope']) {
      expect(await _names(some, typed), ["St. Mary’s “Hope” & Sons"], reason: typed);
    }
  });

  test('saint and st, mount and mt, fort and ft are the same', () async {
    for (final typed in ['saint marys', 'st marys', 'sain mary']) {
      expect(await _names(some, typed), ["St. Mary’s “Hope” & Sons"], reason: typed);
    }
    for (final typed in ['mt', 'mount', 'mou', 'ft hall', 'fort hall', 'st paul', 'saint paul', 'zeta mt ft st']) {
      expect(await _names(some, typed), ['Zeta of the Mount'], reason: typed);
    }
  });

  test('"and", "&", "of" and "the" count for nothing beside another word', () async {
    for (final typed in ['the hope and sons', 'hope & sons', 'hope of sons', 'hope sons the']) {
      expect(await _names(some, typed), ["St. Mary’s “Hope” & Sons"], reason: typed);
    }
    for (final typed in ['of', 'the', 'of the']) {
      expect(await _names(some, typed), ['Zeta of the Mount'], reason: typed);
    }
    for (final typed in ['and', '&', 'hope an']) {
      expect(await _names(some, typed), ["St. Mary’s “Hope” & Sons"], reason: typed);
    }
  });

  test(
    'first by how many words typed begin its name, then by how many of its sites match, then as the list has them',
    () async {
      final all = _of([
        ('A Lake', 0, [', , NE', 'One, Omaha, NE']),
        ('B Lake', 0, [', , NE', 'One, Omaha, NE', 'Two, Omaha, NE', 'Three, Lincoln, NE']),
        ('C Lake', 0, [', , NE', 'One, Omaha, NE', 'Two, Omaha, NE']),
        ('Lake Rest', 0, [', , NE', 'One, Omaha, NE']),
        ('The Lake & Shore', 0, [', , NE', 'One, Omaha, NE']),
      ]);
      expect(await _names(all, 'lake'), ['Lake Rest', 'The Lake & Shore', 'B Lake', 'C Lake', 'A Lake']);
      expect(await _names(all, 'lake and shore').then((it) => it.first), 'The Lake & Shore');
      expect(await _names(all, 'lake omaha'), ['Lake Rest', 'The Lake & Shore', 'B Lake', 'C Lake', 'A Lake']);
      expect(await _names(all, 'omaha'), ['B Lake', 'C Lake', 'A Lake', 'Lake Rest', 'The Lake & Shore']);
      expect(await _names(all, 'lake sh'), ['The Lake & Shore']);
      expect(await _names(all, 'one b'), ['B Lake']);
    },
  );

  test('two words in a row beat more sites; its own states are no sites', () async {
    final all = _of([
      (
        'Lake General',
        0,
        [', , NE', 'One, Omaha, NE', 'Two, Omaha, NE', 'General Shore, Omaha, NE', 'Shore, Omaha, NE'],
      ),
      ('Lake Shore', 0, [', , NE', 'One, Omaha, NE']),
    ]);
    expect(await _names(all, 'lake shore'), ['Lake Shore', 'Lake General']);
    final states = _of([
      ('A Lake', 0, [', , IA', ', , KS', ', , MO', ', , NE', 'One, Omaha, NE']),
      ('B Lake', 0, [', , NE', 'One, Omaha, NE', 'Two, Omaha, NE']),
    ]);
    expect(await _names(states, 'lake'), ['B Lake', 'A Lake']);
  });

  test('one without any place is found by the first words of its name, after all others', () async {
    final all = _of([
      ('Boys Town', 0, [', , ']),
      ('Boys Town Hospital', 0, [', , ']),
      ('Boys With One', 0, [', , IA']),
      ('Boys With Two', 0, [', , ', ', Reno, NV']),
      ('Saint Elsewhere', 0, [', , ']),
      ('The Boys & Girls', 0, [', , ']),
      ('Zeta', 0, [', , ', 'Boys Town Annex, Omaha, NE']),
    ]);
    expect(await _names(all, 'boys town omaha'), ['Zeta', 'Boys Town', 'Boys Town Hospital', 'The Boys & Girls']);
    expect(await _names(all, 'boys town hosp omaha'), ['Boys Town Hospital', 'Boys Town', 'The Boys & Girls']);
    expect(await _names(all, 'boys and girls omaha'), ['The Boys & Girls', 'Boys Town', 'Boys Town Hospital']);
    expect(await _first(all, 'boys lincoln'), ['Boys Town', null, '', '']);
    expect(await _names(all, 'boys'), hasLength(6)); // all of them in full, with Zeta's
    for (final typed in ['omaha town', 'town boys lincoln', 'st lincoln', 'saint lincoln', 'lincoln boys']) {
      expect(await _names(all, typed), typed == 'omaha town' ? ['Zeta'] : isEmpty, reason: typed);
    }
    expect(await _names(all, 'saint else lincoln'), ['Saint Elsewhere']);
    expect(await _names(all, 'st'), ['Saint Elsewhere']);
  });

  test('50 at most of both kinds together', () async {
    for (final (full, rest) in [(30, 20), (30, 21), (50, 1), (0, 51)]) {
      final all = _of([
        for (var i = 0; i < rest; i++) ('Clinic A$i', 0, [', , ']),
        for (var i = 0; i < full; i++) ('Clinic B$i', 0, [', , NE']),
      ]);
      final (:found, :more) = await all.find('clinic ne');
      expect([found.length, more], [50, full + rest > 50]);
      expect(found.where((it) => it.state == 'NE'), hasLength(full));
      expect(found.take(full).every((it) => it.state == 'NE'), isTrue);
    }
  });

  test('a lone st, mount or the like is no word in a row once more is typed', () async {
    final all = _of([
      ('BC Health', 0, [', , ', 'One, Saint Louis, MO', 'Two, Saint Louis, MO']),
      ('Mount Vale', 0, [', , ', 'One, Louisville, KY', 'Mount Fort, Louisville, KY']),
      ('St. Tam', 0, [', , LA']),
    ]);
    for (final typed in ['st louis', 'saint louis', 'st lo']) {
      expect(await _names(all, typed), ['BC Health', 'St. Tam'], reason: typed);
    }
    expect(await _names(all, 'st'), ['St. Tam', 'BC Health']);
    expect(await _names(all, 'st tam'), ['St. Tam']);
  });

  test('a name that was typed needs no site; one of several states is not picked', () async {
    final all = _of([
      ('Carla', 0, [', , NE', 'Carla Two, Omaha, NE']),
      ('Carlb', 0, [', , IA', ', , NE', 'Carlb Two, Omaha, NE']),
    ]);
    expect(await _first(all, 'carla'), ['Carla', null, '', 'NE']);
    expect(await _first(all, 'carlb'), ['Carlb', null, '', '']);
    expect(await _first(all, 'carlb ne'), ['Carlb', null, '', 'NE']);
  });

  test('the same name at two servers is there twice, each with what tells it apart', () async {
    final all = _of([
      ('Carelo', 0, [', , ', 'Carelo West, Reno, NV', 'Carelo West Annex, Reno, NV']),
      ('CARELO', 1, [', , NE']),
      ('Carelo', 3, [', , ', 'Carelo East, Boston, MA']),
    ]);
    final (:found, :more) = await all.find('carelo');
    expect(found, [
      (name: 'Carelo', site: 'Carelo West', city: 'Reno', state: 'NV', server: Uri.parse(_servers[0])),
      (name: 'Carelo', site: 'Carelo East', city: 'Boston', state: 'MA', server: Uri.parse(_servers[3])),
      (name: 'CARELO', site: null, city: '', state: 'NE', server: Uri.parse(_servers[1])),
    ]);
    expect(more, isFalse);
  });

  test('of several sites, the one that says most of what was typed, and then the shortest name', () async {
    final all = _of([
      (
        'Plains Health',
        0,
        [
          ', , MA',
          'Boston Eyes, Wellesley, MA',
          'General Hospital Annex, Boston, MA',
          'General Hospital, Boston, MA',
          'Lab, Wellesley, MA',
        ],
      ),
    ]);
    expect(await _first(all, 'boston'), ['Plains Health', 'General Hospital', 'Boston', 'MA']);
    expect(await _first(all, 'boston eyes'), ['Plains Health', 'Boston Eyes', 'Wellesley', 'MA']);
    expect(await _first(all, 'general hospital annex boston'), [
      'Plains Health',
      'General Hospital Annex',
      'Boston',
      'MA',
    ]);
  });

  test('of several sites in the town typed, the one called most like the organisation', () async {
    final all = _of([
      (
        'The Plains General',
        0,
        [', , MA', 'Lab, Boston, MA', 'Boston Lab, Boston, MA', 'Plainsfield General Hospital, Boston, MA'],
      ),
    ]);
    expect(await _first(all, 'boston'), ['The Plains General', 'Plainsfield General Hospital', 'Boston', 'MA']);
    expect(await _first(all, 'boston lab'), ['The Plains General', 'Boston Lab', 'Boston', 'MA']);
  });

  test('50 at most, and whether there are more', () async {
    for (final count in [50, 51]) {
      final all = _of([
        for (var i = 0; i < count; i++) ('Clinic $i', 0, [', , NE']),
      ]);
      final (:found, :more) = await all.find('clinic');
      expect([found.length, more], [50, count > 50]);
    }
  });

  test('nothing typed finds nothing', () async {
    for (final typed in ['', '    ', '\n\t', '--- .', "'", '\u202e']) {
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

  test('a machine of the list is known whatever the path, and only as plainly', () async {
    for (final yes in ['https://host.org/oauth2/token', 'https://HOST.org:443/', 'https://b.example.org']) {
      expect(await some.isOnList(Uri.parse(yes)), isTrue, reason: yes);
    }
    for (final no in [
      'https://evilhost.org/fhir/R4',
      'https://host.org.evil.com/fhir/R4',
      'https://me@host.org/fhir/R4',
      'https://host.org:8443/fhir/R4',
      'http://host.org/fhir/R4',
      '/fhir/R4',
    ]) {
      expect(await some.isOnList(Uri.parse(no)), isFalse, reason: no);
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
      'https://host.org/fhir/R4/..;/other',
      'https://host.org/fhir/R4/%2e%2e;/other',
      'https://host.org/fhir/R4/a/...',
      'https://host.org/fhir/R4/..a',
      'https://host.org/fhir/R4/%c0%ae%c0%ae/other',
      'https://host.org/fhir/R4/%C1%9C',
      'https://host.org/fhir/R4/%e0%80%ae%e0%80%ae/other',
      'https://host.org/fhir/R4/a%E0%80%AF',
      'https://host.org/fhir/R4/%f0%80%80%ae/other',
      'wss://host.org/fhir/R4',
      '//host.org/fhir/R4',
      '/fhir/R4',
      'host.org/fhir/R4',
      '',
    ]) {
      expect(await some.isKnown(Uri.parse(address)), isFalse, reason: address);
    }
  });

  test('each read once, and only when something is asked', () async {
    final brings = _Brings(
      _list([
        ('A', 0, [', , ']),
      ]),
    );
    final all = Hospitals(brings);
    await Future<void>.delayed(Duration.zero);
    expect(brings.asked, isEmpty);
    await Future.wait([all.find('a'), all.find('b')]);
    await all.find('a');
    expect(brings.asked, ['assets/hospitals.Z']);
    await Future.wait([all.isKnown(Uri.parse(_servers[0])), all.serverOf(Uri.parse(_servers[1]))]);
    await all.isKnown(Uri.parse(_servers[0]));
    expect(brings.asked, ['assets/hospitals.Z', 'assets/hospitals.Z']);
  });

  test('a server is known without looking at the hospitals', () async {
    final all = Hospitals(_Brings(_packed(['hospitals\t2\t1\t1\t1', _servers[0], 'no organisation', 'no place'])));
    expect(await all.isKnown(Uri.parse(_servers[0])), isTrue);
    await expectLater(all.find('no'), throwsA(isA<NoHospitals>()));
    expect(await all.isKnown(Uri.parse(_servers[0])), isTrue);
  });

  group("a list that can't be read is said to be, and isn't an empty one:", () {
    const one = ('A', 0, [', , NE']);
    final said = throwsA(isA<NoHospitals>().having((it) => it.said, 'said', noHospitalsSaid));
    final good = _list([
      for (var i = 0; i < 500; i++) ('Clinic ${i * i}', 0, [', , NE']),
    ]);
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
      ('of another kind', _list([one], head: 'others\t2\t4\t1\t1')),
      ('of an earlier version', _list([one], head: 'hospitals\t1\t4\t2')),
      ('of a later version', _list([one], head: 'hospitals\t3\t4\t1\t1')),
      ('a place missing', _list([one], head: 'hospitals\t2\t4\t1\t2')),
      ('without hospitals', _list([])),
      ('without servers', _list([one], servers: [])),
      ('a server not of https', _list([one], servers: ['http://a.example.org'])),
      ('a server with a user', _list([one], servers: ['https://me@a.example.org'])),
      ('a server with an empty user', _list([one], servers: ['https://@a.example.org'])),
      ('a server at another port', _list([one], servers: ['https://a.example.org:8443'])),
      (
        'with a line begun after its last',
        gzip.encode([
          ...gzip.decode(_list([one], servers: ['https://a.example.org'])),
          0x41,
        ]),
      ),
      ('a server without a name', _list([one], servers: ['https:///a'])),
      (
        'without the end of its last line',
        gzip.encode(utf8.encode('hospitals\t2\t1\t1\t1\nhttps://a.example.org\nA\t0\t1\n\t\tNE')),
      ),
    ]) {
      test(what, () async {
        final all = Hospitals(_Brings(bytes));
        await expectLater(all.find('a'), said);
        await expectLater(all.find(''), said);
        await expectLater(all.isKnown(Uri.parse('https://a.example.org')), said);
      });
    }

    for (final (what, bytes) in [
      (
        'a place cut off',
        _list([
          ('A', 0, [', ']),
        ]),
      ),
      (
        'a server that is none',
        _list([
          ('A', 4, [', , ']),
        ]),
      ),
      (
        'a server before the first',
        _list([
          ('A', -1, [', , ']),
        ]),
      ),
      (
        'an organisation without a place',
        _list([
          ('A', 0, []),
          ('B', 0, [', , ', ', , ']),
        ]),
      ),
      ('more places than it has', _packed(['hospitals\t2\t1\t1\t1', _servers[0], 'A\t0\t2', '\t\t'])),
      ('fewer places than it has', _packed(['hospitals\t2\t1\t1\t2', _servers[0], 'A\t0\t1', '\t\t', '\t\t'])),
    ]) {
      test(what, () async => expectLater(Hospitals(_Brings(bytes)).find('a'), said));
    }

    test('asked again, it looks again', () async {
      final brings = _Brings(null);
      final all = Hospitals(brings);
      await expectLater(all.find('a'), throwsA(isA<NoHospitals>()));
      brings.bytes = _list([one]);
      expect(await _names(all, 'a'), ['A']);
    });
  });

  group('the list in the app', () {
    final all = Hospitals();

    /// The name and the site of the first so many, each as one text.
    Future<List<String>> first(int count, String typed) async => [
      for (final it in (await all.find(typed)).found.take(count)) '${it.name}, ${it.site}, ${it.city}',
    ];

    // Nebraska Medicine and Massachusetts General Hospital are there as sites of these
    for (final (typed, count, name) in [
      ('omaha', 5, 'The Nebraska Medical Center, NEBRASKA MEDICAL CENTER, Omaha'),
      ('omaha ne', 5, 'The Nebraska Medical Center'),
      ('nebraska medicine', 1, 'The Nebraska Medical Center, Nebraska Medicine, Omaha'),
      ('nebraska medicine omaha', 1, 'The Nebraska Medical Center, Nebraska Medicine, Omaha'),
      ('boston', 5, 'Mass General Brigham'),
      ('massachusetts general hospital', 1, 'Mass General Brigham'),
      ('rochester', 10, 'Mayo Clinic'),
      ('upmc pittsburgh', 1, 'MyUPMC'),
      ('barnes jewish hospital st louis', 1, 'BJC Healthcare & Washington University'),
      ('mt sinai new york', 5, 'MountSinai'),
      ('baylor scott and white', 1, 'Baylor Scott & White Health'),
      ('st louis', 1, 'BJC Healthcare & Washington University'),
      ('st lo', 1, 'BJC Healthcare & Washington University'),
      ('mercy hospital st louis', 10, 'Mercy'),
      ('boys town omaha', 5, 'Boys Town'),
      ('bon secours richmond', 5, 'Bon Secours'),
    ]) {
      test('"$typed" has $name among the first $count', () async {
        expect(await first(count, typed), contains(startsWith(name)));
      });
    }

    test('has one result for an organisation at a server, and no server that is none', () async {
      final (:found, :more) = await all.find('carelon');
      expect([for (final it in found) it.name], ['Carelon']);
      expect(more, isFalse);
      for (final typed in ['a', 'boston', 'health']) {
        final found = (await all.find(typed)).found;
        expect({for (final it in found) (it.name, it.server)}, hasLength(found.length));
        for (final it in found) {
          expect(await all.serverOf(it.server.replace(path: '${it.server.path}/Patient')), it.server);
        }
      }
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
