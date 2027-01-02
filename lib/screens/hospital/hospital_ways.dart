import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../engine/engine.dart' show EngineFailed, EngineRefused, brokeSaid;
import '../../hospital/connection.dart';
import '../../hospital/sender.dart' show HospitalFault;
import '../../hospital/their_hospitals.dart';
import '../../hospital/whose.dart';
import '../../hospitals.dart';
import '../../intake.dart' show OneImport;
import '../../last_profile.dart';
import '../../log.dart';
import '../../meds.dart' show Meds;
import '../../opening.dart';
import '../adding/add_sheet.dart' show AddWay;
import '../adding/whose.dart' show SomeoneNewDialog;
import '../frame.dart';
import '../over.dart';
import '../question.dart';
import 'find_page.dart';
import 'getting_page.dart';
import 'hospital_page.dart';
import 'hospitals_page.dart';
import 'sign_in_page.dart';
import 'whose_page.dart';
import 'words.dart';

/// The way from "Find my hospital" to the records, page by page, and the pages of the hospitals there are. It's the app's own and
/// no screen's, as it begins on the first page and ends on somebody's tabs; each of its pages takes the last one's place.
class HospitalWays {
  HospitalWays(
    this._theirs,
    this._hospitals,
    this._opening,
    this._pages,
    this._place,
    this._last, {
    required this._openImport,
  });
  final TheirHospitals _theirs;
  final Hospitals _hospitals;
  final Opening _opening;
  final OpenPages _pages;
  final Place _place;
  final LastProfile _last;

  /// To the page of what's being added.
  final void Function(OneImport one) _openImport;

  final _routes = <Route<void>>[]; // of these pages, the lowest first

  NavigatorState get _navigator => _pages.navigator!;
  Route<void>? get _here => (_routes..removeWhere((it) => !it.isActive)).lastOrNull;

  void _push(Widget page) {
    final route = MaterialPageRoute<void>(builder: (_) => page);
    _navigator.push(route);
    _routes.add(route);
  }

  /// In the place of all there are.
  void _show(Widget page) {
    _here;
    final before = [..._routes];
    _push(page);
    before.reversed.forEach(_navigator.removeRoute);
  }

  /// With what's over them, as a question.
  void _close() {
    _here;
    final first = _routes.firstOrNull;
    _routes.clear();
    if (first != null) OpenPages.close(_navigator, first);
  }

  /// The list of hospitals. [other]: what another way to bring records in leads to, once these pages are closed.
  void find({required void Function(AddWay way) other}) {
    if (_here != null) return; // a second tap
    _push(
      FindPage(
        find: _hospitals.find,
        choose: _toSignIn,
        other: (way) {
          _close();
          other(way);
        },
        practice: _theirs.practice,
      ),
    );
  }

  /// Over the list, so that Back leads there.
  void _toSignIn(Hospital hospital) {
    if (_here case final list? when !list.isCurrent) return; // a second tap
    _push(SignInPage(hospital, signIn: () => _signIn(hospital), updates: _theirs.updates));
  }

  Future<bool> _signIn(Hospital hospital) async {
    final one = await _theirs.connect(hospital);
    if (one == null) return false;
    await _goOn(one);
    return true;
  }

  /// Signed in, perhaps with the app locked meanwhile: then it goes on once it's open.
  Future<void> _goOn(Connection one) async {
    if (!await _theirs.untilOpen()) return;
    final to = _theirs.whose(one);
    if (to != null) return _theirs.isDone(one) ? _sayDone(one.hospital) : _get(one, to, isNew: one.lastGood == null);
    // On the first page there's nobody yet, and where the hospital hasn't said who it is, it does with the records
    if (_opening.stage is Welcome || one.name.isEmpty) return _get(one, null, isNew: true);
    await _askWhose(one, (to) => _get(one, to, isChosen: true, isNew: true));
  }

  Future<void> _sayDone(Hospital hospital) async {
    _close();
    await _say(alreadyHereSaid(hospital));
  }

  Future<void> _say(String said) => openDialog<void>(
    _navigator.context,
    settings: OpenPages.told,
    builder: (_) => Notice(about: Text(said)),
  );

  // whose

  /// Goes on with the person who shows if it's surely them, or else with whom somebody chooses. [leave]: also lets go of what
  /// came already.
  Future<void> _askWhose(Connection one, void Function(Profile to) goOn, {Future<void> Function()? leave}) async {
    final people = _theirs.people, same = await _theirs.same(one);
    if (!await _theirs.untilOpen()) return;
    final shown = Frame.whose(_theirs.people, _last);
    var isAnswered = false;
    Future<void> leaves() async {
      if (isAnswered) return;
      isAnswered = true;
      await leave?.call();
      await _theirs.drop(one);
      _close();
    }

    Future<void> chosen(Profile to) async {
      if (isAnswered) return;
      isAnswered = true;
      if (_theirs.hasDone(to, one.hospital)) {
        await leave?.call();
        await _theirs.drop(one);
        return _sayDone(one.hospital);
      }
      await _theirs.belongs(one, to);
      goOn(to);
    }

    if (same.any((it) => it.person == shown.person)) return chosen(shown);
    final once = Meds.newOnce();
    _show(
      WhosePage(
        hospital: one.hospital,
        name: one.name,
        born: one.born,
        people: people,
        same: same.firstOrNull,
        add: () async {
          if (isAnswered) return null;
          final (to, refused) = await _make(firstNameOf(one.name), once: once);
          if (to != null) await chosen(to);
          return refused;
        },
        choose: (to) => unawaited(chosen(to)),
        leave: () => unawaited(leaves()),
      ),
    );
  }

  /// Somebody new, by the [first] name the hospital has. Where there's none, or one of that name is here already, another is
  /// asked for. Or why there's nobody.
  Future<(Profile?, String?)> _make(String first, {required String once}) async {
    String? refused;
    if (first.isNotEmpty) {
      try {
        final made = await _opening.addProfile(first, once: once);
        return (made, made == null ? busySaid : null);
      } on EngineRefused catch (e) {
        refused = e.said;
      } on EngineFailed catch (e) {
        return (null, e.said);
      }
    }
    final onces = <String, String>{};
    final made = await _askName(
      (name) => _opening.addProfile(name, once: onces[name] ??= Meds.newOnce()),
      refused: refused,
    );
    return (made, made == null ? refused : null);
  }

  Future<Profile?> _askName(Future<Profile?> Function(String name) add, {String? refused}) async {
    Profile? made;
    await openDialog<void>(
      _navigator.context,
      tapBeside: false,
      builder: (_) => SomeoneNewDialog(refused: refused, add: (name) async => made = await add(name)),
    );
    return made;
  }

  /// The first one here, made of what the hospital says, as on the page for the name. null: nobody is, after all.
  Future<Profile?> _first(Connection one) async {
    String? refused;
    Profile? now() => _opening.stage is Home ? _theirs.people.firstOrNull : null;
    final first = firstNameOf(one.name);
    if (first.isNotEmpty) {
      refused = await _opening.start(first);
      if (now() case final made?) return made;
    }
    if (_opening.stage is! Welcome) return null;
    return _askName((name) async {
      if (await _opening.start(name) case final said?) throw EngineRefused(400, said);
      return now();
    }, refused: refused);
  }

  // the records

  /// Fetches them for this person; null: whose they are is still to be asked. Until the engine has them, Cancel leaves nothing
  /// of them, nor of a connection that [isNew].
  void _get(Connection one, Profile? to, {bool isChosen = false, bool isNew = false}) {
    if (_theirs.waiting(one) case final import?) {
      _close();
      return _openImport(import);
    }
    final it = _theirs.get(one);
    if (it == null) return _close(); // it's being updated, and the hospital's page says so
    final isTheirs = to == null ? _opening.stage is Welcome : _isShown(to);
    void leave() {
      _close();
      if (to == null) unawaited(_theirs.drop(one));
    }

    _show(
      ListenableBuilder(
        listenable: it,
        builder: (_, _) => GettingPage(
          hospital: one.hospital,
          name: to?.name ?? one.name,
          isTheirs: isTheirs,
          came: it.came,
          fault: it.fault,
          isStopping: it.isStopped,
          cancel: () {
            _theirs.stop(it);
            unawaited(
              it.ended.whenComplete(() {
                _close();
                if (isNew) unawaited(_theirs.drop(one));
              }),
            );
          },
          tryAgain: () => _again(one, to, isChosen: isChosen, isNew: isNew),
          signIn: () {
            leave();
            _toSignIn(one.hospital);
          },
          close: leave,
        ),
      ),
    );
    final page = _here;
    unawaited(_take(it, to, isChosen: isChosen, isThere: () => page?.isActive ?? false));
  }

  void _again(Connection one, Profile? to, {required bool isChosen, required bool isNew}) {
    final now = _theirs.still(one);
    if (now != null) return _get(now, to, isChosen: isChosen, isNew: isNew);
    // It was let go of, as the hospital's no to its key
    _close();
    _toSignIn(one.hospital);
  }

  bool _isShown(Profile one) => _theirs.people.isNotEmpty && Frame.whose(_theirs.people, _last).person == one.person;

  Future<void> _take(Getting it, Profile? to, {required bool isChosen, required bool Function() isThere}) async {
    try {
      final came = await it.ended;
      if (came == null || !await _theirs.untilOpen()) return;
      if (to != null) return await _give(it, came, to, isChosen: isChosen, opens: isThere());
      final one = _theirs.still(it.connection); // (with the name, which came with the records)
      if (one == null || it.isStopped) return await _theirs.refuse(it, came);
      if (_opening.stage is! Welcome) {
        return await _askWhose(
          one,
          (to) => unawaited(_give(it, came, to, isChosen: true, opens: true)),
          leave: () => _theirs.refuse(it, came),
        );
      }
      final made = await _first(one);
      if (made == null) {
        await _theirs.refuse(it, came);
        await _theirs.drop(one);
        _close();
        return;
      }
      await _theirs.belongs(one, made);
      await _give(it, came, made, isChosen: true, opens: true);
    } catch (e, stack) {
      logBroke('going on with what came from a hospital', e, stack);
      _close();
      await _say(brokeSaid);
    }
  }

  /// To the page of what came, in the place of this one. Where the person went on to something else, a line on the tabs of whom
  /// it's for leads to it.
  Future<void> _give(Getting it, Fetched came, Profile to, {required bool isChosen, required bool opens}) async {
    final import = await _theirs.give(it, came, to, isChosen: isChosen);
    if (import == null) return; // its page says why
    if (!opens) return;
    if (_pages.top.value case final top? when top != _here) return;
    _close();
    _showPerson(import.profile);
    _openImport(import);
  }

  void _showPerson(Profile profile) {
    if (_isShown(profile)) return;
    _place.forAnother();
    _last.choose(profile.id);
  }

  // the hospitals there are

  /// The only one's page, or all of them.
  void openFromToday(Profile profile, {required void Function(AddWay way) other}) => switch (_theirs.of(profile)) {
    [] => null,
    [final only] => openOne(profile, only),
    _ => openAll(profile, other: other),
  };

  void openAll(Profile profile, {required void Function(AddWay way) other}) => unawaited(
    RecordPage.push(
      _navigator.context,
      profile: profile,
      page: (profile) => ListenableBuilder(
        listenable: _theirs,
        builder: (_, _) {
          final all = _theirs.of(profile);
          return HospitalsPage(
            all,
            profile: profile,
            now: _theirs.now(),
            updates: _theirs.updates,
            open: (one) => openOne(profile, all.firstWhere((it) => it.connection == one)),
            find: () => find(other: other),
          );
        },
      ),
    ),
  );

  void openOne(Profile profile, AtHospital it) {
    var last = it;
    unawaited(
      RecordPage.push(
        _navigator.context,
        profile: profile,
        page: (profile) => ListenableBuilder(
          listenable: _theirs,
          builder: (context, _) {
            final which = last.connection;
            last =
                _theirs
                    .of(profile)
                    .where(
                      (it) =>
                          it.connection.hospital.server == which.hospital.server &&
                          it.connection.patient == which.patient,
                    )
                    .firstOrNull ??
                last;
            final one = last.connection;
            return HospitalPage(
              last,
              profile: profile,
              now: _theirs.now(),
              updates: _theirs.updates,
              refused: one.refused,
              update: () => one.lastGood == null ? _get(one, profile) : unawaited(_update(one, profile)),
              signIn: () => _toSignIn(one.hospital),
              disconnect: () => unawaited(_disconnect(context, one)),
            );
          },
        ),
      ),
    );
  }

  Future<void> _disconnect(BuildContext context, Connection one) async {
    final route = ModalRoute.of(context)!;
    try {
      await _theirs.disconnect(one);
    } on HospitalFault catch (e) {
      return _say(e.said);
    }
    if (route.isActive) OpenPages.close(_navigator, route);
  }

  /// "Update": the hospital's page stays, and what came opens over it, if it's still what's looked at.
  Future<void> _update(Connection one, Profile profile) async {
    if (_theirs.waiting(one) case final import?) return _openImport(import);
    final at = _pages.top.value, it = _theirs.get(one), came = await it?.ended;
    if (it == null || came == null) return;
    final import = await _theirs.give(it, came, profile, isChosen: false);
    if (import != null && at != null && _pages.top.value == at) _openImport(import);
  }
}
