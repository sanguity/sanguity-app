/// One fetch of a patient's records from their hospital, into files that the engine takes as any others: records.json, a FHIR
/// Bundle, and the papers it names.
///
///   - Where the hospital can't be reached, is too busy or takes the access no more while the records come, that ends the fetch,
///     and what had come is gone.
///   - A kind of records that it doesn't let Sanguity read, or whose answer is wrong, is named, and the rest goes on. What a
///     record only names, and the papers, may fail one by one, and are counted: one that's never to be had doesn't block
///     everything.
///   - What comes is as untrusted as a file. A record that isn't the patient's, or doesn't say whose it is, is left out and
///     counted. Nothing the hospital calls a file becomes a name of one.
///   - Pages are followed only on the hospital's own server.
///   - A record is written as it comes, so that a long history doesn't have to fit in the phone's memory. One with papers waits
///     for them, as it's to name the files there are.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../hospitals.dart' show isUnder;
import '../log.dart';
import '../running.dart';
import 'as_sent.dart';
import 'sender.dart';
import 'signing_in.dart';

const noRoomForRecordsSaid =
    "There isn't enough space on this phone for your records. Free some space, then try again.";
const recordsNotKeptSaid =
    "Sanguity couldn't keep what the hospital sent on this phone. Try again, and if that doesn't help, restart your phone.";

/// Why a file couldn't be written or moved: a full phone says so itself.
HospitalFault notKept(FileSystemException fault) =>
    HospitalFault(fault.osError?.errorCode == 28 ? noRoomForRecordsSaid : recordsNotKeptSaid);
const otherPatientSaid = "The hospital sent somebody else's records, so nothing was added. Try signing in again.";
const notSharedSaid =
    "The hospital didn't share whose records these are, so nothing was added. Sign in again, and allow it there.";

const nothingSharedSaid =
    "The hospital didn't let Sanguity read any of your records, so nothing was added. Sign in again, and allow it there.";

/// records.json (a FHIR Bundle) and its papers, for the engine's ordinary way, each called as its file is. [refused]: the kinds
/// of records that the hospital didn't give, or not all of, in words. [skipped]: how many were left out, as they aren't this
/// patient's. [papersLeft]: how many papers the records name that couldn't be had. [namesLeft]: of how many doctors, places and
/// medicines no more than the name in the record could be had, as the hospital failed or there are too many.
typedef Fetched = ({List<File> files, List<String> refused, int skipped, int papersLeft, int namesLeft});

/// A kind of records, as it's asked for. [byDate]: in an ordinary fetch only the last year of it.
typedef _Kind = ({String name, String type, String? category, bool byDate});

const _kinds = <_Kind>[
  (name: 'lab results', type: 'Observation', category: 'laboratory', byDate: true),
  (name: 'vitals', type: 'Observation', category: 'vital-signs', byDate: true),
  (name: 'reports', type: 'DiagnosticReport', category: null, byDate: true),
  (name: 'medicines', type: 'MedicationRequest', category: null, byDate: false),
  (name: 'pharmacy fills', type: 'MedicationDispense', category: null, byDate: false),
  (name: 'visits', type: 'Encounter', category: null, byDate: true),
  (name: 'conditions', type: 'Condition', category: 'problem-list-item', byDate: false),
  (name: 'diagnoses at visits', type: 'Condition', category: 'encounter-diagnosis', byDate: false),
  (name: 'allergies', type: 'AllergyIntolerance', category: null, byDate: false),
  (name: 'vaccines', type: 'Immunization', category: null, byDate: false),
  (name: 'procedures', type: 'Procedure', category: null, byDate: true),
  (name: 'notes', type: 'DocumentReference', category: null, byDate: true),
];
const _papers = 'papers', _withPapers = {'reports', 'notes'};

/// Every kind a person's asked to share, in words.
final kindsAsked = List<String>.unmodifiable([for (final kind in _kinds) kind.name, _papers]);

/// What was sent at one time, by [Sender.sent], in sentences.
List<String> sentSaid(Set<String> sent) {
  final names = {
    'Patient': 'name, birth date and contact details',
    for (final kind in _kinds) [kind.type, ?kind.category].join(' '): kind.name,
    ..._named,
    'Binary': _papers,
  };
  // (a further page's address may lack the category)
  bool isMore(String one) => names.keys.any((name) => name.startsWith('$one ') && sent.contains(name));
  const way = {'connect', 'code', 'access', 'register'};
  final asked = [
    for (final MapEntry(key: one, value: name) in names.entries)
      if (sent.contains(one)) name,
    if (sent.any((one) => !names.containsKey(one) && !way.contains(one) && !isMore(one))) 'other files it named',
  ];
  return [
    if (sent.contains('code')) 'You signed in.',
    if (sent.contains('register')) 'Sanguity registered this phone there, to stay connected.',
    if (asked.isNotEmpty) 'Asked for ${asked.join(', ')}.',
    if (asked.isEmpty && sent.contains('access')) 'Asked to be let in.',
    if (sent.length == 1 && sent.single == 'connect') 'Asked how to connect.',
  ];
}

/// What a record only names, and is read for it, the most wanted first.
const _named = {
  'Medication': 'names of medicines',
  'Practitioner': 'names of doctors',
  'Organization': 'names of clinics',
  'Location': 'names of places',
};

/// The kinds of papers, the best first. Of a note that comes as several, one is taken.
enum _Form { pdf, picture, html, txt }

const _forms = {
  'application/pdf': (_Form.pdf, 'pdf'),
  'image/jpeg': (_Form.picture, 'jpg'),
  'image/png': (_Form.picture, 'png'),
  'image/gif': (_Form.picture, 'gif'),
  'image/tiff': (_Form.picture, 'tif'),
  'image/webp': (_Form.picture, 'webp'),
  'image/bmp': (_Form.picture, 'bmp'),
  'text/html': (_Form.html, 'html'),
  'application/xhtml+xml': (_Form.html, 'html'),
  'text/plain': (_Form.txt, 'txt'),
};

/// How each begins, where it has a beginning.
const _begins = {
  'pdf': ['%PDF-'],
  'jpg': ['\xff\xd8\xff'],
  'png': ['\x89PNG'],
  'gif': ['GIF8'],
  'tif': ['II*\x00', 'MM\x00*'],
  'webp': ['RIFF'],
  'bmp': ['BM'],
};

const _mb = 1 << 20;
const _mostAnswer = 8 * _mb, _mostPaper = 20 * _mb, _mostPapers = 200 * _mb;

/// The engine reads at most 512 MB of memory's worth, and JSON takes about 12 times its size there.
const _mostRecords = 40 * _mb;
const _mostPages = 1000, _mostFiles = 4000, _mostNamed = 2000;

/// So many of the small ones in a row without an answer, and the others aren't asked for any more.
const _mostInARow = 6;

/// An hour's access ends once in a fetch. What's refused with a new one too is refused for itself.
const _mostRenewals = 3;
const _longestWait = Duration(minutes: 2), _longest = Duration(minutes: 30);

/// What Epic gives as a record's number.
final isNumber = RegExp(r'^(?!\.+$)[A-Za-z0-9.-]{1,512}$').hasMatch;

typedef Patient = ({String name, DateTime? born, Map<String, Object?> record});

/// Reads who [patient] is, and makes sure that it's them. [shut]: the fault where the access isn't taken.
Future<Patient> readPatient(
  Future<Answer> Function(Uri) ask,
  Uri server,
  String patient, {
  HospitalFault shut = const HospitalFault(signInAgainSaid, Trouble.signIn),
}) async {
  final answer = await ask(_at(server, 'Patient/$patient'));
  if (answer.status == 401) throw shut;
  if (answer.status == 403 || answer.status == 404) throw const HospitalFault(notSharedSaid, Trouble.signIn);
  sureOf(answer);
  final record = await readBeside(answer.bytes);
  if (record == null || record['resourceType'] != 'Patient') throw const HospitalFault(strangeSaid);
  if (record['id'] != patient) throw const HospitalFault(otherPatientSaid, Trouble.signIn);
  final day = record['birthDate'];
  return (
    name: _nameOf(record['name']),
    born: day is String && day.length == 10 ? DateTime.tryParse(day) : null,
    record: record,
  );
}

/// What they go by: their usual name, else the official one, else the first there is.
String _nameOf(Object? names) {
  final all = [
    if (names is List)
      for (final one in names)
        if (one is Map<String, Object?>) one,
  ];
  for (final use in ['usual', 'official', null]) {
    for (final one in all.where((one) => use == null || one['use'] == use)) {
      final text = one['text'], given = one['given'], family = one['family'];
      final said = text is String && text.trim().isNotEmpty
          ? text
          : [if (given is List) ...given.whereType<String>(), if (family is String) family].join(' ');
      final plain = said.replaceAll(
        RegExp('[\\x00-\\x1f\\x7f-\\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]'),
        ' ',
      );
      final name = plain.split(' ').where((part) => part.isNotEmpty).join(' ');
      if (name.isNotEmpty) return name.length > 200 ? name.substring(0, 200) : name;
    }
  }
  return '';
}

Uri _at(Uri server, String path, [Map<String, String>? asked]) =>
    server.replace(path: '${server.path}/$path', queryParameters: asked);

/// One file of a paper: its place among the record's forms, where it's from, and as what.
typedef _File = ({int at, Uri from, String ending, int? size});

/// A paper that a record names, in one form or several. [all]: the places of its forms, and [here] those whose text is in the
/// record itself. [ways]: of each form that can be fetched its files, the best form first.
typedef _Paper = ({List<int> all, List<int> here, List<List<_File>> ways});

/// A record that waits for its papers, as a text, which takes far less memory.
typedef _Held = ({String one, Uint8List text, String day, List<_Paper> papers});

/// What a kind's answer says makes no sense, or has no end.
class _WentWrong implements Exception {
  const _WentWrong();
}

class Fetching {
  /// [access] gives what there is, or another, where the server took the [not] one no more. [since]: as far back as a long
  /// kind goes, or null for all there is. [folder] is there, empty, and this fetch's alone.
  Fetching(
    this._sender, {
    required this.server,
    required this.patient,
    required this.access,
    required this.folder,
    required this.since,
    this.told,
  });

  final Sender _sender;
  final Uri server;
  final String patient;
  final Future<Access> Function({String? not}) access;
  final Directory folder;
  final DateTime? Function(String kind) since;
  final void Function(String kind, int n)? told;

  late final RandomAccessFile _records;
  late Access _access;
  int _written = 0, _entries = 0, _skipped = 0, _namesLeft = 0;
  bool _wentWrong = false;
  final _short = <String>{}; // the kinds that something's missing of, for a reason that may be over the next time
  final _refused = <String>{};
  final _have = <String>{}; // "Observation/abc", of what's written or read
  final _toRead = <String>{}; // the same, of what's only named so far
  final _seen = <String>{}; // all that were ever in there
  int _asked = 0; // of them
  final _held = <_Held>[];

  final _fetched = <Uri, Future<String?>>{}; // each once, whatever names it
  final _files = <Uri, String>{};
  final _papersLeft = <String>{};
  int _paperBytes = 0;

  final _stopped = Completer<HospitalFault>();
  final _late = Completer<void>(); // the time is up, but the records are there
  bool _hasRecords = false;
  int _unanswered = 0; // in a row, of what may fail one by one
  int _renewals = 0;
  int _free = 3; // requests that may still go beside the others
  final _waiting = <Completer<void>>[];
  Future<void> _reading = Future.value();

  /// Ends it, as if the hospital had failed.
  void stop([HospitalFault why = const HospitalFault(stoppedSaid)]) {
    if (_stopped.isCompleted) return;
    _stopped.complete(why);
    _sender.close();
    for (final one in _waiting) {
      one.complete();
    }
    _waiting.clear();
  }

  void _timeIsUp() {
    if (!_hasRecords) return stop(const HospitalFault(tooSlowToSaid));
    _late.complete();
    _sender.close();
  }

  /// The files and whose records they are, or a [HospitalFault]. The folder is the caller's to delete then. [full]: the kinds that came
  /// in full, as far back as they were asked for.
  Future<({Fetched came, Patient who, Set<String> full})> all() async {
    final limit = RunningTimer(_longest, _timeIsUp);
    try {
      _access = await access();
      final file = File('${folder.path}/records.json');
      _records = file.openSync(mode: FileMode.writeOnly);
      final Patient who;
      try {
        _write('{"resourceType":"Bundle","type":"collection","entry":[');
        who = await readPatient((at) => _turn(() => _ask(at, most: _mostAnswer)), server, patient);
        _keep(who.record);
        await _together([for (final kind in _kinds) () => _read(kind)]);
        if (_have.length == 1 && _kinds.every((kind) => _refused.contains(kind.name))) {
          throw _wentWrong ? const HospitalFault(strangeSaid) : const HospitalFault(nothingSharedSaid, Trouble.signIn);
        }
        _hasRecords = true;
        while (_toRead.isNotEmpty) {
          final next = _nextNamed();
          await _together([for (final one in next) () => _readNamed(one)]);
        }
        await _readPapers();
        await _writeHeld();
        _write(']}');
      } finally {
        _records.closeSync();
      }
      final came = (
        files: [file, for (final name in _files.values) File('${folder.path}/$name')],
        refused: _inOrder(),
        skipped: _skipped,
        papersLeft: _papersLeft.length,
        namesLeft: _namesLeft,
      );
      final full = {
        for (final kind in _kinds)
          if (!_refused.contains(kind.name) && !_short.contains(kind.name)) kind.name,
      };
      return (came: came, who: who, full: full);
    } catch (error, stack) {
      _broke(error, stack);
      throw await _stopped.future; // what broke first
    } finally {
      limit.cancel();
      stop();
    }
  }

  void _broke(Object error, StackTrace stack) {
    if (error is! HospitalFault && error is! FileSystemException) logBroke('a fetch', error, stack);
    stop(switch (error) {
      final HospitalFault why => why,
      final FileSystemException fault => notKept(fault),
      _ => const HospitalFault(strangeSaid),
    });
  }

  List<String> _inOrder() => [
    for (final name in {for (final kind in _kinds) kind.name, ..._named.values, _papers})
      if (_refused.contains(name)) name,
  ];

  /// All of them, and only then goes on: with nothing at work any more, whatever came of it.
  Future<void> _together(List<Future<void> Function()> all) async {
    await Future.wait([for (final one in all) one().catchError(_broke)]);
    if (_stopped.isCompleted) throw await _stopped.future;
  }

  /// Three requests at once at most.
  Future<T> _turn<T>(Future<T> Function() does) async {
    while (_free == 0 && !_stopped.isCompleted) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _free--;
    try {
      return await does();
    } finally {
      _free++;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }

  /// One answer at a time is taken apart, as that needs many times its size.
  Future<T> _alone<T>(Future<T> Function() does) async {
    final before = _reading, over = Completer<void>();
    _reading = over.future;
    await before;
    try {
      if (_stopped.isCompleted) throw await _stopped.future;
      return await does();
    } finally {
      over.complete();
    }
  }

  /// The hospital is left alone as long as it wants, twice. Access that it doesn't take any more is renewed, once.
  Future<Answer> _ask(Uri at, {required int most, String? accept}) async {
    for (var waits = 0, renewed = false; ;) {
      if (_stopped.isCompleted) throw await _stopped.future;
      if (_late.isCompleted) throw const NoAnswer(tooSlowToSaid);
      final token = _access.token;
      final answer = accept == null
          ? await _sender.get(at, access: token, most: most)
          : await _sender.get(at, access: token, most: most, accept: accept);
      if (answer.status == 401 && !renewed && (token != _access.token || _renewals < _mostRenewals)) {
        renewed = true;
        if (token != _access.token) continue; // another one's done it
        try {
          _access = await access(not: token);
          _renewals++;
        } catch (_) {
          _renewals = _mostRenewals;
          rethrow;
        }
      } else if ((answer.status == 429 || answer.status == 503) && waits < 2) {
        waits++;
        final wait = answer.wait ?? const Duration(seconds: 5);
        if (wait > _longestWait) throw const Passing(busySaid);
        final over = Completer<void>(), timer = RunningTimer(wait, over.complete);
        await Future.any([over.future, _stopped.future, _late.future]);
        timer.cancel();
      } else {
        return answer;
      }
    }
  }

  /// For what may fail by itself: null where no answer is to be had. What the hospital says to one is that one's own, however many
  /// it says it to. After a few in a row that it says nothing to, or once the time is up, it isn't asked any more: then [of]
  /// are the kinds that came short. Nor is it where [unless] says so once its turn has come.
  Future<Answer?> _try(
    Uri at, {
    required int most,
    required Iterable<String> of,
    String? accept,
    bool Function()? unless,
  }) => _turn(() async {
    if (unless?.call() ?? false) return null;
    if (_unanswered < _mostInARow && !_late.isCompleted) {
      try {
        final answer = await _ask(at, most: most, accept: accept);
        _unanswered = 0;
        return answer;
      } on NoAnswer {
        if (_stopped.isCompleted) rethrow;
        _unanswered++;
      } on HospitalFault {
        if (_stopped.isCompleted) rethrow;
        _unanswered = 0;
        return null;
      }
    }
    _short.addAll(of);
    return null;
  });

  Future<void> _read(_Kind kind) async {
    if (!_access.isFor(kind.type, kind.category)) {
      _refused.add(kind.name);
      return;
    }
    try {
      await _readPages(kind);
    } on _WentWrong {
      _refused.add(kind.name);
      _wentWrong = true;
    }
  }

  Future<void> _readPages(_Kind kind) async {
    final from = kind.byDate ? since(kind.name) : null;
    Uri? at = _at(server, kind.type, {
      'patient': patient,
      'category': ?kind.category,
      if (from != null) 'date': 'ge${from.toIso8601String().substring(0, 10)}',
      '_count': '100',
    });
    final pages = <Uri>{};
    var n = 0, had = 0;
    while (at != null) {
      final here = at;
      if (!isUnder(here, server) || !pages.add(here) || pages.length > _mostPages) throw const _WentWrong();
      final Answer answer;
      try {
        answer = await _turn(() => _ask(here, most: _mostAnswer));
      } on TooLarge {
        throw const _WentWrong();
      }
      if (answer.status == 401 || answer.status == 429 || answer.status >= 500) sureOf(answer);
      if (answer.status != 200) {
        _refused.add(kind.name);
        return;
      }
      at = await _alone<Uri?>(() async {
        final page = await readBeside(answer.bytes);
        if (page?['resourceType'] == 'OperationOutcome') {
          _refused.add(kind.name);
          return null;
        }
        if (page == null || page['resourceType'] != 'Bundle') throw const _WentWrong();
        final entries = page['entry'] ?? const <Object?>[];
        if (entries is! List) throw const _WentWrong();
        for (final (i, entry) in entries.indexed) {
          if (i % 20 == 19) await Future<void>.delayed(Duration.zero); // the screen's turn
          if (entry is! Map) throw const _WentWrong();
          final record = entry['resource'];
          if (record is! Map<String, Object?>) continue;
          if (record['resourceType'] == 'OperationOutcome') {
            if (_holdsBack(record)) _refused.add(kind.name);
            continue;
          }
          had++;
          if (!_isTheirs(record, kind.type)) {
            _skipped++;
          } else if (_keep(record)) {
            n++;
          }
        }
        told?.call(kind.name, n);
        final next = _next(page, here);
        // By FHIR that's of all pages, but some count the one. So it says something only at the end
        if (next == null && had < (wholeOf(page['total']) ?? 0)) throw const _WentWrong();
        return next;
      });
    }
  }

  /// Whether the server says with the records that it didn't give them all: Epic does so in a warning, with a number of its own.
  static bool _holdsBack(Map<String, Object?> outcome) {
    final issues = outcome['issue'];
    if (issues is! List) return false;
    return issues.any((issue) {
      if (issue is! Map) return false;
      final details = issue['details'], codes = details is Map ? details['coding'] : null;
      return const {'error', 'fatal'}.contains(issue['severity']) ||
          issue['code'] == 'suppressed' ||
          codes is List && codes.any((one) => one is Map && one['code'] == '59204');
    });
  }

  /// The page after the one [from].
  static Uri? _next(Map<String, Object?> page, Uri from) {
    final links = page['link'] ?? const <Object?>[];
    if (links is! List) throw const _WentWrong();
    for (final link in links) {
      if (link is! Map) throw const _WentWrong();
      if (link['relation'] != 'next') continue;
      final said = link['url'], at = said is String ? Uri.tryParse(said) : null;
      if (at == null) throw const _WentWrong();
      return from.resolveUri(at);
    }
    return null;
  }

  bool _isTheirs(Map<String, Object?> record, String type) {
    final id = record['id'];
    if (record['resourceType'] != type || id is! String || !isNumber(id)) return false;
    final whose = [record['subject'], record['patient']].nonNulls;
    return whose.isNotEmpty && whose.every((one) => one is Map && _numberOf(one['reference']) == 'Patient/$patient');
  }

  /// "Patient/abc", of a reference to this server.
  String? _numberOf(Object? reference) {
    if (reference is! String) return null;
    final own = '$server/';
    final parts = (reference.startsWith(own) ? reference.substring(own.length) : reference).split('/');
    final isOne = parts.length == 2 || parts.length == 4 && parts[2] == '_history';
    return isOne && isNumber(parts[1]) ? '${parts[0]}/${parts[1]}' : null;
  }

  /// Writes it, unless it's there already, and notes what it names.
  bool _keep(Map<String, Object?> record) {
    final one = '${record['resourceType']}/${record['id']}';
    if (!_have.add(one)) return false;
    _lookFor(record);
    final (day, papers) = _papersOf(record);
    if (papers.any((paper) => paper.all.length > paper.here.length)) {
      final text = utf8.encode(jsonEncode(record));
      _count(text.length);
      _held.add((one: one, text: text, day: day, papers: papers));
    } else {
      _writeEntry(one, record);
    }
    return true;
  }

  void _writeEntry(String one, Map<String, Object?> record) {
    // With its address, the engine knows it from a record of another hospital with the same number
    final entry = asSent({'fullUrl': '$server/$one', 'resource': record});
    _write(_entries++ == 0 ? entry : ',\n$entry');
  }

  void _write(String text) {
    final bytes = utf8.encode(text);
    _count(bytes.length);
    _records.writeFromSync(bytes);
  }

  void _count(int bytes) {
    if ((_written += bytes) > _mostRecords) throw const TooLarge();
  }

  void _lookFor(Object? it) {
    switch (it) {
      case final List<Object?> all:
        all.forEach(_lookFor);
      case final Map<String, Object?> all:
        final one = _numberOf(all['reference']);
        if (one != null && _named.containsKey(one.split('/').first) && !_have.contains(one) && _seen.add(one)) {
          _toRead.add(one);
        }
        all.values.forEach(_lookFor);
    }
  }

  /// What's to be read next of what's only named, as long as it isn't too many in all. The others are counted.
  List<String> _nextNamed() {
    final next = <String>[];
    for (final MapEntry(key: type, value: name) in _named.entries) {
      final its = _toRead.where((one) => one.startsWith('$type/')).toList();
      if (its.isEmpty) continue;
      if (!_access.isFor(type)) _refused.add(name);
      if (_refused.contains(name)) continue;
      final now = its.take(_mostNamed - _asked).toList();
      _asked += now.length;
      _namesLeft += its.length - now.length;
      next.addAll(now);
    }
    _toRead.clear();
    return next;
  }

  Future<void> _readNamed(String one) async {
    final name = _named[one.split('/').first]!;
    if (_refused.contains(name)) return;
    final answer = await _try(_at(server, one), most: _mostAnswer, of: _kinds.map((kind) => kind.name));
    if (answer?.status == 403) _refused.add(name);
    // One that's gone is no fault: the record has its name beside the number
    if (const {403, 404, 410}.contains(answer?.status)) return;
    if (answer?.status == 200) {
      final record = await _alone(() => readBeside(answer!.bytes));
      if ('${record?['resourceType']}/${record?['id']}' == one) {
        _keep(record!);
        return;
      }
    }
    _namesLeft++;
  }

  /// The forms that a record has its papers in, and the day it's of.
  static (List<Object?> forms, String day) _formsOf(Map<String, Object?> record) {
    final (forms, day) = switch (record) {
      {'resourceType': 'DocumentReference', 'content': final List<Object?> all} => (
        [for (final one in all) one is Map ? one['attachment'] : null],
        record['date'],
      ),
      {'resourceType': 'DiagnosticReport', 'presentedForm': final List<Object?> all} => (
        all,
        record['effectiveDateTime'] ?? record['issued'],
      ),
      _ => (const <Object?>[], null),
    };
    return (forms, day is String ? day : '');
  }

  (String day, List<_Paper>) _papersOf(Map<String, Object?> record) {
    final (forms, day) = _formsOf(record);
    // A note is one paper. A report's come side by side, such as the findings and the impression: each has a title of its own
    final isNote = record['resourceType'] == 'DocumentReference', places = <Object?, List<int>>{};
    for (final (at, form) in forms.indexed) {
      if (form is Map<String, Object?>) (places[isNote ? null : form['title']] ??= []).add(at);
    }
    return (day, [for (final all in places.values) _paperOf(forms, all)]);
  }

  _Paper _paperOf(List<Object?> forms, List<int> all) {
    final ways = <_Form, List<_File>>{}, here = <int>[];
    for (final at in all) {
      final form = forms[at]! as Map<String, Object?>, type = form['contentType'];
      if (form['url'] == null) {
        here.add(at);
        continue;
      }
      final known = type is String ? _forms[type.split(';').first.trim().toLowerCase()] : null;
      final number = _numberOf(form['url']);
      if (known == null || number == null || !number.startsWith('Binary/')) continue;
      final (kind, ending) = known;
      (ways[kind] ??= []).add((at: at, from: _at(server, number), ending: ending, size: wholeOf(form['size'])));
    }
    return (all: all, here: here, ways: [for (final form in _Form.values) ?ways[form]]);
  }

  /// The newest first, as long as there's room and time. Of each the best form that's to be had.
  Future<void> _readPapers() async {
    final all = [
      for (final held in _held)
        for (final paper in held.papers)
          if (paper.ways.isNotEmpty) (day: held.day, ways: paper.ways),
    ];
    if (all.isEmpty) return;
    if (!_access.isFor('Binary')) {
      _refused.add(_papers);
      _short.addAll(_withPapers);
      return;
    }
    _unanswered = 0;
    all.sort((a, b) => b.day.compareTo(a.day));
    await _together([
      for (final paper in all)
        () async {
          for (final way in paper.ways) {
            var has = false;
            for (final one in way) {
              if (await (_fetched[one.from] ??= _readPaper(one)) != null) has = true;
            }
            if (has) return;
          }
        },
    ]);
  }

  /// The name of its file: our own, as the hospital's is never one.
  Future<String?> _readPaper(_File one) async {
    bool isFull(int more) => _files.length >= _mostFiles || _paperBytes + more > _mostPapers;
    if ((one.size ?? 0) > _mostPaper) return null;
    final answer = await _try(one.from, most: _mostPaper, of: _withPapers, accept: '*/*', unless: () => isFull(1));
    if (answer?.status == 403) _refused.add(_papers);
    if (answer == null || answer.status != 200) return null;
    final bytes = answer.bytes, fits = !isFull(bytes.length);
    _paperBytes += bytes.length; // also of what isn't kept: so much was fetched
    if (!_isOne(answer, one.ending) || !fits) return null;
    final name = 'paper-${_files.length + 1}.${one.ending}';
    _files[one.from] = name;
    File('${folder.path}/$name').writeAsBytesSync(bytes);
    told?.call(_papers, _files.length);
    return name;
  }

  /// Each with the names of the files there are, in place of the hospital's addresses. Where there's none, the name is one that
  /// no file has: the engine then lists the paper without one.
  Future<void> _writeHeld() async {
    for (final (i, held) in _held.indexed) {
      if (i % 20 == 19) await Future<void>.delayed(Duration.zero);
      if (_stopped.isCompleted) throw await _stopped.future;
      final record = jsonDecode(utf8.decode(held.text)) as Map<String, Object?>, forms = _formsOf(record).$1;
      final out = <int>{};
      for (final paper in held.papers) {
        final way = paper.ways.where((way) => way.any((one) => _files.containsKey(one.from))).firstOrNull;
        final Map<int, String?> chosen;
        if (way == null && paper.here.isNotEmpty) {
          chosen = {for (final at in paper.here) at: null};
        } else if (way ?? paper.ways.firstOrNull case final files?) {
          chosen = {for (final one in files) one.at: _files[one.from] ?? 'not-fetched.${one.ending}'};
          _papersLeft.addAll([
            for (final one in way ?? files.take(1))
              if (!_files.containsKey(one.from)) '${one.from}',
          ]);
        } else {
          chosen = {for (final at in paper.all) at: 'not-fetched'};
          _papersLeft.add('${held.one} ${paper.all.first}');
        }
        for (final at in paper.all) {
          if (!chosen.containsKey(at)) out.add(at);
          if (chosen[at] case final name?) (forms[at]! as Map<String, Object?>)['url'] = name;
        }
      }
      final field = record['resourceType'] == 'DocumentReference' ? 'content' : 'presentedForm';
      record[field] = [
        for (final (at, one) in (record[field]! as List<Object?>).indexed)
          if (!out.contains(at)) one,
      ];
      _written -= held.text.length;
      _writeEntry(held.one, record);
    }
  }

  static bool _isOne(Answer answer, String ending) {
    if (answer.bytes.isEmpty) return false;
    final begins = _begins[ending];
    if (begins == null) return answer.type.startsWith('text/') || answer.type == 'application/xhtml+xml';
    final start = latin1.decode(Uint8List.sublistView(answer.bytes, 0, answer.bytes.length.clamp(0, 1024)));
    return ending == 'pdf' ? start.contains(begins.single) : begins.any(start.startsWith);
  }
}
