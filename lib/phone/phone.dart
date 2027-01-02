/// What only the phone itself can do: keep the key to the records, open its file sheets, make a page of a photo, tell a time
/// nobody can set, its time zone and what it is, and open its browser at one page and its settings.
/// The other side is PhoneKey, PhoneFiles and PagePhoto, in Kotlin and in Swift.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show TargetPlatform, ValueListenable, ValueNotifier, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../engine/engine.dart' show failedSaid, tooSlowSaid;
import '../log.dart';
import '../running.dart';

const saveSaid = "Sanguity couldn't save the file there. Try again, or choose another place.";
const pickSaid = "Sanguity couldn't read that file. Try again, or choose another copy.";
const keepSaid =
    "Your phone couldn't keep the key to your records, so nothing was changed. Try again, and if that doesn't help, "
    'restart your phone.';
const issuesSaid = "Your phone couldn't open the page. You can find it at github.com/sanguity/sanguity-app/issues.";
const copySaid = "Sanguity couldn't copy that. Try again, or choose another copy.";
const noRoomSaid = "There isn't enough space on this phone to copy that. Free some space, then try again.";
const stillCopyingSaid = 'Sanguity is still copying other files. Wait a moment, then try again.';
const droppedSaid = "Some files that were sent to Sanguity weren't kept. Send them again.";
const noFileSaid = 'What was sent to Sanguity has no file in it.';
const tooBigSaid = "That's more than Sanguity can take at once. Choose fewer files, or smaller ones.";
const tooManySaid = 'Sanguity takes up to 500 files at once. Choose fewer.';

const browserSaid = "Your phone couldn't open the page in a browser.";

const cameraOffSaid =
    "Sanguity isn't allowed to use the camera. You can change that in your phone's settings, or add a photo or a file instead.";
const cameraSaid = "The camera didn't start. Try again, or add a photo or a file instead.";
const noCameraSaid = 'Sanguity found no camera on this phone. You can add a photo or a file instead.';
const noLightSaid = "The light couldn't be turned on.";
const photoSaid = "That picture didn't come out. Take it again.";
const noRoomForPhotoSaid =
    "There isn't enough space on this phone for another page. Free some space, then take it again.";
const settingsSaid = "Your phone couldn't open its settings. Open them yourself, and look for Sanguity there.";

/// What came of reading the key.
sealed class KeyRead {}

class KeyThere extends KeyRead {
  KeyThere(this.keys);

  /// In base64. The first encrypts; any of them opens what was written with it.
  final List<String> keys;
}

/// The phone says it holds none.
class KeyNone extends KeyRead {}

/// Any other answer. There may well be a key, so never make a new one now.
class KeyUnreadable extends KeyRead {}

abstract interface class Phone {
  Future<KeyRead> readKeys();

  /// In place of the ones kept now, all or nothing: read back and compared, or [PhoneFailed]. They may be there all the same
  /// then, so read again.
  Future<void> keepKeys(List<String> keys);

  /// The phone's save sheet, for a copy of the file at [path], with [name] filled in. Whether it was saved: false is
  /// cancelled, and [PhoneFailed] is anything else. One sheet at a time: a second call fails, and the first goes on.
  Future<bool> saveFile(String path, String name);

  /// The phone's file picker; a copy of the file picked is put at [to], whole or not at all. Otherwise as [saveFile].
  Future<bool> pickFile(String to);

  /// The phone's file picker, for the files to add, several at once: copies of them, all whole. Null when nothing was
  /// picked, or the copying was stopped. [TooBig] when they have more than [most] bytes together or are too many, and
  /// [CopyFailed] for anything else, also while others are being copied: nothing was copied then.
  Future<Copied?> pickToAdd({required int most});

  /// Files other apps send, one event for what one of them sent together, copied as by [pickToAdd]; and as errors why that
  /// didn't work. What's sent waits on the phone while nobody listens or the listening is paused. What was picked just as
  /// Android ended the app comes here too. One listener at a time.
  Stream<Copied> sent({required int most});

  /// Whether files are being copied, for either. It can take long: another app may be fetching them.
  ValueListenable<bool> get copying;

  /// Ends it, whatever the other app does.
  Future<void> stopCopying();

  /// Whether the phone has a page of its own for scanning paper, and [scanPages] opens it: an iPhone does.
  bool get scansItself;

  /// Has the phone scan paper on that page. The pages are then at [folder], a new one, as 0, 1, … (plain JPEGs, their longest
  /// side [pageSide] at most); how many there are, or null when the person left it. [CameraOff] or [PhoneFailed] else, and then
  /// nothing is there.
  Future<int?> scanPages(String folder);

  /// Whether what [scanPages] shows is out of sight, as it lies over the app's own lock: it's kept as it is.
  Future<void> hideScan({required bool hidden});

  /// Makes a page of the [photo] a camera just took, as [scanPages] leaves one: its [part], in fractions of the photo as it's
  /// seen, in a new file [to]. Whole or not at all, and the photo is gone whatever comes of it. [PhoneFailed] when it can't.
  Future<void> cutPage(String photo, String to, {required Rect part});

  /// Whether there's room for another page: asked where the camera couldn't make a photo, as it doesn't say why. Yes where the
  /// phone doesn't say.
  Future<bool> hasRoomForPage();

  /// Opens the phone's settings where they're about this app.
  Future<void> openSettings();

  /// Since the phone was started, its sleep included. Nobody can set it, as they can the time of day.
  Future<Duration> sinceStart();

  /// Makes the records' folder if there's none, and has the phone leave it out of its backups. At every opening, before
  /// Python starts.
  Future<void> keepOutOfBackups();

  /// Has the phone's own browser open [page], one of [testPages]. The app itself only ever asks the hospitals that a person connects to.
  Future<void> openPage(String page);

  /// The app's version, and what kind of phone this is with its system. Never the name a person gave it.
  Future<({String version, String phone})> about();

  /// Opens the page where faults are reported, in the phone's browser: the app itself doesn't go there. The address is in the
  /// phone's own code, so nothing here can have another one opened, or one that tells something.
  Future<void> openIssues();
}

/// All the pages about tests are there, and the browser is sent nowhere else: MainActivity.kt and AppDelegate.swift each check
/// it too. By the letters, before anything reads them as an address: up to that slash every reader takes the same site.
const testPages = 'https://medlineplus.gov/';

/// The phone couldn't.
class PhoneFailed implements Exception {
  PhoneFailed(this.said);

  /// For the person to read.
  final String said;
}

/// The camera isn't to be used: the person said so, or the phone does.
class CameraOff extends PhoneFailed {
  CameraOff() : super(cameraOffSaid);
}

/// The longest side of a scanned page, in pixels, and how good its JPEG is, of 100.
const pageSide = 3000, pageQuality = 85;

/// Files copied for the app.
class Copied {
  Copied(this.folder, this.names, {required this.picked});

  /// Its name in the app's sanguity/tmp. No other lot has the same, and nothing else is in it but the files: 0, 1, …
  final String folder;

  /// In that order, as [nameOf] leaves them.
  final List<String> names;

  /// By the person in the picker; else another app sent them.
  final bool picked;
}

/// They're more than may be added at once.
class TooBig extends PhoneFailed {
  TooBig(super.said);
}

/// They couldn't be copied, and nothing is left of them.
class CopyFailed extends PhoneFailed {
  CopyFailed(super.said);
}

/// A file's name, of what another app says that it is, which may be anything: its last part, without what isn't seen or
/// turns the letters around it about. At most 200 letters, of which its ending stays; "File" when nothing is left.
String nameOf(Object? told) {
  if (told is! String) return _noName;
  final name = told.replaceAll(_unseen, '').split(RegExp(r'[/\\]')).last.trim();
  if (name.isEmpty || name == '.' || name == '..') return _noName;
  final letters = name.runes.toList();
  if (letters.length <= _mostLetters) return name;
  final dot = letters.lastIndexOf(0x2e), ending = dot > letters.length - _mostEnding ? letters.sublist(dot) : <int>[];
  return String.fromCharCodes([...letters.take(_mostLetters - ending.length), ...ending]);
}

const _noName = 'File', _mostLetters = 200, _mostEnding = 12;

/// Controls, ends of lines, half letters, and marks for the direction of writing or with no width.
final _unseen = RegExp(
  r'[\p{Cc}\p{Cs}\p{Zl}\p{Zp}\u{61c}\u{200b}\u{200e}\u{200f}\u{202a}-\u{202e}\u{2060}-\u{206f}\u{feff}\u{fff9}-\u{fffb}\u{e0000}-\u{e007f}]',
  unicode: true,
);

/// A new key to the records: 32 bytes from the phone's own source of secrets.
String newKey() {
  final random = Random.secure();
  return base64.encode(List.generate(32, (_) => random.nextInt(256)));
}

/// The phone the app runs on. An error's own words may hold a path, so they go nowhere.
class RealPhone implements Phone {
  const RealPhone();

  static const _channel = MethodChannel('sanguity/phone');

  /// The phone's store of keys can fall silent, and the app would stay blank. Both phones do what's asked about the key one
  /// after the other (keyQueue in AppDelegate.swift, keyThread in MainActivity.kt), so a keeping that ends after its limit
  /// is still seen by the next reading. It has to stay so: a reading that overtook it could say "none", and a new key made
  /// then would take the place of the records' own.
  ///
  /// On an iPhone the folder is taken out of the backups in that same queue, so a silent store holds that up too. If it's
  /// done after its limit that does no harm: it makes the folder if there's none, and marks it. The limits count from the
  /// asking, and the phone may not even get to it: its main thread can be stuck for half a minute as a service of its own
  /// starts, such as the one that's asked for a screen lock. So this one is as long as the engine's, and only says that it's
  /// slow. They count only the time the app runs, as it may be left just as it's opened.
  static const _readWithin = Duration(seconds: 10),
      _keepWithin = Duration(seconds: 20),
      _keepOutWithin = Duration(seconds: 60);

  @override
  Future<KeyRead> readKeys() async {
    final String? text;
    try {
      text = await _channel.invokeMethod<String>('readKey').withinRunning(_readWithin);
    } catch (e, stack) {
      logBroke('readKey', e, stack);
      return KeyUnreadable();
    }
    if (text == null) return KeyNone();
    final keys = text.split('\n');
    return keys.every(_isKey) ? KeyThere(keys) : KeyUnreadable();
  }

  @override
  Future<void> keepKeys(List<String> keys) async {
    if (keys.isEmpty || !keys.every(_isKey)) throw ArgumentError('Not 32 bytes in base64'); // never which
    await _ask<void>('keepKey', {'text': keys.join('\n')}, keepSaid, within: _keepWithin);
  }

  @override
  Future<bool> saveFile(String path, String name) async =>
      await _ask<bool>('saveFile', {'path': path, 'name': name}, saveSaid) ?? (throw PhoneFailed(saveSaid));

  @override
  Future<bool> pickFile(String to) async =>
      await _ask<bool>('pickFile', {'to': to}, pickSaid) ?? (throw PhoneFailed(pickSaid));

  @override
  Future<Copied?> pickToAdd({required int most}) async {
    try {
      return await _copied('pickToAdd', most);
    } on _Nothing catch (e) {
      return e.busy ? throw CopyFailed(stillCopyingSaid) : null;
    }
  }

  @override
  Stream<Copied> sent({required int most}) {
    late final StreamController<Copied> to;
    var looks = false;
    Future<void> look() async {
      if (looks) return;
      looks = true;
      while (to.hasListener && !to.isPaused) {
        try {
          final came = await _copied('takeSent', most);
          if (came == null) break;
          to.add(came);
        } on _Nothing catch (e) {
          if (e.busy) break; // the phone says so when it's free again
        } on PhoneFailed catch (e) {
          to.addError(e);
          if (e is _Broken) break; // or it would go on for ever
        }
      }
      looks = false;
    }

    // At once, so that a listener that pauses at one keeps the next from being copied
    to = StreamController(sync: true, onListen: () => _look = look, onResume: look, onCancel: () => _look = null);
    return to.stream;
  }

  @override
  ValueListenable<bool> get copying => _copying;

  @override
  Future<void> stopCopying() async {
    try {
      await _channel.invokeMethod<void>('stopCopying');
    } catch (_) {} // there's nobody who copies either
  }

  static final _aLot = RegExp(r'^adding-[0-9a-fA-F-]{36}$');
  static final _copying = ValueNotifier(false);
  static int _copies = 0; // the calls that wait for an answer
  static void Function()? _lookNow; // for what was sent

  static set _look(void Function()? look) {
    _lookNow = look;
    _hear();
    look?.call();
  }

  /// What the phone says by itself: that something was sent, and that a file is being copied.
  static void _hear() => _channel.setMethodCallHandler((call) async {
    if (call.method == 'sent') _lookNow?.call();
    if (call.method == 'copying' && _copies > 0) _copying.value = true;
  });

  /// What the phone copied; null when there's nothing. [_Nothing] when it was stopped, or something else goes on.
  static Future<Copied?> _copied(String what, int most) async {
    _hear();
    _copies++;
    try {
      return switch (await _channel.invokeMethod<Object?>(what, {'most': most})) {
        null => null,
        {'folder': final String folder, 'names': final List<Object?> names, 'picked': final bool picked}
            when _aLot.hasMatch(folder) =>
          Copied(folder, names.map(nameOf).toList(), picked: picked),
        _ => throw _Broken(copySaid),
      };
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'stopped' => _Nothing(busy: false),
        'busy' => _Nothing(busy: true),
        'big' => TooBig(tooBigSaid),
        'many' => TooBig(tooManySaid),
        'room' => CopyFailed(noRoomSaid),
        'none' => CopyFailed(noFileSaid),
        'dropped' => CopyFailed(droppedSaid),
        _ => CopyFailed(copySaid),
      };
    } catch (_) {
      throw _Broken(copySaid);
    } finally {
      if (--_copies == 0) _copying.value = false;
    }
  }

  @override
  bool get scansItself => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<int?> scanPages(String folder) => _page('scanPages', {'folder': folder}, cameraSaid);

  @override
  Future<void> hideScan({required bool hidden}) => _channel.invokeMethod('hideScan', hidden);

  @override
  Future<void> cutPage(String photo, String to, {required Rect part}) => _page<void>('cutPage', {
    'photo': photo,
    'to': to,
    'part': [part.left, part.top, part.right, part.bottom],
  }, photoSaid);

  static Future<T?> _page<T>(String what, Map<String, Object> about, String said) async {
    try {
      return await _channel.invokeMethod<T>(what, {...about, 'side': pageSide, 'quality': pageQuality});
    } catch (e, stack) {
      final why = e is PlatformException ? e.code : null;
      if (why == 'camera') throw CameraOff();
      logBroke(what, e, stack);
      throw PhoneFailed(why == 'room' ? noRoomForPhotoSaid : said);
    }
  }

  @override
  Future<bool> hasRoomForPage() async {
    try {
      return await _channel.invokeMethod<bool>('hasRoomForPage') ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<void> openSettings() => _ask<void>('openSettings', null, settingsSaid);

  @override
  Future<Duration> sinceStart() async => Duration(milliseconds: (await _channel.invokeMethod<int>('sinceStart'))!);

  @override
  Future<void> keepOutOfBackups() =>
      _ask<void>('keepOutOfBackups', null, failedSaid, within: _keepOutWithin, late: tooSlowSaid);

  @override
  Future<({String version, String phone})> about() async {
    final about = await _ask<Map<Object?, Object?>>('about', null, failedSaid);
    if (about case {'version': final String version, 'phone': final String phone}) {
      return (version: version, phone: phone);
    }
    throw PhoneFailed(failedSaid);
  }

  @override
  Future<void> openIssues() => _ask<void>('openIssues', null, issuesSaid);

  @override
  Future<void> openPage(String page) async {
    if (!page.startsWith(testPages)) throw PhoneFailed(browserSaid);
    await _ask<void>('openPage', {'page': page}, browserSaid);
  }

  /// The zone the phone is set to, by its name ("America/New_York"), or null if it doesn't say. Not in [Phone], as only the
  /// engine asks (engine/bridge.dart).
  Future<String?> timeZone() async {
    try {
      return await _channel.invokeMethod<String>('timeZone').withinRunning(const Duration(seconds: 5));
    } catch (_) {
      return null; // the app opens without it
    }
  }

  /// [late] is what to say, if not [said], when the phone took longer than [within].
  Future<T?> _ask<T>(String what, Object? about, String said, {Duration? within, String? late}) async {
    try {
      final answer = _channel.invokeMethod<T>(what, about);
      return await (within == null ? answer : answer.withinRunning(within));
    } catch (e, stack) {
      logBroke(what, e, stack);
      throw PhoneFailed(e is TimeoutException ? late ?? said : said);
    }
  }
}

class _Nothing implements Exception {
  _Nothing({required this.busy});

  /// Whether that's because something else goes on, and not because it was stopped.
  final bool busy;
}

/// The phone's side didn't answer as it should, and won't the next time either.
class _Broken extends CopyFailed {
  _Broken(super.said);
}

bool _isKey(String text) {
  try {
    return base64.decode(text).length == 32;
  } on FormatException {
    return false; // its words would hold the key
  }
}
