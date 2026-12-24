import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Whose records were looked at last, for the next opening. The file has the profile's number and never a name, as it
/// isn't encrypted.
class LastProfile extends ChangeNotifier {
  LastProfile(this._settings);
  final File _settings;
  late int? _id = _read();

  /// null: nobody chose one yet. It may be one that isn't there any more.
  int? get id => _id;

  /// It counts until the app ends, also where it can't be kept: the next opening then shows another profile first, and
  /// says whose it is.
  void choose(int id) {
    if (id == _id) return;
    _id = id;
    notifyListeners();
    try {
      // Whole or not at all. At once: it's a few bytes
      File('${_settings.path}.new')
        ..writeAsStringSync(jsonEncode({'profile': id}), flush: true)
        ..renameSync(_settings.path);
    } on FileSystemException {
      return;
    }
  }

  /// For when other records take these ones' place, where the number may be somebody else's.
  void forget() {
    _id = null;
    notifyListeners();
    try {
      _settings.deleteSync();
    } on FileSystemException {
      return; // there was none
    }
  }

  int? _read() {
    try {
      if (jsonDecode(_settings.readAsStringSync()) case {'profile': final int id}) return id;
    } catch (_) {} // none yet, or damaged
    return null;
  }
}
