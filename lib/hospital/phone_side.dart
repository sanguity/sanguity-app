/// What only the phone itself can do for a hospital's connection: hold the key that signs, keep a few words in its secure
/// storage, and show the hospital's own page to sign in.
library;

import 'dart:typed_data';

/// The phone has no key of that id, for good. Any other fault says nothing of whether there is one.
class KeyGone implements Exception {}

abstract class HospitalPhone {
  /// RSA 2048, base64url without padding. An old one of that [id] is replaced.
  Future<({String modulus, String exponent})> makeKey(String id);

  /// RS384 (PKCS#1 v1.5), base64url. Throws [KeyGone] if there's none.
  Future<String> sign(String id, Uint8List what);

  /// No error if there's none.
  Future<void> dropKey(String id);

  Future<List<String>> keys();

  /// In the phone's secure storage, on this phone only.
  Future<void> keep(String id, String json);

  Future<Map<String, String>> kept();

  Future<void> dropKept(String id);

  /// Shows the hospital's [page]: the address it came back with, or null where the person closed it.
  Future<Uri?> signIn(Uri page);
}
