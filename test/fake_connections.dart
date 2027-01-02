import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospitals.dart';

import 'hospital_app.dart' as made_up;

const nothingMissing = (files: <File>[], refused: <String>[], skipped: 0, papersLeft: 0, namesLeft: 0);

/// Connections to hospitals that aren't there, for the tests of whose records go where: the test says who signs in, and when what
/// comes. test/hospital_signing_in_test.dart has the real ones.
class FakeConnections extends ChangeNotifier implements Connections {
  FakeConnections(this.cache, {this.isThere = true});
  final Directory cache;
  @override
  final bool isThere;

  /// What's kept on the phone, as each was made last.
  @override
  List<Connection> all = [];

  /// Who signs in next; null: the page is closed. While [signing] is set they're still at it.
  Connection? signsIn;
  HospitalFault? signInFault;
  Completer<void>? signing;

  /// While it's set the hospital's page is closed, and the phone is getting to know the hospital.
  Completer<void>? registering;
  int signedIn = 0;
  Completer<void>? _isAtIt; // done once they leave it

  /// What's missing of what comes next, or why nothing does. While [coming] is set it's on its way.
  Fetched missing = nothingMissing;
  HospitalFault? fetchFault;
  Completer<void>? coming;

  /// The name and birth date that the fetch brings.
  Connection? fetchBrings;
  final fetches = <Connection>[];
  final dones = <(bool added, int? job)>[];
  void Function(String kind, int n)? told;

  /// The phone can't say what it keeps, or won't let go of it.
  bool isLocked = false, holdsOn = false;
  final gone = <String>[]; // the patients' numbers

  int _n = 0;

  @override
  Hospital? practice;

  Connection? _find(Connection one) =>
      all.where((it) => it.hospital.server == one.hospital.server && it.patient == one.patient).firstOrNull;

  void _set(Connection was, Connection now) {
    all = [for (final it in all) identical(it, was) ? now : it];
    notifyListeners();
  }

  @override
  Future<void> begin() async {
    if (isLocked) throw const HospitalFault(phoneCantSaid);
  }

  @override
  Future<Connection?> connect(Hospital hospital, {void Function()? isBack}) async {
    if (_isAtIt != null) throw const HospitalFault(signingInSaid);
    final mine = _isAtIt = Completer<void>();
    try {
      return await _connect(isBack, mine);
    } finally {
      if (_isAtIt == mine) _isAtIt = null;
    }
  }

  @override
  void leaveSigningIn() {
    _isAtIt?.complete();
    _isAtIt = null;
  }

  Future<Connection?> _connect(void Function()? isBack, Completer<void> left) async {
    await signing?.future;
    signedIn++;
    if (signInFault case final fault?) throw fault;
    final came = signsIn;
    if (came == null) return null;
    isBack?.call();
    if (registering case final it?) await Future.any([it.future, left.future]);
    if (left.isCompleted) return null;
    final had = _find(came);
    if (had == null) {
      all = [...all, came];
      notifyListeners();
      return came;
    }
    final now = made_up.changed(had, signInNeeded: false);
    _set(had, now);
    return now;
  }

  @override
  Future<Fetched> fetch(Connection one, {void Function(String kind, int n)? told}) async {
    fetches.add(one);
    this.told = told;
    await coming?.future;
    final it = _find(one);
    if (it == null) throw const HospitalFault(stoppedSaid);
    if (fetchFault case final fault?) throw fault;
    if (fetchBrings case final who?) _set(it, made_up.changed(it, name: who.name, born: who.born));
    final folder = Directory('${cache.path}/hospital/${++_n}')..createSync(recursive: true);
    final (files: _, :refused, :skipped, :papersLeft, :namesLeft) = missing;
    return (
      files: [File('${folder.path}/records.json')..writeAsStringSync('of ${one.patient}')],
      refused: refused,
      skipped: skipped,
      papersLeft: papersLeft,
      namesLeft: namesLeft,
    );
  }

  @override
  void stop(Connection one) {
    if (coming case final it? when !it.isCompleted) it.completeError(const HospitalFault(stoppedSaid));
  }

  @override
  Future<void> belongs(Connection one, int? whose) async {
    if (_find(one) case final it?) _set(it, made_up.changed(it, whose: () => whose, gaveBorn: () => null));
  }

  @override
  Future<void> bornGiven(Connection one, DateTime? born) async {
    if (_find(one) case final it?) _set(it, made_up.changed(it, gaveBorn: () => born));
  }

  Connection? _lastOf(Fetched came) => all.where((it) => fetches.any((one) => one.patient == it.patient)).lastOrNull;

  @override
  Future<void> given(Fetched came, int job) async {
    if (_lastOf(came) case final it?) _set(it, made_up.changed(it, last: came, jobs: {...it.jobs, job}));
  }

  @override
  Future<void> done(Fetched came, {required bool added, int? job}) async {
    dones.add((added, job));
    final it = _lastOf(came);
    if (it == null) return;
    if (added) _set(it, made_up.changed(it, lastGood: () => made_up.now, isPaused: false));
    if (!added) _set(it, made_up.changed(it, jobs: {...it.jobs}..remove(job)));
  }

  @override
  Future<void> compared(Connection one, {required Set<int> there, required Set<int> out, DateTime? at}) async {
    final it = _find(one)!, left = it.jobs.difference(out);
    if (left.length < it.jobs.length) {
      final isLeft = left.any(there.contains);
      _set(it, made_up.changed(it, jobs: left, isPaused: true, lastGood: () => isLeft ? it.lastGood : null));
    } else if (it.lastGood == null && left.any(there.contains)) {
      _set(it, made_up.changed(it, lastGood: () => at));
    }
  }

  @override
  Future<void> disconnect(Connection one) async {
    if (holdsOn) throw const HospitalFault(phoneCantSaid);
    final it = _find(one);
    if (it == null) return;
    gone.add(it.patient);
    all = [
      for (final other in all)
        if (other != it) other,
    ];
    stop(one);
    notifyListeners();
  }

  @override
  int get accessesHeld => 0;
}
