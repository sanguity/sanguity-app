import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_phone.dart';

const shortSaid = 'Use at least 12 characters. A few unrelated words are easy to remember.';
const unreadableSaid =
    "The password kept on this phone can't be read, and backups need it. Turn it off, then add one again.";

/// What the engine answered about backups that lack something, by name (scripts/make_backup_answers.py).
final recordedBackups = (jsonDecode(File('testdata/backup.json').readAsStringSync()) as Map)
    .cast<String, Map<String, dynamic>>();

/// What it says that one lacks: "gone" has a file missing, "both" also some that are damaged.
String lacksOf(String name) => (recordedBackups['$name.made']!['answer'] as Map)['said'] as String;

/// The engine's backups, as its routes_phone.py and phone_backup.py treat them, and the phone's save sheet.
mixin FakeBackups on FakePhone {
  /// The password kept, and whether it can't be read; whether it asks for a backup; the day of the last one saved, and the
  /// file it waits to hear of.
  String? password;
  bool passwordUnreadable = false, asks = false;
  String? savedDay, offered;

  /// What each new file lacks, and what the last one saved lacks, in the engine's words. An [older] engine says neither.
  Object? lacks, savedLacks;
  bool older = false;

  /// The day it is to the engine.
  String today = '2026-12-23';

  /// What was asked of the backup's routes, with what: "POST /done" and so on.
  final backupLog = <(String, Object?)>[];
  List<String> get backupAsked => [for (final (what, _) in backupLog) what];

  /// The next answer to one of them, instead of the engine's own; each once.
  final refuses = <String, (int, Object)>{};

  /// These are done, and then answered with an error; each once.
  final breaks = <String>{};

  /// One of them takes until this is completed.
  final holds = <String, Completer<void>>{};

  /// While this is set the save sheet is up, or its copy under way: complete it to answer.
  Completer<bool>? sheet;
  bool _sheetUp = false;
  final savedFrom = <String>[];

  @override
  Future<bool> saveFile(String path, String name) async {
    if (_sheetUp) throw PhoneFailed(saveSaid);
    savedFrom.add(path);
    backupLog.add(('sheet', name));
    if (sheet case final sheet?) {
      _sheetUp = true;
      try {
        return await sheet.future;
      } finally {
        _sheetUp = false;
      }
    }
    return super.saveFile(path, name);
  }

  Map<String, Object?> get _backupStatus => {
    'password': password != null,
    'saved': savedDay,
    'ask': asks,
    if (!older) 'lacks_said': savedLacks,
  };

  Future<(int, Object?)> answerBackup(String what, Object? asked) async {
    backupLog.add((what, asked));
    await holds[what]?.future;
    if (refuses.remove(what) case final no?) return no;
    final answer = _answer(what, asked);
    return breaks.remove(what) ? (500, {'detail': brokeSaid}) : answer;
  }

  (int, Object?) _answer(String what, Object? asked) {
    const unreadable = (409, {'detail': unreadableSaid});
    switch (what) {
      case 'GET ':
        return (200, _backupStatus);
      case 'GET /password':
        if (passwordUnreadable) return unreadable;
        return password == null ? (404, {'detail': 'There is no password.'}) : (200, {'password': password});
      case 'POST /password':
        final typed = ((asked as Map)['password'] as String).trim();
        if (typed.length < 12) return (400, {'detail': shortSaid});
        password = typed;
        passwordUnreadable = false;
        return (200, _backupStatus);
      case 'DELETE /password':
        password = null;
        passwordUnreadable = false;
        return (200, _backupStatus);
      case 'POST ':
        if (passwordUnreadable) return unreadable;
        return (200, {'name': offered = 'Sanguity-backup-$today.sanguity', 'said': ?older ? null : lacks});
      case 'POST /done':
        final done = asked as Map;
        if (offered != null && done['name'] == offered) {
          if (done['saved'] == true) {
            savedDay = today;
            savedLacks = lacks;
            asks = false;
          }
          offered = null;
        }
        return (200, _backupStatus);
    }
    return (404, {'detail': brokeSaid});
  }
}
