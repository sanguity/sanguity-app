/// What the tests that add files share: a file left where the engine takes it from, its review waited for, and added.
library;

import 'dart:convert';
import 'dart:io';

import 'package:sanguity_app/engine/engine.dart';

const samples = String.fromEnvironment('SAMPLES');

Future<Map<String, Object?>> ask(Future<Object?> answer) async => (await answer)! as Map<String, Object?>;

class Adds {
  /// [tmp]: the engine's own folder for what comes in, sanguity/tmp.
  Adds(this.engine, this.tmp);
  final Engine engine;
  final String tmp;

  final _people = <String, int>{};

  /// A new profile of that name. The engine has one of a name only, so an earlier one gets another.
  Future<int> profile(String name) async {
    if (_people[name] case final before?) {
      await engine.put('/api/profiles/$before/phone/profile', {'key': 'name', 'value': '$name $before'});
    }
    return _people[name] = (await ask(engine.post('/api/profiles', {'name': name})))['id']! as int;
  }

  /// The newest profile of that name, deleted with all in it.
  Future<void> gone(String name) async =>
      engine.delete('/api/profiles/${_people.remove(name)}', {'confirm_name': name});

  /// A plain copy of the file, where the app leaves what was picked. A copy, as a big one doesn't fit in memory.
  Future<Directory> laid(String path) async {
    final folder = await Directory('$tmp/adding').create();
    await File(path).copy('${folder.path}/0');
    return folder;
  }

  /// What was laid there, added: the way to its import.
  Future<String> post(int profile, String name) async {
    final job = await ask(
      engine.post('/api/profiles/$profile/phone/add', {
        'names': [name],
      }),
    );
    if (Directory('$tmp/adding').existsSync()) throw StateError('the plain copy is still there');
    return '/api/profiles/$profile/jobs/${job['id']}';
  }

  /// One of the [samples], added.
  Future<String> add(int profile, String name) async {
    await laid('$samples/$name');
    return post(profile, name);
  }

  /// Its review, once it isn't being read or saved.
  Future<Map<String, Object?>> settled(String job, {Duration within = const Duration(minutes: 12)}) async {
    final waited = Stopwatch()..start();
    while (true) {
      final said = await ask(engine.get('$job/review'));
      if (said['state'] != 'reading' && said['state'] != 'saving') return said;
      if (waited.elapsed > within) throw StateError('still ${said['state']} after ${within.inMinutes} minutes');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Added as [review] said.
  Future<void> save(String job, Map<String, Object?> review) async {
    await engine.post('$job/add', {'mark': review['mark']}); // an older engine's review has none
    final state = (await settled(job))['state'];
    if (state != 'saved') throw StateError('it is $state, not saved');
  }

  /// Doses logged and undone, of the first medication [profile] has, taken every day from now on. It has to have one.
  Future<Doses> doses(int profile) async {
    final medications = await ask(engine.get('/api/profiles/$profile/phone/medications'));
    final known = [...medications['now']! as List<Object?>, ...medications['ended']! as List<Object?>];
    final schedule = '/api/profiles/$profile/phone/medications/${(known.first! as Map)['key']}/schedule';
    final line = (await ask(engine.get(schedule)))['new']! as Map<String, Object?>;
    final day = await ask(
      engine.post(schedule, {
        ...line,
        'times': [
          {'at': '00:01', 'amount': 1, 'unit': 'tablet'},
        ],
      }),
    );
    return Doses._(
      engine,
      '/api/profiles/$profile/phone/doses',
      ((day['today']! as List<Object?>).first! as Map)['id'],
    );
  }
}

class Doses {
  Doses._(this._engine, this._path, this._dose);
  final Engine _engine;
  final String _path;
  final Object? _dose;
  var _longest = Duration.zero;
  var _logged = 0, _refused = 0;

  /// Asked for until it's done: the engine says no after half a minute, and the same is asked again. The wait is all of it.
  Future<Object?> _timed(Future<Object?> Function() write) async {
    final waited = Stopwatch()..start();
    try {
      while (true) {
        try {
          return await write();
        } on EngineRefused catch (e) {
          if (e.status != 503 || waited.elapsed.inMinutes >= 30) rethrow;
          _refused++;
        }
      }
    } finally {
      if (waited.elapsed > _longest) _longest = waited.elapsed;
    }
  }

  /// Logged and undone: both are written, so either may have to wait.
  Future<void> log() async {
    final logged = await _timed(() => _engine.post(_path, {'dose': _dose, 'state': 'skipped'}));
    await _timed(() => _engine.delete('$_path/${(logged! as Map)['logged_id']}'));
    _logged++;
  }

  /// Logged one after the other for as long as [work] takes, with a [pause] between them.
  Future<T> during<T>(Future<T> work, {Duration pause = Duration.zero}) async {
    var over = false;
    final logging = () async {
      while (!over) {
        await log();
        if (pause > Duration.zero) await Future<void>.delayed(pause);
      }
    }();
    try {
      return await work;
    } finally {
      over = true;
      await logging;
    }
  }

  /// How many since it was last asked, the longest wait of one, and how often the engine said no.
  (int, Duration, int) held() {
    final said = (_logged, _longest, _refused);
    _longest = Duration.zero;
    _logged = _refused = 0;
    return said;
  }
}

/// All a review says but what the app itself goes by: its mark, another for each import, and the options' values, which
/// may be made with this app's own key. An option goes by its place here.
Map<String, Object?> words(Object? review) {
  final said = jsonDecode(jsonEncode(review)) as Map<String, Object?>..remove('mark');
  for (final asked in (said['asks'] as List<Object?>? ?? []).cast<Map<String, Object?>>()) {
    final options = (asked['options']! as List<Object?>).cast<Map<String, Object?>>();
    final places = {for (final (place, option) in options.indexed) option['value']: 'option $place'};
    Object? placed(Object? value) => value is List ? value.map(placed).toList() : places[value] ?? value;
    asked['picked'] = placed(asked['picked']);
    for (final option in options) {
      option['value'] = placed(option['value']);
    }
  }
  return said;
}

/// The [words] of a review that scripts/samples.py had for "Ada Test", as [person]'s: theirs where it says whose profile it is,
/// in the group about the person ([hasGroup]) and in the note that the file names somebody else, and nowhere else. One that
/// isn't there once any more is an error, or these would be the same words for whomever.
Map<String, Object?> wordsFor(String person, Object? review, {required bool hasGroup}) {
  final said = words(review);
  void put(String list, String key, String Function(String person) its) {
    final all = (said[list]! as List<Object?>).cast<Map<String, Object?>>();
    final found = all.where((it) => (it[key]! as String).endsWith(its('Ada Test'))).toList();
    if (found.length != 1) throw StateError('"${its('Ada Test')}" is there ${found.length} times, not once');
    final before = found.single[key]! as String;
    found.single[key] = before.substring(0, before.length - its('Ada Test').length) + its(person);
  }

  if (hasGroup) put('groups', 'name', (person) => 'About $person');
  put('notes', 'said', (person) => 'This profile has another name: “$person”.');
  return said;
}

String seconds(Duration time) => (time.inMilliseconds / 1000).toStringAsFixed(1);
String megabytes(int bytes) => '${bytes ~/ (1 << 20)} MB';
