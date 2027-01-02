import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:path_provider/path_provider.dart';
import 'package:serious_python/bridge.dart';

import 'adding.dart';
import 'changes.dart';
import 'document_copy.dart';
import 'documents.dart';
import 'engine/bridge.dart';
import 'engine/engine.dart';
import 'example.dart';
import 'export.dart';
import 'hospital/connection.dart';
import 'hospital/phone_side.dart';
import 'hospital/their_hospitals.dart';
import 'hospital/updating.dart';
import 'hospitals.dart';
import 'intake.dart';
import 'last_profile.dart';
import 'lock/lock.dart';
import 'lock/lock_screen.dart';
import 'log.dart';
import 'look.dart';
import 'more.dart';
import 'opening.dart';
import 'person_colours.dart';
import 'phone/page_camera.dart';
import 'phone/phone.dart';
import 'reminders.dart';
import 'scanning.dart';
import 'screens/about_screen.dart';
import 'screens/adding/add_sheet.dart' show AddWay;
import 'screens/adding/added_files.dart';
import 'screens/adding/adding_around.dart';
import 'screens/adding/lines.dart';
import 'screens/adding/page_photo.dart' show forgetPhotos;
import 'screens/backup_screen.dart';
import 'screens/couldnt_open_screen.dart';
import 'screens/documents/documents_page.dart';
import 'screens/doses_around.dart';
import 'screens/frame.dart';
import 'screens/hospital/hospital_line.dart';
import 'screens/hospital/hospital_ways.dart';
import 'screens/labs/labs_screen.dart';
import 'screens/made_up.dart';
import 'screens/meds/meds_screen.dart';
import 'screens/more/also.dart';
import 'screens/more/export_page.dart';
import 'screens/more/profile_page.dart' show ProfileWays;
import 'screens/more_screen.dart';
import 'screens/no_key_screen.dart';
import 'screens/over.dart';
import 'screens/today_screen.dart';
import 'screens/page.dart';
import 'screens/question.dart';
import 'screens/records_around.dart';
import 'screens/records_screen.dart';
import 'screens/replace_page.dart';
import 'screens/restore_screen.dart';
import 'screens/timeline/timeline_screen.dart';
import 'screens/typing/type_form.dart' show TypeKit;
import 'screens/typing/type_sheet.dart' show TypeKind;
import 'screens/welcome_screen.dart';
import 'told.dart';
import 'typing.dart' show TypingNote;

/// How Android's side names what it copies of a picked file, in the cache, until all of it is there (PhoneFiles.kt).
const pickedPart = 'sanguity-picked';

void main() async {
  if (kReleaseMode) logAllThatBreaks(); // else Flutter's own words help who builds it
  WidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();
  final folder = await _path(getApplicationSupportDirectory), cache = await _path(getTemporaryDirectory);
  final lock = Lock(PhoneAsker(), phone.sinceStart, File('$folder/lock.json'));
  runApp(
    SanguityApp(
      open: () => saysReady(openEngine()),
      phone: phone,
      lock: lock,
      folder: folder,
      cache: cache,
      newProcess: _noPythonYet(),
    ),
  );
}

/// Where a folder of the app's own is. Without its main one the app still opens, and says what's wrong: the lock then goes
/// by its usual minute.
Future<String> _path(Future<Directory> Function() folder) async {
  try {
    return (await folder()).path;
  } catch (_) {
    return ''; // its words may hold a path
  }
}

bool _noPythonYet() {
  try {
    return !DartBridge.instance.isPythonInitialized;
  } catch (_) {
    return false; // the engine won't open either, and says so
  }
}

/// All the app ever logs of what it does, but for what goes wrong (log.dart); the tests on simulated phones wait for it.
Engine saysReady(Engine engine) {
  engine.ready.then((_) => debugPrint('sanguity: ready'), onError: (_) {});
  return engine;
}

class SanguityApp extends StatefulWidget {
  const SanguityApp({
    super.key,
    required this.open,
    required this.phone,
    required this.lock,
    required this.folder,
    required this.cache,
    this.newProcess = false,
    this.reminders = const RealReminderPhone(),
    this.now = DateTime.now,
    this.mostToAdd = 2 << 30,
    this.camera = RealPageCamera.new,
    this.connections = connectionsOf,
    this.updates = updatesRecords,
  });

  /// Called once, and again for each new try; the engine is closed first, and with the app's screen.
  final Engine Function() open;
  final Phone phone;

  /// In front of everything, and not started yet. The records are opened behind it meanwhile, so that they're there once
  /// it's open.
  final Lock lock;

  /// The app's own folder on the phone.
  final String folder;

  /// Another of its own, which no phone puts in a backup; the phone may empty it.
  final String cache;

  /// Whether no Python runs yet in the app's process: no engine reads a file then, and none was picked. Android can close
  /// the screen and keep the process.
  final bool newProcess;

  /// What shows the reminders.
  final ReminderPhone reminders;

  /// What the app's own page for scanning takes its photos with, a new one each time.
  final PageCamera Function() camera;

  /// The connections to hospitals, given the list of those and a folder that no phone puts in a backup.
  final Connections Function(Hospitals list, Directory cache) connections;

  /// Whether records are fetched from a hospital again once they're here.
  final bool updates;

  static Connections connectionsOf(Hospitals list, Directory cache) =>
      Connections(const RealHospitalPhone(), list, cache: cache);

  /// The phone's clock.
  final DateTime Function() now;

  /// How many bytes of files may be added at once: 2 GB, until the engine says what it takes.
  final int mostToAdd;

  @override
  State<SanguityApp> createState() => _SanguityAppState();
}

class _SanguityAppState extends State<SanguityApp> {
  late final _opening = Opening(
    widget.open,
    widget.phone,
    widget.lock,
    Example(widget.folder, widget.now),
    broughtBack: () {
      _forget(); // of what was there, where a backup took its place
      return Future.wait([_reminders.clear(), _hospitals.endAll()]);
    },
    mayBring: (may) => _hospitals.mayBring(may),
  );
  late final _startOwn = StartOwn(_opening, _say);
  late final _adding = Adding(widget.phone, widget.lock, _opening, folder: widget.folder, most: widget.mostToAdd);
  late final _last = LastProfile(File('${widget.folder}/profile.json'));
  late final _colours = PersonColours(File('${widget.folder}/colours.json'));
  late final Reminders _reminders;
  late final Changes _changes;
  late final Intake _intake;
  late final _typing = TypingNote(File('${widget.folder}/typing.json'));
  late final Scanning _scanning;
  final _hospitalList = Hospitals();
  late final TheirHospitals _hospitals;
  late final _hospitalWays = HospitalWays(
    _hospitals,
    _hospitalList,
    _opening,
    _pages,
    _place,
    _last,
    openImport: _openImport,
  );
  final _addingAround = GlobalKey<AddingAroundState>();
  final _around = <int, GlobalKey<RecordsAroundState>>{}; // each person's own, so that nothing of one is another's
  final _place = Place();
  final _pages = OpenPages();
  final _told = <int, ToldList>{}; // by person
  bool _backupAsked = false;
  bool _copyIsDone = false; // the file to bring back was tried from here, and the engine doesn't read it any more

  @override
  void initState() {
    super.initState();
    // Left by a run that ended, or by a screen that Android closed. Here, as some screens come without the engine's start,
    // which deletes it too. The engine may still be reading it for that screen: its restore then ends as it would or is
    // refused, and the records that are here stay as they were
    _deleteCopy();
    // In a process that's new only: in one that was kept, an earlier screen's can still be on its way
    if (widget.newProcess) _deleteParts();
    _adding.begin();
    DocumentCopy.deleteLeft(widget.folder);
    Export.deleteLeft(widget.folder);
    _opening.addListener(_closePages);
    widget.lock.addListener(_locks);
    // After the opening, both: as the app comes back, that hands the time zone over first
    _reminders = Reminders(widget.reminders);
    // (a record put right can end a medication, and an import or its undo brings or takes some)
    _changes = Changes(widget.now)..addListener(_reminders.changed);
    _scanning = Scanning(widget.phone, _changes, folder: widget.folder, cache: widget.cache)..begin();
    _intake = Intake(
      _adding,
      _opening,
      widget.lock,
      _changes,
      File('${widget.folder}/reading.json'),
      isNewProcess: widget.newProcess,
    );
    _hospitals = TheirHospitals(
      widget.connections(_hospitalList, Directory(widget.cache)),
      _opening,
      _intake,
      widget.lock,
      _changes,
      File('${widget.folder}/hospitals-ending'),
      now: widget.now,
      updates: widget.updates,
    )..begin();
    _intake.begin();
    _opening
      ..addListener(_dropLeftCopy)
      ..addListener(_remind)
      ..onZone = _changes.zoned
      ..begin();
    _reminders.addListener(_openTapped);
    _scanning.addListener(_openTapped);
    widget.lock.addListener(_openTapped);
  }

  /// The page of what's being added, over the tabs; they can come with the next frame only, as the first person is there.
  void _openImport(OneImport one) => WidgetsBinding.instance
    ..addPostFrameCallback((_) => _addingAround.currentState?.open(one))
    ..ensureVisualUpdate();

  /// To the list of hospitals, and from there to another way of adding something.
  void _findHospital() => _hospitalWays.find(other: _addAnotherWay);
  void _addAnotherWay(AddWay way) => unawaited(_addingAround.currentState?.add(way));

  bool _wasOpen = false; // the lock

  /// Once it isn't open the engine drops the pages of documents it keeps in memory; the screens do so with their own.
  void _locks() {
    final isOpen = widget.lock.state == LockState.open;
    // (an engine that failed keeps none)
    if (_wasOpen && !isOpen) {
      unawaited(_opening.engine?.forget().catchError((_) {}));
      forgetPhotos();
    }
    // (the phone hides it itself as the app leaves the screen, and only this shows it again)
    if (widget.phone.scansItself && _wasOpen != isOpen) {
      unawaited(widget.phone.hideScan(hidden: !isOpen).catchError((_) {}));
    }
    _wasOpen = isOpen;
  }

  /// The reminders are the open records'. Where there are none they go; where they only can't be opened they stay. A tap
  /// waits for what's still to be decided, and an iPhone's key that can't be read yet; else it opens nothing any more, as
  /// these may be other records by the time they open.
  void _remind() {
    switch (_opening.stage) {
      case Home(isExample: true): // nobody is reminded of what's made up
        _reminders.closed();
      case Home():
        _reminders.opened(_opening.engine!);
      case Welcome():
        _reminders.closed();
        unawaited(_reminders.clear());
      case StillOpening() || MakingUp() || NoKey() || KeyUnread() || CouldntOpen():
        _reminders.closed();
    }
    unawaited(_openTapped());
  }

  Engine? _saidDamaged; // the one that was open as that was said

  /// That some records can't be read, once for each opening. Today says so itself, so this is for where a tap on a
  /// reminder led past it.
  void _sayDamaged() {
    if (_opening.stage case Home(:final damaged?) when _saidDamaged != _opening.engine) {
      if (_place.spot == FrameTab.today) return;
      _saidDamaged = _opening.engine;
      unawaited(
        openDialog<void>(
          _pages.navigator!.context,
          settings: OpenPages.told,
          builder: (context) => Notice(about: Text(damaged), does: saveWhatCanSaid, then: () => _saveWhatCan(context)),
        ),
      );
    }
  }

  bool _tapWaited = false; // for the phone's own scanner

  /// A reminder was tapped: once the records are open and unlocked, the Medications of whose dose it is, or Backups. The
  /// number counts only if these records have it.
  Future<void> _openTapped() async {
    final tap = _reminders.tap;
    if (tap == null) return;
    switch (_opening.stage) {
      case Welcome() || MakingUp() || NoKey() || CouldntOpen():
        return _reminders.dropTap();
      case StillOpening() || KeyUnread():
        return;
      case Home():
        if (widget.lock.state != LockState.open) return;
    }
    if (_scanning.inScanner) {
      _tapWaited = true; // it lies over the app, and what's on it is only there once it's closed
      return;
    }
    // Its page is closed now, which would have said this
    final failed = _tapWaited ? _scanning.scannerFailed : null;
    _tapWaited = false;
    _reminders.dropTap();
    if (_isExample) return _askToStart(); // it's of records that are gone
    if (!_has(tap) || !await _pages.closeAll() || !mounted || !_has(tap)) return;
    if (tap.profile case final id?) {
      if (_opening.stage case Home(:final profiles)) {
        if (Frame.whose(profiles, _last).id != id) _place.forAnother();
        _last.choose(id);
        final dose = (at: tap.at ?? widget.now(), isExact: tap.at != null);
        _place.showDose(profiles.firstWhere((profile) => profile.id == id), dose);
      }
    } else {
      _place.openSettings(MorePage.backups);
    }
    if (failed != null) unawaited(_say(failed));
    _sayDamaged();
  }

  bool _has(Tap tap) => switch (_opening.stage) {
    Home(:final profiles) => tap.profile == null || profiles.any((profile) => profile.id == tap.profile),
    _ => false,
  };

  bool get _isExample => switch (_opening.stage) {
    Home(:final isExample) => isExample,
    _ => false,
  };

  bool _asksToStart = false;

  /// In the place of whatever adds to the made-up records or saves them, of units, and of being reminded.
  Future<void> _askToStart() async {
    if (_asksToStart) return; // a second tap, before the first one's sheet is there
    _asksToStart = true;
    final starts = await askToStart(_pages.navigator!.context, widget.lock);
    _asksToStart = false;
    if (starts && mounted) await _startOwn.go();
  }

  List<Profile> _people = const []; // as last told
  bool _wereExample = false; // and they the made-up ones
  bool _areOpen = false; // their records

  /// What's open over the tabs goes with the person it's about, or once the records close.
  void _closePages() {
    final before = _people, wereOpen = _areOpen, wereExample = _wereExample, stage = _opening.stage;
    _wereExample = _isExample;
    _areOpen = stage is Home;
    if (stage is Home) {
      _people = stage.profiles;
      _colours.keep([for (final profile in _people) profile.id]);
    }
    if (stage is Welcome) _people = const [];
    if (before.isEmpty) return;
    final there = {for (final profile in _people) profile.person}, shown = Frame.whose(before, _last);
    final maybeSaved = _typing.mayBeSaved || _pages.mayBeSaved, scanMayBe = _scanning.mayBeSaved;
    final lost = wereOpen && _pages.keepOnly(_areOpen ? _people : const [], before: before, whose: shown);
    _told.removeWhere((person, _) => !there.contains(person));
    if (!before.any((profile) => there.contains(profile.person))) {
      _last.forget();
      _place.startAfresh();
    } else if (!there.contains(shown.person)) {
      _last.forget(); // they start with the next one, where nothing is as the one that's gone left it
      _place.startAfresh();
    }
    if (lost && !wereExample) _sayLost(maybeSaved: maybeSaved, scanMayBe: scanMayBe);
  }

  /// Whose tabs show, and where in them the person is.
  void _forget() {
    _last.forget();
    _place.startAfresh();
    _intake.forget();
    _typing.forget();
  }

  void _sayLost({required bool maybeSaved, required bool scanMayBe}) {
    final scanned = _scanning.hasPages;
    if (scanned) _scanning.saidNotSaved();
    final (what, how) = scanned && scanMayBe
        ? (
            'The pages you scanned may not have been saved',
            "Their page had to close. Look in Records, under Papers: if they aren't there, scan the paper again.",
          )
        : scanned
        ? ("The pages you scanned weren't saved", 'Their page had to close. If you still need them, scan them again.')
        : maybeSaved
        ? (
            'What you typed may not have been saved',
            "The page you typed it on had to close while it was being saved. Look whether it's there before you type it "
                'again.',
          )
        : (
            "What you typed wasn't saved",
            'The page you typed it on had to close. If you still need it, type it again.',
          );
    unawaited(
      openDialog<void>(
        _pages.navigator!.context,
        builder: (_) => Notice(title: what, about: Text(how)),
      ),
    );
  }

  @override
  void dispose() {
    _hospitals.dispose();
    _intake.dispose();
    _scanning.dispose();
    widget.lock
      ..removeListener(_locks)
      ..removeListener(_openTapped);
    _adding.dispose();
    _reminders.dispose();
    _opening.dispose();
    _changes.dispose();
    _place.dispose();
    _startOwn.dispose();
    _last.dispose();
    _colours.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Sanguity',
    navigatorObservers: [_pages],
    theme: _light,
    darkTheme: _dark,
    builder: (context, child) => AnnotatedRegion(
      value: Look.of(context).bars,
      child: LockCover(
        lock: widget.lock,
        child: WaysOn(
          save: _saveWhatCan,
          bringBack: () => unawaited(_replace(isDamaged: true)),
          child: PersonColoursScope(
            _colours,
            child: MadeUpAround(
              opening: _opening,
              start: _startOwn,
              child: SwipeAsks(pages: _pages, child: child!),
            ),
          ),
        ),
      ),
    ),
    home: ListenableBuilder(
      listenable: _opening,
      builder: (context, _) => KeyedSubtree(key: _keyOf(_opening.stage), child: _screen(context, _opening.stage)),
    ),
  );

  late final _light = Look.light.theme, _dark = Look.dark.theme;

  /// Another key is another page to a screen reader, and is said. Home stays the same one when the engine says anew what's
  /// there, with what goes on in it.
  static Key _keyOf(Stage stage) => ValueKey(switch (stage) {
    CouldntOpen(:final said) => said,
    _ => stage.runtimeType,
  });

  Widget _screen(BuildContext context, Stage stage) => switch (stage) {
    StillOpening() => const StepPage(
      title: 'Opening your records…',
      hasBack: false,
      children: [Center(child: CircularProgressIndicator())],
    ),
    MakingUp() => const StepPage(
      title: 'Making up some records…',
      hasBack: false,
      children: [Center(child: CircularProgressIndicator())],
    ),
    Welcome(:final said) => WelcomeScreen(
      start: _opening.start,
      lookAround: () => unawaited(_opening.lookAround()),
      useBackup: () => _useBackup(context),
      findHospital: _hospitals.isThere ? (otherWay) => _hospitalWays.find(other: (_) => otherWay()) : null,
      said: said,
    ),
    Home(:final profiles, :final kept, :final isExample) => BackupScreen(
      engine: _opening.engine!,
      phone: widget.phone,
      lock: widget.lock,
      folder: widget.folder,
      cache: widget.cache,
      changed: _intake.brought,
      bringBack: () => unawaited(_replace()),
      home: (backup) => AddingAround(
        key: _addingAround,
        intake: _intake,
        pages: _pages,
        place: _place,
        last: _last,
        profiles: profiles,
        addProfile: _opening.addProfile,
        typing: (openMed) => TypeKit(
          engine: _opening.engine!,
          lock: widget.lock,
          changes: _changes,
          note: _typing,
          intake: _intake,
          openMed: openMed,
        ),
        scanning: _scanning,
        startScan: (profile) => _scanning.start(_opening.engine!, profile),
        recordsOf: (profile) => _around[profile.person]?.currentState,
        bringBack: () => unawaited(_replace()),
        phone: widget.phone,
        camera: widget.camera,
        lock: widget.lock,
        now: widget.now,
        instead: isExample ? _askToStart : null,
        findHospital: _hospitals.isThere && !isExample ? _findHospital : null,
        child: Builder(
          builder: (context) => Frame(
            place: _place,
            now: widget.now,
            last: _last,
            profiles: profiles,
            lock: widget.lock,
            add: () => unawaited(AddingAround.of(context).add()),
            addPerson: () => unawaited(AddingAround.of(context).addPerson()),
            instead: isExample ? () => unawaited(_askToStart()) : null,
            openHospitals: _hospitals.isThere && !isExample
                ? (profile) => _hospitalWays.openAll(profile, other: _addAnotherWay)
                : null,
            openTheirs: (page, profile) => _around[profile.person]?.currentState?.openTheirs(page),
            around: (profile, parts) => RecordsAround(
              key: _around.putIfAbsent(profile.person, GlobalKey.new),
              engine: _opening.engine!,
              profile: profile,
              place: _place,
              lock: widget.lock,
              changes: _changes,
              intake: _intake,
              phone: widget.phone,
              folder: widget.folder,
              told: _toldOf(profile),
              ways: ProfileWays(
                renamed: () => unawaited(_opening.lookAgain()),
                addPerson: () => unawaited(AddingAround.of(context).addPerson()),
                remove: _removePerson,
                say: (said) {
                  if (mounted) unawaited(_say(said));
                },
                toBackups: () => unawaited(_openBackups()),
                instead: isExample ? () => unawaited(_askToStart()) : null,
              ),
              child: DosesAround(
                engine: _opening.engine!,
                profile: profile,
                changes: _changes,
                reminders: _reminders,
                told: _toldOf(profile),
                child: AddingLines(intake: _intake, profile: profile, child: parts),
              ),
            ),
            screen: (spot, profile) => switch (spot) {
              FrameTab.today => ListenableBuilder(
                listenable: _hospitals,
                builder: (context, _) => TodayScreen(
                  engine: _opening.engine!,
                  profile: profile,
                  place: _place,
                  lock: widget.lock,
                  changes: _changes,
                  phone: widget.phone,
                  told: _toldOf(profile),
                  reminders: _reminders,
                  kept: kept,
                  asksForBackup: !isExample,
                  openAdded: (news) => RecordsAround.of(context).openAdded(context, import: news.import),
                  add: (way) => unawaited(AddingAround.of(context).add(way)),
                  findHospital: _hospitals.isThere && !isExample ? _findHospital : null,
                  under: switch (_hospitals.of(profile)) {
                    [] => null,
                    final all => HospitalLine(
                      all,
                      now: widget.now(),
                      updates: widget.updates,
                      open: () => _hospitalWays.openFromToday(profile, other: _addAnotherWay),
                    ),
                  },
                  hospitalsEnded: _hospitals.hasEnded,
                  pulled: () => unawaited(_hospitals.pulled(profile)),
                  now: widget.now,
                ),
              ),
              FrameTab.records => RecordsScreen(
                place: _place,
                more: More(_opening.engine!, profile.id),
                lock: widget.lock,
                changes: _changes,
              ),
              RecordsPage.meds => MedsScreen(
                profile: profile,
                changes: _changes,
                told: _toldOf(profile),
                reminders: _reminders,
                place: _place,
                add: () => AddingAround.of(context).type(TypeKind.med),
                change: AddingAround.of(context).changeMed,
                take: AddingAround.of(context).takeMed,
              ),
              RecordsPage.labs => LabsScreen(
                engine: _opening.engine!,
                profile: profile,
                place: _place,
                lock: widget.lock,
                changes: _changes,
                phone: widget.phone,
              ),
              RecordsPage.timeline => TimelineScreen(place: _place, lock: widget.lock, changes: _changes),
              RecordsPage.documents => DocumentsPage(
                place: _place,
                documents: Documents(_opening.engine!, profile.id),
                lock: widget.lock,
                changes: _changes,
                add: () => unawaited(AddingAround.of(context).add()),
              ),
              RecordsPage.alsoSaved => AlsoPage(
                more: More(_opening.engine!, profile.id),
                lock: widget.lock,
                changes: _changes,
                place: _place,
              ),
              final MorePage page => MoreScreen(
                page,
                lock: widget.lock,
                added: AddedFiles(
                  engine: _opening.engine!,
                  profile: profile,
                  lock: widget.lock,
                  changes: _changes,
                  intake: _intake,
                  fromHospital: (it) => _hospitals.nameOf(profile, it),
                ),
                backup: backup,
                about: AboutScreen(phone: widget.phone, engine: _opening.engine!.version),
              ),
            },
          ),
        ),
      ),
    ),
    NoKey() => NoKeyScreen(useBackup: () => _useBackup(context, instead: true)),
    KeyUnread() => CouldntOpenScreen(said: keyUnreadSaid, tryAgain: _opening.tryAgain),
    CouldntOpen(:final said, :final takesBackup, :final damaged) => CouldntOpenScreen(
      said: [said],
      tryAgain: _opening.tryAgain,
      useBackup: takesBackup ? () => _useBackup(context, instead: true) : null,
      bringBack: damaged ? () => unawaited(_replace()) : null,
    ),
  };

  Future<void> _openBackups() async {
    if (_isExample) return _askToStart();
    if (await _pages.closeAll()) _place.openSettings(MorePage.backups);
  }

  /// Removes them, and says so, or what the engine does of it, over whatever is there
  /// then: the next person, or the first opening.
  Future<void> _removePerson(Profile profile, String name) async {
    final said = await _opening.removeProfile(profile, name);
    _changes.told();
    if (said != null && mounted) await _say(said);
  }

  /// Over whatever is there.
  Future<void> _say(String said) => openDialog<void>(
    _pages.navigator!.context,
    settings: OpenPages.told,
    builder: (_) => Notice(about: Text(said)),
  );

  /// To the page that saves what can be read, of whomever [context]'s page is about, or else the tabs, or of [of].
  void _saveWhatCan(BuildContext context, {Profile? of}) {
    if (_isExample) return unawaited(_askToStart());
    if (_opening.stage case Home(:final profiles)) {
      final whose = of ?? OpenPages.whose(context) ?? Frame.whose(profiles, _last);
      unawaited(
        RecordPage.push(
          _pages.navigator!.context,
          profile: whose,
          page: (profile) => ExportPage(
            profile: profile,
            more: More(_opening.engine!, profile.id),
            lock: widget.lock,
            phone: widget.phone,
            folder: widget.folder,
          ),
        ),
      );
    }
  }

  bool _asksToReplace = false;

  /// "Bring back a backup": the page that says that all that's here is replaced, and only after its
  /// button and the phone's lock the file. Nothing else in the app replaces records that are there.
  Future<void> _replace({bool isDamaged = false}) async {
    if (_isExample) return _askToStart();
    if (_asksToReplace || _backupAsked) return; // a second tap
    _asksToReplace = true;
    try {
      final people = switch (_opening.stage) {
        Home(:final profiles) => profiles,
        _ => const <Profile>[],
      };
      final sure = await _pages.navigator!.push(
        MaterialPageRoute<bool>(
          builder: (_) => ReplacePage(
            lock: widget.lock,
            people: people,
            isDamaged:
                isDamaged ||
                switch (_opening.stage) {
                  Home(:final damaged) => damaged != null,
                  _ => true,
                },
            save: (context, profile) => _saveWhatCan(context, of: profile),
          ),
        ),
      );
      if (sure != true || !mounted || !await _pages.closeAll() || !mounted) return;
      await _opening.replaceWith(
        (use, look) => _pages.navigator!.push(
          MaterialPageRoute<void>(
            builder: (_) => _restoreScreen(
              (password) => _tries(() => use(password)),
              look: (password) => _tries(() => look(password)),
            ),
          ),
        ),
      );
    } on EngineRefused catch (e) {
      if (mounted) unawaited(_say(e.said));
    } finally {
      _asksToReplace = false;
      if (mounted) _dropLeftCopy();
    }
  }

  RestoreScreen _restoreScreen(
    Future<bool> Function(String? password) useBackup, {
    bool says = false,
    Future<String?> Function(String? password)? look,
  }) => RestoreScreen(
    says: says,
    pickFile: () => widget.phone.pickFile(_copy),
    useBackup: useBackup,
    lock: widget.lock,
    drop: () {
      if (_copyIsDone) _deleteCopy();
    },
    look: look,
  );

  ToldList _toldOf(Profile profile) => _told.putIfAbsent(profile.person, ToldList.new);

  /// The app's copy of the backup picked.
  String get _copy => '${widget.folder}/sanguity/tmp/incoming.sanguity';

  /// "I have a backup", wherever it's offered. [instead]: of records that are on the phone.
  Future<void> _useBackup(BuildContext context, {bool instead = false}) async {
    if (_backupAsked) return; // a second tap, before the first one's screen is there
    _backupAsked = true;
    try {
      if (instead && !await sureToUseBackup(context) || !context.mounted) return;
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => _restoreScreen(_bringBack, says: !instead)));
    } finally {
      _backupAsked = false;
    }
  }

  Future<bool> _bringBack(String? password) {
    // Now, as the app may end at any moment from here on. No records are open, so nobody misses it if they stay
    _forget();
    return _tries(() => _opening.useBackup(password));
  }

  /// Whatever has the engine read the copy: [use] comes to false or null where it didn't.
  Future<T> _tries<T>(Future<T> Function() use) async {
    _copyIsDone = false;
    try {
      final came = await use(), opened = came != null && came != false;
      // Else the engine may have been given up on in the middle
      _copyIsDone = opened || _opening.stage is! CouldntOpen && _opening.stage is! StillOpening;
      return came;
    } on EngineRefused catch (e) {
      _copyIsDone = e.why != 'busy'; // that's perhaps with an earlier screen's
      rethrow;
    } on PhoneFailed {
      _copyIsDone = true;
      rethrow;
    }
  }

  /// Android can close the screen and keep the process, and then the file that was picked is left with nobody to drop it, and
  /// an engine that never starts anew. While the records are open no restore reads it: the engine has just said so.
  void _dropLeftCopy() {
    if (_opening.stage is Home && !_asksToReplace) _deleteCopy();
  }

  /// It holds someone's records, and may hold their key. One that stays is deleted as a screen or the engine next starts.
  void _deleteCopy() {
    _copyIsDone = false;
    try {
      File(_copy).deleteSync();
    } catch (_) {} // the engine has, there was none, or the phone won't
  }

  /// What an ended run had copied by then of a file that was picked (the iPhone's side does so by itself), and what it had
  /// fetched from a hospital: the connections do that too, but only once the records are open.
  void _deleteParts() {
    try {
      for (final it in Directory(widget.cache).listSync(followLinks: false)) {
        if (it is! File || !it.uri.pathSegments.last.startsWith(pickedPart)) continue;
        try {
          it.deleteSync();
        } catch (_) {} // the phone won't, and the next may go
      }
    } catch (_) {} // there's no such folder
    try {
      Directory('${widget.cache}/hospital').deleteSync(recursive: true);
    } catch (_) {} // there was none
  }
}
