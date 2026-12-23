import 'package:material_ui/material_ui.dart';

import 'engine/bridge.dart';
import 'engine/engine.dart';
import 'opening.dart';
import 'phone/phone.dart';
import 'screens/first_screen.dart';

void main() => runApp(SanguityApp(open: () => saysReady(openEngine()), phone: const RealPhone()));

/// All the app ever logs of what it does; the tests on simulated phones wait for it.
Engine saysReady(Engine engine) {
  engine.ready.then((_) => debugPrint('sanguity: ready'), onError: (_) {});
  return engine;
}

class SanguityApp extends StatefulWidget {
  const SanguityApp({super.key, required this.open, required this.phone});

  /// Called once, and again for each Try again; the engine is closed first, and with the app's screen.
  final Engine Function() open;
  final Phone phone;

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
