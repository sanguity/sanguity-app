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
import 'screens/first_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();
  final lock = Lock(PhoneAsker(), phone.sinceStart, await _lockSettings());
  runApp(SanguityApp(open: () => saysReady(openEngine()), phone: phone, lock: lock));
  unawaited(lock.start(needed: true));
}

/// Without the folder the app still opens, and says what's wrong: the lock then goes by its usual minute.
Future<File> _lockSettings() async {
  var folder = '';
  try {
    folder = (await getApplicationSupportDirectory()).path;
  } catch (_) {} // its words may hold a path
  return File('$folder/lock.json');
}

/// All the app ever logs of what it does; the tests on simulated phones wait for it.
Engine saysReady(Engine engine) {
  engine.ready.then((_) => debugPrint('sanguity: ready'), onError: (_) {});
  return engine;
}

class SanguityApp extends StatefulWidget {
  const SanguityApp({super.key, required this.open, required this.phone, required this.lock});

  /// Called once, and again for each Try again; the engine is closed first, and with the app's screen.
  final Engine Function() open;
  final Phone phone;

  /// In front of everything. The records are opened behind it meanwhile, so that they're there once it's open.
  final Lock lock;

  @override
  State<SanguityApp> createState() => _SanguityAppState();
}

class _SanguityAppState extends State<SanguityApp> {
  late Engine _engine = widget.open();

  void _openAgain(Engine failed) {
    if (failed != _engine) return; // a second tap, before the screen is drawn again
    failed.close();
    setState(() => _engine = widget.open());
  }

  @override
  void dispose() {
    _engine.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Sanguity',
    theme: ThemeData.light(),
    darkTheme: ThemeData.dark(),
    builder: (context, child) => LockCover(lock: widget.lock, child: child!),
    home: _screen(_engine),
  );

  /// The key makes it a new screen for a new engine.
  Widget _screen(Engine engine) => FirstScreen(
    key: ObjectKey(engine),
    engine: engine,
    open: () => openRecords(engine, widget.phone),
    openAgain: () => _openAgain(engine),
  );
}
