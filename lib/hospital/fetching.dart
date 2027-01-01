/// One fetch of a patient's records from their hospital, into files that the engine takes as any others: records.json, a FHIR
/// Bundle, and the papers it names.
///
///   - Whole or not at all: whatever goes wrong ends it, and what had come is gone. Only what the hospital doesn't let Sanguity
///     read is left out, and named; and what a record merely names, where the hospital has it no more.
///   - What comes is as untrusted as a file. A record that isn't the patient's, or doesn't say whose it is, is left out and
///     counted. Nothing the hospital calls a file becomes a name of one.
///   - Pages are followed only on the hospital's own server.
///   - A record is written as it comes, so that a long history doesn't have to fit in the phone's memory.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../log.dart';
import '../running.dart';
import 'as_sent.dart';
import 'sender.dart';
import 'signing_in.dart';

const noRoomForRecordsSaid =
    "There isn't enough space on this phone for your records. Free some space, then try again.";
const otherPatientSaid = "The hospital sent somebody else's records, so nothing was added. Try signing in again.";
const notSharedSaid =
    "The hospital didn't share whose records these are, so nothing was added. Sign in again, and allow it there.";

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
const _papers = 'papers';

/// What a record only names, and is read for it.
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
const _mostAnswer = 32 * _mb, _mostPaper = 20 * _mb, _mostPapers = 200 * _mb;

/// The engine reads at most 512 MB of memory's worth, and JSON takes about 12 times its size there.
const _mostRecords = 40 * _mb;
const _mostPages = 1000, _mostFiles = 4000;
const _longestWait = Duration(minutes: 2), _longest = Duration(minutes: 30);

/// What Epic gives as a record's number.
final isNumber = RegExp(r'^(?!\.+$)[A-Za-z0-9.-]{1,512}$').hasMatch;

typedef Patient = ({String name, DateTime? born, Map<String, Object?> record});

/// Reads who [patient] is, and makes sure that it's them.
Future<Patient> readPatient(Future<Answer> Function(Uri) ask, Uri server, String patient) async {
  final answer = await ask(_at(server, 'Patient/$patient'));
  if (answer.status == 403) throw const HospitalFault(notSharedSaid, Trouble.signIn);
  sureOf(answer);
  final record = readSent(answer.bytes);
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

/// As it's fetched: where from, as what, and the day it's of.
typedef _Paper = ({Uri at, String file, String day});

class Fetching {
  /// [access] gives what there is, or another, where the server took the [not] one no more. [since]: as far back as the long
  /// kinds go, or null for all there is. [folder] is there, empty, and this fetch's alone.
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
  final DateTime? since;
  final void Function(String kind, int n)? told;

  late final RandomAccessFile _records;
  late Access _access;
  int _written = 0, _skipped = 0;
  final _refused = <String>{};
  final _have = <String>{}; // "Observation/abc", of what's written or read
  final _toRead = <String>{}; // the same, of what's only named so far
  final _toFetch = <Uri, _Paper>{};

  final _stopped = Completer<HospitalFault>();
  int _free = 3; // requests that may still go beside the others
  final _waiting = <Completer<void>>[];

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

  /// The files, or a [HospitalFault]. The folder is the caller's to delete then.
  Future<({List<File> files, List<String> refused, int skipped})> all() async {
    final limit = RunningTimer(_longest, () => stop(const HospitalFault(tooSlowToSaid)));
    try {
      _access = await access();
      final file = File('${folder.path}/records.json');
      _records = file.openSync(mode: FileMode.writeOnly);
      final List<File> papers;
      try {
        _write('{"resourceType":"Bundle","type":"collection","entry":[');
        final who = await readPatient((at) => _ask(at, most: _mostAnswer), server, patient);
        _keep(who.record);
        await _together([for (final kind in _kinds) () => _read(kind)]);
        while (_toRead.isNotEmpty) {
          final next = _toRead.toList();
          _toRead.clear();
          await _together([for (final one in next) () => _readNamed(one)]);
        }
        _write(']}');
        papers = await _readPapers();
      } finally {
        _records.closeSync();
      }
      return (files: [file, ...papers], refused: _inOrder(), skipped: _skipped);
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
      FileSystemException() => const HospitalFault(noRoomForRecordsSaid),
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

  /// Three at once at most. Left alone as long as the hospital wants, twice.
  Future<Answer> _ask(Uri at, {required int most, String? accept}) async {
    while (_free == 0 && !_stopped.isCompleted) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _free--;
    try {
      for (var waits = 0, renewed = false; ;) {
        if (_stopped.isCompleted) throw await _stopped.future;
        final token = _access.token;
        final answer = accept == null
            ? await _sender.get(at, access: token, most: most)
            : await _sender.get(at, access: token, most: most, accept: accept);
        if (answer.status == 401 && !renewed) {
          renewed = true;
          _access = await access(not: token);
        } else if ((answer.status == 429 || answer.status == 503) && waits < 2) {
          waits++;
          final wait = answer.wait ?? const Duration(seconds: 5);
          if (wait > _longestWait) throw const HospitalFault(busySaid);
          final over = Completer<void>(), timer = RunningTimer(wait, over.complete);
          await Future.any([over.future, _stopped.future]);
          timer.cancel();
        } else {
          return answer;
        }
      }
    } finally {
      _free++;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }

  Future<void> _read(_Kind kind) async {
    if (!_access.isFor(kind.type)) {
      _refused.add(kind.name);
      return;
    }
    Uri? at = _at(server, kind.type, {
      'patient': patient,
      'category': ?kind.category,
      if (kind.byDate && since != null) 'date': 'ge${since!.toIso8601String().substring(0, 10)}',
      '_count': '100',
    });
    final pages = <Uri>{};
    var n = 0;
    while (at != null) {
      if (!pages.add(at) || pages.length > _mostPages) throw const HospitalFault(strangeSaid);
      final answer = await _ask(at, most: _mostAnswer);
      if (answer.status == 403) {
        _refused.add(kind.name);
        return;
      }
      sureOf(answer);
      final page = readSent(answer.bytes);
      if (page == null || page['resourceType'] != 'Bundle') throw const HospitalFault(strangeSaid);
      for (final record in _each(page['entry'], 'resource')) {
        if (record['resourceType'] == 'OperationOutcome') continue; // what the server has to say, and no record
        if (!_isTheirs(record, kind.type)) {
          _skipped++;
        } else if (_keep(record)) {
          n++;
        }
      }
      told?.call(kind.name, n);
      at = _next(page, at);
    }
  }

  /// The page after the one [from].
  Uri? _next(Map<String, Object?> page, Uri from) {
    final links = page['link'];
    if (links is! List) return null;
    for (final link in links) {
      if (link case {'relation': 'next', 'url': final String said}) {
        final at = Uri.tryParse(said);
        if (at == null) throw const HospitalFault(strangeSaid);
        return from.resolveUri(at); // the sender looks at whose it is
      }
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
    _choosePapers(record);
    _lookFor(record);
    // With its address, the engine knows it from a record of another hospital with the same number
    final entry = asSent({'fullUrl': '$server/$one', 'resource': record});
    _write(_have.length == 1 ? entry : ',\n$entry');
    return true;
  }

  void _write(String text) {
    final bytes = utf8.encode(text);
    if ((_written += bytes.length) > _mostRecords) throw const TooLarge();
    _records.writeFromSync(bytes);
  }

  void _lookFor(Object? it) {
    switch (it) {
      case final List<Object?> all:
        all.forEach(_lookFor);
      case final Map<String, Object?> all:
        final one = _numberOf(all['reference']);
        if (one != null && _named.containsKey(one.split('/').first) && !_have.contains(one)) _toRead.add(one);
        all.values.forEach(_lookFor);
    }
  }

  Future<void> _readNamed(String one) async {
    final type = one.split('/').first, name = _named[type]!;
    if (!_access.isFor(type)) _refused.add(name);
    if (_refused.contains(name)) return;
    final answer = await _ask(_at(server, one), most: _mostAnswer);
    if (answer.status == 403) _refused.add(name);
    if (const {403, 404, 410}.contains(answer.status)) return;
    sureOf(answer);
    final record = readSent(answer.bytes);
    if (record == null) throw const HospitalFault(strangeSaid);
    if ('${record['resourceType']}/${record['id']}' == one) _keep(record);
  }

  /// Chooses what's fetched of the papers of [record], and gives each the name its file will have, in place of its address. One
  /// that isn't fetched has a name that no file has: the engine then lists it without one.
  void _choosePapers(Map<String, Object?> record) {
    switch (record) {
      case {'resourceType': 'DocumentReference', 'content': final List<Object?> content}:
        final day = record['date'];
        final chosen = _oneForm(_each(content, 'attachment').toList(), day is String ? day : '');
        record['content'] = [
          for (final one in content)
            if (one is! Map || chosen.contains(one['attachment'])) one,
        ];
      case {'resourceType': 'DiagnosticReport', 'presentedForm': final List<Object?> forms}:
        final day = record['effectiveDateTime'] ?? record['issued'];
        // Its parts come side by side, such as the findings and the impression: each has a title of its own
        final parts = <Object?, List<Map<String, Object?>>>{};
        for (final one in forms) {
          if (one is Map<String, Object?>) (parts[one['title']] ??= []).add(one);
        }
        final chosen = [for (final part in parts.values) ..._oneForm(part, day is String ? day : '')];
        record['presentedForm'] = [
          for (final one in forms)
            if (chosen.contains(one)) one,
        ];
    }
  }

  /// Of the same paper in several forms those of the best one, and all of them where none can be fetched.
  List<Map<String, Object?>> _oneForm(List<Map<String, Object?>> all, String day) {
    final can = <(_Form, String, Uri, Map<String, Object?>)>[];
    for (final one in all) {
      final type = one['contentType'], url = one['url'];
      if (url == null) continue;
      one['url'] = 'not-fetched';
      final form = type is String ? _forms[type.split(';').first.trim().toLowerCase()] : null;
      final at = _numberOf(url);
      if (form == null || at == null || !at.startsWith('Binary/')) continue;
      can.add((form.$1, form.$2, _at(server, at), one));
    }
    if (can.isEmpty) return all;
    final best = can.map((one) => one.$1.index).reduce((a, b) => a < b ? a : b);
    return [
      for (final (form, ending, at, one) in can)
        if (form.index == best) one..['url'] = _paper(at, ending, wholeOf(one['size']), day),
    ];
  }

  String _paper(Uri at, String ending, int? size, String day) {
    if (_toFetch[at] case final known?) return known.file;
    if (size != null && size > _mostPaper || _toFetch.length >= _mostFiles) return 'not-fetched.$ending';
    return (_toFetch[at] = (at: at, file: 'paper-${_toFetch.length + 1}.$ending', day: day)).file;
  }

  /// The newest first, as long as there's room.
  Future<List<File>> _readPapers() async {
    if (_toFetch.isEmpty) return const [];
    if (!_access.isFor('Binary')) {
      _refused.add(_papers);
      return const [];
    }
    final files = <File>[];
    var all = 0, n = 0;
    Future<void> read(_Paper paper) async {
      if (all >= _mostPapers) return;
      final Answer answer;
      try {
        answer = await _ask(paper.at, most: _mostPaper, accept: '*/*');
      } on TooLarge {
        return;
      }
      if (answer.status == 403) _refused.add(_papers);
      if (const {403, 404, 410}.contains(answer.status)) return;
      sureOf(answer);
      final bytes = answer.bytes;
      if (!_isOne(answer, paper.file.split('.').last) || all + bytes.length > _mostPapers) return;
      all += bytes.length;
      files.add(File('${folder.path}/${paper.file}')..writeAsBytesSync(bytes));
      told?.call(_papers, ++n);
    }

    final newest = _toFetch.values.toList()..sort((a, b) => b.day.compareTo(a.day));
    await _together([for (final paper in newest) () => read(paper)]);
    return files;
  }

  static bool _isOne(Answer answer, String ending) {
    if (answer.bytes.isEmpty) return false;
    final begins = _begins[ending];
    if (begins == null) return answer.type.startsWith('text/') || answer.type == 'application/xhtml+xml';
    final start = latin1.decode(Uint8List.sublistView(answer.bytes, 0, answer.bytes.length.clamp(0, 1024)));
    return ending == 'pdf' ? start.contains(begins.single) : begins.any(start.startsWith);
  }

  static Iterable<Map<String, Object?>> _each(Object? all, String its) sync* {
    if (all is! List) return;
    for (final one in all) {
      if (one is! Map) continue;
      if (one[its] case final Map<String, Object?> it) yield it;
    }
  }
}
