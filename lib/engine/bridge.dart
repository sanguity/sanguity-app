/// The real engine: Python inside this app's own process, started here and reached over serious_python's bridge.
/// The bridge is only in the phones' builds; everything but [_PhonePython] runs in the tests too.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:serious_python/bridge.dart';
import 'package:serious_python/serious_python.dart';

import 'engine.dart';
import 'frames.dart';

/// Opens the engine, or joins the one that is running since an earlier screen. Close it with the screen.
Engine openEngine() => Engine(PythonChannel(_PhonePython.new));

/// Python and a bridge of one's own to it.
abstract interface class Python {
  /// Whether the app's process has a Python already: Android closed the screen and kept the process.
  bool get isRunning;

  /// Starts python/main.py. Returns as soon as its thread is up, long before the engine is; anything but null is what
  /// went wrong.
  Future<String?> start();

  /// Tells a running Python this bridge's port. It's lost if Python isn't listening yet, and does no harm if it knows.
  void signal();
  Stream<Uint8List> get messages;
  bool send(Uint8List bytes);
  void close();
}

/// Starts Python if there's none, and tells it the port until it's heard from. If that goes wrong, a "failed" of its
/// own is among the [messages].
class PythonChannel implements Channel {
  PythonChannel(Python Function() reach) {
    _open(reach);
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

  Future<void> _open(Python Function() reach) async {
    try {
      final python = _python = reach();
      python.messages.listen(_take); // before Python starts: its first word may come at once
      if (!python.isRunning && await python.start() != null) throw StateError("Python didn't start");
      // After a start too: an earlier screen, closed as it opened, may have got its Python up first.
      if (_heard || _closed) return;
      python.signal();
      _again = Timer.periodic(const Duration(seconds: 1), (_) => python.signal());
    } catch (_) {
      // Its words may hold a path, so they go nowhere.
      if (!_closed) _take(pack({'event': 'failed', 'said': failedSaid}));
    }
  }

  void _take(Uint8List frame) {
    if (_closed) return;
    _heard = true;
    _again?.cancel();
    _messages.add(frame);
  }
}

class _PhonePython implements Python {
  final _bridge = PythonBridge();

  @override
  bool get isRunning => DartBridge.instance.isPythonInitialized;

  @override
  Future<String?> start() async => SeriousPython.run(
    environmentVariables: {
      'SANGUITY_APP_PORT': '${_bridge.port}',
      'SANGUITY_APP_HOME': (await getApplicationSupportDirectory()).path,
    },
  );

  @override
  void signal() => DartBridge.instance.signalDartSession({'engine': _bridge.port});

  @override
  Stream<Uint8List> get messages => _bridge.messages;

  @override
  bool send(Uint8List bytes) => _bridge.send(bytes);

  @override
  void close() => _bridge.close();
}
