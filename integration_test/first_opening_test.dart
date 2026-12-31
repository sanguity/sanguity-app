/// On a phone, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Size;
import 'package:sanguity_app/example.dart' show exampleName;
import 'package:sanguity_app/main.dart' as app;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/made_up.dart' show madeUpSaid, startOwnSaid;
import 'package:sanguity_app/screens/welcome_screen.dart' show firstSaid, lookAroundSaid;

import 'around.dart' show OnThePhone, greets, onOverview;

/// Runs [code] in the engine's own Python, as if it were the engine's: 0 once it's done, -1 if it broke. Nothing in the app does
/// this. Python and the app are in one process, on Android with Python in a library of its own.
int inPython(String code) {
  final process = DynamicLibrary.process();
  final python = Platform.isAndroid ? DynamicLibrary.open('libpython3.14.so') : process;
  final allocate = process.lookupFunction<Pointer<Uint8> Function(Size), Pointer<Uint8> Function(int)>('malloc');
  final free = process.lookupFunction<Void Function(Pointer<Uint8>), void Function(Pointer<Uint8>)>('free');
  final enter = python.lookupFunction<Int32 Function(), int Function()>('PyGILState_Ensure');
  final leave = python.lookupFunction<Void Function(Int32), void Function(int)>('PyGILState_Release');
  final run = python.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('PyRun_SimpleString');
  final bytes = [...utf8.encode(code), 0], said = allocate(bytes.length);
  said.asTypedList(bytes.length).setAll(0, bytes);
  final state = enter();
  try {
    return run(said);
  } finally {
    leave(state);
    free(said);
  }
}

/// Each way out, to a port of this phone's own that's open, and what came of it, a line each.
String waysOut(int port, String to) =>
    '''
def ways_out(port, to):
    import http.client, socket, sys, urllib.request
    def tried(way):
        try:
            way()
            return "went"
        except Exception as error:
            return f"{type(error).__name__}: {error}"
    ways = [
        lambda: socket.create_connection(("127.0.0.1", port), 5),
        lambda: socket.socket().connect(("127.0.0.1", port)),
        lambda: socket.socket(type=socket.SOCK_DGRAM).sendto(b"x", ("127.0.0.1", port)),
        lambda: socket.getaddrinfo("localhost", port),
        lambda: http.client.HTTPConnection("127.0.0.1", port, timeout=5).connect(),
        lambda: urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=5),
    ]
    print("The network is tried on purpose", file=sys.stderr, flush=True)  # scripts/network_log.py: what's between isn't the app's
    try:
        came = [tried(way) for way in ways]
    finally:
        print("The network was tried on purpose", file=sys.stderr, flush=True)
    with open(to, "w") as f:
        f.write("\\n".join(came))
ways_out($port, ${jsonEncode(to)})
del ways_out
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a first opening: the engine opens, made-up records come and go, and a profile is made and shown', (tester) async {
    /// Waits until the screen has [text], or says what it has instead.
    Future<void> shown(String text, Duration within) async {
      final waited = Stopwatch()..start();
      while (find.text(text).evaluate().isEmpty) {
        if (waited.elapsed > within) {
          final has = tester.widgetList<Text>(find.byWidgetPredicate((it) => it is Text)).map((t) => t.data);
          fail('No "$text" after ${within.inSeconds} s. On the screen: ${has.join(' | ')}');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // On a slow Mac the phone's first answer about its keys took longer than the app waits for one. The app then can't tell
    // whether there are records, so it's locked first, and nobody can answer a simulated iPhone's prompt
    var key = await const RealPhone().readKeys();
    for (var more = 5; key is KeyUnreadable && more > 0; more--) {
      key = await const RealPhone().readKeys();
    }
    expect(key, isA<KeyNone>());

    app.main();
    await shown('Get started', const Duration(seconds: 90));
    expect([find.text(firstSaid), find.text('I have a backup')], everyElement(findsOneWidget));
    expect(find.byType(TextField), findsNothing); // nothing is asked on the first page

    // The made-up records: the engine reads and saves them as any file, with a dose to tick today
    await tester.tapOn(lookAroundSaid);
    await tester.shown(greets(exampleName), seconds: 300); // it reads and saves them meanwhile
    await tester.shownHome(exampleName);
    expect(find.text(madeUpSaid), findsOneWidget);
    const dose = 'Lisinopril 10 mg, 1 tablet at 8:00';
    Finder called(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}'));
    await tester.ticks(called('Mark taken: $dose'), done: called('Undo: $dose'));
    expect(find.text('No backup yet. If you lose this phone, the records on it are gone.'), findsNothing);
    await tester.tapOn(startOwnSaid);
    await shown('Get started', const Duration(seconds: 60));
    expect([find.text(madeUpSaid), find.textContaining(exampleName)], everyElement(findsNothing));

    await tester.startsAs('Zoë 🌻');
    await shown('There are no records here yet', const Duration(seconds: 30));
    expect(find.byType(TextField), findsNothing); // so the name is the profile's, not the field's
    expect(onOverview('Zoë 🌻'), findsOneWidget);
    expect([greets('Zoë 🌻'), find.textContaining('Zoë 🌻')], everyElement(findsOneWidget)); // whole, and nowhere else
  });

  // After the test above, whose Python is still there. A test's build has leave for the network on Android too, so what's refused
  // here is refused by no_network in python/main.py
  testWidgets("nothing in the engine's Python reaches the network", (tester) async {
    final there = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    var came = 0;
    there.listen((from) {
      came++;
      from.destroy();
    });
    final folder = await Directory.systemTemp.createTemp('ways-out');
    final said = File('${folder.path}/said');
    try {
      expect(inPython(waysOut(there.port, said.path)), 0);
      expect(await said.readAsLines(), List.filled(6, 'OSError: Nothing in this app reaches the network'));
      expect(came, 0);
      // The way is open for all but Python
      (await Socket.connect(InternetAddress.loopbackIPv4, there.port)).destroy();
      for (var wait = 50; came == 0 && wait > 0; wait--) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(came, 1);
    } finally {
      await there.close();
      await folder.delete(recursive: true);
    }
  });
}
