import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospital/fetching.dart';
import 'package:sanguity_app/hospital/phone_side.dart';
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospital/signing_in.dart';
import 'package:sanguity_app/hospitals.dart';
import 'package:sanguity_app/phone/phone.dart' show PhoneFailed;

import 'fake_hospital.dart';

Matcher fault(String said, [Trouble? trouble]) => throwsA(
  isA<HospitalFault>()
      .having((it) => it.said, 'said', said)
      .having((it) => it.trouble, 'trouble', trouble ?? isA<Trouble>()),
);

/// As fetched, and the engine has them.
Future<Fetched> fetched(Connections all, Connection one) async {
  final came = await all.fetch(one);
  await all.done(came, added: true);
  return came;
}

Map<String, Object?> part(String jwt, int n) =>
    jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(jwt.split('.')[n])))) as Map<String, Object?>;

void main() {
  late FakeHospital hospital;
  late FakeHospitalPhone phone;
  late Directory cache;

  /// The app, started anew with what the phone has.
  Connections started({String practice = ''}) =>
      Connections(phone, listed(), cache: cache, client: client, practice: practice);

  setUp(() async {
    hospital = FakeHospital();
    phone = FakeHospitalPhone();
    cache = newFolder();
    await hospital.open();
  });

  void answer(String what, Object? body, {int status = 200}) =>
      hospital.instead[what] = (it) => it.say(body, status: status);

  /// Nothing is kept, and nothing was asked with a code.
  void nothingCame() {
    expect(phone.storage, isEmpty);
    expect(phone.keyIds, isEmpty);
    expect(hospital.forms, isEmpty);
  }

  group('the page to sign in', () {
    test('asks for what the app reads, with a proof that only it can give', () async {
      final all = started();
      await all.connect(willowbrook);
      final page = phone.pages.single, asked = page.queryParameters;
      expect('$page', startsWith('${FakeHospital.root}/oauth2/authorize?'));
      expect(asked['response_type'], 'code');
      expect(asked['client_id'], client);
      expect(asked['redirect_uri'], 'com.sanguity.app://connected');
      expect(asked['aud'], '${willowbrook.server}');
      expect(asked['code_challenge_method'], 'S256');
      final scopes = asked['scope']!.split(' ');
      expect(
        scopes,
        containsAll(['launch/patient', 'openid', 'fhirUser', 'patient/Observation.rs', 'patient/Binary.r']),
      );
      expect(scopes, hasLength(19));
      expect(scopes.join(), isNot(contains('offline')));

      final form = hospital.forms.first, verifier = form['code_verifier']!;
      expect(verifier.length, inInclusiveRange(43, 128));
      expect(
        asked['code_challenge'],
        base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', ''),
      );
      expect('$page', isNot(contains(verifier)));
      expect(form, {
        'grant_type': 'authorization_code',
        'code': 'the-code',
        'redirect_uri': 'com.sanguity.app://connected',
        'client_id': client,
        'code_verifier': verifier,
      });

      await all.connect(willowbrook);
      expect(phone.pages.last.queryParameters['state'], isNot(asked['state']));
      expect(phone.pages.last.queryParameters['code_challenge'], isNot(asked['code_challenge']));
    });

    test('keeps what the address of it has already', () async {
      hospital.says['authorization_endpoint'] = '${FakeHospital.root}/oauth2/authorize?site=a%20b';
      await started().connect(willowbrook);
      expect(phone.pages.single.queryParameters, containsPair('site', 'a b'));
    });

    test("is the hospital's own, or one on the list", () async {
      hospital.says['authorization_endpoint'] = 'https://other.example/login';
      expect(await started().connect(willowbrook), isNotNull);
    });

    for (final name in ['authorization_endpoint', 'token_endpoint', 'registration_endpoint']) {
      test('is not shown where the $name is elsewhere', () async {
        for (final no in [
          'https://evil.example/oauth2/x',
          'http://fhir.willowbrook.example/PRD/oauth2/x',
          'https://fhir.willowbrook.example:8443/PRD/oauth2/x',
          'https://me:word@fhir.willowbrook.example/PRD/oauth2/x',
          'https://fhir.willowbrook.example.evil.example/x',
          'javascript:alert(1)',
          '/oauth2/x',
          '',
        ]) {
          hospital.says[name] = no;
          await expectLater(started().connect(willowbrook), fault(elsewhereSaid), reason: no);
        }
        expect(phone.pages, isEmpty);
        nothingCame();
      });
    }

    test("isn't shown where the hospital says nothing sensible", () async {
      const what = '.well-known/smart-configuration';
      Future<void> says(Object? body, String said, {int status = 200}) async {
        // (it isn't below the address that the others are)
        hospital.instead['.well-known/smart-configuration'] = (it) => it.say(body, status: status);
        await expectLater(started().connect(willowbrook), fault(said), reason: '$what: $body');
      }

      await says('<html>', noSuchWaySaid);
      await says({'authorization_endpoint': 5}, noSuchWaySaid);
      await says('', busySaid, status: 503);
      await says('', strangeSaid, status: 302);
      expect(phone.pages, isEmpty);
    });

    test("isn't for a hospital that isn't on the list, nor for Epic's practice server in an ordinary build", () async {
      for (final no in [
        'https://evil.example/R4',
        '${willowbrook.server}/below',
        'https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4',
      ]) {
        final hospitalThere = (name: 'X', site: null, city: '', state: '', server: Uri.parse(no));
        await expectLater(started().connect(hospitalThere), fault(notOnListSaid), reason: no);
      }
      expect(hospital.asked, isEmpty);
      expect(started().practice, isNull);
      expect(started(practice: 'https://fhir.epic.com/R4').practice!.server, Uri.parse('https://fhir.epic.com/R4'));
    });

    test('there is none in a build without a number of its own', () {
      expect(Connections(phone, listed(), cache: cache).isThere, isFalse);
      expect(started().isThere, isTrue);
    });
  });

  group('what the page comes back with', () {
    test('closed, or a no, is null and leaves nothing', () async {
      final all = started();
      for (final said in <Uri? Function(String state)>[
        (_) => null,
        (state) => Uri.parse('com.sanguity.app://connected?error=access_denied&state=$state'),
        (state) => Uri.parse('com.sanguity.app://connected?error=access_denied'),
      ]) {
        phone.person = (page) async => said(page.queryParameters['state']!);
        expect(await all.connect(willowbrook), isNull);
      }
      nothingCame();
      expect(all.all, isEmpty);
    });

    test('a code is taken only with our own word, and only once there', () async {
      for (final no in [
        'com.sanguity.app://connected?code=x',
        'com.sanguity.app://connected?code=x&state=',
        'com.sanguity.app://connected?code=x&state=STATEx',
        'com.sanguity.app://connected?code=x&state=STATE&state=STATE',
        'com.sanguity.app://connected?code=x&code=y&state=STATE',
        'com.sanguity.app://connected?code=&state=STATE',
        'com.sanguity.app://connected?state=STATE',
        'com.sanguity.app://connected?code=x&state=STATE&error=server_error',
        'com.sanguity.app://connected?error=access_denied&state=other',
        'com.sanguity.app://connected.evil?code=x&state=STATE',
        'com.sanguity.app://connected:80?code=x&state=STATE',
        'com.sanguity.app://me@connected?code=x&state=STATE',
        'com.sanguity.app://connected/there?code=x&state=STATE',
        'com.sanguity.application://connected?code=x&state=STATE',
        'https://connected?code=x&state=STATE',
        'com.sanguity.app://connected?code=%ff&state=STATE',
      ]) {
        phone.person = (page) async => Uri.parse(no.replaceAll('STATE', page.queryParameters['state']!));
        await expectLater(started().connect(willowbrook), fault(notBackSaid), reason: no);
      }
      nothingCame();
    });

    test("a code from another sign-in, with that one's word, isn't taken", () async {
      late Uri first;
      phone.person = (page) async {
        first = (await FakeHospitalPhone.allows(page))!;
        return null;
      };
      final all = started();
      await all.connect(willowbrook);
      phone.person = (_) async => first;
      await expectLater(all.connect(willowbrook), fault(notBackSaid));
      nothingCame();
    });

    test('one sign-in at a time; and after it, or a fault, the next may go', () async {
      final back = Completer<Uri?>(), shown = Completer<void>(), all = started();
      phone.person = (_) {
        shown.complete();
        return back.future;
      };
      final first = all.connect(willowbrook);
      await shown.future;
      await expectLater(all.connect(willowbrook), fault(signingInSaid));
      back.complete(null);
      expect(await first, isNull);
      phone.person = (_) async => throw StateError('no browser');
      await expectLater(all.connect(willowbrook), fault(phoneCantSaid));
      phone.person = FakeHospitalPhone.allows;
      expect(await all.connect(willowbrook), isNotNull);
    });

    test('a code the hospital refuses, or whose answer is none, leaves nothing', () async {
      for (final (body, status, said) in [
        ({'error': 'invalid_grant'}, 400, notSignedInSaid),
        ({'token_type': 'Bearer'}, 200, strangeSaid),
        ({'access_token': 'a\r\nx: y'}, 200, strangeSaid),
        ('<html>', 200, strangeSaid),
        ('', 500, busySaid),
        ({'access_token': 'a'}, 200, notSharedSaid), // whose?
        ({'access_token': 'a', 'patient': '../Patient/x'}, 200, notSharedSaid),
      ]) {
        answer('token', body, status: status);
        await expectLater(started().connect(willowbrook), fault(said), reason: '$body');
      }
      nothingCame();
    });

    test("whoever it is has to be who the hospital's answer named", () async {
      for (final (body, status, said) in [
        ({'resourceType': 'Patient', 'id': 'somebody-else'}, 200, otherPatientSaid),
        ({'resourceType': 'OperationOutcome'}, 200, strangeSaid),
        ('<html>', 200, strangeSaid),
        ('', 403, notSharedSaid),
      ]) {
        answer('Patient/$camilasId', body, status: status);
        await expectLater(started().connect(willowbrook), fault(said), reason: '$body');
      }
      expect(phone.storage, isEmpty);
      expect(phone.keyIds, isEmpty);
    });
  });

  group('connected', () {
    test('says whose records they are, and registers the phone once', () async {
      final all = started(), one = (await all.connect(willowbrook))!;
      expect((one.name, one.born, one.patient), ('Camila Maria Lopez', DateTime(1987, 9, 12), camilasId));
      expect((one.hospital, one.staysConnected, one.until, one.lastGood), (willowbrook, true, null, null));
      expect(all.all, hasLength(1));

      final id = phone.made.single;
      expect(utf8.encode(id).length, inInclusiveRange(1, 100)); // what the phone takes
      expect(hospital.registered.single, {
        'software_id': client,
        'jwks': {
          'keys': [
            {'kty': 'RSA', 'n': 'modulus-of-$id', 'e': 'AQAB', 'kid': id, 'alg': 'RS384', 'use': 'sig'},
          ],
        },
      });
      expect(hospital.heads[hospital.asked.indexOf('POST register')]['authorization'], 'Bearer access-1');
    });

    test('what the phone keeps has no access, no code, no proof and no key in it', () async {
      final all = started();
      await fetched(all, (await all.connect(willowbrook))!);
      final kept = phone.storage.values.single;
      for (final secret in [
        'access-1', 'the-code', hospital.forms.first['code_verifier']!, 'modulus', //
        phone.pages.single.queryParameters['state']!,
      ]) {
        expect(kept, isNot(contains(secret)));
      }
    });

    test('where to register is asked of the server too, and is else beside where access is', () async {
      Map<String, Object?> described(String at) => {
        'rest': [
          {
            'security': {
              'extension': [
                {
                  'url': 'http://fhir-registry.smarthealthit.org/StructureDefinition/oauth-uris',
                  'extension': [
                    {'url': 'register', 'valueUri': at},
                  ],
                },
              ],
            },
          },
        ],
      };
      final all = started();
      await all.connect(willowbrook);
      expect(hospital.heads[hospital.asked.indexOf('GET metadata')]['epic-client-id'], client);
      expect(hospital.asked, contains('POST register'));

      hospital.instead['there'] = (it) => it.say({'client_id': 'G'});
      answer('metadata', described('${FakeHospital.root}/there'));
      expect((await all.connect(willowbrook))!.staysConnected, isTrue);
      expect(hospital.asked, contains('POST there'));

      hospital.says['registration_endpoint'] = '${FakeHospital.root}/named/there';
      hospital.asked.clear();
      await all.connect(willowbrook);
      expect(hospital.asked, isNot(contains('GET metadata')));
      expect(hospital.asked, contains('POST there'));

      // One that's elsewhere is never told of the phone's key, nor given the access
      hospital.says.remove('registration_endpoint');
      hospital.asked.clear();
      phone = FakeHospitalPhone();
      answer('metadata', described('https://evil.example/register'));
      expect((await started().connect(willowbrook))!.staysConnected, isFalse);
      expect(hospital.asked.where((one) => one.startsWith('POST')), ['POST token']);
    });

    test('where the phone is refused, the connection is for now only', () async {
      for (final (body, status) in [
        ({'error': 'invalid_client'}, 400),
        ({'client_id': 5}, 201),
        ('', 500),
      ]) {
        answer('register', body, status: status);
        phone = FakeHospitalPhone();
        final all = started(), one = (await all.connect(willowbrook))!;
        expect(one.staysConnected, isFalse);
        expect(one.until!.difference(DateTime.now()).inMinutes, inInclusiveRange(58, 60));
        expect(phone.keyIds, isEmpty);
        expect((await fetched(all, one)).files, isNotEmpty);

        // It's remembered, and asks for a sign-in once the app starts again
        final later = started();
        await later.begin();
        expect(later.all.single.lastGood, isNotNull);
        await expectLater(later.fetch(later.all.single), fault(signInAgainSaid, Trouble.signIn));
      }
    });

    test("where the phone can't make a key too; and where it can't keep a word, nothing is left", () async {
      phone.onMakeKey = () async => throw StateError('no');
      expect((await started().connect(willowbrook))!.staysConnected, isFalse);
      phone = FakeHospitalPhone()..onKeep = () async => throw StateError('no');
      await expectLater(started().connect(willowbrook), fault(phoneCantSaid));
      expect(phone.keyIds, isEmpty);
    });
  });

  group('later', () {
    test("access comes by the phone's key, signed for this hospital and for five minutes", () async {
      final first = started();
      await first.connect(willowbrook);
      hospital.forms.clear();
      phone.pages.clear();

      final all = started();
      await all.begin();
      await fetched(all, all.all.single);
      expect(phone.pages, isEmpty);
      final form = hospital.forms.single, jwt = form['assertion']!, id = phone.made.single;
      expect(form['grant_type'], 'urn:ietf:params:oauth:grant-type:jwt-bearer');
      expect(form['client_id'], 'G-this-phone');
      expect(part(jwt, 0), {'alg': 'RS384', 'typ': 'JWT', 'kid': id});
      final said = part(jwt, 1), now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(said.keys, unorderedEquals(['iss', 'sub', 'aud', 'jti', 'iat', 'nbf', 'exp']));
      expect(
        (said['iss'], said['sub'], said['aud']),
        ('G-this-phone', 'G-this-phone', '${FakeHospital.root}/oauth2/token'),
      );
      expect((said['exp'] as int) - (said['iat'] as int), 300);
      expect(now - (said['iat'] as int), inInclusiveRange(55, 90));
      expect(said['nbf'], said['iat']);
      expect(jwt.split('.')[2], FakeHospitalPhone.signature(id, ascii.encode(jwt.substring(0, jwt.lastIndexOf('.')))));

      hospital.forms.clear();
      await fetched(all, all.all.single); // the hour isn't over
      expect(hospital.forms, isEmpty);
      await fetched(started(), all.all.single);
      expect(part(hospital.forms.single['assertion']!, 1)['jti'], isNot(said['jti']));
    });

    test('where the hospital ended it the key goes, and the person signs in again', () async {
      await started().connect(willowbrook);
      answer('token', {'error': 'invalid_grant'}, status: 400);
      final all = started();
      await all.begin();
      await expectLater(all.fetch(all.all.single), fault(signInAgainSaid, Trouble.signIn));
      expect(phone.keyIds, isEmpty);
      expect((all.all.single.staysConnected, all.all.single.until != null), (false, true));
      hospital.asked.clear();
      final again = started();
      await again.begin();
      await expectLater(again.fetch(again.all.single), fault(signInAgainSaid, Trouble.signIn));
      expect(hospital.asked, isEmpty);
    });

    test('any other fault is tried again later, and nothing is dropped', () async {
      await started().connect(willowbrook);
      for (final (body, status, said) in [
        ({'error': 'invalid_client'}, 400, notNowSaid),
        ({'error': 'invalid_grant'}, 500, busySaid),
        ('<html>', 200, strangeSaid),
        ('', 404, notNowSaid),
      ]) {
        answer('token', body, status: status);
        final all = started();
        await all.begin();
        await expectLater(all.fetch(all.all.single), fault(said, Trouble.later), reason: '$body $status');
        expect(all.all.single.staysConnected, isTrue);
      }
    });

    test("a phone that can't just now, as a locked one, loses no connection", () async {
      await started().connect(willowbrook);
      final kept = {...phone.storage};
      final all = started();
      await all.begin();
      for (final (error, said) in [(PhoneFailed('Later.'), 'Later.'), (StateError('/data/x'), phoneCantSaid)]) {
        phone.onSign = phone.onKept = phone.onKeys = phone.onKeep = phone.onDropKey = phone.onDropKept = () async =>
            throw error;
        await expectLater(all.fetch(all.all.single), fault(said, Trouble.later));
        expect(all.all.single.staysConnected, isTrue);
        await expectLater(started().begin(), fault(said));
        phone.onKept = null;
        await expectLater(started().begin(), fault(said)); // by the keys
      }
      phone.onSign = phone.onKeys = phone.onKeep = phone.onDropKey = phone.onDropKept = null;
      expect(phone.storage, kept);
      expect(phone.keyIds, hasLength(1));
      await fetched(all, all.all.single);
      expect(all.all.single.hospital, willowbrook);

      // Nor does signing in again, where the phone can't make another key
      phone.onMakeKey = () async => throw PhoneFailed('Later.');
      expect((await all.connect(willowbrook))!.staysConnected, isTrue);
      expect(phone.keyIds, phone.made);
    });

    test("a wrong clock isn't taken for an end, and is said in words", () async {
      await started().connect(willowbrook);
      answer('token', {'error': 'invalid_grant'}, status: 400);
      for (final (off, said) in [
        (const Duration(hours: 1), 'about 1 hour,'),
        (const Duration(hours: -1), 'about 1 hour,'),
        (const Duration(minutes: 7, seconds: 30), 'about 7 minutes,'),
        (const Duration(days: 400), 'about 400 days,'),
      ]) {
        hospital.clock = off;
        final all = started();
        await all.begin();
        await expectLater(
          all.fetch(all.all.single),
          throwsA(
            isA<HospitalFault>()
                .having((it) => it.trouble, 'trouble', Trouble.clock)
                .having((it) => it.said, 'said', allOf(contains(said), contains('by itself'))),
          ),
        );
        expect(phone.keyIds, hasLength(1));
        expect(all.all.single.staysConnected, isTrue);
      }
    });

    test('a key the phone lost is an end too', () async {
      await started().connect(willowbrook);
      phone.keyIds.clear();
      final all = started();
      await all.begin();
      await expectLater(all.fetch(all.all.single), fault(signInAgainSaid, Trouble.signIn));
      expect(all.all.single.staysConnected, isFalse);
    });

    test("access for somebody else isn't used", () async {
      await started().connect(willowbrook);
      hospital
        ..patient = 'somebody-else'
        ..asked.clear();
      final all = started();
      await all.begin();
      await expectLater(all.fetch(all.all.single), fault(otherPatientSaid));
      expect(hospital.asked.where((one) => one.contains('Patient')), isEmpty);
    });
  });

  group('several', () {
    test('two people at one hospital are two, and one of them signing in again takes their own place', () async {
      final all = started(), camila = (await all.connect(willowbrook))!;
      await fetched(all, camila);
      hospital
        ..patient = 'ben'
        ..records['Patient']!.add({'resourceType': 'Patient', 'id': 'ben', 'name': []});
      final ben = (await all.connect(willowbrook))!;
      expect((ben.name, ben.born), ('', null));
      expect(all.all.map((one) => one.patient), [camilasId, 'ben']);
      expect(phone.keyIds, hasLength(2));

      hospital.patient = camilasId;
      final again = (await all.connect(willowbrook))!;
      expect(again.lastGood, isNotNull);
      expect(all.all.map((one) => one.patient), [camilasId, 'ben']); // in its place
      final later = started();
      await later.begin();
      expect(later.all.map((one) => one.patient), [camilasId, 'ben']);
      expect(phone.keyIds, {phone.made[1], phone.made[2]});
      expect(phone.storage.keys.toSet(), phone.keyIds);
      await fetched(all, camila); // the one from before is found all the same

      await all.disconnect(ben);
      expect(all.all.map((one) => one.patient), [camilasId]);
      expect(phone.keyIds, {phone.made[2]});
      expect(phone.storage.keys, [phone.made[2]]);
      await expectLater(all.fetch(ben), fault(signInAgainSaid, Trouble.signIn));
    });

    test("one person at two hospitals is two, and neither's access goes to the other", () async {
      final otherOne = (name: 'Other', site: null, city: 'Omaha', state: 'NE', server: Uri.parse(other));
      final all = started();
      for (final one in [(await all.connect(willowbrook))!, (await all.connect(otherOne))!]) {
        await fetched(all, one);
      }
      expect(all.all.map((one) => one.hospital), [willowbrook, otherOne]);
      expect(phone.keyIds, hasLength(2));
      final given = {
        for (final isOther in [false, true])
          isOther: {
            for (final (i, asked) in hospital.asked.indexed)
              if (asked.contains('other.example') == isOther) ?hospital.heads[i]['authorization'],
          },
      };
      expect(given, {
        false: {'Bearer access-1', 'Bearer access-2'},
        true: {'Bearer access-3', 'Bearer access-4'},
      });
    });

    test('a sign-in again without a new key leaves the earlier key its use', () async {
      final all = started();
      await all.connect(willowbrook);
      answer('register', '', status: 400);
      expect((await all.connect(willowbrook))!.staysConnected, isTrue);
      expect(all.all, hasLength(1));
      expect(phone.keyIds, {phone.made.first});
    });
  });

  /// Each step of signing in, and what has it do something else there.
  final steps = <String, void Function(Future<void> Function() does)>{
    'the page': (does) => phone.person = (page) async {
      await does();
      return null;
    },
    'access for the code': (does) => hospital.instead['token'] = (_) => does(),
    'whose records they are': (does) => hospital.instead['Patient/$camilasId'] = (_) => does(),
    'the new key': (does) => phone.onMakeKey = does,
    'registering it': (does) => hospital.instead['register'] = (_) => does(),
    'signing with it': (does) => phone.onSign = does,
    'the first access with it': (does) =>
        hospital.instead['token'] = (it) => hospital.asked.contains('POST register') ? does() : hospital.usual(it),
    'keeping it': (does) => phone.onKeep = does,
    'having kept it': (does) => phone.onceKept = does,
    'dropping the earlier key': (does) => phone.onDropKey = does,
    'dropping what was kept of it': (does) => phone.onDropKept = does,
  };

  /// Signs in and stops for good at a step, as where the app ended there. Then all works again.
  Future<void> endAt(void Function(Future<void> Function() does) step) async {
    final there = Completer<void>();
    hospital.asked.clear();
    step(() {
      if (!there.isCompleted) there.complete();
      return Completer<void>().future;
    });
    unawaited(started().connect(willowbrook).then((_) {}, onError: (_) {}));
    await there.future.timeout(const Duration(seconds: 10));
    phone.works();
    hospital.instead.clear();
  }

  group('the app ended while signing in', () {
    for (final MapEntry(key: step, value: at) in steps.entries) {
      test('again, at $step: then there is one that works, with no key but its own', () async {
        final first = started();
        await fetched(first, (await first.connect(willowbrook))!);
        await endAt(at);
        final all = started();
        await all.begin();
        expect(all.all.single.staysConnected, isTrue);
        expect(all.all.single.lastGood, isNotNull);
        final isNew = const {
          'having kept it',
          'dropping the earlier key',
          'dropping what was kept of it',
        }.contains(step);
        expect(phone.keyIds, {isNew ? phone.made.last : phone.made.first});
        expect(phone.storage.keys, phone.keyIds);
        await fetched(all, all.all.single);
      });
    }

    test('the first time, at any step: nothing is left, or all is there', () async {
      for (final MapEntry(key: step, value: at) in steps.entries.take(9)) {
        phone = FakeHospitalPhone();
        await endAt(at);
        final all = started();
        await all.begin();
        expect(all.all, hasLength(step == 'having kept it' ? 1 : 0), reason: step);
        expect(phone.keyIds, phone.storage.keys.toSet(), reason: step);
      }
    });
  });

  group('signing in again that fails at', () {
    for (final MapEntry(key: step, value: at) in steps.entries.take(8)) {
      test('$step leaves the earlier one as it was', () async {
        final all = started();
        await fetched(all, (await all.connect(willowbrook))!);
        final kept = {...phone.storage};
        hospital.asked.clear();
        at(() async => throw PhoneFailed('Later.'));
        const tellsIt = {'the page', 'access for the code', 'whose records they are', 'keeping it'};
        final came = all.connect(willowbrook);
        tellsIt.contains(step)
            ? await expectLater(came, throwsA(isA<HospitalFault>()))
            : expect((await came)!.staysConnected, isTrue); // the earlier one, which goes on
        phone.works();
        hospital.instead.clear();
        expect(phone.storage, kept);
        expect(phone.keyIds, {phone.made.first});
        expect(all.all.single.staysConnected, isTrue);
        await fetched(all, all.all.single);
      });
    }

    test("the clock: that's said, and nothing is connected", () async {
      hospital
        ..clock = const Duration(hours: 1)
        ..instead['token'] = (it) => hospital.asked.contains('POST register')
            ? it.say({'error': 'invalid_grant'}, status: 400)
            : hospital.usual(it);
      final all = started();
      await expectLater(
        all.connect(willowbrook),
        throwsA(isA<HospitalFault>().having((it) => it.trouble, 'trouble', Trouble.clock)),
      );
      expect(phone.keyIds, isEmpty);
      expect(all.all, isEmpty);
    });
  });

  group('at the start', () {
    test("no key goes where the phone can't say what's kept, and it's asked again", () async {
      await started().connect(willowbrook);
      phone.onKept = () async => throw StateError('no');
      final all = started();
      await expectLater(all.begin(), fault(phoneCantSaid));
      expect(phone.keyIds, hasLength(1));
      phone.onKept = null;
      await all.begin();
      expect(all.all, hasLength(1));
    });

    test('what is damaged of them is dropped, and the others stay', () async {
      await started().connect(willowbrook);
      phone.storage.addAll({'a': '{"hospital"', 'b': '[]', 'c': '{"hospital": []}'});
      final all = started();
      await all.begin();
      expect(all.all.single.name, 'Camila Maria Lopez');
      expect(phone.storage.keys, phone.made);
    });

    test('files of a fetch are gone at the start', () async {
      final all = started();
      await all.fetch((await all.connect(willowbrook))!);
      expect(cache.listSync(recursive: true), isNotEmpty);
      await started().begin();
      expect(cache.listSync(recursive: true), isEmpty);
    });
  });

  test("disconnected although the phone can't: the key is gone, and it's said", () async {
    final all = started(), one = (await all.connect(willowbrook))!;
    phone.onDropKept = () async => throw StateError('no');
    await expectLater(all.disconnect(one), fault(phoneCantSaid));
    expect(phone.keyIds, isEmpty);
    expect(all.all.single.staysConnected, isFalse);
    phone.onDropKept = null;
    await all.disconnect(one);
    expect(all.all, isEmpty);
  });

  test("the list that's in the app doesn't know Epic's practice server", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await Hospitals().isOnList(Uri.parse('https://fhir.epic.com/x')), isFalse);
    expect(await Hospitals().isKnown(Uri.parse('https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4')), isFalse);
  });

  test(
    'the phone without a key says so',
    () => expect(FakeHospitalPhone().sign('x', ascii.encode('')), throwsA(isA<KeyGone>())),
  );
}
