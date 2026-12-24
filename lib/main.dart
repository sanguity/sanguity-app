import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:path_provider/path_provider.dart';
import 'package:serious_python/bridge.dart';

import 'adding.dart';
import 'changes.dart';
import 'document_copy.dart';
import 'engine/bridge.dart';
import 'engine/engine.dart';
import 'intake.dart';
import 'last_profile.dart';
import 'lock/lock.dart';
import 'lock/lock_screen.dart';
import 'look.dart';
import 'opening.dart';
import 'phone/phone.dart';
import 'reminders.dart';
import 'screens/about_screen.dart';
import 'screens/adding/add_sheet.dart';
import 'screens/adding/added_files.dart';
import 'screens/adding/adding_around.dart';
import 'screens/adding/lines.dart';
import 'screens/backup_screen.dart';
import 'screens/couldnt_open_screen.dart';
import 'screens/doses_around.dart';
import 'screens/frame.dart';
import 'screens/labs/labs_screen.dart';
import 'screens/meds/meds_screen.dart';
import 'screens/more_screen.dart';
import 'screens/no_key_screen.dart';
import 'screens/overview_screen.dart';
import 'screens/page.dart';
import 'screens/records_around.dart';
import 'screens/restore_screen.dart';
import 'screens/timeline/timeline_screen.dart';
import 'screens/welcome_screen.dart';
import 'told.dart';

void main() async {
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

  /// The phone's clock.
  final DateTime Function() now;

  /// How many bytes of files may be added at once: 2 GB, until the engine says what it takes.
  final int mostToAdd;

  @override
  State<SanguityApp> createState() => _SanguityAppState();
}

class _SanguityAppState extends State<SanguityApp> {
  late final _opening = Opening(widget.open, widget.phone, widget.lock, broughtBack: () => _reminders.clear());
  late final _adding = Adding(widget.phone, widget.lock, _opening, folder: widget.folder, most: widget.mostToAdd);
  late final _last = LastProfile(File('${widget.folder}/profile.json'));
  late final Reminders _reminders;
  late final Changes _changes;
  late final Intake _intake;
  final _place = Place();
  final _pages = OpenPages();
  final _told = <int, ToldList>{}; // by person
  bool _backupAsked = false;
  bool _copyIsDone = false; // the file to bring back was tried from here, and the engine doesn't read it any more

  @override
  void initState() {
    super.initState();
    // Left by a run that ended. Here, as some screens come without the engine's start, which deletes it too, and as a file
    // can only be picked once Python runs
    if (widget.newProcess) _deleteCopy();
    _adding.begin();
    DocumentCopy.deleteLeft(widget.folder);
    _opening.addListener(_closePages);
    widget.lock.addListener(_locks);
    // After the opening, both: as the app comes back, that hands the time zone over first
    _reminders = Reminders(widget.reminders);
    // (a record put right can end a medication, and an import or its undo brings or takes some)
    _changes = Changes(widget.now)..addListener(_reminders.changed);
    _intake = Intake(
      _adding,
      _opening,
      widget.lock,
      _changes,
      File('${widget.folder}/reading.json'),
      isNewProcess: widget.newProcess,
    )..begin();
    _opening
      ..addListener(_remind)
      ..onZone = _changes.zoned
      ..begin();
    _reminders.addListener(_openTapped);
    widget.lock.addListener(_openTapped);
  }

  bool _wasOpen = false; // the lock

  /// Once it isn't open the engine drops the pages of documents it keeps in memory; the screens do so with their own.
  void _locks() {
    final isOpen = widget.lock.state == LockState.open;
    // (an engine that failed keeps none)
    if (_wasOpen && !isOpen) unawaited(_opening.engine?.forget().catchError((_) {}));
    _wasOpen = isOpen;
  }

  /// The reminders are the open records'. Where there are none they go; where they only can't be opened they stay. A tap
  /// waits for what's still to be decided, and an iPhone's key that can't be read yet; else it opens nothing any more, as
  /// these may be other records by the time they open.
  void _remind() {
    switch (_opening.stage) {
      case Home():
        _reminders.opened(_opening.engine!);
      case Welcome():
        _reminders.closed();
        unawaited(_reminders.clear());
      case StillOpening() || NoKey() || KeyUnread() || CouldntOpen():
        _reminders.closed();
    }
    unawaited(_openTapped());
  }

  /// A reminder was tapped: once the records are open and unlocked, the Medications of whose dose it is, or Backups. The
  /// number counts only if these records have it.
  Future<void> _openTapped() async {
    final tap = _reminders.tap;
    if (tap == null) return;
    switch (_opening.stage) {
      case Welcome() || NoKey() || CouldntOpen():
        return _reminders.dropTap();
      case StillOpening() || KeyUnread():
        return;
      case Home():
        if (widget.lock.state != LockState.open) return;
    }
    _reminders.dropTap();
    if (!_has(tap) || !await _pages.closeAll() || !mounted || !_has(tap)) return;
    if (tap.profile case final id?) {
      _last.choose(id);
      _place.show(FrameTab.meds);
    } else {
      _place.open(MorePage.backups);
    }
  }

  bool _has(Tap tap) => switch (_opening.stage) {
    Home(:final profiles) => tap.profile == null || profiles.any((profile) => profile.id == tap.profile),
    _ => false,
  };

  List<Profile> _people = const []; // as last told
  bool _areOpen = false; // their records

  /// What's open over the tabs goes with the person it's about, or once the records close.
  void _closePages() {
    final before = _people, wereOpen = _areOpen, stage = _opening.stage;
    _areOpen = stage is Home;
    if (stage is Home) _people = stage.profiles;
    if (before.isEmpty) return;
    final there = {for (final profile in _people) profile.person};
    final lost =
        wereOpen && _pages.keepOnly(_areOpen ? _people : const [], before: before, whose: Frame.whose(before, _last));
    _told.removeWhere((person, _) => !there.contains(person));
    if (!before.any((profile) => there.contains(profile.person))) {
      _last.forget();
      _place.startAfresh();
    }
    if (lost) _sayLost();
  }

  void _sayLost() => unawaited(
    showDialog<void>(
      context: _pages.navigator!.context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text("What you typed wasn't saved"),
        content: const Text('The page you typed it on had to close. If you still need it, type it again.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    ),
  );

  @override
  void dispose() {
    _intake.dispose();
    widget.lock
      ..removeListener(_locks)
      ..removeListener(_openTapped);
    _adding.dispose();
    _reminders.dispose();
    _opening.dispose();
    _changes.dispose();
    _place.dispose();
    _last.dispose();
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
        child: SwipeAsks(pages: _pages, child: child!),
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
    Welcome() => WelcomeScreen(start: _opening.start, useBackup: () => _useBackup(context)),
    Home(:final profiles, :final kept) => BackupScreen(
      engine: _opening.engine!,
      phone: widget.phone,
      lock: widget.lock,
      folder: widget.folder,
      cache: widget.cache,
      changed: _intake.brought,
      home: (backup) => AddingAround(
        intake: _intake,
        pages: _pages,
        place: _place,
        last: _last,
        profiles: profiles,
        addProfile: _opening.addProfile,
        child: Frame(
          place: _place,
          last: _last,
          profiles: profiles,
          actions: [SearchButton(_place), const AddButton()],
          around: (profile, tabs) => RecordsAround(
            engine: _opening.engine!,
            profile: profile,
            place: _place,
            lock: widget.lock,
            changes: _changes,
            phone: widget.phone,
            folder: widget.folder,
            child: DosesAround(
              engine: _opening.engine!,
              profile: profile,
              changes: _changes,
              reminders: _reminders,
              told: _toldOf(profile),
              child: AddingLines(intake: _intake, profile: profile, child: tabs),
            ),
          ),
          screen: (tab, profile) => switch (tab) {
            FrameTab.overview => Builder(
              builder: (context) => OverviewScreen(
                engine: _opening.engine!,
                profile: profile,
                place: _place,
                lock: widget.lock,
                changes: _changes,
                phone: widget.phone,
                told: _toldOf(profile),
                kept: kept,
                openAdded: () => _place.open(MorePage.added),
                add: () => unawaited(AddingAround.of(context).add()),
              ),
            ),
            FrameTab.meds => MedsScreen(
              profile: profile,
              changes: _changes,
              told: _toldOf(profile),
              reminders: _reminders,
            ),
            FrameTab.labs => LabsScreen(
              engine: _opening.engine!,
              profile: profile,
              place: _place,
              lock: widget.lock,
              changes: _changes,
              phone: widget.phone,
            ),
            FrameTab.timeline => TimelineScreen(place: _place, lock: widget.lock, changes: _changes),
            FrameTab.more => MoreScreen(
              place: _place,
              lock: widget.lock,
              added: AddedFiles(
                engine: _opening.engine!,
                profile: profile,
                lock: widget.lock,
                changes: _changes,
                intake: _intake,
              ),
              backup: backup,
              about: AboutScreen(phone: widget.phone, engine: _opening.engine!.version),
            ),
          },
        ),
      ),
    ),
    NoKey() => NoKeyScreen(useBackup: () => _useBackup(context, instead: true)),
    KeyUnread() => CouldntOpenScreen(said: keyUnreadSaid, tryAgain: _opening.tryAgain),
    CouldntOpen(:final said, :final takesBackup) => CouldntOpenScreen(
      said: [said],
      tryAgain: _opening.tryAgain,
      useBackup: takesBackup ? () => _useBackup(context, instead: true) : null,
    ),
  };

  ToldList _toldOf(Profile profile) => _told.putIfAbsent(profile.person, ToldList.new);

  /// The app's copy of the backup picked.
  String get _copy => '${widget.folder}/sanguity/tmp/incoming.sanguity';

  /// "I have a backup", wherever it's offered. [instead]: of records that are on the phone.
  Future<void> _useBackup(BuildContext context, {bool instead = false}) async {
    if (_backupAsked) return; // a second tap, before the first one's screen is there
    _backupAsked = true;
    try {
      if (instead && !await sureToUseBackup(context) || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RestoreScreen(pickFile: () => widget.phone.pickFile(_copy), useBackup: _bringBack),
        ),
      );
      if (_copyIsDone) _deleteCopy();
    } finally {
      _backupAsked = false;
    }
  }

  Future<bool> _bringBack(String? password) async {
    _copyIsDone = false;
    // Now, as the app may end at any moment from here on. No records are open, so nobody misses it if they stay
    _last.forget();
    _place.startAfresh();
    _intake.forget();
    try {
      final opened = await _opening.useBackup(password);
      _copyIsDone = _opening.stage is! CouldntOpen; // else the engine may have been given up on in the middle
      return opened;
    } on EngineRefused catch (e) {
      _copyIsDone = e.why != 'busy'; // that's perhaps with an earlier screen's
      rethrow;
    } on PhoneFailed {
      _copyIsDone = true;
      rethrow;
    }
  }

  /// It holds someone's records, and may hold their key. One that stays is deleted as the app or the engine next starts.
  void _deleteCopy() {
    _copyIsDone = false;
    try {
      File(_copy).deleteSync();
    } catch (_) {} // the engine has, there was none, or the phone won't
  }
}
