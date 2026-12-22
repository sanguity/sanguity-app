import 'package:material_ui/material_ui.dart';

import 'engine/bridge.dart';
import 'engine/engine.dart';
import 'screens/first_screen.dart';

void main() => runApp(SanguityApp(open: () => saysReady(openEngine())));

/// All the app ever logs of what it does; the tests on simulated phones wait for it.
Engine saysReady(Engine engine) {
  engine.ready.then((_) => debugPrint('sanguity: ready'), onError: (_) {});
  return engine;
}

class SanguityApp extends StatefulWidget {
  const SanguityApp({super.key, required this.open});

  /// Called once; the engine is closed with the app's screen.
  final Engine Function() open;

  @override
  State<SanguityApp> createState() => _SanguityAppState();
}

class _SanguityAppState extends State<SanguityApp> {
  late final Engine _engine = widget.open();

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
    home: FirstScreen(engine: _engine),
  );
}
