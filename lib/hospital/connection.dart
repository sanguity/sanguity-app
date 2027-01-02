/// The hospitals a person is connected to: signing in, fetching the records, and doing that again later without signing in, for
/// as long as the person chose on the hospital's page. Nothing here knows the engine: a fetch gives files, as the picker does.
///
///   - No password is ever seen here: it's typed on the hospital's own page. The access a hospital gives, good for an hour at
///     most, is only in memory. What's kept on the phone is whose records they are, the number the hospital gave this phone,
///     and when it was fetched last; the key that goes with the number is the phone's, and can't be read.
///   - Each sign-in has a new key of the phone's. The access for the code is good once, for registering that; the records are read
///     with what the key gets. Where the hospital won't register the phone, the connection is for now only, with the first
///     access if that's taken, and remembered without a key.
///   - A connection ends where the hospital says that the key doesn't count any more, with the clock right, or where the phone
///     lost it. Then the key goes and the records stay. Where the hospital doesn't know the app or the phone, the key stays and
///     signing in again is asked for. Anything else is tried again later, and nothing is dropped for it.
///   - Signing in anew for the same person at the same hospital is a new one in the earlier one's place, once its key has worked.
///     Until then, and where it's refused, the earlier one goes on as it was. So a sign-in that got as far as registering the
///     phone is kept, and finished by the next fetch. Two people at one hospital are two, as is one
///     person at two.
///   - Once disconnecting has begun, nothing is kept of that one any more, whatever else is still on its way.
///   - The app may be stopped at any moment. A code not used yet is lost with it, a key that nothing goes with is dropped at the
///     next start, and so are the files of a fetch.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';

import '../hospitals.dart';
import '../phone/phone.dart' show PhoneFailed;
import 'fetching.dart';
import 'phone_side.dart';
import 'sender.dart';
import 'signing_in.dart';

export 'fetching.dart' show Fetched;

const signingInSaid = "You're already signing in to a hospital. Finish that first.";
const noRecordsNowSaid =
    "You signed in, but the hospital didn't let Sanguity read your records, so nothing was added. Try again later.";
const notOnListSaid = "This hospital isn't on Sanguity's list, so nothing was sent to it.";
const phoneCantSaid =
    "Your phone couldn't get at what Sanguity keeps of your hospitals. Try again, and if that doesn't help, "
    'restart your phone.';

/// Epic's practice server, with made-up patients. Only in a build for trying: in any other the address isn't even there.
const _practice = bool.fromEnvironment('EPIC_PRACTICE')
    ? 'https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4'
    : '';

/// As it was when it was asked for.
class Connection {
  const Connection({
    required this.hospital,
    required this.patient,
    required this.name,
    required this.born,
    required this.until,
    required this.lastGood,
    required this.staysConnected,
    required this.signInNeeded,
    this.whose,
    this.last,
    this.jobs = const {},
    this.brought = const {},
    this.isPaused = false,
    this.gaveBorn,
    this.sent = const {},
  });

  final Hospital hospital;

  /// Whose records: the hospital's number for them, their name there and their birth date. The name is empty where the hospital
  /// has none, and until the first fetch where it failed just as they had signed in.
  final String patient, name;
  final DateTime? born;

  /// When access ends, or ended. Null where nobody says: a hospital doesn't tell for how long the person chose.
  final DateTime? until;

  /// When records last came and were added.
  final DateTime? lastGood;

  /// Whether the phone has a key for it, to fetch again without signing in.
  final bool staysConnected;

  /// Whether nothing more comes until the person signs in again: it has ended, or was for a while only, or the hospital didn't
  /// know this phone the last time.
  final bool signInNeeded;

  /// The engine's number for the person here whose records these are; null: nobody has said yet.
  final int? whose;

  /// What was missing of the last fetch that the engine was given, without its files.
  final Fetched? last;
  List<String> get refused => last?.refused ?? const [];

  /// The engine's numbers for what it was given, and that as far as anybody knows wasn't turned down or taken out again.
  final Set<int> jobs;

  /// The same, with what was taken out again.
  final Set<int> brought;

  /// Whether some of it was taken out again: nothing more is fetched by itself then.
  final bool isPaused;

  /// Whether any of its records are here, or on their way in. Where none are, as nothing came, or it was turned down or taken out
  /// again, whoever was said to have them may have been the wrong one.
  bool get hasRecords => jobs.isNotEmpty || lastGood != null;

  /// The birth date that the app wrote into that person's profile, as the hospital had it.
  final DateTime? gaveBorn;

  /// What the app sent there, as [Sender.sent], by when it began: the last [sentKept] times.
  final Map<DateTime, Set<String>> sent;
}

const sentKept = 20;

/// What's kept of one.
class _Kept {
  _Kept(this.id, this.hospital, this.patient, this.made);

  /// Of the key too.
  final String id;
  final Hospital hospital;
  final String patient;
  String name = '';
  DateTime? born;
  final DateTime made; // by which the later of two counts
  DateTime? since; // the first of those whose place it took: they're listed by it
  String? number; // that the hospital gave this phone: null where it isn't to stay connected
  bool isUnknown = false; // to the hospital, the last time
  bool isNew = false; // registered, and its key hasn't worked yet
  DateTime? until, lastGood;
  final whole = <String, DateTime>{}; // when all there is last came in full, of each kind
  int? whose;
  Fetched? last;
  final jobs = <int>{}, brought = <int>{}; // the earliest first
  bool isPaused = false;
  DateTime? gaveBorn;
  final sent = <DateTime, Set<String>>{};

  void addSent(Map<DateTime, Set<String>> more) {
    for (final MapEntry(key: at, value: what) in more.entries) {
      if (what.isNotEmpty) (sent[at] ??= {}).addAll(what);
    }
    while (sent.length > sentKept) {
      sent.remove(sent.keys.reduce((a, b) => a.isBefore(b) ? a : b));
    }
  }

  Connection now({required bool hasAccess}) => Connection(
    hospital: hospital,
    patient: patient,
    name: name,
    born: born,
    until: until,
    lastGood: lastGood,
    staysConnected: number != null,
    signInNeeded: !hasAccess && (number == null || isUnknown),
    whose: whose,
    last: last,
    jobs: {...jobs},
    brought: {...brought, ...jobs},
    isPaused: isPaused,
    gaveBorn: gaveBorn,
    sent: {
      for (final MapEntry(:key, :value) in sent.entries) key: {...value},
    },
  );

  bool get mayWork => number != null && !isUnknown;

  (Uri, String) get who => (hospital.server, patient);

  /// Takes over what's known of the one before. Not what came in full: the person may have allowed more now.
  void follow(_Kept? before) {
    if (before == null) return;
    since = before.since ?? before.made;
    lastGood = before.lastGood;
    whose = before.whose;
    last = before.last;
    jobs.addAll(before.jobs);
    brought.addAll(before.brought);
    isPaused = before.isPaused;
    gaveBorn = before.gaveBorn;
    addSent(before.sent);
    if (name.isEmpty) {
      name = before.name;
      born = before.born;
    }
  }

  bool isFor(Uri server, String who) => hospital.server == server && patient == who;

  String get json => jsonEncode({
    'hospital': [hospital.name, hospital.site, hospital.city, hospital.state, '${hospital.server}'],
    'patient': patient,
    'name': name,
    'born': born?.toIso8601String(),
    'made': made.toIso8601String(),
    'since': since?.toIso8601String(),
    'number': number,
    'isUnknown': isUnknown,
    'isNew': isNew,
    'until': until?.toIso8601String(),
    'lastGood': lastGood?.toIso8601String(),
    'whole': {for (final MapEntry(:key, :value) in whole.entries) key: value.toIso8601String()},
    'whose': whose,
    'last': switch (last) {
      (files: _, :final refused, :final skipped, :final papersLeft, :final namesLeft) => [
        refused,
        skipped,
        papersLeft,
        namesLeft,
      ],
      null => null,
    },
    'jobs': [...jobs],
    'brought': [...brought],
    'isPaused': isPaused,
    'gaveBorn': gaveBorn?.toIso8601String(),
    'sent': {
      for (final MapEntry(:key, :value) in sent.entries) key.toIso8601String(): [...value],
    },
  });

  static _Kept? of(String id, String json) {
    DateTime? time(Object? it) => it is String ? DateTime.tryParse(it) : null;
    try {
      if (jsonDecode(json)
          case {
                'hospital': [
                  final String hospital,
                  final String? site,
                  final String city,
                  final String state,
                  final String server,
                ],
                'patient': final String patient,
                'name': final String name,
                'number': final String? number,
              } &&
              final Map<String, Object?> all) {
        final one =
            _Kept(
                id,
                (name: hospital, site: site, city: city, state: state, server: Uri.parse(server)),
                patient,
                time(all['made']) ?? DateTime(0),
              )
              ..name = name
              ..born = time(all['born'])
              ..number = number
              ..isUnknown = all['isUnknown'] == true
              ..isNew = all['isNew'] == true
              ..since = time(all['since'])
              ..until = time(all['until'])
              ..lastGood = time(all['lastGood'])
              ..isPaused = all['isPaused'] == true
              ..gaveBorn = time(all['gaveBorn']);
        if (all['whose'] case final int whose) one.whose = whose;
        if (all['jobs'] case final List<Object?> jobs) one.jobs.addAll(jobs.whereType<int>());
        if (all['brought'] case final List<Object?> brought) one.brought.addAll(brought.whereType<int>());
        if (all['last'] case [final List<Object?> refused, final int skipped, final int papers, final int names]) {
          one.last = (
            files: const [],
            refused: [...refused.whereType<String>()],
            skipped: skipped,
            papersLeft: papers,
            namesLeft: names,
          );
        }
        if (all['whole'] case final Map<String, Object?> whole) {
          for (final MapEntry(:key, :value) in whole.entries) {
            if (time(value) case final at?) one.whole[key] = at;
          }
        }
        if (all['sent'] case final Map<String, Object?> sent) {
          one.addSent({
            for (final MapEntry(:key, :value) in sent.entries)
              if ((time(key), value) case (final at?, final List<Object?> what)) at: {...what.whereType<String>()},
          });
        }
        return one;
      }
    } on FormatException {} // ignore: empty_catches, as what's damaged is as good as not there
    return null;
  }
}

/// Somebody signs in.
class _Signing {
  Sender? sender;
  bool isLeft = false;
  final cutOff = <(Uri, String)>{}; // disconnected meanwhile
}

class Connections extends ChangeNotifier {
  /// [cache] is a folder that the phone keeps out of its backups. [client] is the app's number at Epic, which a build is given.
  Connections(
    this._phone,
    this._hospitals, {
    required this._cache,
    this._client = const String.fromEnvironment('EPIC_CLIENT_ID'),
    String practice = _practice,
  }) : _practiceServer = practice.isEmpty ? null : Uri.parse(practice);

  final HospitalPhone _phone;
  final Hospitals _hospitals;
  final String _client;
  final Uri? _practiceServer;
  final Directory _cache;
  late final _folder = Directory('${_cache.path}/hospital');

  final _all = <_Kept>[];
  final _pending = <(Uri, String), _Kept>{}; // new ones, of whom an earlier one goes on until they work
  final _access = <String, Access>{}; // by the connection's id, as all below
  final _renewing = <String, Future<Access>>{};
  final _going = <String, ({Future<Fetched> it, Fetching at})>{};
  final _gone = <String>{}; // of these nothing is kept any more
  final _replaced =
      <String, (Uri, String)>{}; // whose place another took, while the phone still keeps something of them
  Future<void> _storing = Future.value();
  final _brought = <String, ({String id, DateTime at, Set<String> whole})>{}; // by the folder of the fetch
  Future<void>? _begun;
  _Signing? _signing;

  /// Whether this build can connect to a hospital at all.
  bool get isThere => _client.isNotEmpty;

  /// Epic's practice hospital, in a build for trying.
  Hospital? get practice => switch (_practiceServer) {
    null => null,
    final server => (name: 'Practice hospital', site: null, city: '', state: '', server: server),
  };

  /// Once [begin] is done.
  List<Connection> get all => [for (final one in _all) _now(one)];

  Connection _now(_Kept one) => one.now(hasAccess: _access[one.id]?.until.isAfter(DateTime.now()) ?? false);

  @visibleForTesting
  int get accessesHeld => _access.length;

  /// As the app starts, and waited for by all the others here. It can be asked again where it failed.
  Future<void> begin() async {
    final begun = _begun ??= _begin();
    try {
      await begun;
    } catch (_) {
      if (identical(_begun, begun)) _begun = null;
      rethrow;
    }
  }

  Future<void> _begin() async {
    _delete(_folder);
    _all.clear();
    _pending.clear();
    final kept = await _asked(_phone.kept), keys = await _asked(_phone.keys), there = <_Kept>[];
    for (final MapEntry(key: id, value: json) in kept.entries) {
      final one = _Kept.of(id, json);
      one == null ? await _dropKept(id) : there.add(one);
    }
    // Of several for the same person the last one counts. Where that hasn't worked yet, so does the one before that may
    there.sort((a, b) => a.made.compareTo(b.made));
    for (final who in {for (final one in there) one.who}) {
      final own = there.where((one) => one.who == who).toList(), last = own.removeLast();
      final before = last.isNew ? own.where((one) => one.mayWork && !one.isNew).lastOrNull : null;
      _all.add(before ?? last);
      if (before != null) _pending[who] = last;
      for (final one in own) {
        if (one != before) await _dropKept(one.id);
      }
    }
    _all.sort((a, b) => (a.since ?? a.made).compareTo(b.since ?? b.made));
    for (final id in keys) {
      if (![..._all, ..._pending.values].any((one) => one.id == id && one.number != null)) await _dropKey(id);
    }
    notifyListeners();
  }

  /// Signs in on the hospital's own page. Null where the person closed it or said no, or left or disconnected this one meanwhile.
  /// [isBack] is told once they're back from there, signed in: the phone then gets to know the hospital, which can take a while.
  Future<Connection?> connect(Hospital hospital, {void Function()? isBack}) async {
    if (_signing != null) throw const HospitalFault(signingInSaid);
    final mine = _signing = _Signing();
    try {
      await begin();
      final server = hospital.server;
      await _sureOf(server);
      final sender = mine.sender = Sender(server), places = await findPlaces(sender, server);
      final signing = SigningIn(places, server, _client, _phone.backTo);
      final back = await _asked(() => _phone.signIn(signing.page));
      final code = back == null ? null : signing.codeOf(back);
      if (code == null) return null;
      isBack?.call();

      sender.allowPost(places.access);
      final hour = await signing.accessFor(sender, code), patient = hour.patient;
      if (patient == null || !isNumber(patient)) throw const HospitalFault(notSharedSaid, Trouble.signIn);
      try {
        return await _connected(mine, sender, places, hour, _Kept(byChance(16), hospital, patient, DateTime.now()));
      } finally {
        await _keepSent(sender, server, patient);
      }
    } catch (_) {
      if (mine.isLeft) return null;
      rethrow;
    } finally {
      mine.sender?.close();
      if (_signing == mine) _signing = null;
    }
  }

  /// Ends the sign-in that goes on, if one does: nothing comes of it, and the next may begin at once.
  void leaveSigningIn() {
    _signing
      ?..isLeft = true
      ..sender?.close();
    _signing = null;
  }

  Future<Connection?> _connected(_Signing mine, Sender sender, Places places, Access hour, _Kept one) async {
    final server = one.hospital.server, who = one.who;
    _Kept? before() => _all.where((it) => it.isFor(server, one.patient)).firstOrNull;
    bool isCutOff() => mine.isLeft || mine.cutOff.contains(who);
    Connection? still(_Kept it) => _gone.contains(it.id) ? null : _now(it);

    Access? access;
    var isRefused = false;
    try {
      if (await _register(sender, places, hour, one)) {
        // Kept before it's tried: the access for the code is used up, so the key is all there is of this sign-in
        one
          ..isNew = true
          ..follow(before());
        await _keep(one);
        (access, isRefused) = isCutOff() ? (null, false) : await _byNewKey(sender, places, one);
      }
      final had = before();
      if (isCutOff()) {
        await _drop(one);
        return null;
      }
      if (had != null && had.mayWork && (isRefused || one.number == null)) {
        await _drop(one);
        return still(had);
      }
      if (had != null && had.mayWork && access == null) {
        final other = _pending[who];
        _pending[who] = one;
        if (other != null) await _drop(other);
        return still(had);
      }
      if (one.number == null) {
        await _readWho(sender, hour, one, const HospitalFault(noRecordsNowSaid));
        if (had != null && had.number != null && !_gone.contains(had.id)) {
          await _drop(one);
          _access[had.id] = hour;
          notifyListeners();
          return still(had);
        }
        access = hour;
        one.until = hour.until;
      }
      one
        ..isNew = access == null
        ..follow(before());
      if (!isCutOff()) await _keep(one);
    } catch (_) {
      await _drop(one);
      rethrow;
    }
    if (isCutOff()) {
      await _drop(one);
      return null;
    }

    if (access != null) _access[one.id] = access;
    final other = _pending.remove(who);
    await _takesPlace(one, before());
    if (other != null) await _drop(other);
    return still(one);
  }

  Future<void> _takesPlace(_Kept one, _Kept? had) async {
    if (had == null) {
      _all.add(one);
    } else {
      _all[_all.indexOf(had)] = one;
      _replaced[had.id] = had.who;
      try {
        await _forget(had);
      } on HospitalFault {} // ignore: empty_catches, as the next start drops it
    }
    notifyListeners();
  }

  /// Has the hospital know a new key. False where it won't; where it may later, or the phone can't make one, that's a fault.
  Future<bool> _register(Sender sender, Places places, Access hour, _Kept one) async {
    final Uri at;
    try {
      at = await findRegister(sender, one.hospital.server, places, client: _client);
    } on Passing {
      rethrow;
    } on HospitalFault {
      return false;
    }
    final ({String modulus, String exponent}) key;
    try {
      key = await _phone.makeKey(one.id);
    } catch (e) {
      throw HospitalFault(e is PhoneFailed ? e.said : hospitalKeySaid);
    }
    try {
      sender.allowPost(at);
      one.number = await register(sender, at, client: _client, access: hour.token, id: one.id, key: key);
      return true;
    } on Passing {
      rethrow;
    } on HospitalFault {
      await _dropKey(one.id);
      return false;
    }
  }

  /// Access by the key that's just been registered, and who it is; or whether the hospital refused it. One it ended for good, or
  /// that the phone has lost, is dropped. Where there's no answer, or none that says so, it's tried again later.
  Future<(Access?, bool isRefused)> _byNewKey(Sender sender, Places places, _Kept one) async {
    final Access access;
    try {
      access = await _byKey(sender, places.access, one);
    } catch (e) {
      if (e is HospitalFault && e.said == otherPatientSaid) rethrow;
      if (e is! KeyGone && e is! AccessRefused) return (null, false);
      if (e is AccessRefused && !_isOver(e)) {
        one.isUnknown = _isUnknown(e);
      } else {
        one.number = null;
        await _dropKey(one.id);
      }
      return (null, true);
    }
    try {
      await _readWho(sender, access, one, const HospitalFault(notSharedSaid, Trouble.signIn));
    } on Passing {} // ignore: empty_catches, as the first fetch reads it
    return (access, false);
  }

  /// The one to fetch by: a new one that hasn't worked yet, if it does now, in place of [had].
  Future<_Kept> _finished(_Kept had, Sender sender) async {
    final one = _pending[had.who];
    if (one == null) return had;
    final Access access;
    try {
      final places = await findPlaces(sender, one.hospital.server);
      if (_gone.contains(one.id)) return had;
      sender.allowPost(places.access);
      access = await _byKey(sender, places.access, one);
    } catch (e) {
      final isNo = e is KeyGone || e is AccessRefused || e is HospitalFault && e.said == otherPatientSaid;
      if (isNo) await _dropPending(one);
      return had;
    }
    one
      ..isNew = false
      ..follow(had);
    try {
      await _keep(one);
    } on HospitalFault {
      one.isNew = true;
      return had;
    }
    if (_gone.contains(one.id) || !_all.contains(had)) return had;
    _pending.remove(one.who);
    _access[one.id] = access;
    if (_going.remove(had.id) case final going?) _going[one.id] = going;
    await _takesPlace(one, had);
    return one;
  }

  Future<void> _dropPending(_Kept one) async {
    if (_pending[one.who] == one) _pending.remove(one.who);
    await _drop(one);
  }

  Future<void> _readWho(Sender sender, Access access, _Kept one, HospitalFault shut) async {
    final who = await readPatient(
      (at) => sender.get(at, access: access.token, most: 1 << 20),
      one.hospital.server,
      one.patient,
      shut: shut,
    );
    one
      ..name = who.name
      ..born = who.born;
  }

  /// A new one that came to nothing. Nobody knows whether the phone has anything of it.
  Future<void> _drop(_Kept one) async {
    _gone.add(one.id);
    await _dropKept(one.id);
    await _dropKey(one.id);
  }

  /// The records, as files in a folder of their own: [done] is to be called once they aren't needed. [told] hears how many
  /// there are so far of a kind. A second call while one is going on gets what that one gets.
  Future<Fetched> fetch(Connection one, {void Function(String kind, int n)? told}) async {
    await begin();
    final it = _find(one);
    if (it == null) throw const HospitalFault(signInAgainSaid, Trouble.signIn);
    var by = it;
    if (_going[it.id] case final going?) return going.it;
    final server = it.hospital.server, now = DateTime.now(), whole = <String>{};
    final Directory folder;
    try {
      folder = (_folder..createSync(recursive: true)).createTempSync();
    } on FileSystemException catch (e) {
      throw notKept(e);
    }
    final sender = Sender(server);
    final at = Fetching(
      sender,
      server: server,
      patient: it.patient,
      access: ({not}) => _accessOf(by, sender, not: not),
      folder: folder,
      since: (kind) {
        if (!_isWhole(by.whole[kind], now)) return DateTime(now.year - 1, now.month, now.day);
        whole.add(kind);
        return null;
      },
      told: told,
    );
    Future<Fetched> all() async {
      try {
        await _sureOf(server);
        by = await _finished(it, sender);
        final (:came, :who, :full) = await at.all();
        if (by.name.isEmpty) {
          by
            ..name = who.name
            ..born = who.born;
        }
        _brought[folder.path] = (id: by.id, at: now, whole: whole.intersection(full));
        return came;
      } catch (_) {
        _delete(folder);
        rethrow;
      } finally {
        sender.close();
        await _keepSent(sender, server, it.patient);
        _going.removeWhere((_, going) => going.at == at);
      }
    }

    return (_going[it.id] = (it: all(), at: at)).it;
  }

  /// Of a sign-in that didn't get as far as whose records they are, there's nothing to keep it with.
  Future<void> _keepSent(Sender sender, Uri server, String patient) async {
    final one = _all.where((one) => one.isFor(server, patient)).firstOrNull;
    if (one == null || sender.sent.isEmpty) return;
    one.addSent({sender.began: sender.sent});
    try {
      await _keep(one);
    } on HospitalFault {} // ignore: empty_catches, as the next time it's kept with the rest
  }

  /// Of a long kind all there is: until that came in full, and every 30 days, as a hospital adds to old records too. Else the
  /// last 12 months.
  static bool _isWhole(DateTime? last, DateTime now) =>
      last == null || last.isAfter(now) || now.difference(last) > const Duration(days: 30);

  /// Ends the fetch that goes on, as its fault then says.
  void stop(Connection one) {
    if (_find(one) case final it?) _going[it.id]?.at.stop();
  }

  /// Whose records they are, by the engine's number for that person; null: nobody's.
  Future<void> belongs(Connection one, int? whose) async {
    final it = _find(one);
    if (it == null) return;
    if (it.whose != whose) it.gaveBorn = null;
    it.whose = whose;
    notifyListeners();
    await _keep(it);
  }

  /// The app wrote this birth date into their profile, by what the hospital says; null: it's out of it again.
  Future<void> bornGiven(Connection one, DateTime? born) async {
    final it = _find(one);
    if (it == null) return;
    it.gaveBorn = born;
    await _keep(it);
  }

  /// The engine has the files of [came], by its number [job] for them. That says nothing of whether they're added: [done] does.
  Future<void> given(Fetched came, int job) async {
    final of = _brought[came.files.first.parent.path];
    final one = _all.where((one) => one.id == of?.id).firstOrNull;
    if (one == null) return;
    one
      ..jobs.add(job)
      ..brought.add(job)
      ..last = (
        files: const [],
        refused: came.refused,
        skipped: came.skipped,
        papersLeft: came.papersLeft,
        namesLeft: came.namesLeft,
      );
    notifyListeners();
    await _keep(one);
  }

  /// What the engine has of its [jobs] by now: those that are [there], the last of them since [at], and those that were taken
  /// out again. Then the next fetch is one of all there is, once the person asks.
  Future<void> compared(Connection one, {required Set<int> there, required Set<int> out, DateTime? at}) async {
    final it = _find(one);
    if (it == null) return;
    if (it.jobs.any(out.contains)) {
      it
        ..jobs.removeAll(out)
        ..isPaused = true
        ..whole.clear();
      if (!it.jobs.any(there.contains)) it.lastGood = null;
    } else if (it.lastGood == null && it.jobs.any(there.contains)) {
      it.lastGood = at; // the app ended before it was told
    } else {
      return;
    }
    notifyListeners();
    await _keep(it);
  }

  /// The files of [came] aren't needed any more. [added]: the engine has what's in them, also where that was nothing new. Only
  /// then does the next fetch build on this one. Else [job] is what it was called there, if it came that far.
  Future<void> done(Fetched came, {required bool added, int? job}) async {
    final folder = came.files.first.parent, of = _brought.remove(folder.path);
    _delete(folder);
    final one = _all.where((one) => one.id == of?.id).firstOrNull;
    if (of == null || one == null) return;
    if (!added) {
      one.brought.remove(job);
      if (one.jobs.remove(job)) await _keep(one);
      return;
    }
    one
      ..lastGood = of.at
      ..isPaused = false;
    for (final kind in of.whole) {
      one.whole[kind] = of.at;
    }
    notifyListeners();
    await _keep(one);
  }

  /// What's kept changes in the order it was asked for, and nothing is kept of one that's gone by its turn.
  Future<void> _keep(_Kept one) => _stored(() async {
    if (!_gone.contains(one.id)) await _phone.keep(one.id, one.json);
  });

  Future<void> _stored(Future<void> Function() does) {
    final it = _storing.then((_) => _asked(does));
    _storing = it.catchError((_) {});
    return it;
  }

  /// Takes the key, the access and what's kept of it off this phone. The records are the engine's, and stay.
  Future<void> disconnect(Connection one) async {
    await begin();
    final it = _find(one);
    if (it == null) return;
    _signing?.cutOff.add(it.who);
    if (_pending.remove(it.who) case final other?) {
      _gone.add(other.id);
      _replaced[other.id] = other.who;
      await _dropKey(other.id);
    }
    try {
      await _forget(it);
    } finally {
      notifyListeners();
    }
  }

  Future<void> _forget(_Kept one) async {
    _gone.add(one.id);
    _going[one.id]?.at.stop();
    _access.remove(one.id);
    one.number = null;
    await _dropKey(one.id);
    for (final id in {
      one.id,
      for (final MapEntry(:key, :value) in _replaced.entries)
        if (one.who == value) key,
    }) {
      await _stored(() => _phone.dropKept(id));
      _replaced.remove(id);
    }
    _all.remove(one);
  }

  _Kept? _find(Connection one) => _all.where((it) => it.isFor(one.hospital.server, one.patient)).firstOrNull;

  /// What there is, unless it's the [not] one, or what this phone's key gets.
  Future<Access> _accessOf(_Kept one, Sender sender, {String? not}) async {
    final have = _access[one.id], soon = DateTime.now().add(const Duration(minutes: 1));
    if (have != null && have.token != not && have.until.isAfter(soon)) return have;
    if (have != null && have.token == not) {
      _access.remove(one.id);
      notifyListeners();
    }
    if (one.number == null) throw const HospitalFault(signInAgainSaid, Trouble.signIn);
    return _renewing[one.id] ??= _renew(one, sender).whenComplete(() => unawaited(_renewing.remove(one.id)));
  }

  Future<Access> _renew(_Kept one, Sender sender) async {
    final server = one.hospital.server;
    final places = await findPlaces(sender, server);
    if (_gone.contains(one.id)) throw const HospitalFault(stoppedSaid); // disconnected meanwhile
    sender.allowPost(places.access);
    final Access access;
    try {
      access = await _byKey(sender, places.access, one);
    } catch (e) {
      if (e is! KeyGone && e is! AccessRefused) rethrow;
      if (e is! AccessRefused || _isOver(e)) {
        if (one.isNew && one.lastGood == null) {
          // Nothing ever came by it
          _all.remove(one);
          await _drop(one);
          notifyListeners();
          throw const HospitalFault(notSignedInSaid, Trouble.signIn);
        }
        await _end(one);
      } else if (_isUnknown(e)) {
        await _mark(one, isUnknown: true);
      } else {
        throw const HospitalFault(notNowSaid);
      }
      throw const HospitalFault(signInAgainSaid, Trouble.signIn);
    }
    if (_gone.contains(one.id)) throw const HospitalFault(stoppedSaid);
    _access[one.id] = access;
    await _mark(one, isUnknown: false);
    return access;
  }

  /// What came of its key. One that has worked isn't new any more.
  Future<void> _mark(_Kept one, {required bool isUnknown}) async {
    final isNew = one.isNew && isUnknown;
    if (one.isUnknown == isUnknown && one.isNew == isNew) return;
    one
      ..isUnknown = isUnknown
      ..isNew = isNew;
    notifyListeners();
    try {
      await _keep(one);
    } on HospitalFault {} // ignore: empty_catches, as the next time says it again
  }

  /// Whether the hospital doesn't know the app or the phone, or may not.
  static bool _isUnknown(AccessRefused refused) =>
      const {'invalid_client', 'unauthorized_client', 'invalid_grant'}.contains(refused.error);

  /// Whether the hospital ended it for good. Without its time nobody can tell that from a wrong clock.
  static bool _isOver(AccessRefused refused) => refused.error == 'invalid_grant' && refused.date != null;

  /// What's signed counts from a minute before this phone's time until four after it. With a little left over on both sides: a
  /// clock that's off by less can't be why it was refused.
  static const _mostAhead = Duration(seconds: 45), _mostBehind = Duration(minutes: 3);

  /// Throws [KeyGone], [AccessRefused] with the clock right, or a [HospitalFault].
  Future<Access> _byKey(Sender sender, Uri at, _Kept one) async {
    Future<String> sign(Uint8List what) async {
      try {
        return await _phone.sign(one.id, what);
      } on KeyGone {
        rethrow;
      } catch (e) {
        throw Passing(e is PhoneFailed ? e.said : phoneCantSaid);
      }
    }

    final Access access;
    try {
      access = await accessByKey(sender, at, client: one.number!, id: one.id, sign: sign);
    } on AccessRefused catch (refused) {
      // What's signed says when, so a wrong clock looks like a key that doesn't count
      final behind = refused.date?.difference(DateTime.now()) ?? Duration.zero;
      if (behind > _mostBehind || -behind > _mostAhead) throw HospitalFault(_clockSaid(behind.abs()), Trouble.clock);
      rethrow;
    }
    if (access.patient != null && access.patient != one.patient) {
      throw const HospitalFault(otherPatientSaid, Trouble.signIn);
    }
    return access;
  }

  /// The hospital doesn't take this phone's key any more, or the phone has none.
  Future<void> _end(_Kept one) async {
    one
      ..number = null
      ..until = DateTime.now();
    _access.remove(one.id);
    notifyListeners();
    await _keep(one);
    await _dropKey(one.id);
  }

  /// One that won't go now goes at the next start: nothing kept goes with it then.
  Future<void> _dropKey(String id) async {
    try {
      await _phone.dropKey(id);
    } catch (_) {} // ignore: empty_catches
  }

  Future<void> _dropKept(String id) async {
    try {
      await _stored(() => _phone.dropKept(id));
    } catch (_) {} // ignore: empty_catches
  }

  Future<void> _sureOf(Uri server) async {
    if (!isThere) throw const HospitalFault(notOnListSaid);
    if (server == _practiceServer) return;
    if (await _onList(() => _hospitals.serverOf(server)) != server) throw const HospitalFault(notOnListSaid);
  }

  static Future<T> _onList<T>(Future<T> Function() ask) async {
    try {
      return await ask();
    } on NoHospitals catch (e) {
      throw HospitalFault(e.said);
    }
  }

  /// A phone that couldn't is one to ask again, as while it's locked: nothing is dropped for it. What else went wrong has words
  /// that aren't for the person.
  static Future<T> _asked<T>(Future<T> Function() what) async {
    try {
      return await what();
    } on PhoneFailed catch (e) {
      throw HospitalFault(e.said);
    } catch (_) {
      throw const HospitalFault(phoneCantSaid);
    }
  }

  static void _delete(Directory it) {
    try {
      it.deleteSync(recursive: true);
    } on FileSystemException {} // ignore: empty_catches, as there's none, or it goes at the next start
  }

  @override
  void dispose() {
    for (final one in _going.values) {
      one.at.stop();
    }
    super.dispose();
  }
}

const notNowSaid = "The hospital didn't let Sanguity in just now. Try again later.";

String _clockSaid(Duration off) {
  String many(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
  final about = switch (off) {
    Duration(inMinutes: < 55) => many(max(off.inMinutes, 1), 'minute'),
    Duration(inHours: < 36) => many((off.inMinutes / 60).round(), 'hour'),
    _ => many((off.inHours / 24).round(), 'day'),
  };
  return "Your phone's clock is wrong by about $about, so the hospital didn't let Sanguity in. Have your phone set its date and "
      'time by itself, in its settings, then try again.';
}
