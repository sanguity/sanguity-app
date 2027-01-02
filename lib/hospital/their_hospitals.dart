/// The hospitals of the people here: whose each connection is, fetching its records, and giving them to the engine for that
/// person. What's shown of it, and asked, is lib/screens/hospital's.
///
///   - Records go only to the person somebody chose for them, or who surely is the one: whatever shows by then, and whoever
///     was removed, added or brought back with a backup meanwhile. Behind the lock nothing is given to the engine.
///   - They're added without a look only the first time, and only where nothing that's here may be from that hospital. Where
///     nobody can tell, and each later time, they stop at the check.
///   - A connection goes with the person: once the records are open and its person isn't among them, the key and the access
///     go. So do all of them where a backup took the records' place, as a number is somebody else's then. Before that can
///     happen it's noted on the phone, so that it holds as well if the app ends in the middle.
///   - Of whose records they are nobody has said until they're asked: a connection that the app ended with before that goes at
///     the next start, and the person begins again.
///   - What came is told to the connection as soon as the engine has it, so that an end of the app between that and the last
///     word isn't a second fetch. Whether it's still there is the engine's to say, each time something changed.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../changes.dart';
import '../engine/engine.dart' show brokeSaid;
import '../hospitals.dart' show Hospital;
import '../imports.dart';
import '../intake.dart';
import '../lock/lock.dart';
import '../log.dart';
import '../more.dart';
import '../opening.dart';
import '../when.dart' show isoDay;
import 'connection.dart';
import 'fetching.dart' show noRoomForRecordsSaid;
import 'from_hospital.dart';
import 'sender.dart' show HospitalFault;
import 'updating.dart';
import 'whose.dart';

/// One of a person's hospitals, whether the last fetch [failed], and whether one is going on.
typedef AtHospital = ({Connection connection, bool failed, bool isUpdating});

/// Which one: its server, and the hospital's number for the person.
typedef _Which = (Uri, String);
_Which _of(Connection one) => (one.hospital.server, one.patient);

/// One fetch, from its beginning until the engine has what came, or it failed.
class Getting extends ChangeNotifier {
  Getting._(this.connection);
  final Connection connection;

  /// How many there are so far of each kind.
  final came = <String, int>{};

  /// Why it ended, if that wasn't the person.
  HospitalFault? get fault => _fault;
  HospitalFault? _fault;

  /// Whether the person wants none of it any more.
  bool get isStopped => _isStopped;
  bool _isStopped = false;

  /// What came; null: nothing, by [fault] or as it was stopped.
  late final Future<Fetched?> ended;

  void _told(String kind, int n) {
    came[kind] = n;
    notifyListeners();
  }

  void _tell() => notifyListeners();
}

class TheirHospitals extends ChangeNotifier {
  /// [_note] is where it's noted that other records may take these ones' place.
  TheirHospitals(
    this._connections,
    this._opening,
    this._intake,
    this._lock,
    this._changes,
    this._note, {
    this.now = DateTime.now,
    this.updates = updatesRecords,
  });

  final Connections _connections;
  final Opening _opening;
  final Intake _intake;
  final Lock _lock;
  final Changes _changes;
  final File _note;
  final DateTime Function() now;

  /// Whether records are fetched again once they're here.
  final bool updates;

  final _going = <_Which, Getting>{};
  final _failed = <_Which>{};
  final _asked = <_Which>{}; // nobody has said yet whose these are, and somebody is at it
  final _given = <_Which, ({OneImport one, Fetched came, Connection connection, bool isTold})>{};
  final _tried = <_Which, DateTime>{}; // by itself
  int _signing = 0;
  bool _isReady = false, _settles = false, _again = false, _disposed = false;

  /// Whether this build can connect to any.
  bool get isThere => _connections.isThere;
  Hospital? get practice => _connections.practice;

  /// Once, as the app starts, before the [Opening] begins.
  void begin() {
    if (!isThere) return;
    _intake
      ..fromJob = _fromJob
      ..addListener(_intakeTold);
    _opening.addListener(_moved);
    _lock.addListener(_moved);
    _changes.addListener(_moved);
    _connections.addListener(_tell);
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  List<Connection> _all(Profile profile) => _isReady
      ? [
          for (final one in _connections.all)
            if (one.whose == profile.id) one,
        ]
      : const [];

  /// This person's.
  List<AtHospital> of(Profile profile) => [
    for (final one in _all(profile))
      (connection: one, failed: _failed.contains(_of(one)), isUpdating: _going.containsKey(_of(one))),
  ];

  /// As it is now; null: it's gone.
  Connection? still(Connection one) => _connections.all.where((it) => _of(it) == _of(one)).firstOrNull;

  /// Whether the records are here, in a version that doesn't fetch them again.
  bool isDone(Connection one) => !updates && one.lastGood != null;

  /// Whether this person has the records of that [hospital] already, by another of its numbers for them too.
  bool hasDone(Profile profile, Hospital hospital) =>
      _all(profile).any((one) => one.hospital.server == hospital.server && isDone(one));

  /// What the engine has of this one, and nobody has added or thrown away yet.
  OneImport? waiting(Connection one) => _given[_of(one)]?.one;

  // whose they are

  /// Waits until the app is unlocked and shows its first page or somebody's own records. false: it won't any more.
  Future<bool> untilOpen() => _until(
    () =>
        _lock.state == LockState.open &&
        switch (_opening.stage) {
          Home(:final isExample) => !isExample,
          Welcome() => true,
          _ => false,
        },
  );

  Future<bool> _until(bool Function() test) async {
    final all = [_lock, _opening, _intake.adding];
    while (!_disposed && !test()) {
      final told = Completer<void>();
      void tell() => told.isCompleted ? null : told.complete();
      for (final one in [...all, this]) {
        one.addListener(tell);
      }
      await told.future;
      if (_disposed) return false; // (they're gone, or going)
      for (final one in [...all, this]) {
        one.removeListener(tell);
      }
    }
    return !_disposed;
  }

  List<Profile> get people => _intake.people;

  /// The same person by now, under whatever name.
  Profile? _now(Profile then) => people.where((it) => it.person == then.person).firstOrNull;

  /// Whose this one is; null: nobody has said.
  Profile? whose(Connection one) => people.where((it) => it.id == one.whose).firstOrNull;

  /// Who of the people here surely is the one the hospital means: by the name and the birth date.
  Future<List<Profile>> same(Connection one) async => [
    if (one.born != null)
      for (final profile in [...people])
        if (isSamePerson(
          name: profile.name,
          born: await _bornOf(profile),
          atHospital: one.name,
          bornAtHospital: one.born,
        ))
          profile,
  ];

  Future<DateTime?> _bornOf(Profile profile) async {
    try {
      return _dayOf(await More(_opening.engine!, profile.id).page())?.day;
    } catch (_) {
      return null; // then it isn't sure, and is asked
    }
  }

  static DayField? _dayOf(ProfilePage page) =>
      page.fields.whereType<DayField>().where((it) => it.key == 'birthDate').firstOrNull;

  /// Somebody said so, or it's sure.
  Future<void> belongs(Connection one, Profile profile) async {
    try {
      await _connections.belongs(one, profile.id);
    } on HospitalFault {} // ignore: empty_catches, as it holds until the app ends, and then it's asked again
    _asked.remove(_of(one));
  }

  // signing in and letting go

  /// As [Connections.connect]. It's asked whose it is from then on, or [drop]ped.
  Future<Connection?> connect(Hospital hospital) async {
    _signing++;
    try {
      final one = await _connections.connect(hospital);
      if (one != null) {
        _failed.remove(_of(one));
        if (one.whose == null) _asked.add(_of(one));
      }
      return one;
    } finally {
      _signing--;
    }
  }

  /// Nothing is kept of it any more. The records stay. Throws a [HospitalFault] where the phone couldn't.
  Future<void> disconnect(Connection one) async {
    final which = _of(one);
    _going[which]?._isStopped = true;
    await _connections.disconnect(one);
    _asked.remove(which);
    _failed.remove(which);
    _tried.remove(which);
    _tell();
  }

  /// One that came to nothing. What the phone won't let go of now goes at the next start, as nobody's.
  Future<void> drop(Connection one) async {
    try {
      await disconnect(one);
    } on HospitalFault {
      _asked.remove(_of(one));
    }
  }

  // fetching

  /// Begins a fetch. Who began it sees to what comes of it; null: one is going on already.
  Getting? get(Connection one) {
    final which = _of(one);
    if (_going.containsKey(which)) return null;
    final it = _going[which] = Getting._(one);
    _failed.remove(which);
    it.ended = _fetch(it);
    _tell();
    return it;
  }

  Future<Fetched?> _fetch(Getting it) async {
    await Future<void>.value(); // who began it has to have it first
    try {
      final came = await _connections.fetch(it.connection, told: it._told);
      if (!it._isStopped) return came;
      await _done(came, added: false);
    } on HospitalFault catch (e) {
      if (!it._isStopped) it._fault = e;
    } catch (e, stack) {
      logBroke('fetching from a hospital', e, stack);
      it._fault = const HospitalFault(brokeSaid);
    }
    if (it._fault != null) _failed.add(_of(it.connection));
    _over(it);
    return null;
  }

  void _over(Getting it) {
    final which = _of(it.connection);
    if (identical(_going[which], it)) _going.remove(which);
    it._tell();
    _tell();
  }

  /// The person wants none of it. Until the engine has it, nothing of it stays.
  void stop(Getting it) {
    it._isStopped = true;
    _connections.stop(it.connection);
    it._tell();
  }

  /// What came isn't to be added to anybody's.
  Future<void> refuse(Getting it, Fetched came) async {
    _over(it);
    await _done(came, added: false);
  }

  /// Gives the engine what came, for this person, once the app is open and no other files are on their way. [isChosen]: the person
  /// said whose they are, or was made of what the hospital said. null: it was stopped, they're gone, or the phone
  /// couldn't; then it's as if nothing had come.
  Future<OneImport?> give(Getting it, Fetched came, Profile to, {required bool isChosen}) async {
    try {
      if (await _gives(it, came, to, isChosen: isChosen) case final one?) return one;
    } catch (e, stack) {
      logBroke('taking in what came from a hospital', e, stack);
    }
    if (!it._isStopped) {
      it._fault = const HospitalFault(noRoomForRecordsSaid);
      _failed.add(_of(it.connection));
    }
    await refuse(it, came);
    return null;
  }

  Future<OneImport?> _gives(Getting it, Fetched came, Profile to, {required bool isChosen}) async {
    bool isOff() => it._isStopped || _disposed || _isOpen && _now(to) == null;
    while (true) {
      await _until(() => isOff() || _isOpen && _intake.adding.takesPut);
      if (isOff()) return null;
      final one = still(it.connection), profile = _now(to)!;
      if (one == null || one.whose != profile.id) return null; // let go of meanwhile
      if (one.isPaused && !it.connection.isPaused) {
        // What came before was taken out meanwhile: nothing more comes until the person asks
        it._isStopped = true;
        return null;
      }
      if (isChosen) await _giveBorn(one, profile);
      final checks = await _mayBeHere(one, profile);
      if (isOff()) return null;
      if (!_isOpen || !_intake.adding.takesPut) continue; // locked just then, or a file was picked
      if (still(one)?.whose != _now(to)!.id) return null;
      final import = _intake.startFetched(
        _now(to)!,
        came.files,
        from: (hospital: oneLine(one.hospital.name), fetched: came),
        checks: checks,
      );
      if (import == null) return null;
      _given[_of(one)] = (one: import, came: came, connection: one, isTold: false);
      _over(it);
      _intakeTold();
      return import;
    }
  }

  bool get _isOpen => _intake.isOpen;

  /// The birth date, where the person's profile has none: never over one that's there.
  Future<void> _giveBorn(Connection one, Profile profile) async {
    final born = one.born;
    if (born == null) return;
    try {
      final more = More(_opening.engine!, profile.id);
      if (_dayOf(await more.page()) case final field? when field.day == null) await more.set(field.key, isoDay(born));
    } catch (_) {} // without it the records are the same
  }

  /// Whether some of what this person has may be from that hospital, as far as anybody can tell: then it's for them to check.
  Future<bool> _mayBeHere(Connection one, Profile profile) async {
    if (one.lastGood != null || one.jobs.isNotEmpty) return true;
    final others = {
      for (final other in _all(profile))
        if (other.hospital.server != one.hospital.server) ...other.jobs,
    };
    try {
      final added = await Imports(_opening.engine!, profile.id).added();
      return added.any(
        (it) =>
            it.undoneAt == null &&
            switch (it.from) {
              CameFrom.file || CameFrom.unknown => !others.contains(it.job),
              CameFrom.keptFile || CameFrom.scan || CameFrom.typed => false,
            },
      );
    } catch (_) {
      return true;
    }
  }

  /// How far the engine is with what it was given.
  void _intakeTold() {
    for (final MapEntry(key: which, value: it) in [..._given.entries]) {
      final one = it.one, job = one.job;
      if (job != null && !it.isTold) {
        _given[which] = (one: one, came: it.came, connection: it.connection, isTold: true);
        unawaited(_kept(_connections.given(it.came, job)));
      }
      final isNothingNew = one.step == AddStep.nothing && one.review?.headline != null && !one.wasStopped;
      if (one.step == AddStep.saved || isNothingNew) {
        _given.remove(which);
        unawaited(_done(it.came, added: true));
      } else if (one.isOver || one.isDiscarded) {
        _given.remove(which);
        unawaited(_done(it.came, added: false, job: job));
      } else if (!_intake.has(one)) {
        _given.remove(which); // the engine is another one, and goes on with it: [_compare] hears what comes of it
      }
    }
    _nameThem();
    _tell();
  }

  Future<void> _done(Fetched came, {required bool added, int? job}) =>
      _kept(_connections.done(came, added: added, job: job));

  /// Where the phone wouldn't keep that, it holds until the app ends; then the engine's own list says it again.
  Future<void> _kept(Future<void> keeping) async {
    try {
      await keeping;
    } on HospitalFault {} // ignore: empty_catches
  }

  /// Those that the engine had from an earlier run, as soon as it's known where they came from.
  void _nameThem() {
    for (final profile in people) {
      for (final one in _intake.of(profile)) {
        if (one.job case final job? when one.from == null) one.from = _fromJob(profile, job);
      }
    }
  }

  FromHospital? _fromJob(Profile profile, int job) {
    final one = _all(profile).where((one) => one.jobs.contains(job)).firstOrNull;
    if (one == null) return null;
    const none = (files: <File>[], refused: <String>[], skipped: 0, papersLeft: 0, namesLeft: 0);
    return (hospital: oneLine(one.hospital.name), fetched: one.last ?? none);
  }

  // by itself

  static const _day = Duration(days: 1), _hour = Duration(hours: 1);

  /// Today was pulled down.
  Future<void> pulled(Profile profile) async {
    if (!updates) return;
    await Future.wait([
      for (final one in _all(profile))
        if (_mayAsk(one)) _update(one, profile),
    ]);
  }

  bool _mayAsk(Connection one) =>
      one.lastGood != null &&
      !one.isPaused &&
      !one.signInNeeded &&
      waiting(one) == null &&
      !_going.containsKey(_of(one));

  /// As the app opens: of those whose records are a day old, and once an hour where it fails.
  void _updateOld() {
    if (!updates || !_isOpen) return;
    final at = now();
    for (final profile in people) {
      for (final one in _all(profile)) {
        final tried = _tried[_of(one)];
        if (!_mayAsk(one) || at.difference(one.lastGood!).abs() < _day) continue;
        if (tried != null && at.difference(tried).abs() < _hour) continue;
        _tried[_of(one)] = at;
        unawaited(_update(one, profile));
      }
    }
  }

  /// What's new waits at the check, with a line on the person's tabs. Where nothing is, nobody hears of it.
  Future<void> _update(Connection one, Profile profile) async {
    final it = get(one), came = await it?.ended;
    if (it == null || came == null) return;
    final import = await give(it, came, profile, isChosen: false);
    if (import == null) return;
    void look() {
      if (!import.isOver) return;
      import.removeListener(look);
      if (import.step == AddStep.nothing) scheduleMicrotask(() => _intake.left(import));
    }

    import.addListener(look);
    look();
  }

  // who is here

  void _moved() {
    // (after a restore the numbers are somebody else's until all that was is gone)
    if (_opening.stage is! Home) _isReady = false;
    unawaited(_settle());
  }

  Future<void> _settle() async {
    _again = true;
    if (_settles) return;
    _settles = true;
    try {
      while (_again && !_disposed) {
        _again = false;
        await _settleOnce();
      }
    } on HospitalFault {
      // the phone can't say now, as while it's locked: it's asked again as the app is opened
    } finally {
      _settles = false;
    }
    if (_disposed) return;
    _tell();
    _updateOld();
  }

  Future<void> _settleOnce() async {
    Set<int>? here() => switch (_opening.stage) {
      Home(:final profiles, isExample: false) => {for (final profile in profiles) profile.id},
      Home() || Welcome() => const {},
      _ => null,
    };
    if (here() == null) return;
    await _connections.begin();
    if (_note.existsSync() && here() != null) {
      await endAll();
      if (_note.existsSync()) return;
    }
    for (final one in _connections.all) {
      final ids = here();
      if (ids == null) return;
      if (one.whose == null ? _signing > 0 || _asked.contains(_of(one)) : ids.contains(one.whose)) continue;
      await drop(one);
    }
    _isReady = true;
    _nameThem();
    await _compare();
  }

  /// What the engine still has of what it was given.
  Future<void> _compare() async {
    final engine = _opening.engine;
    for (final profile in people) {
      final all = _all(profile).where((one) => one.jobs.isNotEmpty).toList();
      if (all.isEmpty) continue;
      final List<Added> added;
      try {
        added = await Imports(engine!, profile.id).added();
      } catch (_) {
        continue; // it's asked again with the next change
      }
      if (engine != _opening.engine) return;
      final there = {
        for (final it in added)
          if (it.undoneAt == null) ?it.job,
      };
      final out = {
        for (final it in added)
          if (it.undoneAt != null) ?it.job,
      }.difference(there);
      for (final one in all) {
        final last = added.where((it) => it.undoneAt == null && one.jobs.contains(it.job)).firstOrNull;
        await _kept(
          _connections.compared(
            one,
            there: there,
            out: out,
            at: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last.at * 1000),
          ),
        );
      }
    }
  }

  /// Other records may take these ones' place from here on, or with false, surely didn't.
  void mayBring(bool may) {
    if (!isThere) return;
    try {
      may ? _note.writeAsStringSync('', flush: true) : _note.deleteSync();
    } on FileSystemException {} // ignore: empty_catches, as there was none, or [endAll] does it right after
  }

  /// They did: no number is who it was.
  Future<void> endAll() async {
    if (!isThere) return;
    try {
      await _connections.begin();
      for (final one in _connections.all) {
        await disconnect(one);
      }
      if (_note.existsSync()) _note.deleteSync();
    } on HospitalFault {
      // the note stays, and with it the next opening does
    } on FileSystemException {} // ignore: empty_catches, as above
  }

  @override
  void dispose() {
    _disposed = true;
    if (isThere) {
      _intake.removeListener(_intakeTold);
      _opening.removeListener(_moved);
      _lock.removeListener(_moved);
      _changes.removeListener(_moved);
      _connections.removeListener(_tell);
    }
    _connections.dispose();
    super.dispose();
  }
}
