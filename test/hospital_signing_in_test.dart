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
      expect(asked['redirect_uri'], 'https://sanguity.com/app/connected');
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
        'redirect_uri': 'https://sanguity.com/app/connected',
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

    test("isn't shown where all of it is at another hospital of the list", () async {
      hospital.says.addAll({
        'authorization_endpoint': 'https://other.example/PRD/oauth2/authorize',
        'token_endpoint': 'https://other.example/PRD/oauth2/token',
        'registration_endpoint': 'https://other.example/PRD/oauth2/register',
      });
      await expectLater(started().connect(willowbrook), fault(elsewhereSaid));
      expect(phone.pages, isEmpty);
      nothingCame();
    });

    for (final name in ['authorization_endpoint', 'token_endpoint', 'registration_endpoint']) {
      test('is not shown where the $name is elsewhere', () async {
        for (final no in [
          'https://evil.example/oauth2/x',
          'https://other.example/PRD/oauth2/x',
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
        (state) => Uri.parse('https://sanguity.com/app/connected?error=access_denied&state=$state'),
        (state) => Uri.parse('https://sanguity.com/app/connected?error=access_denied'),
      ]) {
        phone.person = (page) async => said(page.queryParameters['state']!);
        expect(await all.connect(willowbrook), isNull);
      }
      nothingCame();
      expect(all.all, isEmpty);
    });

    test('a code is taken only with our own word, and only once there', () async {
      for (final no in [
        'https://sanguity.com/app/connected?code=x',
        'https://sanguity.com/app/connected?code=x&state=',
        'https://sanguity.com/app/connected?code=x&state=STATEx',
        'https://sanguity.com/app/connected?code=x&state=STATE&state=STATE',
        'https://sanguity.com/app/connected?code=x&code=y&state=STATE',
        'https://sanguity.com/app/connected?code=&state=STATE',
        'https://sanguity.com/app/connected?state=STATE',
        'https://sanguity.com/app/connected?code=x&state=STATE&error=server_error',
        'https://sanguity.com/app/connected?error=access_denied&state=other',
        'https://sanguity.com.evil.example/app/connected?code=x&state=STATE',
        'https://sanguity.com:80/app/connected?code=x&state=STATE',
        'https://me@sanguity.com/app/connected?code=x&state=STATE',
        'https://sanguity.com/app/connected/there?code=x&state=STATE',
        'com.sanguity.app://connected?code=x&state=STATE',
        'http://sanguity.com/app/connected?code=x&state=STATE',
        'https://sanguity.com/?code=x&state=STATE',
        'https://sanguity.com/app/connected/?code=x&state=STATE',
        'https://sanguity.com/app/connected?code=%ff&state=STATE',
      ]) {
        phone.person = (page) async => Uri.parse(no.replaceAll('STATE', page.queryParameters['state']!));
        await expectLater(started().connect(willowbrook), fault(notBackSaid), reason: no);
      }
      nothingCame();
    });

    test('on an iPhone it comes back by the name of the app, and by nothing else', () async {
      phone.backTo = backToOn(android: false);
      for (final no in [
        'https://sanguity.com/app/connected?code=x&state=STATE',
        'com.sanguity.app://connected.evil?code=x&state=STATE',
        'com.sanguity.app://connected:80?code=x&state=STATE',
        'com.sanguity.app://me@connected?code=x&state=STATE',
        'com.sanguity.app://connected/there?code=x&state=STATE',
        'com.sanguity.application://connected?code=x&state=STATE',
      ]) {
        phone.person = (page) async => Uri.parse(no.replaceAll('STATE', page.queryParameters['state']!));
        await expectLater(started().connect(willowbrook), fault(notBackSaid), reason: no);
      }
      nothingCame();
      phone.person = FakeHospitalPhone.allows;
      expect(await started().connect(willowbrook), isNotNull);
      expect(phone.pages.last.queryParameters['redirect_uri'], 'com.sanguity.app://connected');
      expect(hospital.forms.first['redirect_uri'], 'com.sanguity.app://connected');
    });

    test(
      'an answer that names another hospital than the one that was asked is not taken, nor is its code used',
      () async {
        final own = willowbrook.server.host;
        for (final (iss, isOurs) in [
          ('iss=https%3A%2F%2F$own%2FPRD%2Foauth2', true),
          ('iss=https%3A%2F%2Ffhir.another.example%2FPRD%2Foauth2', false),
          ('iss=https%3A%2F%2F$own&iss=https%3A%2F%2Ffhir.another.example', false),
          ('iss=https%3A%2F%2F$own%40fhir.another.example', false),
          ('iss=', false),
          ('iss=%5B', false),
        ]) {
          phone = FakeHospitalPhone()
            ..person = (page) async => Uri.parse('${await FakeHospitalPhone.allows(page)}&$iss');
          hospital.forms.clear();
          if (isOurs) {
            expect(await started().connect(willowbrook), isNotNull, reason: iss);
          } else {
            await expectLater(started().connect(willowbrook), fault(notBackSaid), reason: iss);
            nothingCame();
          }
        }
      },
    );

    test('where the place for access has no path, there is none beside it to register: for now only', () async {
      hospital.says['token_endpoint'] = 'https://${willowbrook.server.host}';
      hospital.instead[''] = (it) => it.say({
        'access_token': 'access-1',
        'token_type': 'Bearer',
        'expires_in': 3600,
        'patient': camilasId,
        'scope': hospital.scope,
      });
      expect((await started().connect(willowbrook))!.staysConnected, isFalse);
      expect(phone.keyIds, isEmpty);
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

    test('one that is left ends at once, leaves nothing, and the next may go', () async {
      for (final step in ['token', 'register']) {
        for (final isAgain in [false, true]) {
          phone = FakeHospitalPhone();
          final all = started();
          if (isAgain) await all.belongs((await all.connect(willowbrook))!, 3);
          final keys = {...phone.keyIds}, there = Completer<void>(), gate = Completer<void>();
          hospital.instead[step] = (it) async {
            there.complete();
            await gate.future; // it says nothing more
          };
          final first = all.connect(willowbrook);
          await there.future;
          all.leaveSigningIn();
          hospital.instead.clear();
          expect(await first.timeout(const Duration(seconds: 5)), isNull, reason: step);
          expect([all.all.length, phone.keyIds], [isAgain ? 1 : 0, keys], reason: step);
          final one = await all.connect(willowbrook);
          expect([one?.whose, all.all.length, phone.keyIds.length], [isAgain ? 3 : null, 1, 1], reason: step);
          all.leaveSigningIn(); // none goes on
          expect(all.all, hasLength(1));
          gate.complete();
        }
      }
    });

    test("one that is left doesn't end the next, nor is it kept, however late its end comes", () async {
      final all = started(), there = Completer<void>(), gate = Completer<void>();
      phone.onKeep = () {
        there.complete();
        return gate.future;
      };
      final first = all.connect(willowbrook);
      await there.future;
      all.leaveSigningIn();
      phone.works();
      final shown = Completer<void>(), back = Completer<void>();
      phone.person = (page) async {
        shown.complete();
        await back.future;
        return FakeHospitalPhone.allows(page);
      };
      final next = all.connect(willowbrook);
      await shown.future;
      gate.complete();
      expect(await first, isNull);
      expect(all.all, isEmpty);
      await expectLater(all.connect(willowbrook), fault(signingInSaid));
      back.complete();
      expect(await next, isNotNull);
      expect([all.all.length, phone.keyIds.length, phone.storage.length], [1, 1, 1]);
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
        ('', 302, strangeSaid),
        ('', 401, notSharedSaid),
        ('', 403, notSharedSaid),
        ('', 404, notSharedSaid),
      ]) {
        answer('Patient/$camilasId', body, status: status);
        await expectLater(started().connect(willowbrook), fault(said), reason: '$body $status');
      }
      // It was asked with the key's own access, and the key is gone again
      expect(phone.made, hasLength(7));
      expect(phone.storage, isEmpty);
      expect(phone.keyIds, isEmpty);
    });

    test("nor is it somebody else whom the key's own access names", () async {
      hospital.instead['token'] = (it) {
        if (hospital.asked.contains('POST register')) hospital.patient = 'somebody-else';
        return hospital.usual(it);
      };
      await expectLater(started().connect(willowbrook), fault(otherPatientSaid));
      expect(phone.storage, isEmpty);
      expect(phone.keyIds, isEmpty);
    });
  });

  group('connected', () {
    test('first the phone is registered, with an access good for that alone, and then the records are read', () async {
      expect((await started().connect(willowbrook))!.staysConnected, isTrue);
      expect(hospital.asked, [
        'GET .well-known/smart-configuration',
        'POST token',
        'GET metadata',
        'POST register',
        'POST token',
        'GET Patient/$camilasId',
      ]);
      expect(hospital.heads[3]['authorization'], 'Bearer access-1');
      expect(hospital.heads[5]['authorization'], 'Bearer access-2');
    });

    for (final MapEntry(key: what, value: does) in {
      'busy': (HttpRequest it) => it.say('', status: 429),
      'down': (HttpRequest it) => it.say('', status: 503),
      'not there': hangUp,
    }.entries) {
      test('a hospital that is $what once the phone is registered: that stays, and goes on later', () async {
        for (final at in ['token', 'Patient/$camilasId']) {
          phone = FakeHospitalPhone();
          hospital.asked.clear();
          hospital.instead[at] = (it) => hospital.asked.contains('POST register') ? does(it) : hospital.usual(it);
          final one = (await started().connect(willowbrook))!;
          expect((one.patient, one.name, one.born), (camilasId, '', null));
          expect((one.staysConnected, one.signInNeeded, one.until), (true, false, null));
          expect(phone.keyIds, phone.made);

          hospital.instead.clear();
          final all = started();
          await all.begin();
          await fetched(all, all.all.single);
          expect(all.all.single.name, 'Camila Maria Lopez');
          final later = started();
          await later.begin();
          expect((later.all.single.name, later.all.single.born), ('Camila Maria Lopez', DateTime(1987, 9, 12)));
        }
      });

      test('a hospital that is $what as the phone is registered: try later, and nothing is left', () async {
        hospital.instead['register'] = does;
        await expectLater(
          started().connect(willowbrook),
          fault(what == 'not there' ? notThereSaid : busySaid, Trouble.later),
        );
        expect(phone.made, hasLength(1));
        expect(phone.keyIds, isEmpty);
        expect(phone.storage, isEmpty);
      });
    }

    test("a phone that can't sign just then, or a wrong clock, doesn't undo it either", () async {
      phone.onSign = () async => throw PhoneFailed('Later.');
      expect((await started().connect(willowbrook))!.staysConnected, isTrue);
      expect(phone.keyIds, hasLength(1));

      phone = FakeHospitalPhone();
      hospital
        ..asked.clear()
        ..clock = const Duration(hours: 1)
        ..instead['token'] = (it) => hospital.asked.contains('POST register')
            ? it.say({'error': 'invalid_grant'}, status: 400)
            : hospital.usual(it);
      final all = started(), one = (await all.connect(willowbrook))!;
      expect(one.staysConnected, isTrue);
      await expectLater(all.fetch(one), throwsA(isA<HospitalFault>().having((it) => it.trouble, '', Trouble.clock)));
      expect(phone.keyIds, hasLength(1));
    });

    test('a key that is refused at once, or lost, is dropped: the connection is for now only', () async {
      hospital
        ..hourReads = true
        ..instead['token'] = (it) => hospital.asked.contains('POST register')
            ? it.say({'error': 'invalid_grant', 'error_description': null}, status: 400)
            : hospital.usual(it);
      final one = (await started().connect(willowbrook))!;
      expect((one.staysConnected, one.signInNeeded, one.name), (false, false, 'Camila Maria Lopez'));
      expect(phone.keyIds, isEmpty);

      phone = FakeHospitalPhone()..onSign = () async => throw KeyGone();
      hospital.asked.clear();
      expect((await started().connect(willowbrook))!.staysConnected, isFalse);
      expect(phone.keyIds, isEmpty);
    });

    test("where neither the phone is taken nor the records are to be read, it says just that", () async {
      answer('register', {'error': 'invalid_client'}, status: 400);
      await expectLater(started().connect(willowbrook), fault(noRecordsNowSaid, Trouble.later));
      expect(noRecordsNowSaid, isNot(signInAgainSaid));
      expect(phone.keyIds, isEmpty);
      expect(phone.storage, isEmpty);
    });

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
      hospital.hourReads = true;
      for (final no in ['https://evil.example/register', 'https://other.example/PRD/oauth2/register']) {
        answer('metadata', described(no));
        phone = FakeHospitalPhone();
        hospital.asked.clear();
        expect((await started().connect(willowbrook))!.staysConnected, isFalse);
        expect(hospital.asked.where((one) => one.startsWith('POST')), ['POST token'], reason: no);
      }
    });

    test('where the phone is refused, the connection is for now only', () async {
      hospital.hourReads = true;
      for (final (body, status) in [
        ({'error': 'invalid_client'}, 400),
        ({'client_id': 5}, 201),
        ('', 403),
      ]) {
        answer('register', body, status: status);
        phone = FakeHospitalPhone();
        final all = started(), one = (await all.connect(willowbrook))!;
        expect((one.staysConnected, one.signInNeeded), (false, false));
        expect(one.until!.difference(DateTime.now()).inMinutes, inInclusiveRange(58, 60));
        expect(phone.keyIds, isEmpty);
        expect((await fetched(all, one)).files, isNotEmpty);

        // It's remembered, and asks for a sign-in once the app starts again
        final later = started();
        await later.begin();
        expect(later.all.single.lastGood, isNotNull);
        expect(later.all.single.signInNeeded, isTrue);
        await expectLater(later.fetch(later.all.single), fault(signInAgainSaid, Trouble.signIn));
      }
    });

    test("where the phone can't make a key that's said, and not that the hospital refused", () async {
      for (final (error, said) in [(PhoneFailed('Restart it.'), 'Restart it.'), (StateError('no'), hospitalKeySaid)]) {
        for (final reads in [true, false]) {
          hospital.hourReads = reads;
          phone.onMakeKey = () async => throw error;
          await expectLater(started().connect(willowbrook), fault(said, Trouble.later));
        }
      }
      expect(phone.storage, isEmpty);
    });

    test("where the phone can't keep a word, nothing is left", () async {
      phone.onKeep = () async => throw StateError('no');
      await expectLater(started().connect(willowbrook), fault(phoneCantSaid));
      expect(phone.keyIds, isEmpty);
    });

    test("a new key that the hospital doesn't know: signing in is asked for at once", () async {
      hospital.instead['token'] = (it) => hospital.asked.contains('POST register')
          ? it.say({'error': 'invalid_client'}, status: 400)
          : hospital.usual(it);
      final one = (await started().connect(willowbrook))!;
      expect((one.staysConnected, one.signInNeeded), (true, true));
      final later = started();
      await later.begin();
      expect(later.all.single.signInNeeded, isTrue);
    });

    test('one that never had its first access, and is refused it, is gone', () async {
      for (final ends in [
        () => answer('token', {'error': 'invalid_grant'}, status: 400),
        () => phone.keyIds.clear(),
      ]) {
        phone = FakeHospitalPhone()..onSign = () async => throw PhoneFailed('Later.');
        await started().connect(willowbrook);
        phone.works();
        final all = started();
        await all.begin();
        expect(all.all.single.staysConnected, isTrue);
        ends();
        await expectLater(all.fetch(all.all.single), fault(notSignedInSaid, Trouble.signIn));
        expect(all.all, isEmpty);
        expect(phone.keyIds, isEmpty);
        expect(phone.storage, isEmpty);
        hospital.instead.clear();
      }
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
      hospital.clock = const Duration(seconds: 90); // less than a wrong clock could be blamed for
      final all = started();
      await all.begin();
      await expectLater(all.fetch(all.all.single), fault(signInAgainSaid, Trouble.signIn));
      expect(phone.keyIds, isEmpty);
      expect(all.all.single.signInNeeded, isTrue);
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
        ({'error': 'invalid_request'}, 400, notNowSaid),
        ({'error': 'invalid_grant'}, 500, busySaid),
        ('<html>', 200, strangeSaid),
        ('', 404, notNowSaid),
      ]) {
        answer('token', body, status: status);
        final all = started();
        await all.begin();
        await expectLater(all.fetch(all.all.single), fault(said, Trouble.later), reason: '$body $status');
        expect((all.all.single.staysConnected, all.all.single.signInNeeded), (true, false));
      }
    });

    test(
      "an app or a phone it doesn't know: the key stays, signing in is asked for, and a later yes ends that",
      () async {
        await started().connect(willowbrook);
        for (final (error, sends) in [
          ('invalid_client', true),
          ('unauthorized_client', true),
          ('invalid_client', false),
          ('invalid_grant', false), // it may be the clock: nobody can tell
        ]) {
          hospital.sendsDate = sends;
          answer('token', {'error': error}, status: error == 'invalid_client' ? 401 : 400);
          final all = started();
          await all.begin();
          expect(all.all.single.signInNeeded, isFalse);
          await expectLater(all.fetch(all.all.single), fault(signInAgainSaid, Trouble.signIn), reason: error);
          expect((all.all.single.staysConnected, all.all.single.signInNeeded), (true, true));
          expect(phone.keyIds, hasLength(1));

          final later = started(); // Today can say so after a restart
          await later.begin();
          expect((later.all.single.staysConnected, later.all.single.signInNeeded), (true, true));
          hospital.instead.clear();
          await later.fetch(later.all.single);
          expect(later.all.single.signInNeeded, isFalse);
          final last = started();
          await last.begin();
          expect(last.all.single.signInNeeded, isFalse);
        }
      },
    );

    test('access that is refused within its hour is let go at once', () async {
      final all = started(), one = (await all.connect(willowbrook))!;
      answer('token', {'error': 'invalid_client'}, status: 400);
      answer('Patient/$camilasId', '', status: 401);
      await expectLater(all.fetch(one), fault(signInAgainSaid, Trouble.signIn));
      expect((all.all.single.signInNeeded, all.accessesHeld), (true, 0));
    });

    test("with the clock wrong it's the clock's, whatever it calls that", () async {
      await started().connect(willowbrook);
      hospital.clock = const Duration(hours: 2);
      answer('token', {'error': 'invalid_client'}, status: 400);
      final all = started();
      await all.begin();
      await expectLater(
        all.fetch(all.all.single),
        throwsA(isA<HospitalFault>().having((it) => it.trouble, 'trouble', Trouble.clock)),
      );
      expect(all.all.single.signInNeeded, isFalse);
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
      await expectLater(all.connect(willowbrook), fault('Later.'));
      expect(all.all.single.staysConnected, isTrue);
      expect(phone.keyIds, phone.made);
    });

    test("a wrong clock isn't taken for an end, and is said in words", () async {
      await started().connect(willowbrook);
      answer('token', {'error': 'invalid_grant'}, status: 400);
      for (final (off, said) in [
        (const Duration(hours: 1), 'about 1 hour,'),
        (const Duration(hours: -1), 'about 1 hour,'),
        (const Duration(minutes: 7, seconds: 30), 'about 7 minutes,'),
        (const Duration(seconds: -52), 'about 1 minute,'), // what it signs isn't good yet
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
      hospital.heads.clear();
      await all.fetch(again); // all there is, as if it were the first time
      expect(hospital.heads.where((it) => it['query']!.contains('date=')), isEmpty);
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
    'the new key': (does) => phone.onMakeKey = does,
    'registering it': (does) => hospital.instead['register'] = (_) => does(),
    'signing with it': (does) => phone.onSign = does,
    'the first access with it': (does) =>
        hospital.instead['token'] = (it) => hospital.asked.contains('POST register') ? does() : hospital.usual(it),
    'whose records they are': (does) => hospital.instead['Patient/$camilasId'] = (_) => does(),
    'keeping it': (does) => phone.onKeep = does,
    'having kept it': (does) => phone.onceKept = does,
    'having kept that it works': (does) {
      var n = 0;
      phone.onceKept = () async => ++n == 2 ? await does() : null;
    },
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
        // Registered, but not tried yet: the earlier one stays until it has been
        final isBoth = const {
          'signing with it',
          'the first access with it',
          'whose records they are',
          'having kept it',
        }.contains(step);
        final isNew = const {
          'having kept that it works',
          'dropping the earlier key',
          'dropping what was kept of it',
        }.contains(step);
        expect(all.all.single.signInNeeded, isFalse);
        expect(phone.keyIds, {if (!isNew) phone.made.first, if (isNew || isBoth) phone.made.last});
        expect(phone.storage.keys.toSet(), phone.keyIds);
        await fetched(all, all.all.single);
        expect(phone.keyIds, {isNew || isBoth ? phone.made.last : phone.made.first});
        expect(phone.storage.keys, phone.keyIds);
      });
    }

    test('the first time, at any step: nothing is left, or all is there', () async {
      for (final MapEntry(key: step, value: at) in steps.entries.take(10)) {
        phone = FakeHospitalPhone();
        await endAt(at);
        final all = started();
        await all.begin();
        const before = {'the page', 'access for the code', 'the new key', 'registering it', 'keeping it'};
        expect(all.all, hasLength(before.contains(step) ? 0 : 1), reason: step);
        expect(phone.keyIds, phone.storage.keys.toSet(), reason: step);
        for (final one in all.all) {
          await fetched(all, one); // without signing in again
          expect(all.all.single.name, 'Camila Maria Lopez');
        }
      }
    });
  });

  /// What's kept, but for the list of what was sent, which has the sign-in that failed too.
  Object? butSent(String kept) => (jsonDecode(kept) as Map)..remove('sent');

  group('signing in again that fails at', () {
    for (final MapEntry(key: step, value: at) in steps.entries.take(8)) {
      const isBoth = {'signing with it', 'the first access with it'}, isThere = {'whose records they are'};
      test('$step ${isThere.contains(step) ? 'puts the new one in its place' : 'leaves the earlier one'}', () async {
        final all = started();
        await fetched(all, (await all.connect(willowbrook))!);
        final kept = {...phone.storage};
        hospital.asked.clear();
        at(() async => throw PhoneFailed('Later.'));
        const tellsIt = {'the page', 'access for the code', 'the new key', 'registering it', 'keeping it'};
        final came = all.connect(willowbrook);
        tellsIt.contains(step)
            ? await expectLater(came, throwsA(isA<HospitalFault>()))
            : expect((await came)!.staysConnected, isTrue);
        phone.works();
        hospital.instead.clear();
        if (isThere.contains(step)) {
          expect(phone.made, hasLength(2));
          expect(phone.storage.keys, [phone.made.last]);
          expect(phone.keyIds, {phone.made.last});
          expect(all.all.single.name, 'Camila Maria Lopez'); // as it was before
        } else if (isBoth.contains(step)) {
          expect(phone.storage.keys, phone.made);
          expect(butSent(phone.storage[phone.made.first]!), butSent(kept.values.single));
          expect(phone.keyIds, phone.made.toSet());
        } else {
          expect(phone.storage.map((id, it) => MapEntry(id, butSent(it))), kept.map((id, it) => MapEntry(id, butSent(it))));
          expect(phone.keyIds, {phone.made.first});
        }
        expect(all.all.single.staysConnected, isTrue);
        await fetched(all, all.all.single);
      });
    }

    /// What the hospital says to any key but the [first].
    void saysToOthers(String first, Answering says) => hospital.instead['token'] = (it) async {
      final form = Uri.splitQueryString(await utf8.decodeStream(it)), jwt = form['assertion'];
      if (jwt != null && part(jwt, 0)['kid'] != first) return says(it);
      await it.say({
        'access_token': jwt == null ? 'access-once' : 'access-of-the-first',
        'expires_in': 3600,
        'patient': camilasId,
        'scope': 'patient/*.read',
      });
    };

    test('a no to its key, whatever the hospital calls that, leaves the earlier one', () async {
      hospital.instead['register'] = (it) => it.say({'client_id': 'G'}, status: 201);
      for (final error in ['invalid_grant', 'invalid_client', 'temporarily_unavailable', null]) {
        hospital.instead.remove('token');
        phone = FakeHospitalPhone();
        final all = started();
        await all.connect(willowbrook);
        final first = phone.made.single;
        saysToOthers(first, (it) => it.say({'error': ?error}, status: 400));
        final again = (await all.connect(willowbrook))!;
        expect((again.staysConnected, again.signInNeeded), (true, false), reason: error);
        expect(phone.made, hasLength(2));
        expect(phone.keyIds, {first});
        expect(phone.storage.keys, [first]);
        final later = started();
        await later.begin();
        await fetched(later, later.all.single);
        expect(later.all.single.signInNeeded, isFalse);
      }
    });

    for (final isLater in [false, true]) {
      test(
        'no answer to its key: the earlier one goes on until it works${isLater ? ', after a restart too' : ''}',
        () async {
          var all = started();
          await fetched(all, (await all.connect(willowbrook))!);
          final first = phone.made.single;
          hospital.instead['register'] = (it) => it.say({'client_id': 'G'}, status: 201);
          for (final says in <Answering>[(it) => it.say('', status: 429), (it) => it.say('', status: 503), hangUp]) {
            saysToOthers(first, says);
            expect((await all.connect(willowbrook))!.signInNeeded, isFalse);
            // Of two that haven't worked yet the later one counts
            expect(phone.keyIds, {first, phone.made.last});
            expect(phone.storage.keys.toSet(), {first, phone.made.last});
            if (isLater) {
              all = started();
              await all.begin();
            }
            expect(all.all.single.lastGood, isNotNull);
            await fetched(all, all.all.single); // by the earlier one
            expect(phone.keyIds, {first, phone.made.last});
          }
          hospital.instead.clear();
          hospital.heads.clear();
          await fetched(all, all.all.single);
          expect(phone.keyIds, {phone.made.last});
          expect(phone.storage.keys, [phone.made.last]);
          expect(hospital.heads.where((it) => it['query']!.contains('date=')), isEmpty); // all there is
          final later = started();
          await later.begin();
          expect((later.all.single.name, later.all.single.lastGood), ('Camila Maria Lopez', all.all.single.lastGood));
          await fetched(later, later.all.single);
        },
      );
    }

    test('no answer, and a no later: the earlier one goes on. And disconnecting ends both', () async {
      for (final disconnects in [false, true]) {
        phone = FakeHospitalPhone();
        final all = started();
        await all.connect(willowbrook);
        final first = phone.made.single;
        hospital.instead['register'] = (it) => it.say({'client_id': 'G'}, status: 201);
        saysToOthers(first, hangUp);
        await all.connect(willowbrook);
        expect(phone.keyIds, hasLength(2));
        if (disconnects) {
          await all.disconnect(all.all.single);
          expect(phone.keyIds, isEmpty);
          expect(phone.storage, isEmpty);
          expect(all.all, isEmpty);
        } else {
          saysToOthers(first, (it) => it.say({'error': 'invalid_grant'}, status: 400));
          await fetched(all, all.all.single);
          expect(phone.keyIds, {first});
          expect(phone.storage.keys, [first]);
        }
        hospital.instead.clear();
      }
    });

    test('whose records they are, as they are somebody else\'s, leaves the earlier one too', () async {
      final all = started();
      await all.connect(willowbrook);
      answer('Patient/$camilasId', {'resourceType': 'Patient', 'id': 'somebody-else'});
      await expectLater(all.connect(willowbrook), fault(otherPatientSaid));
      hospital.instead.clear();
      expect(phone.keyIds, {phone.made.first});
      expect(phone.storage.keys, [phone.made.first]);
      await fetched(all, all.all.single);
    });
  });

  group('disconnecting while', () {
    Future<void> nothingIsKept(Connections all) async {
      expect(all.all, isEmpty);
      expect(all.accessesHeld, 0);
      expect(phone.storage, isEmpty);
      expect(phone.keyIds, isEmpty);
      final later = started();
      await later.begin();
      expect(later.all, isEmpty);
    }

    test('the last fetch is being kept: nothing is', () async {
      for (final isKeepingFirst in [true, false]) {
        final all = started(), one = (await all.connect(willowbrook))!;
        final came = await all.fetch(one), gate = Completer<void>(), there = Completer<void>();
        Future<void> waits() {
          if (!there.isCompleted) there.complete();
          return gate.future;
        }

        late Future<void> done, gone;
        if (isKeepingFirst) {
          phone.onKeep = waits;
          done = all.done(came, added: true);
          await there.future;
          gone = all.disconnect(one);
        } else {
          phone.onDropKept = waits;
          gone = all.disconnect(one);
          await there.future;
          done = all.done(came, added: true);
        }
        await pumpEventQueue();
        gate.complete();
        await Future.wait([done, gone]);
        phone.works();
        await nothingIsKept(all);
      }
    });

    test('signing in again, at any step: that one comes to nothing too', () async {
      const phones = {
        'the new key', 'signing with it', 'keeping it', 'having kept it', 'dropping the earlier key', //
        'dropping what was kept of it',
      };
      for (final (MapEntry(key: step, value: at), goesOn) in [
        for (final one in steps.entries) (one, false),
        for (final one in steps.entries)
          if (phones.contains(one.key)) (one, true),
      ]) {
        phone = FakeHospitalPhone();
        hospital.asked.clear();
        final all = started(), one = (await all.connect(willowbrook))!;
        final there = Completer<void>(), gate = Completer<void>();
        hospital.asked.clear();
        var isFirst = true;
        at(() async {
          if (!isFirst) return;
          isFirst = false;
          there.complete();
          await gate.future;
          if (!goesOn) throw PhoneFailed('Later.');
        });
        if (step == 'the page') {
          phone.person = (page) async {
            there.complete();
            await gate.future;
            return FakeHospitalPhone.allows(page);
          };
        }
        final again = all.connect(willowbrook).then<Object?>((it) => it, onError: (Object it) => it);
        await there.future.timeout(const Duration(seconds: 10), onTimeout: () => fail(step));
        final gone = all.disconnect(one).then<Object?>((_) => null, onError: (Object it) => it);
        await pumpEventQueue();
        gate.complete();
        hospital.instead.clear();
        final came = await again;
        expect(came, goesOn ? isNull : anyOf(isNull, isA<HospitalFault>()), reason: step);
        await gone;
        phone.works();
        for (final left in all.all) {
          await all.disconnect(left); // the phone couldn't, and said so
        }
        for (final key in {...phone.keyIds}) {
          expect(phone.storage.keys, isNot(contains(key)), reason: step);
        }
        final later = started();
        await later.begin();
        await nothingIsKept(later);
      }
    });

    test('access is being renewed: it is not held', () async {
      await started().connect(willowbrook);
      final all = started(), gate = Completer<void>(), there = Completer<void>();
      await all.begin();
      hospital.instead['token'] = (it) async {
        there.complete();
        await gate.future;
        return hospital.usual(it);
      };
      final going = expectLater(all.fetch(all.all.single), fault(stoppedSaid));
      await there.future;
      final gone = all.disconnect(all.all.single);
      gate.complete();
      await gone;
      await going;
      await pumpEventQueue();
      await nothingIsKept(all);
    });

    test('nothing at all: the access is gone with it', () async {
      final all = started(), one = (await all.connect(willowbrook))!;
      expect(all.accessesHeld, 1);
      await all.disconnect(one);
      await nothingIsKept(all);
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
    expect(await Hospitals().isKnown(Uri.parse('https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4')), isFalse);
  });

  test(
    'the phone without a key says so',
    () => expect(FakeHospitalPhone().sign('x', ascii.encode('')), throwsA(isA<KeyGone>())),
  );
}
