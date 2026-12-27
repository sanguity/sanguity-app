/// The engine as the screens see it: they ask, it answers. How the bytes get there is a [Channel]'s work.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../log.dart';
import '../running.dart';
import '../times.dart';
import 'as_written.dart';
import 'frames.dart';

const tooSlowSaid = "Sanguity is taking a long time to open. Try again, and if that doesn't help, restart your phone.";

// The same words as BROKE_SAID and so on in python/phone_host/__init__.py.
const brokeSaid =
    "Something went wrong inside the app. If you were saving something, check whether it's there before you try again.";
const failedSaid =
    "Something in the app went wrong as it opened. Your records haven't been changed. Try again, and if that doesn't "
    'help, restart your phone.';
const damagedSaid =
    "The records on this phone are damaged, so Sanguity can't open them. Nothing was changed. Try again, and if that "
    "doesn't help, bring back a backup.";
const noSpaceSaid = "This phone is out of space, so Sanguity can't open your records. Free some space, then try again.";
const noKeySaid = "The key to these records isn't on this phone.";
const newerRecordsSaid = 'These records were made by a newer version of Sanguity. Update the app to open them.';

abstract interface class Channel {
  /// Frames from the engine's side.
  Stream<Uint8List> get messages;

  /// Whether the frame was delivered.
  bool send(Uint8List bytes);
  void close();
}

/// What the engine found on the phone, before it's open.
class Loaded {
  const Loaded({required this.records, required this.restored, required this.open});

  /// Whether there are records, or may be: never make a new key then.
  final bool records;

  /// Whether a backup was brought back and hasn't been opened yet.
  final bool restored;

  /// Whether the engine is open already, since an earlier screen.
  final bool open;
}

/// The engine couldn't be loaded, or was closed before it answered.
class EngineFailed implements Exception {
  EngineFailed(this.said);

  /// For the person to read.
  final String said;
}

/// The engine said no, or gave no answer that can be used.
class EngineRefused implements Exception {
  EngineRefused(this.status, this.said, [this.why, this.restored = false, this.answer = const {}]);
  final int status;

  /// All that the engine said: with a refusal it can tell what's there now.
  final Map<Object?, Object?> answer;

  /// The reason in one word, where the app may do something about it (python/phone_host/opening.py has them all).
  final String? why;

  /// From [Engine.open]: whether a backup brought back is there that hasn't opened yet, now that this failed.
  final bool restored;

  /// For the person to read.
  final String said;
}

typedef _Asked = ({String path, Completer<Object?> answer, bool isPicture});

class Engine {
  /// [phoneZone] asks the phone for its time zone, by its name; null when it doesn't say. [openWithin] is of time the app
  /// runs: one that's left as it opens is stopped by the phone, and Python with it.
  Engine(this._channel, {Duration openWithin = const Duration(seconds: 60), this._phoneZone}) {
    _loaded.future.ignore(); // whoever asks for it still gets its error
    _ready.future.ignore();
    _tooSlow = RunningTimer(openWithin, () {
      logHere('the engine said nothing for ${openWithin.inSeconds} s');
      _fail(tooSlowSaid);
    });
    _listening = _channel.messages.listen(_take);
  }

  final Channel _channel;
  final Future<String?> Function()? _phoneZone;
  String? _zone; // Python's, by its own word: null if it couldn't set the last one
  String? _handed; // the one on its way to it
  Future<void>? _checking; // the phone is asked for it
  var _loaded = Completer<Loaded>();
  var _ready = Completer<void>();
  final _waiting = <int, _Asked>{}; // by the request's id
  late final RunningTimer _tooSlow;
  late final StreamSubscription<Uint8List> _listening;
  int _lastId = 0;
  String? _failed; // why it was given up
  bool _closed = false;

  /// What's on the phone, as last told, once the engine is in memory; or throws [EngineFailed], as it does when that
  /// takes too long. After it nothing here has a time limit.
  Future<Loaded> get loaded => _loaded.future;

  /// The time zone the engine's days are in, by its name, as last heard; null if it isn't known. An answer still on its way
  /// may go by the one before.
  String? get zone => _zone;

  /// Told each time the engine says what's on the phone.
  void Function(Loaded)? onLoaded;

  /// Told when the engine's days have become another time zone's: what a page shows of them is to be asked for again.
  void Function()? onZone;

  /// Asks the phone for its time zone, and hands it over if it isn't the one Python has: whenever the app comes back to the
  /// front, as the process can be days old. The engine does it itself at a new screen. What's asked of the engine meanwhile
  /// waits, so that its answer goes by the new one.
  void checkZone() {
    final ask = _phoneZone;
    if (ask == null || !_loaded.isCompleted || _failed != null) return;
    late final Future<void> mine;
    mine = _checking = _handOver(ask).whenComplete(() {
      if (identical(_checking, mine)) _checking = null;
    });
  }

  Future<void> _handOver(Future<String?> Function() ask) async {
    try {
      final zone = await ask();
      if (zone == null || zone == (_handed ?? _zone) || _failed != null) return;
      if (_channel.send(pack({'event': 'zone', 'name': zone}))) _handed = zone;
    } catch (_) {} // the days stay as they were, and the next return tries again
  }

  /// Completes once the engine is open ([open]), or throws [EngineFailed] if it couldn't even be loaded.
  Future<void> get ready => _ready.future;

  /// Which engine it is, by its own word: the commit it was made from. null until it's [ready].
  String? get version => _version;
  String? _version;

  /// Opens the records with [keys], in base64: the first encrypts, any of them opens what was written with it. Throws
  /// [EngineRefused] if they don't open, and may then be tried again.
  Future<void> open(List<String> keys) async {
    await loaded;
    await _send('POST', '/host/open', body: utf8.encode(jsonEncode({'keys': keys})));
  }

  /// Brings back the backup at sanguity/tmp/incoming.sanguity, with the [password] typed if it has one: its keys, for
  /// [open] once they're kept, and whether they open the records on the phone already, which were then kept in the backup's
  /// place; and whether there were any. The engine isn't open after it, nor after most refusals; what was on the phone is as
  /// it was until [open].
  ///
  /// [replace]: the person said that the backup is to take the place of what's on the phone, whatever that is. Without it
  /// open records are never touched, and the ones its keys open are kept.
  Future<({List<String> keys, bool kept, bool records})> restore({String? password, bool replace = false}) async {
    await loaded;
    final asked = {'password': password, 'replace': replace};
    final answer = await _send('POST', '/host/restore', body: utf8.encode(jsonEncode(asked)));
    if (answer case {'keys': final List<Object?> keys, 'kept': final bool kept, 'records': final bool records}
        when keys.isNotEmpty && keys.every((key) => key is String)) {
      return (keys: keys.cast<String>(), kept: kept, records: records);
    }
    throw EngineRefused(200, brokeSaid);
  }

  /// Whose records the backup at the same place has and when it was saved, in the engine's words. It changes nothing, and is
  /// refused as [restore] is.
  Future<String> look({String? password}) async {
    await loaded;
    final answer = await _send('POST', '/host/look', body: utf8.encode(jsonEncode({'password': password})));
    if (answer case {'said': final String said} when said.trim().isNotEmpty) return said;
    throw EngineRefused(200, brokeSaid);
  }

  /// The answer's JSON, or null when it has no body. Asked before [ready], it waits for it, and throws what it throws.
  Future<Object?> get(String path, {Map<String, String> query = const {}}) => _ask('GET', path, query: _query(query));
  static String _query(Map<String, String> query) => Uri(queryParameters: query).query;

  /// As [get], for an answer that's a PNG: its bytes as they came, which nobody has looked at yet.
  Future<Uint8List> picture(String path, {Map<String, String> query = const {}}) async =>
      await _ask('GET', path, query: Uri(queryParameters: query).query, isPicture: true) as Uint8List;

  /// Has the engine drop the pages of documents it keeps in memory: the app isn't open to the person any more. It's done
  /// whether the engine is open or not.
  Future<void> forget() async {
    if (_loaded.isCompleted) await _send('POST', '/host/forget');
  }

  /// Whether the engine may read the words in documents: only while the app is on the screen. One that has just opened does,
  /// and one that was open before this screen does as that one's last word was, so nobody knows. The last one said is what
  /// holds, however fast they come.
  void readsWords(bool read) {
    _reads = read;
    if (!_tellsReads) unawaited(_tellReads());
  }

  bool _reads = true, _tellsReads = false, _wasOpen = false;
  bool? _toldReads; // null: nobody knows

  Future<void> _tellReads() async {
    _tellsReads = true;
    try {
      while (_ready.isCompleted && _failed == null && _reads != _toldReads) {
        final read = _toldReads = _reads;
        await _send('POST', '/host/words', body: utf8.encode(jsonEncode({'read': read})));
      }
    } catch (_) {
      _toldReads = null; // the next time it's said
    } finally {
      _tellsReads = false;
    }
  }

  /// As [get]. [once] marks what's to be done once, however often it's sent: another one each time, and the same one only
  /// for the very same request sent again.
  Future<Object?> post(String path, Object? json, {String? once, Map<String, String> query = const {}}) async =>
      _ask('POST', path, query: _query(query), body: utf8.encode(jsonEncode(json)), once: once);

  /// As [get].
  Future<Object?> patch(String path, Object? json) async => _ask('PATCH', path, body: utf8.encode(jsonEncode(json)));

  /// As [get].
  Future<Object?> put(String path, Object? json) async => _ask('PUT', path, body: utf8.encode(jsonEncode(json)));

  /// As [get].
  Future<Object?> delete(String path, [Object? json]) async =>
      _ask('DELETE', path, body: json == null ? const [] : utf8.encode(jsonEncode(json)));

  void close() {
    if (_closed) return;
    _closed = true;
    _fail(brokeSaid);
    _listening.cancel();
    _channel.close();
  }

  Future<Object?> _ask(
    String method,
    String path, {
    String query = '',
    List<int> body = const [],
    String? once,
    bool isPicture = false,
  }) async {
    await ready;
    return _send(method, path, query: query, body: body, once: once, isPicture: isPicture);
  }

  Future<Object?> _send(
    String method,
    String path, {
    String query = '',
    List<int> body = const [],
    String? once,
    bool isPicture = false,
  }) async {
    while (_checking != null) {
      await _checking;
    }
    if (_closed) throw EngineFailed(brokeSaid);
    if (_failed case final said?) throw EngineFailed(said);
    final id = ++_lastId;
    final head = {'id': id, 'method': method, 'path': path, 'query': query, 'type': 'application/json', 'once': ?once};
    final asked = Completer<Object?>();
    _waiting[id] = (path: path, answer: asked, isPicture: isPicture);
    bool sent;
    try {
      sent = _channel.send(pack(head, body));
    } catch (_) {
      sent = false; // its words aren't for a person
    }
    if (!sent) {
      _waiting.remove(id);
      throw EngineRefused(500, brokeSaid);
    }
    return asked.future;
  }

  /// Given up, for good: whoever waits is told, and whoever asks later. A request to the engine may have been done all the
  /// same, so [said], which may say that nothing was changed, isn't for that. Opening and restoring change no record.
  void _fail(String said) {
    _tooSlow.cancel();
    _failed ??= said;
    for (final (:path, :answer, isPicture: _) in _waiting.values) {
      answer.completeError(EngineFailed(path.startsWith('/host/') ? said : brokeSaid));
    }
    _waiting.clear();
    if (!_loaded.isCompleted) _loaded.completeError(EngineFailed(said));
    if (!_ready.isCompleted) _ready.completeError(EngineFailed(said));
  }

  /// It's said again when a new screen asks, and when the engine is no longer open, as before a restore.
  void _tell(Loaded news, String? zone) {
    if (_failed != null) return;
    _tooSlow.cancel();
    if (_loaded.isCompleted) _loaded = Completer();
    _loaded.complete(news);
    _zone = zone;
    _handed = null;
    checkZone();
    if (!news.open && _ready.isCompleted) _ready = Completer()..future.ignore();
    _wasOpen = news.open;
    onLoaded?.call(news);
  }

  void _take(Uint8List frame) {
    final Map<String, Object?> head;
    final Uint8List body;
    try {
      (head, body) = unpack(frame);
    } on FormatException {
      return; // no telling whose it is
    }
    if (head['event'] == 'times') return takeTimes(head);
    if (head['event'] != null) mark('app hears ${head['event']}');
    switch (head) {
      case {'event': 'loaded', 'records': final bool records, 'restored': final bool restored, 'open': final bool open}:
        final zone = head['zone'];
        _tell(Loaded(records: records, restored: restored, open: open), zone is String ? zone : null);
      case {'event': 'ready'}:
        final version = head['engine'];
        if (version is String) _version = version;
        if (!_ready.isCompleted) _ready.complete(); // it's said again when a new screen asks
        _toldReads = _wasOpen ? null : true;
        readsWords(_reads);
      case {'event': 'zone'}:
        final last = _zone, zone = head['zone'];
        _zone = zone is String ? zone : null;
        _handed = null;
        if (_zone != last) onZone?.call();
      case {'event': 'failed'}:
        final said = head['said'];
        _fail(said is String ? said : failedSaid);
      case {'id': final int id}:
        final asked = _waiting.remove(id);
        if (asked == null) return;
        if (asked.isPicture && head['status'] == 200 && head['type'] == 'image/png') return asked.answer.complete(body);
        // (what isn't a picture where one was asked for is no answer)
        _answer(asked.answer, asked.isPicture && head['status'] == 200 ? 500 : head['status'], body);
    }
  }

  void _answer(Completer<Object?> asked, Object? status, Uint8List body) {
    final code = status is int ? status : 500;
    Object? json;
    var readable = true;
    try {
      json = body.isEmpty ? null : answerAsWritten(jsonDecode(utf8.decode(body)));
    } on FormatException {
      readable = false;
    }
    if (readable && code >= 200 && code < 300) {
      asked.complete(json);
    } else {
      final Map<Object?, Object?> no = code >= 400 && json is Map ? json : const {};
      final detail = no['detail'], why = no['why'], restored = no['restored'] == true;
      asked.completeError(
        EngineRefused(code, detail is String ? detail : brokeSaid, why is String ? why : null, restored, no),
      );
    }
  }
}
