/// What an app and a hospital say to each other as a person signs in (SMART on FHIR, with PKCE): where that is, the page to show,
/// what it came back with, and the access given for it. connection.dart says when.
///
///   - Where to sign in, and where to ask for access, is the hospital's word, and is believed only of its own machine, or of one
///     that the list of hospitals has.
///   - A code is taken only with the word this app sent along, which another app that sends the address doesn't have. And one
///     that another app caught is worth nothing without the verifier, which is only in memory until the code is used.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import 'as_sent.dart';
import 'sender.dart';

/// Where the hospital's page sends the person afterwards: the app's own address.
const cameBackAt = 'com.sanguity.app://connected';

const notBackSaid = "Signing in didn't come back as it should, so nothing was added. Try again.";
const notSignedInSaid = "The hospital didn't let Sanguity in, so nothing was added. Try signing in again.";
const signInAgainSaid = 'The hospital ended the access you gave Sanguity. Sign in again to update. Your records stay.';
const busySaid = 'The hospital is too busy just now. Try again later.';
const noSuchWaySaid = "This hospital's server doesn't say how to sign in. Try again later.";

/// Of the kinds of records, those that are searched, and those that are only read by their number.
const searched = {
  'Observation', 'DiagnosticReport', 'MedicationRequest', 'MedicationDispense', 'Encounter', 'Condition', //
  'AllergyIntolerance', 'Immunization', 'Procedure', 'DocumentReference',
};
const readAlone = {'Patient', 'Medication', 'Binary', 'Practitioner', 'Organization', 'Location'};

final _scopes = [
  'launch/patient',
  'openid',
  'fhirUser',
  for (final type in readAlone) 'patient/$type.r',
  for (final type in searched) 'patient/$type.rs',
].join(' ');

final _random = Random.secure();

/// [bytes] of chance, as letters an address can have.
String byChance(int bytes) => _letters([for (var i = 0; i < bytes; i++) _random.nextInt(256)]);

String _letters(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

typedef Places = ({Uri signIn, Uri access, Uri? register});

/// Where the hospital at [server] says each is. [mayBe] says of which addresses it's believed.
Future<Places> findPlaces(Sender sender, Uri server, Future<bool> Function(Uri) mayBe) async {
  final answer = await sender.get(_below(server, '.well-known/smart-configuration'), most: 1 << 20);
  sureOf(answer);
  final said = readSent(answer.bytes);
  Future<Uri?> place(String name) async {
    final it = said?[name];
    return it is String ? _believed(Uri.tryParse(it), mayBe) : null;
  }

  final signIn = await place('authorization_endpoint'), access = await place('token_endpoint');
  if (signIn == null || access == null) throw const HospitalFault(noSuchWaySaid);
  return (signIn: signIn, access: access, register: await place('registration_endpoint'));
}

/// Where a phone's key is registered: as [places] has it, else as the server's long description does, else beside where access
/// is.
Future<Uri> findRegister(
  Sender sender,
  Uri server,
  Places places,
  Future<bool> Function(Uri) mayBe, {
  required String client,
}) async {
  if (places.register case final named?) return named;
  final answer = await sender.get(_below(server, 'metadata'), client: client, most: 16 << 20);
  if (_register(readSent(answer.bytes)) case final named? when answer.status == 200) {
    return _believed(Uri.tryParse(named), mayBe);
  }
  final parts = places.access.pathSegments.toList();
  if (parts.last != 'token') throw const HospitalFault(noSuchWaySaid);
  return places.access.replace(pathSegments: parts..last = 'register');
}

String? _register(Map<String, Object?>? described) {
  for (final rest in _all(described?['rest'])) {
    final security = rest['security'];
    for (final addresses in _all(security is Map<String, Object?> ? security['extension'] : null)) {
      for (final one in _all(addresses['extension'])) {
        if (one case {'url': 'register', 'valueUri': final String named}) return named;
      }
    }
  }
  return null;
}

Iterable<Map<String, Object?>> _all(Object? it) => it is List ? it.whereType<Map<String, Object?>>() : const [];

Future<Uri> _believed(Uri? at, Future<bool> Function(Uri) mayBe) async {
  if (at == null || !isPlain(at) || at.hasFragment || !await mayBe(at)) throw const HospitalFault(elsewhereSaid);
  return at;
}

Uri _below(Uri server, String path) => server.replace(path: '${server.path}/$path');

/// One sign-in. Only in memory, and for one use.
class SigningIn {
  SigningIn(this._places, this._server, this._client);

  final Places _places;
  final Uri _server;
  final String _client;
  final _state = byChance(32), _verifier = byChance(48);

  Uri get page => _places.signIn.replace(
    queryParameters: {
      ..._places.signIn.queryParametersAll,
      'response_type': 'code',
      'client_id': _client,
      'redirect_uri': cameBackAt,
      'scope': _scopes,
      'state': _state,
      'aud': '$_server',
      'code_challenge': _letters(sha256.convert(ascii.encode(_verifier)).bytes),
      'code_challenge_method': 'S256',
    },
  );

  /// The code in the address the page came [back] with; null where the person said no. Throws for any other.
  String? codeOf(Uri back) {
    const wrong = HospitalFault(notBackSaid);
    final Map<String, List<String>> said;
    try {
      said = back.queryParametersAll;
    } catch (_) {
      throw wrong; // not letters
    }
    final Uri(:scheme, :host, :userInfo, :hasPort, :path) = back;
    final ours = Uri.parse(cameBackAt);
    if (scheme != ours.scheme || host != ours.host || userInfo != '' || hasPort || path != '' && path != '/') {
      throw wrong;
    }
    final state = said['state'];
    final isOurs = state != null && state.length == 1 && state.single == _state;
    if (said['error'] case ['access_denied'] when isOurs || state == null) return null;
    if (!isOurs || said.containsKey('error')) throw wrong;
    if (said['code'] case [final code] when code.isNotEmpty) return code;
    throw wrong;
  }

  Future<Access> accessFor(Sender sender, String code) async {
    try {
      return await _access(sender, _places.access, {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': cameBackAt,
        'client_id': _client,
        'code_verifier': _verifier,
      });
    } on AccessRefused {
      throw const HospitalFault(notSignedInSaid);
    }
  }
}

/// What a hospital gave, for about an hour.
class Access {
  Access(this.token, this.until, this.types, this.patient);
  final String token;
  final DateTime until;

  /// The types of records it's for, or null for all that were asked for.
  final Set<String>? types;

  /// Whose records.
  final String? patient;

  bool isFor(String type) => types?.contains(type) ?? true;
}

/// The hospital gave no access. [isOver]: what was shown for it doesn't count any more.
class AccessRefused implements Exception {
  AccessRefused(this.date, {required this.isOver});
  final DateTime? date;
  final bool isOver;
}

/// Has the hospital know this phone's key from now on: the number it gave this phone.
Future<String> register(
  Sender sender,
  Uri at, {
  required String client,
  required String access,
  required String id,
  required ({String modulus, String exponent}) key,
}) async {
  final answer = await sender.post(
    at,
    type: 'application/json',
    access: access,
    body: jsonEncode({
      'software_id': client,
      'jwks': {
        'keys': [
          {'kty': 'RSA', 'n': key.modulus, 'e': key.exponent, 'kid': id, 'alg': 'RS384', 'use': 'sig'},
        ],
      },
    }),
  );
  final given = readSent(answer.bytes)?['client_id'];
  if (answer.status != 200 && answer.status != 201 || given is! String || given.isEmpty) {
    throw const HospitalFault(notSignedInSaid);
  }
  return given;
}

/// Access by this phone's own key, which [sign] signs with, without the person. Throws what that throws, and [AccessRefused].
Future<Access> accessByKey(
  Sender sender,
  Uri at, {
  required String client,
  required String id,
  required Future<String> Function(Uint8List what) sign,
}) async {
  // Good for five minutes, one of them already over: a phone's clock is rarely right to the second
  final from = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60;
  String part(Object it) => _letters(utf8.encode(jsonEncode(it)));
  final said =
      '${part({'alg': 'RS384', 'typ': 'JWT', 'kid': id})}.'
      '${part({'iss': client, 'sub': client, 'aud': '$at', 'jti': byChance(24), 'iat': from, 'nbf': from, 'exp': from + 300})}';
  return _access(sender, at, {
    'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer',
    'assertion': '$said.${await sign(ascii.encode(said))}',
    'client_id': client,
  });
}

final _token = RegExp(r'^[\x21-\x7e]+$');
final _scope = RegExp(r'^(?:patient|user)/([A-Za-z]+|\*)\.(?:read|\*|c?r|c?r?u?d?s)');

Future<Access> _access(Sender sender, Uri at, Map<String, String> asked) async {
  final answer = await sender.post(
    at,
    type: 'application/x-www-form-urlencoded',
    body: Uri(queryParameters: asked).query,
  );
  final said = readSent(answer.bytes);
  if (said case {'access_token': final String token} when answer.status == 200 && _token.hasMatch(token)) {
    final lasts = wholeOf(said['expires_in']) ?? 3600, patient = said['patient'];
    return Access(
      token,
      DateTime.now().add(Duration(seconds: lasts.clamp(0, 3600))),
      _typesOf(said['scope']),
      patient is String ? patient : null,
    );
  }
  if (answer.status >= 400 && answer.status < 500 && answer.status != 429) {
    throw AccessRefused(answer.date, isOver: said?['error'] == 'invalid_grant');
  }
  sureOf(answer);
  throw const HospitalFault(strangeSaid);
}

/// What's granted is written in another way than it was asked for, so only the types are looked at.
Set<String>? _typesOf(Object? scope) {
  if (scope is! String) return null;
  final types = {for (final one in scope.split(' ')) ?_scope.firstMatch(one)?[1]};
  return types.contains('*') ? null : types;
}

/// Goes on only with an answer that is one.
void sureOf(Answer answer) {
  if (answer.status == 200) return;
  if (answer.status == 401) throw const HospitalFault(signInAgainSaid, Trouble.signIn);
  throw HospitalFault(answer.status == 429 || answer.status >= 500 ? busySaid : strangeSaid);
}
