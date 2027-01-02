/// The one place in the app that sends anything, and only to one hospital (test/sends_test.dart looks for any other).
///
///   - Only https, to the hospital's own server or below it. What's posted goes to an address it was told of beforehand, letter
///     for letter.
///   - It follows no redirect: where one points, nobody has looked at yet.
///   - A certificate that isn't right ends it. Nothing here can pass over one.
///   - An answer has a size it may have, unpacked, and a time.
///   - It notes what each request was for, for the person to read: the kind alone, as the address can say whose records they are.
///   - What goes wrong is said in our own words. Those of the system can have the address in them, and with it the patient.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../hospitals.dart' show isUnder;
import '../running.dart';

const notThereSaid = "The hospital couldn't be reached. Look whether your phone is online, then try again.";
const tooSlowToSaid = 'The hospital took too long to answer. Try again later.';
const notSureSaid =
    "Sanguity couldn't make sure that this is the hospital, so it sent nothing. Check your phone's date and time, or try "
    'another network.';
const tooLargeSaid = 'The hospital sent more than Sanguity can take at once, so nothing was added.';
const strangeSaid = "The hospital's answer made no sense to Sanguity, so nothing was added. Try again later.";
const elsewhereSaid =
    "The hospital's answer points to a server that Sanguity doesn't know, so nothing was sent there and nothing was added.";
const stoppedSaid = 'Stopped. Nothing was added.';

/// What helps.
enum Trouble {
  /// Time, or another network.
  later,

  /// Signing in again: access has ended.
  signIn,

  /// Setting the phone's clock.
  clock,
}

class HospitalFault implements Exception {
  const HospitalFault(this.said, [this.trouble = Trouble.later]);

  /// For the person to read.
  final String said;
  final Trouble trouble;
}

/// What goes by itself: no connection, a busy hospital, a phone that can't just now. It says nothing of the access.
class Passing extends HospitalFault {
  const Passing(super.said);
}

/// The hospital wasn't to be had at all: no connection, no answer in time, or a machine that can't show it's the hospital's.
class NoAnswer extends Passing {
  const NoAnswer(super.said);
}

class TooLarge extends HospitalFault {
  const TooLarge() : super(tooLargeSaid);
}

class Answer {
  Answer(this.status, this.type, this.bytes, {this.wait, this.date});
  final int status;

  /// "text/html", without what comes after it. Empty where nothing's said.
  final String type;
  final Uint8List bytes;

  /// How long to leave it alone, as it says.
  final Duration? wait;

  /// The server's clock.
  final DateTime? date;
}

/// Of https, at its usual port, with nobody's name or password in it.
bool isPlain(Uri address) =>
    address.scheme == 'https' && address.host.isNotEmpty && address.userInfo.isEmpty && address.port == 443;

class Sender {
  Sender(this._server, {this.silent = const Duration(minutes: 1), this.whole = const Duration(minutes: 5)}) {
    if (!isPlain(_server)) throw const HospitalFault(elsewhereSaid);
  }

  final Uri _server;

  /// So long it may say nothing, and so long an answer may take in all. Only the time the app runs counts.
  final Duration silent, whole;

  final _posts = <Uri>{};
  final _client = HttpClient()
    ..userAgent = 'Sanguity'
    ..connectionTimeout = const Duration(seconds: 20)
    ..findProxy = (_) => 'DIRECT';
  bool _closed = false;

  /// Since when it has been there, and what its requests were for, each kind once: "Observation laboratory", or "code", "access",
  /// "register" and "connect" for the way there. [sentSaid] has words for them.
  final began = DateTime.now();
  final sent = <String>{};

  static final _type = RegExp(r'^[A-Za-z]{1,40}$'), _category = RegExp(r'^[a-z-]{1,40}$');

  /// The hospital's answers name further addresses, so that nothing of one is taken as it is but short plain words.
  void _note(Uri at, List<int>? body, String? type) {
    final String what;
    if (body != null) {
      final isCode = utf8.decode(body, allowMalformed: true).startsWith('grant_type=authorization_code&');
      what = type != 'application/x-www-form-urlencoded'
          ? 'register'
          : isCode
          ? 'code'
          : 'access';
    } else {
      final path = at.path.substring(_server.path.length).split('/').where((part) => part.isNotEmpty);
      final first = path.firstOrNull ?? '', category = at.queryParametersAll['category']?.firstOrNull;
      what = switch (first) {
        '.well-known' || 'metadata' => 'connect',
        _ when !_type.hasMatch(first) => 'other',
        _ => [first, if (category != null && _category.hasMatch(category)) category].join(' '),
      };
    }
    sent.add(sent.length < 40 ? what : 'other');
  }

  /// [post] may send to [at] from here on. Whoever says so has looked at whose it is.
  void allowPost(Uri at) {
    if (!isPlain(at)) throw const HospitalFault(elsewhereSaid);
    _posts.add(at);
  }

  /// [most] is in bytes. [client]: the app's own number, which Epic wants for one of its pages.
  Future<Answer> get(
    Uri at, {
    String? access,
    String? client,
    String accept = 'application/fhir+json, application/json',
    required int most,
  }) async {
    if (!isUnder(at, _server)) throw const HospitalFault(elsewhereSaid);
    return _send('GET', at, {'accept': accept, 'epic-client-id': ?client}, access, null, most);
  }

  Future<Answer> post(Uri at, {required String body, required String type, String? access}) async {
    if (!_posts.contains(at)) throw const HospitalFault(elsewhereSaid);
    return _send('POST', at, {'accept': 'application/json', 'content-type': type}, access, utf8.encode(body), 1 << 20);
  }

  /// Ends what's going on, and sends nothing any more.
  void close() {
    _closed = true;
    _client.close(force: true);
  }

  Future<Answer> _send(String how, Uri at, Map<String, String> heads, String? access, List<int>? body, int most) async {
    HttpClientRequest? asked;
    StreamIterator<List<int>>? parts;
    var over = false;
    void going() {
      if (over || _closed) {
        asked?.abort();
        throw const HospitalFault(stoppedSaid);
      }
    }

    Future<Answer> all() async {
      going();
      final request = asked = await _client.openUrl(how, at);
      going(); // it may have taken until after the limit
      request.followRedirects = false;
      _note(at, body, heads['content-type']);
      heads.forEach(request.headers.set);
      if (access != null) request.headers.set('authorization', 'Bearer $access');
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final came = await request.close().withinRunning(silent);
      if (came.contentLength > most) throw const TooLarge();
      final bytes = BytesBuilder(copy: false), its = parts = StreamIterator(came);
      while (await its.moveNext().withinRunning(silent)) {
        bytes.add(its.current);
        if (bytes.length > most) throw const TooLarge();
      }
      String? head(String name) => came.headers[name]?.firstOrNull;
      final date = _date(head('date'));
      return Answer(
        came.statusCode,
        (head('content-type') ?? '').split(';').first.trim().toLowerCase(),
        bytes.takeBytes(),
        wait: _wait(head('retry-after'), date),
        date: date,
      );
    }

    try {
      return await all().withinRunning(whole);
    } on HospitalFault {
      rethrow;
    } on TimeoutException {
      throw const NoAnswer(tooSlowToSaid);
    } on TlsException {
      throw NoAnswer(_closed ? stoppedSaid : notSureSaid);
    } on Exception {
      throw NoAnswer(_closed ? stoppedSaid : notThereSaid);
    } finally {
      over = true;
      asked?.abort(); // nothing, once it's all there
      unawaited(parts?.cancel().catchError((_) {}));
    }
  }

  static DateTime? _date(String? said) {
    try {
      return said == null ? null : HttpDate.parse(said);
    } on Exception {
      return null;
    }
  }

  static Duration? _wait(String? said, DateTime? date) {
    if (said == null) return null;
    final seconds = int.tryParse(said.trim());
    final wait = seconds != null ? Duration(seconds: seconds) : _date(said)?.difference(date ?? DateTime.now());
    return wait == null || wait.isNegative ? null : wait;
  }
}
