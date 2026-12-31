/// The made-up records of "Look around first": what they are, how they come into the engine, and the small file that says whose
/// they are. They go in as any file does: read, looked at and saved by the engine. They name no clinic and no doctor, as any
/// name could be a real one's, and every day in them is counted back from today.
///
/// The file says so in numbers only, as it isn't encrypted: that they're being made, before their person is there, and then the
/// number of that person. Nobody is ever removed by the file alone: they also have to be the only one on the phone, and called
/// [exampleName].
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'engine/engine.dart';
import 'imports.dart';
import 'meds.dart';
import 'opening.dart' show Profile;

const exampleName = 'Example';

/// What they're called under "What you added".
const exampleFile = 'Made-up records.zip';

const notMadeSaid = "The made-up records couldn't be put together, so nothing was kept. Try again.";

class Example {
  /// [folder] is the app's own; [_now] the phone's clock.
  Example(String folder, this._now) : _file = File('$folder/example.json'), _place = Directory('$folder/sanguity/tmp/adding');

  final File _file;
  final Directory _place; // where the engine takes files from
  final DateTime Function() _now;
  late Map<String, Object?>? _says = _read();

  /// Whether the app was at making them, and may have ended meanwhile.
  bool get isMaking => _says?['making'] == true;

  /// Whether these are the made-up person, with all that's theirs, and nobody else.
  bool isIt(List<Profile> people) => isOne(people) && _says?['profile'] == people.single.id;

  static bool isOne(List<Profile> people) => people.length == 1 && people.single.name == exampleName;

  /// Before their person is made. Throws [FileSystemException] where that can't be kept: then nobody may be made.
  void begins() => _keep({'making': true});

  /// They're all there, and this person's. Throws as [begins] does.
  void isMade(int profile) => _keep({'profile': profile});

  /// Whoever is there is an ordinary person. Whether the file is gone: one that stays could be taken for somebody else's.
  bool drop() {
    _says = null;
    try {
      _file.deleteSync();
    } on FileSystemException {
      return FileSystemEntity.typeSync(_file.path) == .notFound; // there was none
    }
    return true;
  }

  /// The same as long as others' records may take these ones' place. What it gives back says again how it was, where they didn't;
  /// null: the file can't be put away.
  void Function()? putAway() {
    final was = _says;
    if (!drop()) return null;
    return () {
      if (was == null) return;
      try {
        _keep(was);
      } on FileSystemException {
        return; // an ordinary person from now on
      }
    };
  }

  void _keep(Map<String, Object?> says) {
    // Whole or not at all. At once: it's a few bytes
    File('${_file.path}.new')
      ..writeAsStringSync(jsonEncode(says), flush: true)
      ..renameSync(_file.path);
    _says = says;
  }

  Map<String, Object?>? _read() {
    try {
      return switch (jsonDecode(_file.readAsStringSync())) {
        {'making': true} => {'making': true},
        {'profile': final int id} => {'profile': id},
        _ => null,
      };
    } catch (_) {
      return null; // there's none, or it's damaged
    }
  }

  /// Has the engine take the records in for [profile]. Throws where they aren't all there after it.
  Future<void> fill(Engine engine, int profile) async {
    final imports = Imports(engine, profile), meds = Meds(engine, profile);
    final int job;
    try {
      _clear();
      _place.createSync(recursive: true);
      File('${_place.path}/0').writeAsBytesSync(exampleRecords(_now()), flush: true);
      job = await imports.add([exampleFile], once: Meds.newOnce());
    } finally {
      _clear();
    }
    final read = await _settled(imports, job, await imports.review(job));
    if (read.state != ReviewState.review || !read.canAdd) throw StateError('Nothing to add');
    final saved = await _settled(imports, job, await imports.save(job, read.mark));
    if (saved.state != ReviewState.saved) throw StateError('Not saved');
    // Something to tick on Today. Nobody is reminded of it
    final daily = (await meds.list()).now.rows.firstWhere((it) => it.name == _scheduled);
    final fresh = (await meds.schedule(daily.key)).fresh!;
    await meds.add(daily.key, {
      'times': [
        for (final time in fresh.times) {'at': time.at, 'amount': '1', 'unit': 'tablet'},
      ],
      'days': [...fresh.days],
      'from': fresh.from,
      'until': null,
      'asneeded': false,
      'usual': null,
      'on': false,
    }, once: Meds.newOnce());
  }

  static const _soon = Duration(milliseconds: 250), _looks = 1200; // five minutes

  static Future<Review> _settled(Imports imports, int job, Review now) async {
    var it = now;
    for (var more = _looks; it.state == ReviewState.reading || it.state == ReviewState.saving; more--) {
      if (more == 0) throw StateError('Still at it');
      await Future<void>.delayed(_soon);
      it = await imports.review(job);
    }
    return it;
  }

  void _clear() {
    try {
      _place.deleteSync(recursive: true);
    } on FileSystemException {
      return; // there's none, or the phone won't: then at the next start
    }
  }
}

const _family = 'Family practice', _teeth = 'Dental office', _moves = 'Physical therapy', _lab = 'Clinic laboratory';

/// Days back, of each time blood was drawn.
const _blood = [667, 471, 289, 184, 93, 11];

/// Name, LOINC, unit, its range, and the results at each of [_blood].
const _labs = <(String, String, String, num, num, List<num?>)>[
  ('Ferritin', '2276-4', 'ng/mL', 15, 150, [31, 22, 9, 24, 41, 58]),
  ('Hemoglobin', '718-7', 'g/dL', 12, 15.5, [12.9, 12.4, 11.3, 12.2, 12.8, 13.4]),
  ('Hematocrit', '4544-3', '%', 36, 46, [38.8, 37.5, 34.6, 37.1, 38.4, 40.2]),
  ('LDL cholesterol', '13457-7', 'mg/dL', 0, 130, [151, 147, 144, null, 141, 138]),
  ('HDL cholesterol', '2085-9', 'mg/dL', 50, 90, [56, 58, 57, null, 61, 63]),
  ('Triglycerides', '2571-8', 'mg/dL', 0, 150, [118, 109, 121, null, 98, 94]),
  ('Glucose', '2345-7', 'mg/dL', 70, 99, [92, 95, 90, null, 93, 91]),
  ('Creatinine', '2160-0', 'mg/dL', 0.5, 1.1, [0.82, 0.8, 0.84, null, 0.81, 0.79]),
  ('Potassium', '2823-3', 'mmol/L', 3.5, 5.1, [4.2, 4.4, 4.1, null, 4.3, 4.2]),
  ('TSH', '3016-3', 'mIU/L', 0.4, 4.5, [2.1, null, 2.4, null, null, 1.9]),
  ('Vitamin D', '1989-3', 'ng/mL', 30, 100, [24, null, 27, null, 33, 36]),
];
const _pressure = [(289, 136, 86), (184, 128, 82), (93, 124, 79)];
const _scheduled = 'Lisinopril 10 mg';
const _medicines = [
  (_scheduled, 'Take 1 tablet daily', 280),
  ('Ferrous sulfate 325 mg', 'Take 1 tablet daily', 283),
  ('Vitamin D3 1,000 IU', 'Take 1 capsule daily', 660),
  ('Cetirizine 10 mg', 'Take 1 tablet when needed', 240),
];
const _visits = [
  (667, '09:20', 'Annual checkup', _family),
  (471, '10:40', 'Follow-up visit', _family),
  (430, '15:00', 'Dental cleaning', _teeth),
  (289, '09:10', 'Annual checkup', _family),
  (184, '08:50', 'Follow-up visit', _family),
  (120, '14:30', 'Physical therapy, right knee', _moves),
  (62, '15:20', 'Dental cleaning', _teeth),
  (11, '09:30', 'Annual checkup', _family),
];
const _shots = [(410, '140', 'Flu vaccine'), (285, '115', 'Tdap vaccine'), (74, '140', 'Flu vaccine')];
const _conditions = [('High blood pressure', 280), ('Iron deficiency', 283), ('Seasonal allergies', 660)];

/// Days back, title, the clinic, the engine's word for what kind of record it is, and its words.
const _papers = [
  (
    11,
    'Annual checkup: visit summary',
    _family,
    'visit',
    [
      'Reason for the visit',
      'Annual checkup, and a look at iron and blood pressure.',
      '',
      'What we talked about',
      'Your iron stores have recovered: ferritin is now 58 ng/mL.',
      'Hemoglobin is back in its range at 13.4 g/dL.',
      'Blood pressure was 118/76.',
      'LDL cholesterol is still a little high, at 138 mg/dL.',
      '',
      'What to do next',
      'Keep taking lisinopril once a day.',
      'Keep taking iron until the next visit.',
      'Have your blood drawn again before that visit, in about three months.',
    ],
  ),
  (
    283,
    'Right knee X-ray report',
    'Imaging center',
    'imaging',
    [
      'X-ray of the right knee, two views.',
      '',
      'Findings',
      'The bones are intact, and the joint spaces are kept.',
      'No fluid in the joint.',
      '',
      'Impression',
      'A normal right knee.',
    ],
  ),
];
const _kinds = 'https://github.com/sanguity/sanguity/blob/main/docs/fhir-export.md#record-kinds';

/// All of them, as a clinic hands them over: a FHIR Bundle, and its papers beside it in a zip.
Uint8List exampleRecords(DateTime today) {
  final all = <Json>[], files = <String, List<int>>{};
  void put(String kind, Json it) => all.add({'resourceType': kind, 'id': '${kind.toLowerCase()}-${all.length}', ...it});
  DateTime day(int back) => DateTime.utc(today.year, today.month, today.day - back);
  String on(int back) => day(back).toIso8601String().substring(0, 10);
  String at(int back, String time) => '${on(back)}T$time:00';
  Json coded(String text, String system, String code) => {
    'text': text,
    'coding': [
      {'system': system, 'code': code},
    ],
  };
  Json measured(num value, String unit) => {'value': value, 'unit': unit};
  List<Json> of(String category) => [
    {
      'coding': [
        {'code': category},
      ],
    },
  ];

  put('Patient', {
    'name': [
      {
        'given': [exampleName],
      },
    ],
  });
  for (final (name, code, unit, low, high, values) in _labs) {
    for (final (index, value) in values.indexed) {
      if (value == null) continue;
      put('Observation', {
        'status': 'final',
        'category': of('laboratory'),
        'effectiveDateTime': at(_blood[index], '08:05'),
        'code': coded(name, 'http://loinc.org', code),
        'performer': [
          {'display': _lab},
        ],
        'valueQuantity': measured(value, unit),
        'referenceRange': [
          {if (low > 0) 'low': measured(low, unit), 'high': measured(high, unit)},
        ],
      });
    }
  }
  for (final (back, upper, lower) in _pressure) {
    Json one(String code, String name, int value, int high) => {
      'code': coded(name, 'http://loinc.org', code),
      'valueQuantity': measured(value, 'mmHg'),
      'referenceRange': [
        {'high': measured(high, 'mmHg')},
      ],
    };
    put('Observation', {
      'status': 'final',
      'category': of('vital-signs'),
      'effectiveDateTime': at(back, '09:35'),
      'code': coded('Blood pressure', 'http://loinc.org', '85354-9'),
      'component': [
        one('8480-6', 'Systolic blood pressure', upper, 130),
        one('8462-4', 'Diastolic blood pressure', lower, 80),
      ],
    });
  }
  for (final (name, how, back) in _medicines) {
    put('MedicationRequest', {
      'status': 'active',
      'intent': 'order',
      'authoredOn': on(back),
      'medicationCodeableConcept': {'text': name},
      'dosageInstruction': [
        {'text': how},
      ],
    });
  }
  for (final (back, time, title, clinic) in _visits) {
    put('Encounter', {
      'status': 'finished',
      'class': {'code': 'AMB'},
      'type': [
        {'text': title},
      ],
      'period': {'start': at(back, time)},
      'serviceProvider': {'display': clinic},
    });
  }
  for (final (back, code, name) in _shots) {
    put('Immunization', {
      'status': 'completed',
      'occurrenceDateTime': at(back, '11:00'),
      'vaccineCode': coded(name, 'http://hl7.org/fhir/sid/cvx', code),
    });
  }
  for (final (name, back) in _conditions) {
    put('Condition', {
      'code': {'text': name},
      'onsetDateTime': on(back),
      'clinicalStatus': {
        'coding': [
          {'code': 'active'},
        ],
      },
    });
  }
  for (final (back, title, clinic, kind, lines) in _papers) {
    final name = 'papers/${title.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '-')}.pdf';
    files[name] = _paper(title, clinic, day(back), lines);
    put('DocumentReference', {
      'status': 'current',
      'date': at(back, '12:10'),
      'description': title,
      'custodian': {'display': clinic},
      'category': [
        {
          'coding': [
            {'system': _kinds, 'code': kind},
          ],
        },
      ],
      'content': [
        {
          'attachment': {'contentType': 'application/pdf', 'url': name},
        },
      ],
    });
  }
  final bundle = {
    'resourceType': 'Bundle',
    'type': 'collection',
    'entry': [
      for (final it in all) {'resource': it},
    ],
  };
  return _zipped({'records.json': utf8.encode(jsonEncode(bundle)), ...files});
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// One page as a PDF, in Helvetica, which every reader has.
List<int> _paper(String title, String clinic, DateTime day, List<String> lines) {
  final said = <String>[];
  void put(String font, int size, String text, int at) {
    final safe = text.replaceAllMapped(RegExp(r'[\\()]'), (it) => '\\${it[0]}');
    said.add('BT /$font $size Tf 72 $at Td ($safe) Tj ET');
  }

  put('F1', 11, clinic, 740);
  put('F1', 11, '${_months[day.month - 1]} ${day.day}, ${day.year}   \u00b7   Patient: $exampleName', 722);
  said.add('0.75 G 72 710 m 540 710 l S');
  put('F2', 20, title, 672);
  var y = 634;
  for (final (n, line) in lines.indexed) {
    final isHead =
        n + 1 < lines.length &&
        line.length < 24 &&
        RegExp(r'[A-Za-z]$').hasMatch(line) &&
        lines[n + 1].isNotEmpty &&
        (n == 0 || lines[n - 1].isEmpty);
    put(isHead ? 'F2' : 'F1', 13, line, y);
    y -= 22;
  }
  final page = said.join('\n'); // every letter of it is one byte in Latin-1
  final parts = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>',
    '<< /Length ${page.length} >>\nstream\n$page\nendstream',
    for (final font in ['Helvetica', 'Helvetica-Bold'])
      '<< /Type /Font /Subtype /Type1 /BaseFont /$font /Encoding /WinAnsiEncoding >>',
  ];
  final out = StringBuffer('%PDF-1.4\n'), starts = <int>[];
  for (final (n, part) in parts.indexed) {
    starts.add(out.length);
    out.write('${n + 1} 0 obj\n$part\nendobj\n');
  }
  final xref = out.length;
  out.write('xref\n0 ${parts.length + 1}\n0000000000 65535 f \n');
  for (final start in starts) {
    out.write('${'$start'.padLeft(10, '0')} 00000 n \n');
  }
  out.write('trailer << /Size ${parts.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return latin1.encode(out.toString());
}

/// These files as a zip, each as it is: they're small.
Uint8List _zipped(Map<String, List<int>> files) {
  final out = BytesBuilder(), list = BytesBuilder();
  List<int> two(int it) => [it & 0xff, it >> 8 & 0xff];
  List<int> four(int it) => [...two(it), ...two(it >> 16)];
  for (final MapEntry(key: name, value: raw) in files.entries) {
    final start = out.length, its = ascii.encode(name), size = four(raw.length);
    final about = [
      ...two(20), ...two(0), ...two(0), // what it takes to read it: nothing
      ...two(0), ...two(0x21), // 1 January 1980
      ...four(_crc(raw)), ...size, ...size, ...two(its.length), ...two(0),
    ];
    out
      ..add([0x50, 0x4b, 3, 4, ...about, ...its])
      ..add(raw);
    list.add([0x50, 0x4b, 1, 2, ...two(20), ...about, ...List.filled(10, 0), ...four(start), ...its]);
  }
  final start = out.length, n = two(files.length);
  out
    ..add(list.toBytes())
    ..add([0x50, 0x4b, 5, 6, 0, 0, 0, 0, ...n, ...n, ...four(list.length), ...four(start), 0, 0]);
  return out.toBytes();
}

/// CRC-32, which each file in a zip has beside it.
int _crc(List<int> raw) {
  const whole = (1 << 32) - 1, divisor = 3988292384; // the one every zip goes by
  var crc = whole;
  for (final byte in raw) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? crc >> 1 ^ divisor : crc >> 1;
    }
  }
  return crc ^ whole;
}
