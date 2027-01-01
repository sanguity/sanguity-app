import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospital/fetching.dart';
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospital/signing_in.dart';

import 'fake_hospital.dart';

Matcher fault(String said, [Trouble? trouble]) => throwsA(
  isA<HospitalFault>()
      .having((it) => it.said, 'said', said)
      .having((it) => it.trouble, 'trouble', trouble ?? isA<Trouble>()),
);

void main() {
  late FakeHospital hospital;
  late FakeHospitalPhone phone;
  late Directory cache;
  late Connections all;
  late Connection one;

  Connections started() => Connections(phone, listed(), cache: cache, client: client);

  setUp(() async {
    hospital = FakeHospital();
    phone = FakeHospitalPhone();
    cache = newFolder();
    await hospital.open();
    all = started();
    one = (await all.connect(willowbrook))!;
    hospital.asked.clear();
    hospital.heads.clear();
    hospital.mostAtOnce = 0;
  });

  List<Map<String, Object?>> entries(Fetched came) {
    final bundle = jsonDecode(came.files.first.readAsStringSync()) as Map<String, Object?>;
    expect((bundle['resourceType'], bundle['type']), ('Bundle', 'collection'));
    return (bundle['entry'] as List).cast();
  }

  Map<String, Map<String, Object?>> recordsOf(Fetched came) => {
    for (final entry in entries(came))
      if (entry['resource'] case final Map<String, Object?> it) '${it['resourceType']}/${it['id']}': it,
  };

  Iterable<String> idsOf(String kind) =>
      hospital.records[kind]!.map((it) => '${kind.split('?').first}/${(it as Map)['id']}');
  Map<String, Object?> lab(String id, {String? whose = 'Patient/$camilasId', Object? value = 5.1}) => {
    'resourceType': 'Observation',
    'id': id,
    if (whose != null) 'subject': {'reference': whose},
    'valueQuantity': {'value': value},
  };
  List<String> names(Fetched came) => [for (final file in came.files) file.uri.pathSegments.last];

  void nothingLeft() => expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);

  group('the records', () {
    test('each kind, page by page, as one bundle that the engine can tell the hospital by', () async {
      final told = <(String, int)>[];
      hospital.takes = const Duration(milliseconds: 20);
      final came = await all.fetch(one, told: (kind, n) => told.add((kind, n)));
      final records = recordsOf(came);
      expect(records.keys.first, 'Patient/$camilasId');
      for (final kind in hospital.records.keys.where((kind) => !['Patient', 'Medication'].contains(kind))) {
        expect(records.keys, containsAll(idsOf(kind)), reason: kind);
      }
      expect(records.keys.where((key) => key.startsWith('OperationOutcome')), isEmpty);
      expect(entries(came), hasLength(records.length));
      for (final entry in entries(came)) {
        final it = entry['resource'] as Map;
        expect(entry['fullUrl'], '${willowbrook.server}/${it['resourceType']}/${it['id']}');
      }
      expect(came.skipped, 0);
      expect(came.refused, isEmpty);
      expect(told, containsAllInOrder([('vitals', 2), ('vitals', 4)]));
      expect(hospital.mostAtOnce, 3);

      final searched = [
        for (final (i, asked) in hospital.asked.indexed)
          if (!asked.contains('/') && !hospital.heads[i]['query']!.contains('from='))
            (asked, hospital.heads[i]['query']!),
      ];
      expect(searched, hasLength(12));
      for (final (asked, query) in searched) {
        expect(query, allOf(contains('patient=$camilasId'), contains('_count=100')), reason: asked);
      }
      expect(hospital.heads.map((it) => it['authorization']).toSet(), {'Bearer access-2'}); // the key's own
      expect(hospital.heads.map((it) => it['cookie']).toSet(), {null});
    });

    test('a number comes as it was sent', () async {
      hospital.instead['Observation'] = (it) =>
          it.say(jsonEncode(hospital.bundle([lab('a', value: 'HERE')])).replaceAll('"HERE"', '5.10'));
      expect((await all.fetch(one)).files.first.readAsStringSync(), contains('"value":5.10}'));
    });

    test('all there is at first, then a year of the long kinds, and all again after a month', () async {
      Future<Set<String>> dates({bool added = true}) async {
        hospital.asked.clear();
        hospital.heads.clear();
        await all.done(await all.fetch(all.all.single), added: added);
        return {
          for (final (i, asked) in hospital.asked.indexed)
            if (Uri.splitQueryString(hospital.heads[i]['query']!)['date'] case final date?)
              '${asked.substring(4)} $date',
        };
      }

      expect(await dates(added: false), isEmpty);
      expect(all.all.single.lastGood, isNull);
      expect(await dates(), isEmpty); // as the engine didn't have those
      expect(all.all.single.lastGood!.difference(DateTime.now()).inMinutes, 0);
      final now = DateTime.now(), since = DateTime(now.year - 1, now.month, now.day).toIso8601String().substring(0, 10);
      final year = {
        for (final type in ['Observation', 'DiagnosticReport', 'Encounter', 'Procedure', 'DocumentReference'])
          '$type ge$since',
      };
      expect(await dates(), year);

      // That counts from the last one of all there is, also once the app starts again
      final kept = jsonDecode(phone.storage.values.single) as Map<String, Object?>;
      for (final (ago, expected) in [
        (const Duration(days: 29), year),
        (const Duration(days: 31), <String>{}),
        (const Duration(days: -2), <String>{}), // the clock was ahead then
      ]) {
        phone.storage[phone.made.single] = jsonEncode({...kept, 'lastWhole': now.subtract(ago).toIso8601String()});
        all = started();
        await all.begin();
        expect(await dates(), expected, reason: '$ago');
      }
    });

    test('what a record only names is read once, and what that names too', () async {
      hospital.records['Medication'] = [
        {
          ...hospital.records['Medication']!.single! as Map,
          'manufacturer': {'reference': 'Organization/maker'},
        },
      ];
      hospital.records['Organization'] = [
        {'resourceType': 'Organization', 'id': 'maker', 'name': 'Maker'},
      ];
      final came = await all.fetch(one), records = recordsOf(came);
      expect(records.keys, containsAll([...idsOf('Medication'), 'Organization/maker']));
      final alone = hospital.asked.where((one) => one.contains('/')).toList();
      expect(alone.toSet(), hasLength(alone.length));
      // Those that aren't there any more (404) don't stop it: the records have their names beside the number
      expect(alone.where((one) => one.startsWith('GET Practitioner/')), isNotEmpty);
      expect(records.keys.where((key) => key.startsWith('Practitioner/')), isEmpty);
      expect(alone.where((one) => one.contains('Encounter/')), isEmpty);
    });

    test("another person's, or one that doesn't say whose it is, is left out and counted", () async {
      hospital.records['Observation?laboratory'] = [
        lab('mine'),
        lab('mine-in-full', whose: '${willowbrook.server}/Patient/$camilasId'),
        lab('bens', whose: 'Patient/ben'),
        lab('nobodys', whose: null),
        lab('elsewhere', whose: 'https://other.example/PRD/api/FHIR/R4/Patient/$camilasId'),
        lab('inside', whose: '#$camilasId'),
        {
          ...lab('both'),
          'patient': {'reference': 'Patient/ben'},
        },
        {...lab('x'), 'id': '../../records'},
        {...lab('x')}..remove('id'),
        {'resourceType': 'Patient', 'id': 'ben'},
        lab('mine'),
        null,
        'text',
      ];
      final came = await all.fetch(one);
      final labs = recordsOf(came).keys.where((key) => key.startsWith('Observation/')).toSet()
        ..removeAll(idsOf('Observation?vital-signs'));
      expect(labs, {'Observation/mine', 'Observation/mine-in-full'});
      expect(came.skipped, 8);
      expect(came.files.first.readAsStringSync(), isNot(contains('ben"')));
    });

    test("no records at all where the patient isn't the one who signed in", () async {
      hospital.instead['Patient/$camilasId'] = (it) => it.say({'resourceType': 'Patient', 'id': 'ben'});
      await expectLater(all.fetch(one), fault(otherPatientSaid));
      expect(hospital.asked, ['GET Patient/$camilasId']);
      nothingLeft();
    });
  });

  group('what the hospital lets Sanguity read', () {
    test('a kind it refuses is named, and the rest goes on', () async {
      for (final what in ['MedicationDispense', 'DocumentReference', idsOf('Medication').single]) {
        hospital.instead[what] = (it) => it.say('', status: 403);
      }
      final came = await all.fetch(one);
      expect(came.refused, ['pharmacy fills', 'notes', 'names of medicines']);
      expect(recordsOf(came).keys, containsAll(idsOf('Encounter')));
    });

    test("what it didn't grant isn't asked for; and it may say so in any of its ways", () async {
      Future<(Set<String>, List<String>)> granted(Object? scope) async {
        hospital.scope = scope;
        phone = FakeHospitalPhone();
        all = started();
        one = (await all.connect(willowbrook))!;
        hospital.asked.clear();
        final came = await all.fetch(one);
        return (
          {
            for (final asked in hospital.asked)
              if (!asked.contains('/')) asked.substring(4),
          },
          came.refused,
        );
      }

      for (final scope in [
        'patient/Observation.rs',
        'patient/Patient.r patient/Observation.read',
        'patient/Observation.rs?category=http://terminology.hl7.org/CodeSystem/observation-category|laboratory',
        'launch/patient patient/Observation.cruds patient/Encounter.cud patient/Condition.write Procedure.rs openid',
        'user/Observation.*',
      ]) {
        final (asked, refused) = await granted(scope);
        expect(asked, {'Observation'}, reason: scope);
        expect(refused, containsAll(['reports', 'medicines', 'visits', 'conditions', 'notes']), reason: scope);
        expect(refused, isNot(contains('lab results')));
      }
      for (final every in ['patient/*.rs', 'patient/*.read', null]) {
        final (asked, refused) = await granted(every);
        expect(asked, hasLength(10), reason: every);
        expect(refused, isEmpty, reason: every);
      }
    });
  });

  group('a hospital that answers wrongly', () {
    Future<void> ends(String said) async {
      await expectLater(all.fetch(one), fault(said));
      nothingLeft();
      expect(all.all.single.staysConnected, isTrue);
      expect(all.all.single.lastGood, isNull);
    }

    test('any fault but a refusal ends it, with nothing kept', () async {
      for (final (status, body, said) in [
        (500, '', busySaid),
        (404, '', strangeSaid),
        (302, '', strangeSaid),
        (200, '<html>Sign in</html>', strangeSaid),
        (200, '{"resourceType":"OperationOutcome"}', strangeSaid),
        (200, '{"resourceType":"Bundle","entry":[', strangeSaid),
        (200, '{"a":${'[' * 200}${']' * 200}}', strangeSaid),
      ]) {
        hospital.instead['Encounter'] = (it) => it.say(body, status: status);
        await ends(said);
      }
    });

    test('pages that lead elsewhere', () async {
      for (final no in [
        'https://other.example/PRD/api/FHIR/R4/Encounter?page=2',
        'https://evil.example/Encounter',
        'http://fhir.willowbrook.example/PRD/api/FHIR/R4/Encounter?page=2',
        '/PRD/oauth2/token',
        '../../../../x',
      ]) {
        hospital.instead['Encounter'] = (it) => it.say(hospital.bundle([], next: no));
        hospital.asked.clear();
        await ends(elsewhereSaid);
        expect(hospital.asked.where((one) => one.contains('example') || one.contains('POST')), isEmpty);
      }
    });

    test('pages that go round, and pages without end', () async {
      hospital.instead['Encounter'] = (it) => it.say(
        hospital.bundle([], next: '${FakeHospital.base}/Encounter?from=${it.uri.query.endsWith('from=1') ? 2 : 1}'),
      );
      await ends(strangeSaid);
      var page = 0;
      hospital.instead['Encounter'] = (it) =>
          it.say(hospital.bundle([], next: '${FakeHospital.base}/Encounter?from=${page++}'));
      await ends(strangeSaid);
      expect(page, inInclusiveRange(1000, 1001));
    });

    test('more records than the engine could read', () async {
      var page = 0;
      hospital.instead['Encounter'] = (it) => it.say(
        hospital.bundle([
          {...lab('e${page++}'), 'resourceType': 'Encounter', 'text': 'x' * (4 << 20)},
        ], next: '${FakeHospital.base}/Encounter?from=$page'),
      );
      await ends(tooLargeSaid);
      expect(page, lessThan(12));
    });

    test('access that ends on the way is renewed once; else the person signs in', () async {
      hospital.instead['Encounter'] = (it) =>
          it.headers.value('authorization') == 'Bearer access-2' ? it.say('', status: 401) : hospital.usual(it);
      final came = await all.fetch(one);
      expect(recordsOf(came).keys, containsAll(idsOf('Encounter')));
      expect(hospital.forms, hasLength(3));
      hospital.instead['Encounter'] = (it) => it.say('', status: 401);
      await expectLater(all.fetch(one), fault(signInAgainSaid, Trouble.signIn));
      expect(hospital.forms, hasLength(4));
      expect(phone.keyIds, hasLength(1));
    });
  });

  group('a busy hospital', () {
    test('is left alone as long as it says, twice, and then the fetch ends', () async {
      final times = <DateTime>[];
      hospital.instead['Encounter'] = (it) {
        times.add(DateTime.now());
        return times.length < 3
            ? it.say('', status: times.length == 1 ? 429 : 503, heads: {'retry-after': '1'})
            : hospital.usual(it);
      };
      expect(recordsOf(await all.fetch(one)).keys, containsAll(idsOf('Encounter')));
      expect(times[1].difference(times[0]).inMilliseconds, greaterThanOrEqualTo(990));
      expect(times[2].difference(times[1]).inMilliseconds, greaterThanOrEqualTo(990));

      for (final (wait, asked) in [('0', 3), ('3600', 1)]) {
        var n = 0;
        hospital.instead['Encounter'] = (it) {
          n++;
          return it.say('', status: 429, heads: {'retry-after': wait});
        };
        await expectLater(all.fetch(one), fault(busySaid, Trouble.later));
        expect(n, asked);
      }
    });

    test('disconnecting meanwhile ends it at once, and nothing is left', () async {
      final waits = Completer<void>();
      hospital.instead['Encounter'] = (it) async {
        await it.say('', status: 503, heads: {'retry-after': '60'});
        if (!waits.isCompleted) waits.complete();
      };
      final going = expectLater(all.fetch(one), fault(stoppedSaid));
      await waits.future;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await all.disconnect(one);
      await going.timeout(const Duration(seconds: 5));
      nothingLeft();
      expect(all.all, isEmpty);
      expect(phone.keyIds, isEmpty);
    });
  });

  test('two at once are one', () async {
    final both = await Future.wait([all.fetch(one), all.fetch(one)]);
    expect(both[0].files.first.path, both[1].files.first.path);
    expect(hospital.asked.where((one) => one == 'GET Procedure'), hasLength(1));
  });

  test('each fetch has a folder of its own, gone once the engine has the files', () async {
    final first = await all.fetch(one), second = await all.fetch(one);
    expect(first.files.first.parent.path, isNot(second.files.first.parent.path));
    await all.done(first, added: true);
    expect(first.files.first.parent.existsSync(), isFalse);
    expect(second.files.first.existsSync(), isTrue);
    await all.done(second, added: false);
    nothingLeft();
  });

  group('the papers', () {
    final pdf = [...ascii.encode('%PDF-1.7 a letter'), 0, 255], png = [0x89, ...ascii.encode('PNG\r\n'), 1];

    Map<String, Object?> note(String id, List<(String type, String url)> forms, {String? date, int? size}) => {
      'resourceType': 'DocumentReference',
      'id': id,
      'subject': {'reference': 'Patient/$camilasId'},
      'date': ?date,
      'content': [
        for (final (type, url) in forms)
          {
            'attachment': {'contentType': type, 'url': url, 'size': ?size},
          },
      ],
    };

    List<Object?> urls(Fetched came, String id) => [
      for (final one in recordsOf(came)['DocumentReference/$id']!['content'] as List) (one as Map)['attachment']['url'],
    ];

    void has(List<Map<String, Object?>> notes, Map<String, (String, List<int>)> papers) {
      hospital.records.removeWhere((kind, _) => kind != 'Patient');
      hospital.records['DocumentReference'] = notes;
      hospital.papers.addAll(papers);
    }

    test("Camila's: the page and not the rtf, one named twice once, a report's parts side by side", () async {
      hospital.papers.addAll(papersOf(hospital.records));
      final came = await all.fetch(one), records = recordsOf(came);
      final forms = [
        for (final record in records.values) ...[
          for (final one in record['content'] as List? ?? const []) (one as Map)['attachment'] as Map,
          for (final one in record['presentedForm'] as List? ?? const []) one as Map,
        ],
      ];
      expect(forms.map((form) => form['contentType']).toSet(), {'text/html'});
      expect(forms.map((form) => form['url']).toSet(), names(came).skip(1).toSet());
      expect(forms.length, greaterThan(came.files.length - 1)); // one is in a report and in a note
      expect(hospital.asked.where((one) => one.contains('Binary/')), hasLength(came.files.length - 1));
      final report = records.values.firstWhere((record) => (record['presentedForm'] as List?)?.length == 2);
      expect((report['presentedForm'] as List).map((form) => (form as Map)['title']), ['Narrative', 'Impression']);
      for (final (i, asked) in hospital.asked.indexed) {
        if (asked.contains('Binary/')) expect(hospital.heads[i]['accept'], '*/*');
      }
    });

    test('of each note one form: a pdf, else a picture, a page, a text', () async {
      const four = [
        ('text/rtf', 'Binary/r'), ('text/plain', 'Binary/t'), ('text/html', 'Binary/h'), ('image/png', 'Binary/i'), //
      ];
      has(
        [
          note('a', [...four, ('application/pdf', 'Binary/p')]),
          note('b', four),
          note('c', four.sublist(0, 3)),
          note('d', four.sublist(0, 2)),
          note('e', four.sublist(0, 1)),
          note('f', [('application/pdf', '${willowbrook.server}/Binary/p2'), ('application/pdf', 'Binary/p')]),
        ],
        {
          'r': ('text/rtf', [1]),
          't': ('text/plain', [1]),
          'h': ('text/html', [1]),
          'i': ('image/png', png),
          'p': ('application/pdf', pdf),
          'p2': ('application/pdf', pdf),
        },
      );
      final came = await all.fetch(one);
      String ending(Object? url) => '$url'.split('.').last;
      expect(
        [
          for (final id in ['a', 'b', 'c', 'd']) ...urls(came, id).map(ending),
        ],
        ['pdf', 'png', 'html', 'txt'],
      );
      expect(urls(came, 'e'), ['not-fetched']);
      expect(urls(came, 'f'), hasLength(2));
      expect(hospital.asked, isNot(contains('GET Binary/r')));
      expect(names(came), hasLength(6));
      expect(came.files.firstWhere((file) => file.path.endsWith('${urls(came, 'a').single}')).readAsBytesSync(), pdf);
    });

    test("no name of the hospital's is a file's, and no address but its own is asked", () async {
      const bad = [
        '../../../databases/records', 'Binary/../../x', 'Binary/..', 'https://evil.example/Binary/x', 'records.json', //
        'file:///data/x',
        'Binary/x?y=z',
        'Binary/a/b',
        'https://other.example/PRD/api/FHIR/R4/Binary/x',
        '',
        'paper-1.pdf',
      ];
      has(
        [
          for (final (i, url) in bad.indexed) note('n$i', [('application/pdf', url)]),
          note('good', [('application/pdf; name="../../evil.sh"', 'Binary/good')]),
        ],
        {'good': ('application/pdf', pdf)},
      );
      final came = await all.fetch(one);
      expect(names(came), ['records.json', 'paper-1.pdf']);
      for (var i = 0; i < bad.length; i++) {
        expect(urls(came, 'n$i'), ['not-fetched'], reason: bad[i]);
      }
      expect(hospital.asked.where((one) => one.contains('Binary')), ['GET Binary/good']);
      expect(cache.listSync(recursive: true).whereType<File>(), hasLength(2));
    });

    test("one that isn't there, is too large or isn't what it's called has no file, and the rest goes on", () async {
      has(
        [
          for (final id in ['gone', 'login', 'json', 'empty', 'good', 'huge'])
            note(id, [(id == 'json' ? 'text/html' : 'application/pdf', 'Binary/$id')]),
          note('said', [('application/pdf', 'Binary/said')], size: (20 << 20) + 1),
        ],
        {
          'login': ('text/html', utf8.encode('<html>Sign in</html>')),
          'json': ('application/fhir+json', utf8.encode('{}')),
          'empty': ('application/pdf', []),
          'huge': ('application/pdf', Uint8List((20 << 20) + 1)..setAll(0, pdf)),
          'said': ('application/pdf', pdf),
          'good': ('application/pdf', pdf),
        },
      );
      final came = await all.fetch(one);
      expect(names(came), hasLength(2));
      expect(came.files.last.path, endsWith('${urls(came, 'good').single}'));
      expect(hospital.asked, isNot(contains('GET Binary/said')));
      expect(came.refused, isEmpty);

      hospital.instead['Binary/good'] = (it) => it.say('', status: 403);
      final other = await all.fetch(one);
      expect(names(other), ['records.json']);
      expect(other.refused, ['papers']);
      hospital.instead['Binary/good'] = (it) => it.say('', status: 500);
      await expectLater(all.fetch(one), fault(busySaid));
    });

    test('200 MB in all, the newest first', () async {
      final big = Uint8List(19 << 20)..setAll(0, pdf);
      has(
        [
          for (var i = 0; i < 14; i++) note('n$i', [('application/pdf', 'Binary/b$i')], date: '20${10 + i}-01-01'),
        ],
        {for (var i = 0; i < 14; i++) 'b$i': ('application/pdf', big)},
      );
      final came = await all.fetch(one);
      final kept = {
        for (var i = 0; i < 14; i++)
          if (names(came).contains(urls(came, 'n$i').single)) i,
      };
      expect(kept, hasLength(10)); // 190 MB
      expect(
        kept,
        containsAll([for (var i = 6; i < 14; i++) i]),
      ); // three go at once, so the last few may change places
    });
  });
}
