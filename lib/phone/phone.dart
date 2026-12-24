/// What only the phone itself can do: keep the key to the records, open its file sheets, tell a time nobody can set, its
/// time zone and what it is, and open its browser at one page.
/// The other side is PhoneKey and PhoneFiles, in Kotlin and in Swift.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../engine/engine.dart' show failedSaid, tooSlowSaid;
import '../log.dart';

const saveSaid = "Sanguity couldn't save the file there. Try again, or choose another place.";
const pickSaid = "Sanguity couldn't read that file. Try again, or choose another copy.";
const keepSaid =
    "Your phone couldn't keep the key to your records, so nothing was changed. Try again, and if that doesn't help, "
    'restart your phone.';
const issuesSaid = "Your phone couldn't open the page. You can find it at github.com/sanguity/sanguity-app/issues.";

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

  /// Since the phone was started, its sleep included. Nobody can set it, as they can the time of day.
  Future<Duration> sinceStart();

  /// Makes the records' folder if there's none, and has the phone leave it out of its backups. At every opening, before
  /// Python starts.
  Future<void> keepOutOfBackups();

  /// The app's version, and what kind of phone this is with its system. Never the name a person gave it.
  Future<({String version, String phone})> about();

  /// Opens the page where faults are reported, in the phone's browser: the app itself has no internet. The address is in the
  /// phone's own code, so nothing here can have another one opened, or one that tells something.
  Future<void> openIssues();
}

/// The phone couldn't.
class PhoneFailed implements Exception {
  PhoneFailed(this.said);

  /// For the person to read.
  final String said;
}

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
  /// slow.
  static const _readWithin = Duration(seconds: 10),
      _keepWithin = Duration(seconds: 20),
      _keepOutWithin = Duration(seconds: 60);

  @override
  Future<KeyRead> readKeys() async {
    final String? text;
    try {
      text = await _channel.invokeMethod<String>('readKey').timeout(_readWithin);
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

  /// The zone the phone is set to, by its name ("America/New_York"), or null if it doesn't say. Not in [Phone], as only the
  /// engine asks (engine/bridge.dart).
  Future<String?> timeZone() async {
    try {
      return await _channel.invokeMethod<String>('timeZone').timeout(const Duration(seconds: 5));
    } catch (_) {
      return null; // the app opens without it
    }
  }

  /// [late] is what to say, if not [said], when the phone took longer than [within].
  Future<T?> _ask<T>(String what, Object? about, String said, {Duration? within, String? late}) async {
    try {
      final answer = _channel.invokeMethod<T>(what, about);
      return await (within == null ? answer : answer.timeout(within));
    } catch (e, stack) {
      logBroke(what, e, stack);
      throw PhoneFailed(e is TimeoutException ? late ?? said : said);
    }
  }
}

bool _isKey(String text) {
  try {
    return base64.decode(text).length == 32;
  } on FormatException {
    return false; // its words would hold the key
  }
}
