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
import 'fetching.dart' show notKept, recordsNotKeptSaid;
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

  /// Whether it can't be stopped just now, as somebody is being made for it.
  bool get isHeld => _isHeld;
  bool _isHeld = false;
  set isHeld(bool it) {
    _isHeld = it;
    notifyListeners();
  }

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
  final _given = <_Which, ({OneImport one, Fetched came, Connection connection, bool isChosen, bool isTold})>{};
  final _unwanted = <_Which>{}; // the phone hasn't let go of them yet
  final _tried = <_Which, DateTime>{}; // by itself
  int _signing = 0;
  bool _isReady = false, _again = false, _disposed = false;
  Future<void>? _settling;

  /// Whether a backup that may have taken the records' place ended connections, since the app started.
  bool get hasEnded => _hasEnded;
  bool _hasEnded = false;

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
            if (one.whose == profile.id && !_unwanted.contains(_of(one))) one,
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

  /// Whether this person has the records already that [one] would bring, by another of the hospital's numbers for them too: one
  /// for the same whole name and birth date.
  bool hasDone(Profile profile, Connection one) => _all(profile).any(
    (it) =>
        isDone(it) &&
        it.hospital.server == one.hospital.server &&
        (it.patient == one.patient || isSameName(it.name, one.name) && isSameDay(it.born, one.born)),
  );

  /// What the engine has of this one, also since an earlier run, and nobody has added or thrown away yet.
  OneImport? waiting(Connection one) {
    if (_given[_of(one)] case final given?) return given.one;
    final its = still(one)?.jobs ?? const {}, to = whose(one);
    return to == null ? null : _intake.of(to).where((it) => its.contains(it.job) && !it.isOver).firstOrNull;
  }

  /// What came from a hospital is called by that, in the list of all that was added: with [known], or else as far as the kind of
  /// file tells. null: it's something else.
  ({String title, bool known})? nameOf(Profile profile, Added it) {
    if (!isThere) return null;
    if (_all(profile).where((one) => one.brought.contains(it.job)).firstOrNull case final one?) {
      return (title: oneLine(one.hospital.name), known: true);
    }
    // (as lib/hospital calls the file, and the engine then the lot: somebody's own of that name and kind is one from a hospital)
    final isOne = it.kind == 'Health records file' && RegExp(r'^records\.json( and [\d,]+ more)?$').hasMatch(it.title);
    return isOne ? (title: 'Records from a hospital', known: false) : null;
  }

  // whose they are

  /// Waits until the app is unlocked, shows its first page or somebody's own records, and knows whose each connection is.
  /// false: it won't any more.
  Future<bool> untilOpen() => _until(
    () =>
        _isReady &&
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

  /// Who of the people here may well be the one the hospital means: by the first name and the birth date.
  Future<List<Profile>> same(Connection one) async => [
    if (one.born != null)
      for (final profile in [...people])
        if (maybeSamePerson(
          name: profile.name,
          born: await _bornOf(profile),
          atHospital: one.name,
          bornAtHospital: one.born,
        ))
          profile,
  ];

  /// Whether this surely is the one the hospital means, and nobody has to be asked: born that day, of the same whole name, here or
  /// at a hospital whose records are theirs, and not another patient at this one.
  Future<bool> isSurely(Connection one, Profile profile) async {
    if (!isSameDay(await _bornOf(profile), one.born) || !_isReady) return false;
    final all = _all(profile);
    return [
          profile.name,
          for (final it in all)
            if (it.hasRecords) it.name,
        ].any((name) => isSameName(name, one.name)) &&
        !all.any((it) => it.hospital.server == one.hospital.server && it.patient != one.patient);
  }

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

  /// As [Connections.connect]. It's asked whose it is from then on, or [drop]ped. First what has to go goes: else the new one
  /// would take over whose the old one was.
  Future<Connection?> connect(Hospital hospital, {void Function()? isBack}) async {
    _signing++;
    try {
      await _settle();
      if (!_isReady || _unwanted.isNotEmpty) throw const HospitalFault(phoneCantSaid);
      final one = await _connections.connect(hospital, isBack: isBack);
      if (one == null) return null;
      _hasEnded = false;
      _failed.remove(_of(one));
      // None of it is here, maybe as it was somebody else's: then it's as a new one
      final isAsNew = !one.hasRecords && !_going.containsKey(_of(one)) && waiting(one) == null;
      if (one.whose == null || isAsNew) _asked.add(_of(one));
      if (isAsNew) await _kept(_connections.belongs(one, null));
      return still(one);
    } finally {
      _signing--;
    }
  }

  /// They went back while it was signing them in: nothing comes of that.
  void leaveSigningIn() => _connections.leaveSigningIn();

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

  /// One that came to nothing. What the phone won't let go of now isn't shown, and goes as soon as it can, at the next start as
  /// nobody's.
  Future<void> drop(Connection one) async {
    final which = _of(one);
    _unwanted.add(which);
    _asked.remove(which);
    _tell();
    try {
      if (still(one)?.whose != null) await _kept(_connections.belongs(one, null));
      await disconnect(one);
      _unwanted.remove(which);
    } on HospitalFault {} // ignore: empty_catches, as it's tried again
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
    _tell(); // it may wait for its turn at the engine
  }

  /// What came isn't to be added to anybody's.
  Future<void> refuse(Getting it, Fetched came) async {
    _over(it);
    await _done(came, added: false);
  }

  /// Waits until [give] has its turn. false: it was stopped.
  Future<bool> untilTaken(Getting it) async {
    await _until(() => it._isStopped || _isOpen && _intake.adding.takesPut);
    return !_disposed && !it._isStopped;
  }

  /// Gives the engine what came, for this person, once the app is open and no other files are on their way. [isChosen]: the person
  /// said whose they are, or was made of what the hospital said. null: it was stopped, they're gone, or the phone
  /// couldn't; then it's as if nothing had come.
  Future<OneImport?> give(Getting it, Fetched came, Profile to, {required bool isChosen}) async {
    try {
      if (await _gives(it, came, to, isChosen: isChosen) case final one?) return one;
    } on FileSystemException catch (e) {
      it._fault = notKept(e);
    } catch (e, stack) {
      logBroke('taking in what came from a hospital', e, stack);
    }
    if (!it._isStopped) {
      it._fault ??= const HospitalFault(recordsNotKeptSaid);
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
      _given[_of(one)] = (one: import, came: came, connection: one, isChosen: isChosen, isTold: false);
      _over(it);
      _intakeTold();
      return import;
    }
  }

  bool get _isOpen => _intake.isOpen;

  /// The birth date, once the records are there and where the person's profile has none: never over one that's there.
  Future<void> _giveBorn(Connection one, Profile to) async {
    final born = one.born, engine = _opening.engine, profile = _now(to);
    if (born == null || engine == null || profile == null || !_isOpen) return;
    try {
      final more = More(engine, profile.id);
      if (_dayOf(await more.page()) case final field? when field.day == null) {
        await more.set(field.key, isoDay(born));
        await _kept(_connections.bornGiven(one, born));
        _changes.told();
      }
    } catch (_) {} // without it the records are the same
  }

  /// Takes it out again where all that came with it was, if it's still that one. Where another hospital of theirs says the same,
  /// it's by that one from then on.
  Future<void> _takeBorn() async {
    for (final profile in people) {
      for (final one in _all(profile)) {
        final born = one.gaveBorn, engine = _opening.engine;
        if (born == null || one.hasRecords) continue;
        if (engine == null || !_isOpen) return; // it's asked again once it's open
        final other = _all(profile).where((it) => it.hasRecords && isSameDay(it.born, born)).firstOrNull;
        try {
          if (other != null) {
            await _connections.bornGiven(other, born);
          } else {
            final more = More(engine, profile.id);
            if (_dayOf(await more.page()) case final field? when isSameDay(field.day, born)) {
              await more.set(field.key, '');
              _changes.told();
            }
          }
          await _connections.bornGiven(one, null);
        } catch (_) {} // it's tried again with the next change
      }
    }
  }

  /// Whether some of what this person has may be from that hospital, as far as anybody can tell: then it's for them to check.
  Future<bool> _mayBeHere(Connection one, Profile profile) async {
    if (one.lastGood != null || one.jobs.isNotEmpty) return true;
    final isOther = _all(profile).any((it) => it.hospital.server == one.hospital.server && it.patient != one.patient);
    if (isOther) return true; // another patient's there, for all the hospital says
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
        _given[which] = (one: one, came: it.came, connection: it.connection, isChosen: it.isChosen, isTold: true);
        unawaited(_kept(_connections.given(it.came, job)));
      }
      final isNothingNew = one.step == AddStep.nothing && one.review?.headline != null && !one.wasStopped;
      if (one.step == AddStep.saved || isNothingNew) {
        _given.remove(which);
        unawaited(_done(it.came, added: true));
        if (it.isChosen && !isNothingNew) unawaited(_giveBorn(still(it.connection) ?? it.connection, one.profile));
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

  Future<void> _settle() {
    _again = true;
    return _settling ??= _settles();
  }

  Future<void> _settles() async {
    try {
      while (_again && !_disposed) {
        _again = false;
        await _settleOnce();
      }
    } on HospitalFault {
      // the phone can't say now, as while it's locked: it's asked again as the app is opened
    } finally {
      _settling = null;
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
      final isTheirs = one.whose == null ? _signing > 0 || _asked.contains(_of(one)) : ids.contains(one.whose);
      if (isTheirs && !_unwanted.contains(_of(one))) continue;
      await drop(one);
    }
    _isReady = true;
    _nameThem();
    await _compare();
    await _takeBorn();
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

  /// Other records may take these ones' place from here on, or with false, surely didn't. Throws a [FileSystemException] where the
  /// first can't be noted: the next start wouldn't know then that the connections are to end.
  void mayBring(bool may) {
    if (!isThere) return;
    try {
      may ? _note.writeAsStringSync('', flush: true) : _note.deleteSync();
    } on FileSystemException {
      if (may && !_note.existsSync()) rethrow;
    }
  }

  /// They did: no number is who it was.
  Future<void> endAll() async {
    if (!isThere) return;
    try {
      await _connections.begin();
      for (final one in _connections.all) {
        await disconnect(one);
        _hasEnded = true;
        _tell();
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
