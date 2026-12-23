import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'engine/bridge.dart';
import 'engine/engine.dart';
import 'lock/lock.dart';
import 'lock/lock_screen.dart';
import 'opening.dart';
import 'phone/phone.dart';
import 'screens/backup_screen.dart';
import 'screens/couldnt_open_screen.dart';
import 'screens/home_screen.dart';
import 'screens/no_key_screen.dart';
import 'screens/page.dart';
import 'screens/restore_screen.dart';
import 'screens/welcome_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();
  final folder = await _path(getApplicationSupportDirectory), cache = await _path(getTemporaryDirectory);
  final lock = Lock(PhoneAsker(), phone.sinceStart, File('$folder/lock.json'));
  runApp(SanguityApp(open: () => saysReady(openEngine()), phone: phone, lock: lock, folder: folder, cache: cache));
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

/// All the app ever logs of what it does; the tests on simulated phones wait for it.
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

  @override
  State<SanguityApp> createState() => _SanguityAppState();
}

class _SanguityAppState extends State<SanguityApp> {
  late final _opening = Opening(widget.open, widget.phone, widget.lock);
  bool _backupAsked = false;
  bool _copyIsDone = false; // the file to bring back was tried from here, and the engine doesn't read it any more

  @override
  void initState() {
    super.initState();
    _opening.begin();
  }

  @override
  void dispose() {
    _opening.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Sanguity',
    theme: ThemeData.light(),
    darkTheme: ThemeData.dark(),
    builder: (context, child) => LockCover(lock: widget.lock, child: child!),
    home: ListenableBuilder(listenable: _opening, builder: (context, _) => _screen(context, _opening.stage)),
  );

  Widget _screen(BuildContext context, Stage stage) => switch (stage) {
    StillOpening() => const PlainPage(children: [Text('Opening your records…'), CircularProgressIndicator()]),
    Welcome() => WelcomeScreen(start: _opening.start, useBackup: () => _useBackup(context)),
    Home(:final names, :final kept) => BackupScreen(
      engine: _opening.engine!,
      phone: widget.phone,
      lock: widget.lock,
      folder: widget.folder,
      cache: widget.cache,
      home: (backup) => HomeScreen(names: names, lock: widget.lock, kept: kept, backup: backup),
    ),
    NoKey() => NoKeyScreen(useBackup: () => _useBackup(context, instead: true)),
    KeyUnread() => CouldntOpenScreen(said: keyUnreadSaid, tryAgain: _opening.tryAgain),
    CouldntOpen(:final said, :final takesBackup) => CouldntOpenScreen(
      said: [said],
      tryAgain: _opening.tryAgain,
      useBackup: takesBackup ? () => _useBackup(context, instead: true) : null,
    ),
  };

  /// "I have a backup", wherever it's offered. [instead]: of records that are on the phone.
  Future<void> _useBackup(BuildContext context, {bool instead = false}) async {
    if (_backupAsked) return; // a second tap, before the first one's screen is there
    _backupAsked = true;
    final file = '${widget.folder}/sanguity/tmp/incoming.sanguity';
    try {
      if (instead && !await sureToUseBackup(context) || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RestoreScreen(pickFile: () => widget.phone.pickFile(file), useBackup: _bringBack),
        ),
      );
      if (_copyIsDone) _delete(file);
    } finally {
      _backupAsked = false;
    }
  }

  Future<bool> _bringBack(String? password) async {
    _copyIsDone = false;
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

  /// The copy holds someone's records, and may hold their key. One that stays is deleted as the engine next starts.
  void _delete(String file) {
    _copyIsDone = false;
    try {
      File(file).deleteSync();
    } catch (_) {} // the engine has, or there was none
  }
}
