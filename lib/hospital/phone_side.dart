/// What only the phone itself can do for a connection to a hospital: make a key that signs and never leaves it, keep what the
/// app needs to fetch again, and open the hospital's own page for signing in, in the phone's browser.
/// The other side is HospitalCalls in Kotlin and PhoneHospital in Swift.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../log.dart';
import '../phone/phone.dart' show PhoneFailed, browserSaid;
import '../running.dart';

const hospitalKeySaid =
    "Your phone couldn't make or use the key for your hospital. Try again, and if that doesn't help, restart your phone.";
const hospitalKeptSaid =
    "Your phone couldn't read or keep the connection to your hospital. Try again, and if that doesn't help, "
    'restart your phone.';

/// Every one of these throws [PhoneFailed] when the phone couldn't, and says "there's none" only where the phone is sure. An id
/// is any text of up to 100 bytes, and not empty. A key and a value may have the same id: they don't know of each other.
abstract class HospitalPhone {
  /// A new one of RSA with 2048 bits, its public half in base64url without padding. A new id for each sign-in: one that has a key
  /// is refused, and keeps it. After a fault there may be a key all the same, so [dropKey] then.
  Future<({String modulus, String exponent})> makeKey(String id);

  /// RS384 (PKCS#1 v1.5), in base64url without padding. [KeyGone] if there's no such key.
  Future<String> sign(String id, Uint8List what);

  /// No error if there's none. One if it may still be there.
  Future<void> dropKey(String id);

  /// The ids of all there are.
  Future<List<String>> keys();

  /// In the phone's secure storage, for this phone only. In place of what's there with that id.
  Future<void> keep(String id, String json);

  /// By their ids. On Android one that can never be read again isn't among them.
  Future<Map<String, String>> kept();

  /// No error if there's none.
  Future<void> dropKept(String id);

  /// Where a hospital's page leads back to this app. On Android an address of sanguity.com, which Android hands to the app that
  /// the site names and to no other. On an iPhone one only the open page can hand over.
  Uri get backTo;

  /// Opens the hospital's [page] over the app. The address it came back with, from [backTo]; null: the person closed the page.
  /// Any app can send such an address on Android while the page is open, so it's only worth something with the state this
  /// sign-in was begun with. A second call ends the first, with null.
  Future<Uri?> signIn(Uri page);
}

/// The phone has no key with that id, for good.
class KeyGone implements Exception {}

/// [HospitalPhone.backTo]. Both are registered at Epic, letter for letter.
Uri backToOn({required bool android}) =>
    Uri.parse(android ? 'https://sanguity.com/app/connected' : 'com.sanguity.app://connected');

/// The phone the app runs on. What a fault says goes nowhere: it may hold an address, and that a code.
class RealHospitalPhone implements HospitalPhone {
  const RealHospitalPhone();

  @override
  Uri get backTo => backToOn(android: Platform.isAndroid);

  static const _channel = MethodChannel('sanguity/hospital');

  /// A phone's chip can take many seconds to find a key.
  static const _makeWithin = Duration(seconds: 60), _within = Duration(seconds: 20);

  static const _keyBytes = 256, _mostIdBytes = 100;

  @override
  Future<({String modulus, String exponent})> makeKey(String id) async {
    final name = _nameOf(id);
    return _ask('makeKey', {'id': name}, hospitalKeySaid, _makeWithin, (came) {
      if (came case {'modulus': final Uint8List modulus, 'exponent': final Uint8List exponent}) {
        final n = _bare(modulus), e = _bare(exponent);
        if (n.length == _keyBytes && n[0] >= 0x80 && e.isNotEmpty) return (modulus: _letters(n), exponent: _letters(e));
      }
      return null;
    });
  }

  @override
  Future<String> sign(String id, Uint8List what) async {
    final name = _nameOf(id);
    return _ask('sign', {'id': name, 'what': what}, hospitalKeySaid, _within, (came) {
      return came is Uint8List && came.length == _keyBytes ? _letters(came) : null;
    });
  }

  @override
  Future<void> dropKey(String id) => _do('dropKey', id, hospitalKeySaid);

  @override
  Future<List<String>> keys() => _ask('keys', null, hospitalKeptSaid, _within, (came) {
    return came is List ? [for (final name in came) _idOf(name as String)] : null;
  });

  @override
  Future<void> keep(String id, String json) => _do('keep', id, hospitalKeptSaid, {'text': json});

  @override
  Future<Map<String, String>> kept() => _ask('kept', null, hospitalKeptSaid, _within, (came) {
    return came is Map ? {for (final one in came.entries) _idOf(one.key as String): one.value as String} : null;
  });

  @override
  Future<void> dropKept(String id) => _do('dropKept', id, hospitalKeptSaid);

  @override
  Future<Uri?> signIn(Uri page) async {
    if (!page.isScheme('https') || page.host.isEmpty || page.userInfo.isNotEmpty) {
      throw ArgumentError('Not a page over https'); // never which
    }
    // As long as the person takes. Wrapped, as no address is an answer too
    final (back,) = await _ask('signIn', {'page': '$page'}, browserSaid, null, (came) {
      if (came == null) return (null,);
      final at = Uri.tryParse(came as String);
      return at != null && at.isScheme(backTo.scheme) && at.host == backTo.host ? (at,) : null;
    });
    return back;
  }

  static Future<void> _do(String what, String id, String said, [Map<String, Object?> more = const {}]) async {
    final name = _nameOf(id);
    await _ask(what, {'id': name, ...more}, said, _within, (_) => true);
  }

  /// What [read] makes of the phone's answer; null there is an answer it mustn't give.
  static Future<T> _ask<T extends Object>(
    String what,
    Object? about,
    String said,
    Duration? within,
    T? Function(Object? came) read,
  ) async {
    try {
      final answer = _channel.invokeMethod<Object?>(what, about);
      return read(await (within == null ? answer : answer.withinRunning(within))) ?? (throw const FormatException());
    } catch (e, stack) {
      if (e is PlatformException && e.code == 'gone') throw KeyGone();
      logBroke(what, e, stack);
      throw PhoneFailed(said);
    }
  }

  /// An id as the phone's side has it: a file's name on Android, so of plain letters only.
  static String _nameOf(String id) {
    final bytes = utf8.encode(id);
    if (bytes.isEmpty || bytes.length > _mostIdBytes) throw ArgumentError('Not an id'); // never which
    return _letters(bytes);
  }

  static String _idOf(String name) => utf8.decode(base64Url.decode(base64Url.normalize(name)));

  static String _letters(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  /// A number without the noughts in front, one of which Android writes before a first bit that's set.
  static Uint8List _bare(Uint8List number) {
    var from = 0;
    while (from < number.length && number[from] == 0) {
      from++;
    }
    return Uint8List.sublistView(number, from);
  }
}
