import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/phone_side.dart';
import 'package:sanguity_app/hospitals.dart';
import 'package:sanguity_app/phone/phone.dart' show PhoneFailed;

/// The hospital of these tests, and another one on the list. There's no such machine: [onLoopback] has the test's own server answer
/// for it.
final Hospital willowbrook = (
  name: 'Willowbrook Health',
  site: 'Willowbrook Clinic',
  city: 'Omaha',
  state: 'NE',
  server: Uri.parse('https://fhir.willowbrook.example/PRD/api/FHIR/R4'),
);
const other = 'https://other.example/PRD/api/FHIR/R4';
const client = 'the-apps-number';

final Map<String, List<Object?>> camila = (jsonDecode(File('testdata/hospital.json').readAsStringSync()) as Map).cast();
const camilasId = 'erXuFYUfucBZaryVksYEcMg3';

class _Brings extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
    Uint8List.fromList(
      gzip.encode(
        utf8.encode(
          'hospitals\t2\t2\t2\t2\n${willowbrook.server}\n$other\n'
          'Willowbrook Health\t0\t1\n\tOmaha\tNE\nOther\t1\t1\n\tOmaha\tNE\n',
        ),
      ),
    ),
  );
}

Hospitals listed() => Hospitals(_Brings());

/// A folder that's gone after the test.
Directory newFolder() {
  final folder = Directory.systemTemp.createTempSync('hospital');
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  return folder;
}

/// A certificate for the hospitals here and not for wrong.example, made anew for each run, so that no key is in the repository.
final ({String cert, String key}) _tls = () {
  final folder = Directory.systemTemp.createTempSync('hospital-tls');
  try {
    final cert = '${folder.path}/cert.pem', key = '${folder.path}/key.pem';
    final made = Process.runSync('openssl', [
      ...['req', '-x509', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1', '-nodes', '-days', '2'],
      ...['-subj', '/CN=test', '-addext', 'subjectAltName=DNS:fhir.willowbrook.example,DNS:other.example'],
      ...['-keyout', key, '-out', cert],
    ]);
    if (made.exitCode != 0) throw StateError('openssl: ${made.stderr}');
    return (cert: File(cert).readAsStringSync(), key: File(key).readAsStringSync());
  } finally {
    folder.deleteSync(recursive: true);
  }
}();

/// Dart asks this for every connection, whatever the app does: so the app needs no way in for a test, and has none. Each goes to
/// loopback, and the certificate is looked at as it would be. test/sends_test.dart fails if the app itself does such a thing.
class _ToLoopback extends HttpOverrides {
  _ToLoopback(this.port);
  final int port;
  final _trusts = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(utf8.encode(_tls.cert));

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (at, proxyHost, proxyPort) async {
          if (at.scheme != 'https') throw StateError('not https');
          final socket = Socket.connect(
            InternetAddress.loopbackIPv4,
            port,
          ).then((plain) => SecureSocket.secure(plain, host: at.host, context: _trusts));
          return ConnectionTask.fromSocket(socket, () {});
        };
}

typedef Answering = FutureOr<void> Function(HttpRequest it);

/// Has [answering] answer whatever is asked of any machine, until the test ends.
Future<void> onLoopback(Answering answering) async {
  final context = SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_tls.cert))
    ..usePrivateKeyBytes(utf8.encode(_tls.key));
  final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
  server.listen((it) async {
    try {
      await answering(it);
    } on HttpException {
      return; // the app hung up
    } on SocketException {
      return;
    }
  }, onError: (_) {}); // one that didn't trust us
  final before = HttpOverrides.current;
  HttpOverrides.global = _ToLoopback(server.port);
  addTearDown(() async {
    HttpOverrides.global = before;
    await server.close(force: true);
  });
}

extension Says on HttpRequest {
  Future<void> say(
    Object? body, {
    int status = 200,
    String type = 'application/json',
    Map<String, String> heads = const {},
  }) {
    response.statusCode = status;
    response.headers.set('content-type', type);
    heads.forEach(response.headers.set);
    response.add(body is List<int> ? body : utf8.encode(body is String ? body : jsonEncode(body)));
    return response.close();
  }
}

/// A server as Epic's is, by what its practice server answered, with one patient's records. It answers for any machine it's
/// taken for.
class FakeHospital {
  FakeHospital([Map<String, List<Object?>>? records]) : records = records ?? copyOf(camila);

  /// By type, and by category where it's searched by that: "Observation?laboratory".
  final Map<String, List<Object?>> records;
  String patient = camilasId;
  final papers = <String, (String type, List<int> bytes)>{};

  /// Answers in place of the ordinary one, by the end of the path: "token", "Observation", "Binary/abc".
  final instead = <String, Answering>{};

  /// Changes what's said of itself.
  final says = <String, Object?>{};
  Object? scope = 'launch/patient openid patient/*.read system/DynamicClient.register';
  int perPage = 2;
  Duration takes = Duration.zero; // for each answer
  bool sendsDate = true;
  Duration clock = Duration.zero; // how far its clock is from the phone's

  /// Whether the access for a code is good for reading too. Epic's is good for one thing, registering, and that once.
  bool hourReads = false;
  final _forOnce = <String>{}, _used = <String>{};

  /// What was asked: "GET Patient/abc", and with what.
  final asked = <String>[];
  final heads = <Map<String, String?>>[];
  final forms = <Map<String, String>>[]; // sent to token
  final registered = <Map<String, Object?>>[];
  int atOnce = 0, mostAtOnce = 0, given = 0;

  static Map<String, List<Object?>> copyOf(Map<String, List<Object?>> it) =>
      (jsonDecode(jsonEncode(it)) as Map).cast<String, List<Object?>>();

  static const root = 'https://fhir.willowbrook.example/PRD';
  static const base = '$root/api/FHIR/R4';

  Future<void> open() => onLoopback(_answer);

  Iterable<String> get kindsAsked => asked.where((one) => one.startsWith('GET ') && !one.contains('.well-known'));

  Future<void> _answer(HttpRequest it) async {
    final host = it.headers.host, path = it.uri.path;
    final what = path.startsWith('/PRD/api/FHIR/R4/') ? path.substring(17) : path.split('/').last;
    asked.add('${it.method} ${host == 'fhir.willowbrook.example' ? '' : '$host '}$what');
    heads.add({
      for (final name in ['authorization', 'accept', 'epic-client-id', 'user-agent', 'cookie'])
        name: it.headers.value(name),
      'query': it.uri.query,
    });
    sendsDate ? it.response.headers.date = DateTime.now().add(clock) : it.response.headers.removeAll('date');
    mostAtOnce = [mostAtOnce, ++atOnce].reduce((a, b) => a > b ? a : b);
    try {
      if (takes > Duration.zero) await Future<void>.delayed(takes);
      final access = it.headers.value('authorization');
      if (path.contains('/api/FHIR/') && _forOnce.contains(access) && !hourReads) return await it.say('', status: 401);
      if (instead[what] case final answering?) return await answering(it);
      await usual(it);
    } on PhoneFailed {
      await it.say('', status: 500);
    } finally {
      atOnce--;
    }
  }

  Future<void> usual(HttpRequest it) async {
    final path = it.uri.path, root = 'https://${it.headers.host}/PRD', base = '$root/api/FHIR/R4';
    if (path.endsWith('/.well-known/smart-configuration')) {
      return it.say({
        'authorization_endpoint': '$root/oauth2/authorize',
        'token_endpoint': '$root/oauth2/token',
        ...says,
      });
    }
    if (path.endsWith('/metadata')) return it.say({'resourceType': 'CapabilityStatement'});
    if (path == '/PRD/oauth2/token') return _token(it);
    if (path == '/PRD/oauth2/register') {
      final access = it.headers.value('authorization');
      if (!_forOnce.contains(access) || !_used.add(access!)) return it.say('', status: 401);
      registered.add(jsonDecode(await utf8.decodeStream(it)) as Map<String, Object?>);
      return it.say({'client_id': 'G-this-phone'}, status: 201);
    }
    final [type, ...more] = path.substring(17).split('/');
    if (more case [final id]) {
      if (type == 'Binary') {
        final paper = papers[id];
        return paper == null ? it.say('', status: 404) : it.say(paper.$2, type: paper.$1);
      }
      final one = (records[type] ?? const []).where((one) => (one as Map)['id'] == id).firstOrNull;
      return it.say(one ?? {'resourceType': 'OperationOutcome'}, status: one == null ? 404 : 200);
    }
    final asked = it.uri.queryParameters, category = asked['category'];
    final all = records[category == null ? type : '$type?$category'] ?? const [],
        from = int.parse(asked['from'] ?? '0');
    return it.say(
      bundle(
        all.skip(from).take(perPage).toList(),
        next: all.length > from + perPage
            ? '$base/$type?${category == null ? '' : 'category=$category&'}from=${from + perPage}'
            : null,
      ),
      type: 'application/fhir+json',
    );
  }

  Future<void> _token(HttpRequest it) async {
    final form = Uri.splitQueryString(await utf8.decodeStream(it)), access = 'access-${++given}';
    forms.add(form);
    if (form['grant_type'] == 'authorization_code') _forOnce.add('Bearer $access');
    await it.say({
      'access_token': access,
      'token_type': 'Bearer',
      'expires_in': 3600,
      'patient': patient,
      'scope': ?scope,
    });
  }

  Map<String, Object?> bundle(List<Object?> records, {String? next}) => {
    'resourceType': 'Bundle',
    'type': 'searchset',
    'total': records.length, // on this page, as Epic counts
    'link': [
      {'relation': 'self', 'url': '$base/x'},
      if (next != null) {'relation': 'next', 'url': next},
    ],
    'entry': [
      for (final one in records)
        {
          'resource': one,
          'search': {'mode': 'match'},
        },
      {
        'resource': {
          'resourceType': 'OperationOutcome',
          'issue': [
            {'severity': 'warning', 'diagnostics': 'No more to say'},
          ],
        },
      },
    ],
  };
}

/// Runs [body] with a clock on which a second of the app's limits is over in [second].
Future<T> hurried<T>(Future<T> Function() body, {required Duration second}) => runZoned(
  body,
  zoneSpecification: ZoneSpecification(
    createTimer: (self, parent, zone, duration, f) =>
        parent.createTimer(zone, duration == const Duration(seconds: 1) ? second : duration, f),
  ),
);

/// Hangs up without a word, as where there's no connection.
Future<void> hangUp(HttpRequest it) async => (await it.response.detachSocket(writeHeaders: false)).destroy();

/// A page for each paper that [records] name.
Map<String, (String, List<int>)> papersOf(Map<String, List<Object?>> records) => {
  for (final url in RegExp(r'Binary/([^"]+)').allMatches(jsonEncode(records)))
    url[1]!: ('text/html; charset=utf-8', utf8.encode('<html><body><p>Paper ${url[1]}</p></body></html>')),
};

/// The phone's own side, played by the test. What it signs with can't be told from its answers, as on a phone.
class FakeHospitalPhone implements HospitalPhone {
  final made = <String>[];
  final keyIds = <String>{};
  final storage = <String, String>{};
  final pages = <Uri>[];

  /// Does in place of the ordinary thing: throws, or waits.
  Future<void> Function()? onMakeKey, onSign, onKeys, onKeep, onceKept, onKept, onDropKept, onDropKey;

  /// Does all as it should again.
  void works() {
    person = allows;
    onMakeKey = onSign = onKeys = onKeep = onceKept = onKept = onDropKept = onDropKey = null;
  }

  /// An Android phone's, unless it's an iPhone.
  @override
  Uri backTo = backToOn(android: true);

  /// What the person does on the hospital's page.
  Future<Uri?> Function(Uri page) person = allows;

  static Future<Uri?> allows(Uri page) async =>
      Uri.parse('${page.queryParameters['redirect_uri']}?code=the-code&state=${page.queryParameters['state']}');

  static String signature(String id, List<int> what) =>
      base64Url.encode(Hmac(sha256, utf8.encode(id)).convert(what).bytes).replaceAll('=', '');

  @override
  Future<({String modulus, String exponent})> makeKey(String id) async {
    await onMakeKey?.call();
    if (keyIds.contains(id)) throw PhoneFailed('There is one.'); // as the phone refuses it
    made.add(id);
    keyIds.add(id);
    return (modulus: 'modulus-of-$id', exponent: 'AQAB');
  }

  @override
  Future<String> sign(String id, Uint8List what) async {
    await onSign?.call();
    if (!keyIds.contains(id)) throw KeyGone();
    return signature(id, what);
  }

  @override
  Future<void> dropKey(String id) async {
    await onDropKey?.call();
    keyIds.remove(id);
  }

  @override
  Future<List<String>> keys() async {
    await onKeys?.call();
    return keyIds.toList();
  }

  @override
  Future<void> keep(String id, String json) async {
    await onKeep?.call();
    storage[id] = json;
    await onceKept?.call();
  }

  @override
  Future<Map<String, String>> kept() async {
    await onKept?.call();
    return {...storage};
  }

  @override
  Future<void> dropKept(String id) async {
    await onDropKept?.call();
    storage.remove(id);
  }

  @override
  Future<Uri?> signIn(Uri page) {
    pages.add(page);
    return person(page);
  }
}
