import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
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
      Map<Object?, Object?> lastWhole() => (jsonDecode(phone.storage.values.single) as Map)['whole'] as Map;
      final whole = lastWhole();
      expect(whole, hasLength(6)); // the long ones
      expect(await dates(), year);
      expect(lastWhole(), whole); // a year of them isn't all there is

      // That counts from the last one of all there is, also once the app starts again
      final kept = jsonDecode(phone.storage.values.single) as Map<String, Object?>;
      for (final (ago, expected) in [
        (const Duration(days: 29), year),
        (const Duration(days: 31), <String>{}),
        (const Duration(days: -2), <String>{}), // the clock was ahead then
      ]) {
        phone.storage[phone.made.single] = jsonEncode({
          ...kept,
          'whole': {for (final kind in whole.keys) kind: now.subtract(ago).toIso8601String()},
        });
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
      expect(came.namesLeft, 0);
    });

    test('so many are only named that not all are read: the medicines first, and the others are counted', () async {
      hospital.records
        ..removeWhere((kind, _) => kind != 'Patient')
        ..['Procedure'] = [
          {
            'resourceType': 'Procedure',
            'id': 'p1',
            'subject': {'reference': 'Patient/$camilasId'},
            'performer': [
              for (var i = 0; i < 2100; i++) {'reference': 'Location/l$i'},
            ],
          },
        ]
        ..['MedicationRequest'] = [
          for (var i = 0; i < 5; i++)
            {
              'resourceType': 'MedicationRequest',
              'id': 'r$i',
              'subject': {'reference': 'Patient/$camilasId'},
              'medicationReference': {'reference': 'Medication/m$i'},
            },
        ]
        ..['Medication'] = [
          for (var i = 0; i < 5; i++)
            {
              'resourceType': 'Medication',
              'id': 'm$i',
              // named once more, by what's read last
              'manufacturer': {'reference': 'Location/l2099'},
            },
        ];
      final came = await all.fetch(one);
      int asked(String kind) => hospital.asked.where((one) => one.startsWith('GET $kind/')).length;
      expect([asked('Medication'), asked('Location'), came.namesLeft], [5, 1995, 105]);
      expect(recordsOf(came).keys, containsAll([for (var i = 0; i < 5; i++) 'Medication/m$i']));
    });

    test('of what is only named another than the one asked for is not taken', () async {
      final drug = idsOf('Medication').single;
      for (final wrong in [
        {'resourceType': 'Medication', 'id': 'another'},
        {'resourceType': 'Organization', 'id': drug.split('/').last},
        {'resourceType': 'Medication'},
        {'resourceType': 'Observation', 'id': 'x'},
      ]) {
        hospital.instead[drug] = (it) => it.say(wrong);
        final came = await all.fetch(one);
        final keys = entries(came).map((entry) => entry['fullUrl'] as String);
        expect(keys.where((key) => RegExp('/(Medication|Organization)/|another|/x\$').hasMatch(key)), isEmpty);
        expect(came.namesLeft, 1);
      }
    });

    test('of what is only named one that fails is counted, and the rest goes on', () async {
      hospital.records['Practitioner'] = [
        for (final asked in RegExp(r'"Practitioner/([^"]+)"').allMatches(jsonEncode(hospital.records)).toList())
          {'resourceType': 'Practitioner', 'id': asked[1]},
      ];
      for (final does in <Answering>[
        (it) => it.say('', status: 500),
        (it) => it.say('', status: 400),
        (it) => it.say('', status: 401),
        (it) => it.say('<html>'),
        (it) => it.say({'resourceType': 'OperationOutcome'}),
        hangUp,
      ]) {
        hospital.instead[idsOf('Medication').single] = does;
        final came = await all.fetch(one);
        expect(came.namesLeft, 1);
        expect(came.refused, isEmpty);
        expect(recordsOf(came).keys, containsAll({...idsOf('Practitioner'), ...idsOf('Encounter')}));
      }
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
        hospital.heads.clear();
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
      // Of results and conditions it may be for some kinds only, in either way of writing it
      const codes = 'http://terminology.hl7.org/CodeSystem';
      for (final (scope, kinds, refused) in [
        ('Observation.rs?category=$codes/observation-category|laboratory', ['Observation'], ['vitals']),
        (
          'Observation.rs?category=${Uri.encodeQueryComponent('$codes/observation-category|vital-signs')}',
          ['Observation'],
          ['lab results'],
        ),
        ('Condition.rs?category=$codes/condition-category|encounter-diagnosis', ['Condition'], ['conditions']),
        (
          'Observation.rs?category=$codes/x|laboratory patient/Observation.rs?category=$codes/x|vital-signs',
          ['Observation'],
          <String>[],
        ),
        ('Observation.rs?category=x|laboratory patient/Observation.r', ['Observation'], <String>[]),
        ('Observation.rs?status=final', ['Observation'], <String>[]), // what it means is the hospital's to say
      ]) {
        final (asked, said) = await granted('patient/$scope');
        expect(asked, kinds.toSet(), reason: scope);
        const ofTwo = ['lab results', 'vitals', 'conditions', 'diagnoses at visits'];
        final own = kinds.single == 'Observation' ? ofTwo.sublist(0, 2) : ofTwo.sublist(2);
        expect(said.where(own.contains), refused, reason: scope);
        final searches = hospital.heads.where(
          (it) => it['query']!.contains('category=') && it['query']!.contains('_count'),
        );
        expect(searches, hasLength(2 - refused.length));
        hospital.heads.clear();
      }
      for (final every in ['patient/*.rs', 'patient/*.read', null]) {
        final (asked, refused) = await granted(every);
        expect(asked, hasLength(10), reason: every);
        expect(refused, isEmpty, reason: every);
      }
    });
  });

  group('what the hospital lets Sanguity read, in its notices', () {
    Map<String, Object?> notice(String severity, String code, [String? number]) => {
      'resourceType': 'OperationOutcome',
      'issue': [
        {
          'severity': severity,
          'code': code,
          'details': {
            'coding': [
              {'code': number ?? '4119'},
            ],
          },
        },
      ],
    };

    test('a kind held back is refused, and what came of it stays', () async {
      for (final (it, isRefused) in [
        (notice('warning', 'suppressed', '59204'), true),
        (notice('warning', 'suppressed'), true),
        (notice('warning', 'processing', '59204'), true),
        (notice('error', 'processing'), true),
        (notice('fatal', 'processing'), true),
        (notice('warning', 'processing'), false),
        (notice('information', 'not-found'), false),
      ]) {
        for (final search in [
          null,
          {'mode': 'outcome'},
        ]) {
          final visit = hospital.records['Encounter']!.first;
          hospital.instead['Encounter'] = (asked) => asked.say({
            'resourceType': 'Bundle',
            'entry': [
              {'resource': visit},
              {'resource': it, 'search': ?search},
            ],
          });
          final came = await all.fetch(one);
          expect(came.refused, isRefused ? ['visits'] : isEmpty, reason: '$it');
          expect(came.skipped, 0);
          expect(recordsOf(came).keys, contains('Encounter/${(visit as Map)['id']}'));
        }
      }
    });

    test('nothing at all to be read is a fault, and no good fetch', () async {
      for (final (scope, answer) in [
        ('launch/patient patient/Patient.r openid', null),
        ('patient/*.read', (HttpRequest it) => it.say('', status: 403)),
        (
          'patient/*.read',
          (HttpRequest it) => it.say({
            'resourceType': 'Bundle',
            'entry': [
              {'resource': notice('warning', 'suppressed')},
            ],
          }),
        ),
      ]) {
        hospital.scope = scope;
        phone = FakeHospitalPhone();
        all = started();
        one = (await all.connect(willowbrook))!;
        if (answer != null) {
          for (final type in searched) {
            hospital.instead[type] = answer;
          }
        }
        await expectLater(all.fetch(one), fault(nothingSharedSaid, Trouble.signIn));
        nothingLeft();
        expect((all.all.single.lastGood, all.all.single.staysConnected), (null, true));
      }
    });
  });

  group('a hospital that answers wrongly', () {
    /// The kind is named, and the rest is there.
    Future<Fetched> named({String kind = 'visits'}) async {
      final came = await all.fetch(one);
      expect(came.refused, [kind]);
      expect(recordsOf(came).keys, containsAll(idsOf('Immunization')));
      expect(came.files.first.existsSync(), isTrue);
      return came;
    }

    Future<void> ends(String said) async {
      await expectLater(all.fetch(one), fault(said));
      nothingLeft();
      expect(all.all.single.staysConnected, isTrue);
      expect(all.all.single.lastGood, isNull);
    }

    test('for a kind: that one is named, and the rest goes on', () async {
      for (final (status, body) in [
        (400, '{"resourceType":"OperationOutcome","issue":[{"severity":"fatal","code":"invalid"}]}'),
        (404, ''),
        (302, ''),
        (200, '<html>Sign in</html>'),
        (200, '{"resourceType":"OperationOutcome","issue":[{"severity":"error","code":"suppressed"}]}'),
        (200, '{"resourceType":"Bundle","entry":['),
        (200, '{"a":${'[' * 200}${']' * 200}}'),
        // What ends it is of a wrong type
        (200, '{"resourceType":"Bundle","link":{"relation":"next","url":"x"}}'),
        (200, '{"resourceType":"Bundle","link":["next"]}'),
        (200, '{"resourceType":"Bundle","link":[{"relation":"next","url":5}]}'),
        (200, '{"resourceType":"Bundle","link":[{"relation":"next"}]}'),
        (200, '{"resourceType":"Bundle","entry":{"resource":{}}}'),
        (200, '{"resourceType":"Bundle","entry":["x"]}'),
        (200, '{"resourceType":"Bundle","total":500}'),
        (200, jsonEncode({...hospital.bundle(hospital.records['Encounter']!), 'total': 500})),
      ]) {
        hospital.instead['Encounter'] = (it) => it.say(body, status: status);
        await named();
      }
      hospital.instead['Encounter'] = (it) => it.say({'resourceType': 'Bundle', 'total': 0});
      expect((await all.fetch(one)).refused, isEmpty);
    });

    test('a kind that did not come in full is asked for in full until it does, and only that one', () async {
      /// The types of which a year was asked for.
      Future<Set<String>> years() async {
        hospital.heads.clear();
        hospital.asked.clear();
        final came = await all.fetch(one);
        await all.done(came, added: true);
        return {
          for (final (i, asked) in hospital.asked.indexed)
            if (hospital.heads[i]['query']!.contains('date=')) asked.substring(4),
        };
      }

      const others = {'Observation', 'DiagnosticReport', 'Procedure', 'DocumentReference'};
      final more = [
        for (var i = 0; i < 3; i++) {...lab('e$i'), 'resourceType': 'Encounter'},
      ];
      hospital.records['Encounter'] = more;
      for (final does in <Answering>[
        (it) => it.say('{"resourceType":"Bundle","link":5}'),
        (it) => it.say({...hospital.bundle(more), 'total': 4}),
        (it) => it.say({'resourceType': 'OperationOutcome'}),
        for (final status in [302, 400, 403, 404, 408]) ...[
          (it) => it.say('', status: status),
          (it) => it.uri.query.contains('from=') ? it.say('', status: status) : hospital.usual(it), // the second page
        ],
      ]) {
        phone = FakeHospitalPhone();
        hospital.instead.clear();
        all = started();
        one = (await all.connect(willowbrook))!;
        hospital.instead['Encounter'] = does;
        expect(await years(), isEmpty);
        expect(all.all.single.lastGood, isNotNull);
        expect(await years(), others);
        all = started(); // kept over a restart
        await all.begin();
        expect(await years(), others);
        hospital.instead.clear();
        expect(await years(), others);
        expect(await years(), {...others, 'Encounter'});
      }
    });

    test('so is one that is granted later', () async {
      hospital.scope = 'patient/Patient.r patient/Binary.r patient/Observation.rs';
      phone = FakeHospitalPhone();
      all = started();
      one = (await all.connect(willowbrook))!;
      await all.done(await all.fetch(one), added: true);
      hospital.scope = 'patient/*.rs';
      all = started();
      await all.begin();
      hospital.heads.clear();
      hospital.asked.clear();
      await all.fetch(one);
      expect(
        {
          for (final (i, asked) in hospital.asked.indexed)
            if (hospital.heads[i]['query']!.contains('date=')) asked,
        },
        {'GET Observation'},
      );
    });

    test('what it says there is counts at the end of the list only, whether of the page or of all of them', () async {
      final visits = hospital.records['Encounter'] = [
        for (var i = 0; i < 5; i++) {...lab('e$i'), 'resourceType': 'Encounter'},
      ];
      visits.add(visits.first); // sent twice, and counted twice by the server
      for (final (total, isShort) in <(int? Function(int onPage), bool)>[
        ((_) => 6, false),
        ((onPage) => onPage, false),
        ((_) => null, false),
        ((_) => 7, true),
      ]) {
        hospital.instead['Encounter'] = (it) {
          final from = int.parse(it.uri.queryParameters['from'] ?? '0'), page = visits.skip(from).take(2).toList();
          final next = from + 2 < visits.length ? '${FakeHospital.base}/Encounter?from=${from + 2}' : null;
          return it.say({...hospital.bundle(page, next: next), 'total': total(page.length)});
        };
        final came = await all.fetch(one);
        expect(came.refused, isShort ? ['visits'] : isEmpty);
        expect(recordsOf(came).keys.where((key) => key.startsWith('Encounter/')), hasLength(5));
      }
      hospital.instead['Encounter'] = (it) => it.say({
        ...hospital.bundle([visits.first]),
        'total': 500,
      });
      await named();
    });

    test('one answer at a time is taken apart', () async {
      for (final type in ['Observation?laboratory', 'Observation?vital-signs', 'Encounter', 'Procedure']) {
        hospital.records[type] = [
          for (var i = 0; i < 90; i++) {...lab('${type.hashCode}-$i'), 'resourceType': type.split('?').first},
        ];
      }
      hospital.perPage = 100;
      var now = 0, most = 0, n = 0;
      // Between the records of a page the screen has its turn: that's made long here, so that another page would get in
      await runZoned(
        () => all.fetch(one),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, f) {
            if (duration > Duration.zero || !'${StackTrace.current}'.contains('hospital/fetching.dart')) {
              return parent.createTimer(zone, duration, f);
            }
            n++;
            if (++now > most) most = now;
            return parent.createTimer(zone, const Duration(milliseconds: 20), () {
              now--;
              f();
            });
          },
        ),
      );
      expect(n, greaterThanOrEqualTo(16));
      expect(most, 1);
    });

    test("what breaks has none of the words of its error in the log", () async {
      final said = <String>[], before = debugPrint;
      debugPrint = (text, {wrapWidth}) => said.add('$text');
      try {
        await expectLater(all.fetch(one, told: (_, _) => throw StateError('Camila $camilasId')), fault(strangeSaid));
      } finally {
        debugPrint = before;
      }
      expect(said.single, contains('a fetch: StateError'));
      expect(said.single, isNot(anyOf(contains('Camila'), contains(camilasId))));
    });

    test('with 5xx, or not at all, or not with this access: that ends it', () async {
      for (final (does, said) in <(Answering, String)>[
        ((it) => it.say('', status: 500), busySaid),
        ((it) => it.say('', status: 502), busySaid),
        (hangUp, notThereSaid),
        ((it) => it.say('', status: 401), signInAgainSaid),
      ]) {
        hospital.instead['Encounter'] = does;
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
        await named();
        expect(hospital.asked.where((one) => one.contains('example') || one.contains('POST')), isEmpty);
      }
    });

    test('pages that go round, and pages without end', () async {
      hospital.instead['Encounter'] = (it) => it.say(
        hospital.bundle([], next: '${FakeHospital.base}/Encounter?from=${it.uri.query.endsWith('from=1') ? 2 : 1}'),
      );
      await named();
      var page = 0;
      hospital.instead['Encounter'] = (it) =>
          it.say(hospital.bundle([], next: '${FakeHospital.base}/Encounter?from=${page++}'));
      await named();
      expect(page, inInclusiveRange(1000, 1001));
    });

    test('a page of more than 8 MB, or with more in it than fits in the memory', () async {
      final visit = jsonEncode(hospital.records['Encounter']!.first);
      for (final body in [
        '{"resourceType":"Bundle","text":"${'x' * (8 << 20)}","entry":[{"resource":$visit}]}',
        '{"resourceType":"Bundle","text":[${'[],' * 400000}[]],"entry":[{"resource":$visit}]}',
        '{"resourceType":"Bundle","text":[${'0,' * 400000}0],"entry":[{"resource":$visit}]}',
      ]) {
        hospital.instead['Encounter'] = (it) => it.say(body);
        expect(recordsOf(await named()).keys.where((key) => key.startsWith('Encounter/')), isEmpty);
      }
    });

    test('more records than the engine could read', () async {
      var page = 0;
      hospital.instead['Encounter'] = (it) => it.say(
        hospital.bundle([
          {...lab('e${page++}'), 'resourceType': 'Encounter', 'text': 'x' * (6 << 20)},
        ], next: '${FakeHospital.base}/Encounter?from=$page'),
      );
      await ends(tooLargeSaid);
      expect(page, lessThan(9));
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

  group('the limit of 30 minutes', () {
    const second = Duration(milliseconds: 3);

    test('ends a fetch whose records go on', () async {
      hospital.takes = const Duration(milliseconds: 15);
      var page = 0;
      hospital.instead['Encounter'] = (it) =>
          it.say(hospital.bundle([], next: '${FakeHospital.base}/Encounter?from=${page++}'));
      await expectLater(hurried(() => all.fetch(one), second: second), fault(tooSlowToSaid, Trouble.later));
      expect(page, lessThan(1000)); // it wasn't the pages' own limit
      nothingLeft();
    });

    test('and only the papers, where the records are there', () async {
      hospital.records
        ..removeWhere((kind, _) => kind != 'Patient')
        ..['DocumentReference'] = [
          for (var i = 0; i < 3000; i++)
            {
              'resourceType': 'DocumentReference',
              'id': 'n$i',
              'subject': {'reference': 'Patient/$camilasId'},
              'content': [
                {
                  'attachment': {'contentType': 'text/plain', 'url': 'Binary/b$i'},
                },
              ],
            },
        ];
      hospital
        ..perPage = 1000
        ..papers.addAll({
          for (var i = 0; i < 3000; i++) 'b$i': ('text/plain', [65]),
        });
      // From the first paper on it's slow: all of them would take far longer than the limit
      hospital.instead['Binary/b0'] = (it) {
        hospital.takes = const Duration(milliseconds: 20);
        return hospital.usual(it);
      };
      final came = await hurried(() => all.fetch(one), second: second);
      expect(recordsOf(came), hasLength(3001));
      expect(came.papersLeft, inInclusiveRange(1, 2999));
      expect(came.files, hasLength(3001 - came.papersLeft));
      await all.done(came, added: true);
      hospital
        ..takes = Duration.zero
        ..heads.clear();
      hospital.records['DocumentReference']!.length = 10;
      await all.fetch(one); // the others are fetched the next time
      expect(
        {
          for (final it in hospital.heads)
            if (it['query']!.contains('date=')) Uri.splitQueryString(it['query']!)['category'],
        },
        {'laboratory', 'vital-signs', null},
      ); // and of notes all
      expect(hospital.heads.where((it) => it['query']!.contains('date=')), hasLength(4));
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
      expect(came.papersLeft, 1);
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
      expect(other.papersLeft, 7);
    });

    test('one that fails is left out and counted, and the rest goes on', () async {
      has(
        [
          for (final id in ['bad', 'good']) note(id, [('application/pdf', 'Binary/$id')]),
        ],
        {'good': ('application/pdf', pdf), 'bad': ('application/pdf', pdf)},
      );
      for (final does in <Answering>[
        (it) => it.say('', status: 500),
        (it) => it.say('', status: 400),
        (it) => it.say('', status: 401),
        (it) => it.say('', status: 429, heads: {'retry-after': '3600'}),
        (it) => it.say('', status: 302, heads: {'location': 'https://evil.example/'}),
        hangUp,
      ]) {
        hospital.instead['Binary/bad'] = does;
        final came = await all.fetch(one);
        expect((came.papersLeft, came.refused.length, names(came).length), (1, 0, 2));
        expect(urls(came, 'bad'), ['not-fetched.pdf']);
        expect(names(came), contains(urls(came, 'good').single));
      }
    });

    test('however many fail by themselves, all the others are asked for, and that holds nothing back', () async {
      has(
        [
          for (var i = 0; i < 30; i++) note('n$i', [('application/pdf', 'Binary/b$i')], date: '${2026 - i}-01-01'),
        ],
        {for (var i = 0; i < 30; i++) 'b$i': ('application/pdf', pdf)},
      );
      for (final status in [400, 401, 404, 429, 500, 503]) {
        phone = FakeHospitalPhone();
        all = started();
        one = (await all.connect(willowbrook))!;
        for (var i = 0; i < 20; i++) {
          hospital.instead['Binary/b$i'] = (it) => it.say('', status: status, heads: {'retry-after': '0'});
        }
        final tokens = hospital.forms.length, came = await all.fetch(one);
        expect((came.papersLeft, came.files.length), (20, 11), reason: '$status');
        expect(hospital.forms.length - tokens, lessThan(5)); // no new access for each of them
        await all.done(came, added: true);
        hospital.heads.clear();
        await all.fetch(one);
        expect(hospital.heads.where((it) => it['query']!.contains('date=')), hasLength(6), reason: '$status');
      }
    });

    test('where the connection was lost, notes and reports are asked for in full again', () async {
      has([
        note('a', [('application/pdf', 'Binary/a')]),
      ], {});
      hospital.instead['Binary/a'] = hangUp;
      await all.done(await all.fetch(one), added: true);
      hospital.heads.clear();
      hospital.asked.clear();
      await all.fetch(one);
      expect(
        {
          for (final (i, asked) in hospital.asked.indexed)
            if (hospital.heads[i]['query']!.contains('date=')) asked,
        },
        {'GET Observation', 'GET Encounter', 'GET Procedure'},
      );
    });

    test('a hospital that is gone by then is not asked for each of them', () async {
      has([
        for (var i = 0; i < 60; i++) note('n$i', [('application/pdf', 'Binary/b$i')]),
      ], {});
      for (var i = 0; i < 60; i++) {
        hospital.instead['Binary/b$i'] = hangUp;
      }
      final came = await all.fetch(one);
      expect(came.papersLeft, 60);
      expect(recordsOf(came), hasLength(61));
      expect(hospital.asked.where((one) => one.contains('Binary')).toSet().length, lessThan(12));
    });

    test('a note whose best form is not to be had comes in the next best', () async {
      const all4 = [
        ('text/plain', 'Binary/t'),
        ('text/html', 'Binary/h'),
        ('image/png', 'Binary/i'),
        ('application/pdf', 'Binary/p'), //
      ];
      has(
        [note('a', all4)],
        {
          't': ('text/plain', [1]),
          'h': ('text/html', [1]),
          'i': ('image/png', png),
          'p': ('application/pdf', pdf),
        },
      );
      for (final (bad, ending) in [('p', 'png'), ('i', 'html'), ('h', 'txt')]) {
        bad == 'i'
            ? hospital.papers['i'] = ('image/png', Uint8List((20 << 20) + 1)..setAll(0, png))
            : hospital.papers.remove(bad);
        final came = await all.fetch(one);
        expect('${urls(came, 'a').single}', endsWith('.$ending'));
        expect(names(came), ['records.json', urls(came, 'a').single]);
        expect(came.papersLeft, 0);
      }
      hospital.papers.clear();
      final came = await all.fetch(one);
      expect(urls(came, 'a'), ['not-fetched.pdf']);
      expect(came.papersLeft, 1);
    });

    test("those there's no room for any more aren't fetched", () async {
      final big = Uint8List(19 << 20)..setAll(0, pdf);
      has(
        [
          for (var i = 0; i < 20; i++) note('n$i', [('application/pdf', 'Binary/b$i')]),
        ],
        {for (var i = 0; i < 20; i++) 'b$i': ('application/pdf', big)},
      );
      final came = await all.fetch(one);
      final asked = hospital.asked.where((one) => one.contains('Binary/')).length;
      expect([came.files.length - 1, came.papersLeft], [10, 10]);
      expect(asked, inInclusiveRange(11, 13)); // three go at once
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
