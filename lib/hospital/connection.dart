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
///   - Signing in anew for the same person at the same hospital is a new one in the earlier one's place, once it's kept. Until
///     then, and where its key isn't to be had, the earlier one goes on as it was. Two people at one hospital are two, as is one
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
}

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
  DateTime? until, lastGood, lastWhole;

  Connection now({required bool hasAccess}) => Connection(
    hospital: hospital,
    patient: patient,
    name: name,
    born: born,
    until: until,
    lastGood: lastGood,
    staysConnected: number != null,
    signInNeeded: !hasAccess && (number == null || isUnknown),
  );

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
    'until': until?.toIso8601String(),
    'lastGood': lastGood?.toIso8601String(),
    'lastWhole': lastWhole?.toIso8601String(),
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
        return _Kept(
            id,
            (name: hospital, site: site, city: city, state: state, server: Uri.parse(server)),
            patient,
            time(all['made']) ?? DateTime(0),
          )
          ..name = name
          ..born = time(all['born'])
          ..number = number
          ..isUnknown = all['isUnknown'] == true
          ..since = time(all['since'])
          ..until = time(all['until'])
          ..lastGood = time(all['lastGood'])
          ..lastWhole = time(all['lastWhole']);
      }
    } on FormatException {} // ignore: empty_catches, as what's damaged is as good as not there
    return null;
  }
}

class Connections extends ChangeNotifier {
  /// [cache] is a folder that the phone keeps out of its backups. [client] is the app's number at Epic, which a build is given.
  Connections(
    this._phone,
    this._hospitals, {
    required Directory cache,
    this._client = const String.fromEnvironment('EPIC_CLIENT_ID'),
    String practice = _practice,
  }) : _practiceServer = practice.isEmpty ? null : Uri.parse(practice),
       _folder = Directory('${cache.path}/hospital');

  final HospitalPhone _phone;
  final Hospitals _hospitals;
  final String _client;
  final Uri? _practiceServer;
  final Directory _folder;

  final _all = <_Kept>[];
  final _access = <String, Access>{}; // by the connection's id, as all below
  final _renewing = <String, Future<Access>>{};
  final _going = <String, ({Future<Fetched> it, Fetching at})>{};
  final _gone = <String>{}; // of these nothing is kept any more
  final _replaced =
      <String, (Uri, String)>{}; // whose place another took, while the phone still keeps something of them
  Future<void> _storing = Future.value();
  final _brought = <String, ({String id, DateTime at, bool whole})>{}; // by the folder of the fetch
  Future<void>? _begun;
  bool _signing = false;
  final _cutOff = <(Uri, String)>{}; // disconnected while somebody signs in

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
    final kept = await _asked(_phone.kept), keys = await _asked(_phone.keys), there = <_Kept>[];
    for (final MapEntry(key: id, value: json) in kept.entries) {
      final one = _Kept.of(id, json);
      one == null ? await _dropKept(id) : there.add(one);
    }
    // The app ended just as a new one was there: of two for the same person the later one counts
    there.sort((a, b) => a.made.compareTo(b.made));
    for (final one in there) {
      if (there.last != one &&
          there.skip(there.indexOf(one) + 1).any((it) => it.isFor(one.hospital.server, one.patient))) {
        await _dropKept(one.id);
      } else {
        _all.add(one);
      }
    }
    _all.sort((a, b) => (a.since ?? a.made).compareTo(b.since ?? b.made));
    for (final id in keys) {
      if (!_all.any((one) => one.id == id && one.number != null)) await _dropKey(id);
    }
    notifyListeners();
  }

  /// Signs in on the hospital's own page. Null where the person closed it or said no, or disconnected this one meanwhile.
  Future<Connection?> connect(Hospital hospital) async {
    if (_signing) throw const HospitalFault(signingInSaid);
    _signing = true;
    _cutOff.clear();
    Sender? sender;
    try {
      await begin();
      final server = hospital.server;
      await _sureOf(server);
      sender = Sender(server);
      final places = await findPlaces(sender, server, (at) => _mayBe(at, server));
      final signing = SigningIn(places, server, _client);
      final back = await _asked(() => _phone.signIn(signing.page));
      final code = back == null ? null : signing.codeOf(back);
      if (code == null) return null;

      sender.allowPost(places.access);
      final hour = await signing.accessFor(sender, code), patient = hour.patient;
      if (patient == null || !isNumber(patient)) throw const HospitalFault(notSharedSaid, Trouble.signIn);
      return await _connected(sender, places, hour, _Kept(byChance(16), hospital, patient, DateTime.now()));
    } finally {
      sender?.close();
      _signing = false;
    }
  }

  Future<Connection?> _connected(Sender sender, Places places, Access hour, _Kept one) async {
    final server = one.hospital.server;
    _Kept? before() => _all.where((it) => it.isFor(server, one.patient)).firstOrNull;
    bool isCutOff() => _cutOff.contains((server, one.patient));

    Access? access;
    try {
      if (await _register(sender, places, hour, one)) access = await _byNewKey(sender, places, one);
      if (one.number == null && !isCutOff()) {
        final had = before();
        if (had?.number != null && !had!.isUnknown) return _now(had); // its key may still be good
        await _readWho(sender, hour, one, const HospitalFault(noRecordsNowSaid));
        if (had != null && had.number != null && !isCutOff()) {
          _access[had.id] = hour;
          notifyListeners();
          return _now(had);
        }
        access = hour;
        one.until = hour.until;
      }
      if (!isCutOff()) {
        final had = before();
        one
          ..since = had?.since ?? had?.made
          ..lastGood = had?.lastGood;
        if (one.name.isEmpty) {
          one
            ..name = had?.name ?? ''
            ..born = had?.born;
        }
        await _keep(one);
      }
    } catch (_) {
      await _drop(one);
      rethrow;
    }
    if (isCutOff()) {
      await _drop(one);
      return null;
    }

    if (access != null) _access[one.id] = access;
    final had = before();
    if (had == null) {
      _all.add(one);
    } else {
      _all[_all.indexOf(had)] = one;
      _replaced[had.id] = (server, one.patient);
      try {
        await _forget(had);
      } on HospitalFault {} // ignore: empty_catches, as the next start drops it
    }
    notifyListeners();
    return _gone.contains(one.id) ? null : _now(one);
  }

  /// Has the hospital know a new key. False where that's not to be had; where it may be later, that's a fault.
  Future<bool> _register(Sender sender, Places places, Access hour, _Kept one) async {
    final server = one.hospital.server;
    try {
      final at = await findRegister(sender, server, places, (at) => _mayBe(at, server), client: _client);
      sender.allowPost(at);
      final key = await _asked(() => _phone.makeKey(one.id));
      one.number = await register(sender, at, client: _client, access: hour.token, id: one.id, key: key);
      return true;
    } on Passing {
      rethrow;
    } catch (_) {
      await _dropKey(one.id);
      return false;
    }
  }

  /// Access by the key that's just been registered, and who it is. From here on only the hospital's no to the key, a key that's
  /// lost, or a patient that isn't the one who signed in undoes it. For anything else it stays, and goes on later.
  Future<Access?> _byNewKey(Sender sender, Places places, _Kept one) async {
    final Access access;
    try {
      access = await _byKey(sender, places.access, one);
    } on HospitalFault catch (e) {
      if (e.said == otherPatientSaid) rethrow;
      return null;
    } catch (e) {
      if (e is! KeyGone && !(e is AccessRefused && _isOver(e))) return null;
      one.number = null;
      await _dropKey(one.id);
      return null;
    }
    try {
      await _readWho(sender, access, one, const HospitalFault(notSharedSaid, Trouble.signIn));
    } on Passing {} // ignore: empty_catches, as the first fetch reads it
    return access;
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
    if (_going[it.id] case final going?) return going.it;
    final server = it.hospital.server, now = DateTime.now(), whole = _isWhole(it, now);
    final Directory folder;
    try {
      folder = (_folder..createSync(recursive: true)).createTempSync();
    } on FileSystemException {
      throw const HospitalFault(noRoomForRecordsSaid);
    }
    final sender = Sender(server);
    final at = Fetching(
      sender,
      server: server,
      patient: it.patient,
      access: ({not}) => _accessOf(it, sender, not: not),
      folder: folder,
      since: whole ? null : DateTime(now.year - 1, now.month, now.day),
      told: told,
    );
    Future<Fetched> all() async {
      try {
        await _sureOf(server);
        final (:came, :who, :isWhole) = await at.all();
        if (it.name.isEmpty) {
          it
            ..name = who.name
            ..born = who.born;
        }
        _brought[folder.path] = (id: it.id, at: now, whole: whole && isWhole);
        return came;
      } catch (_) {
        _delete(folder);
        rethrow;
      } finally {
        sender.close();
        _going.remove(it.id);
      }
    }

    return (_going[it.id] = (it: all(), at: at)).it;
  }

  /// All there is: the first time, and every 30 days, as a hospital adds to old records too. Else the last 12 months, where a
  /// kind is long.
  static bool _isWhole(_Kept one, DateTime now) {
    final last = one.lastWhole;
    return last == null || last.isAfter(now) || now.difference(last) > const Duration(days: 30);
  }

  /// The files of [came] aren't needed any more. [added]: the engine has them. Only then does the next fetch build on this one.
  Future<void> done(Fetched came, {required bool added}) async {
    final folder = came.files.first.parent, of = _brought.remove(folder.path);
    _delete(folder);
    final one = _all.where((one) => one.id == of?.id).firstOrNull;
    if (!added || of == null || one == null) return;
    one.lastGood = of.at;
    if (of.whole) one.lastWhole = of.at;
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
    if (_signing) _cutOff.add((it.hospital.server, it.patient));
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
        if (one.isFor(value.$1, value.$2)) key,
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
    if (one.number == null) throw const HospitalFault(signInAgainSaid, Trouble.signIn);
    return _renewing[one.id] ??= _renew(one, sender).whenComplete(() => unawaited(_renewing.remove(one.id)));
  }

  Future<Access> _renew(_Kept one, Sender sender) async {
    final server = one.hospital.server;
    final places = await findPlaces(sender, server, (at) => _mayBe(at, server));
    if (_gone.contains(one.id)) throw const HospitalFault(stoppedSaid); // disconnected meanwhile
    sender.allowPost(places.access);
    final Access access;
    try {
      access = await _byKey(sender, places.access, one);
    } on KeyGone {
      await _end(one);
      throw const HospitalFault(signInAgainSaid, Trouble.signIn);
    } on AccessRefused catch (refused) {
      if (_isOver(refused)) {
        await _end(one);
      } else if (const {'invalid_client', 'unauthorized_client', 'invalid_grant'}.contains(refused.error)) {
        await _setUnknown(one, true);
      } else {
        throw const HospitalFault(notNowSaid);
      }
      throw const HospitalFault(signInAgainSaid, Trouble.signIn);
    }
    if (_gone.contains(one.id)) throw const HospitalFault(stoppedSaid);
    _access[one.id] = access;
    await _setUnknown(one, false);
    return access;
  }

  Future<void> _setUnknown(_Kept one, bool isUnknown) async {
    if (one.isUnknown == isUnknown) return;
    one.isUnknown = isUnknown;
    notifyListeners();
    try {
      await _keep(one);
    } on HospitalFault {} // ignore: empty_catches, as the next time says it again
  }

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

  Future<bool> _mayBe(Uri at, Uri server) async =>
      at.host == server.host || await _onList(() => _hospitals.isOnList(at));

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
