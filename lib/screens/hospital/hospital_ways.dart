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
    var isLeft = false;
    _push(
      SignInPage(
        hospital,
        signIn: (isBack) => _signIn(hospital, isBack, () => isLeft),
        left: () {
          isLeft = true;
          _theirs.leaveSigningIn();
        },
        updates: _theirs.updates,
      ),
    );
  }

  Future<bool> _signIn(Hospital hospital, VoidCallback isBack, bool Function() isLeft) async {
    final one = await _theirs.connect(hospital, isBack: isBack);
    if (one == null) return false;
    // With the app locked meanwhile it goes on once it's open
    if (!isLeft() && !await _theirs.untilOpen()) return true;
    if (isLeft()) {
      if (_theirs.whose(one) == null) await _theirs.drop(one);
      return true;
    }
    await _goOn(one);
    return true;
  }

  Future<void> _goOn(Connection one) async {
    final to = _theirs.whose(one);
    if (to != null && _theirs.isDone(one)) return _sayDone(one.hospital, to);
    if (to != null) return _get(one, to, isNew: one.lastGood == null);
    // On the first page there's nobody yet, and where the hospital hasn't said who it is, it does with the records
    if (_opening.stage is Welcome || one.name.isEmpty) return _get(one, null, isNew: true);
    await _askWhose(one, (to) => _get(one, to, isChosen: true, isNew: true, isSomebodyNew: to == null));
  }

  Future<void> _sayDone(Hospital hospital, Profile to) async {
    _close();
    await _say(alreadyHereSaid(hospital, ownerSaid(to, only: _theirs.people.length == 1)));
  }

  Future<void> _say(String said) => openDialog<void>(
    _navigator.context,
    settings: OpenPages.told,
    builder: (_) => Notice(about: Text(said)),
  );

  // whose

  /// Goes on with the person who shows if it's surely them, or else with whom somebody chooses; null: somebody new, who is
  /// made once the records are there. [leave]: also lets go of what came already.
  Future<void> _askWhose(Connection one, void Function(Profile? to) goOn, {Future<void> Function()? leave}) async {
    final shown = Frame.whose(_theirs.people, _last);
    final isShown = await _theirs.isSurely(one, shown), same = await _theirs.same(one);
    if (!await _theirs.untilOpen()) return;
    var isAnswered = false;
    Future<void> leaves() async {
      if (isAnswered) return;
      isAnswered = true;
      _close();
      await leave?.call();
      await _theirs.drop(one);
    }

    Future<void> chosen(Profile? to) async {
      if (isAnswered) return;
      isAnswered = true;
      if (to != null && _theirs.hasDone(to, one)) {
        await leave?.call();
        await _theirs.drop(one);
        return _sayDone(one.hospital, to);
      }
      if (to != null) await _theirs.belongs(one, to);
      goOn(to);
    }

    final now = _theirs.people;
    if (isShown && now.any((it) => it.person == shown.person)) return chosen(shown);
    final fits = now.where((it) => same.any((one) => one.person == it.person));
    _show(
      WhosePage(
        hospital: one.hospital,
        name: one.name,
        born: one.born,
        people: now,
        same: fits.where((it) => it.person == shown.person).firstOrNull ?? fits.firstOrNull,
        add: () => unawaited(chosen(null)),
        choose: (to) => unawaited(chosen(to)),
        leave: () => unawaited(leaves()),
      ),
    );
  }

  /// Somebody new, by the [first] name the hospital has. Where there's none, or it isn't taken, as somebody of that name is here
  /// already, another is asked for. null: nobody, after all.
  Future<Profile?> _make(String first) async {
    String? refused;
    final onces = <String, String>{};
    Future<Profile?> add(String name) => _opening.addProfile(name, once: onces[name] ??= Meds.newOnce());
    if (first.isNotEmpty) {
      try {
        if (await add(first) case final made?) return made;
        refused = busySaid;
      } on EngineRefused catch (e) {
        refused = e.said;
      } on EngineFailed catch (e) {
        refused = e.said;
      }
    }
    return _askName(add, refused: refused);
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

  /// Fetches them for this person; null: for [isSomebodyNew], or whose they are is still to be asked. Until the engine has them,
  /// Cancel leaves nothing of them, nor of a connection that [isNew].
  void _get(Connection one, Profile? to, {bool isChosen = false, bool isNew = false, bool isSomebodyNew = false}) {
    if (_theirs.waiting(one) case final import?) {
      _close();
      _showPerson(import.profile);
      return _openImport(import);
    }
    final it = _theirs.get(one);
    if (it == null) return _close(); // it's being updated, and the hospital's page says so
    void again() {
      final now = _theirs.still(one);
      if (now != null) {
        return _get(now, to, isChosen: isChosen, isNew: isNew, isSomebodyNew: isSomebodyNew);
      }
      // It was let go of, as the hospital's no to its key
      _close();
      _toSignIn(one.hospital);
    }

    _showGetting(it, to, isNew: isNew, tryAgain: again);
    unawaited(_take(it, to, isChosen: isChosen, isNew: isNew, isSomebodyNew: isSomebodyNew));
  }

  /// The page of a fetch, until the engine has what came, or why it hasn't.
  void _showGetting(Getting it, Profile? to, {required bool isNew, required VoidCallback tryAgain}) {
    final one = it.connection, name = to?.name ?? _theirs.still(one)?.name ?? one.name;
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
          name: name,
          isTheirs: isTheirs,
          came: it.came,
          fault: it.fault,
          isStopping: it.isStopped,
          cancel: it.isHeld
              ? null
              : () {
                  _theirs.stop(it);
                  unawaited(
                    it.ended.whenComplete(() {
                      _close();
                      if (isNew) unawaited(_theirs.drop(one));
                    }),
                  );
                },
          tryAgain: tryAgain,
          signIn: () {
            leave();
            _toSignIn(one.hospital);
          },
          close: leave,
        ),
      ),
    );
  }

  bool _isShown(Profile one) => _theirs.people.isNotEmpty && Frame.whose(_theirs.people, _last).person == one.person;

  Future<void> _take(
    Getting it,
    Profile? to, {
    required bool isChosen,
    required bool isNew,
    required bool isSomebodyNew,
  }) async {
    final page = _here!;
    try {
      final came = await it.ended;
      if (came == null || !await _theirs.untilOpen()) return;
      if (to != null) return await _give(it, came, to, page, isChosen: isChosen);
      final one = _theirs.still(it.connection); // (with the name, which came with the records)
      if (one == null || it.isStopped) return await _theirs.refuse(it, came);
      if (isSomebodyNew || _opening.stage is Welcome) return await _giveNew(it, came, one, page);
      await _askWhose(one, (to) {
        // Its page again, for why it didn't work, and Cancel
        _showGetting(
          it,
          to,
          isNew: isNew,
          tryAgain: () {
            final now = _theirs.still(one);
            now == null ? _close() : _get(now, to, isChosen: true, isNew: isNew, isSomebodyNew: to == null);
          },
        );
        unawaited(to == null ? _giveNew(it, came, one, _here!) : _give(it, came, to, _here!, isChosen: true));
      }, leave: () => _theirs.refuse(it, came));
    } catch (e, stack) {
      await _broke(e, stack, it);
    }
  }

  Future<void> _broke(Object error, StackTrace stack, Getting it) async {
    logBroke('going on with what came from a hospital', error, stack);
    _theirs.stop(it);
    if (await it.ended case final came?) await _theirs.refuse(it, came);
    _close();
    await _say(brokeSaid);
  }

  /// Makes the person first. It can't be cancelled just then, or somebody without records would be left.
  Future<void> _giveNew(Getting it, Fetched came, Connection one, Route<void> page) async {
    try {
      if (_opening.stage is Home && !await _theirs.untilTaken(it)) return await _theirs.refuse(it, came);
      it.isHeld = true;
      final made = _opening.stage is Welcome ? await _first(one) : await _make(firstNameOf(one.name));
      if (made == null) {
        _closeOnly(page);
        await _theirs.refuse(it, came);
        return await _theirs.drop(one);
      }
      await _theirs.belongs(one, made);
      it.isHeld = false;
      var now = page;
      if (page.isActive && _pages.top.value == page) {
        // It's theirs from here on, also where something goes wrong
        void again() => switch (_theirs.still(one)) {
          final still? => _get(still, made, isChosen: true, isNew: true),
          null => _close(),
        };
        _showGetting(it, made, isNew: true, tryAgain: again);
        now = _here!;
      }
      await _give(it, came, made, now, isChosen: true);
    } catch (e, stack) {
      await _broke(e, stack, it);
    }
  }

  /// Only this one of the pages, where something else may have opened over it, which stays.
  void _closeOnly(Route<void> page) {
    _routes.remove(page);
    if (page.isActive) _navigator.removeRoute(page);
  }

  /// To the page of what came, in the place of its own [page]. Where the person went on to something else, or something opened
  /// over it, a line on the tabs of whom it's for leads there.
  Future<void> _give(Getting it, Fetched came, Profile to, Route<void> page, {required bool isChosen}) async {
    final import = await _theirs.give(it, came, to, isChosen: isChosen);
    if (import == null || !page.isActive) return; // its page says why
    final isSeen = _pages.top.value == page;
    _closeOnly(page);
    if (!isSeen) return;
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
              signIn: () {
                // (signing in may make it somebody else's, or nobody's)
                if (!one.hasRecords) OpenPages.close(_navigator, ModalRoute.of(context)!);
                _toSignIn(one.hospital);
              },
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
