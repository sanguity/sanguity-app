/// The real engine: Python inside this app's own process, started here and reached over serious_python's bridge.
/// The bridge is only in the phones' builds; everything but [_PhonePython] runs in the tests too.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:serious_python/bridge.dart';
import 'package:serious_python/serious_python.dart';

import '../log.dart';
import '../phone/phone.dart' show RealPhone;
import '../running.dart';
import '../times.dart';
import 'engine.dart';
import 'frames.dart';

/// Opens the engine, or joins the one that is running since an earlier screen. Close it with the screen. [phoneZone] is for the
/// tests on phones, which can't all be taken to another time zone.
Engine openEngine({Future<String?> Function()? phoneZone}) =>
    Engine(PythonChannel(_PhonePython.new, _starts), phoneZone: phoneZone ?? const RealPhone().timeZone);

final _starts = Starts();

/// Python and a bridge of one's own to it.
abstract interface class Python {
  /// Whether the app's process has a Python already: Android closed the screen and kept the process.
  bool get isRunning;

  /// Starts python/start, which runs main.py. Returns as soon as its thread is up, long before the engine is; anything
  /// but null is what went wrong.
  Future<String?> start();

  /// Tells a running Python this bridge's port. It's lost if Python isn't listening yet, and does no harm if it knows.
  void signal();

  /// Has Python unpacked anew when it's next started, for what's unpacked now may be damaged.
  Future<void> unpackAgain();
  Stream<Uint8List> get messages;
  bool send(Uint8List bytes);
  void close();
}

/// The starts of Python in this Dart session: one, unless it fails. Two at once could delete each other's files as they
/// unpack, and Python takes a moment after its start to say that it's running.
class Starts {
  Future<String?>? _start;
  RunningTimer? _silent;
  bool _spoke = false;

  /// Python said something, so it was unpacked whole.
  void spoke() {
    _spoke = true;
    _silent?.cancel();
  }

  /// What the start that's under way or done came to, or [python]'s if there's none. If the Python started here then says
  /// nothing for a minute that the app runs, to whichever screen, it's unpacked again the next time. One that ran already
  /// may only be busy.
  Future<String?> once(Python python) => _start ??= _run(python);

  Future<String?> _run(Python python) async {
    var up = false;
    try {
      final wrong = await Future.sync(python.start); // one that throws at once too
      up = wrong == null;
      if (up && !_spoke) _silent = RunningTimer(const Duration(seconds: 60), () => python.unpackAgain().ignore());
      return wrong;
    } finally {
      if (!up) _start = null; // the next one tries again
    }
  }
}

/// Starts Python if there's none, and tells it the port until it's heard from. If that goes wrong, a "failed" of its
/// own is among the [messages].
class PythonChannel implements Channel {
  PythonChannel(Python Function() reach, Starts starts) {
    _open(reach, starts);
  }

  final _messages = StreamController<Uint8List>();
  Python? _python;
  Timer? _again;
  bool _heard = false, _closed = false;

  @override
  Stream<Uint8List> get messages => _messages.stream;

  @override
  bool send(Uint8List bytes) => !_closed && (_python?.send(bytes) ?? false);

  @override
  void close() {
    _closed = true;
    _again?.cancel();
    _python?.close();
    _messages.close();
  }

  Future<void> _open(Python Function() reach, Starts starts) async {
    try {
      final python = _python = reach();
      // Before Python starts: its first word may come at once
      python.messages.listen((frame) {
        starts.spoke();
        _take(frame);
      });
      if (!python.isRunning && await starts.once(python) != null) throw StateError("Python didn't start");
      // After a start too: an earlier screen, closed as it opened, may have got its Python up first.
      if (_heard || _closed) return;
      python.signal();
      _again = Timer.periodic(const Duration(seconds: 1), (_) => python.signal());
    } catch (e, stack) {
      logBroke("Python wasn't started", e, stack);
      if (!_closed) _take(pack({'event': 'failed', 'said': _noSpace(e) ? noSpaceSaid : failedSaid}));
    }
  }

  /// Whether [error] is a full phone's: Dart's own, or, as Android unpacks Python, a PlatformException with Java's words.
  bool _noSpace(Object error) =>
      (error is FileSystemException && error.osError?.errorCode == 28) || '$error'.contains('No space left'); // ENOSPC

  void _take(Uint8List frame) {
    if (_closed) return;
    _heard = true;
    _again?.cancel();
    _messages.add(frame);
  }
}

/// Removes the mark serious_python leaves in [support], the app's own folder, once it has unpacked Python. Only Android
/// has one. The other half is unpack_again in python/main.py, for a Python that runs well enough to know.
Future<void> unpackNextTime(Directory support) async {
  try {
    await File('${support.path}/flet/.key').delete();
  } on FileSystemException {
    return; // none there
  }
}

class _PhonePython implements Python {
  final _bridge = PythonBridge();

  @override
  bool get isRunning => DartBridge.instance.isPythonInitialized;

  /// With the phone's time zone, for the engine's days. A later one is handed over by [Engine.checkZone].
  @override
  Future<String?> start() async {
    mark('Python is started: unpacked if need be');
    final zone = await const RealPhone().timeZone();
    await SeriousPython.prepareApp();
    mark('unpacked');
    final said = await SeriousPython.run(
      appFileName: 'start',
      environmentVariables: {
        'SANGUITY_APP_PORT': '${_bridge.port}',
        'SANGUITY_APP_HOME': (await getApplicationSupportDirectory()).path,
        'TZ': ?zone,
      },
    );
    mark("Python's thread is up");
    return said;
  }

  @override
  void signal() => DartBridge.instance.signalDartSession({'engine': _bridge.port});

  @override
  Future<void> unpackAgain() async => unpackNextTime(await getApplicationSupportDirectory());

  @override
  Stream<Uint8List> get messages => _bridge.messages;

  @override
  bool send(Uint8List bytes) => _bridge.send(bytes);

  @override
  void close() => _bridge.close();
}
