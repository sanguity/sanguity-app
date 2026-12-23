import 'dart:async';
import 'dart:math' show max;

import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_phone.dart';

/// The engine's backups, as its routes_phone.py and phone_backup.py treat them, and the phone's save sheet.
mixin FakeBackups on FakePhone {
  /// Whether a phrase is kept, the one shown but not confirmed, the day of the last one saved,
  /// whether it asks for one, and the file it waits to hear of.
  bool phraseKept = false, asks = false;
  List<String>? unconfirmed;
  String? savedDay, offered;
  int phrases = 0; // how many it made; each has other words

  /// The day it is to the engine.
  String today = '2026-12-23';

  /// What was asked of the backup's routes, with what: "POST done" and so on.
  final backupLog = <(String, Object?)>[];
  List<String> get backupAsked => [for (final (what, _) in backupLog) what];

  /// The next answer to one of them, instead of the engine's own; each once.
  final refuses = <String, (int, Object)>{};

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

  /// The words of the phrase made as number [n].
  static List<String> wordsOf(int n) => [
    for (final word in ['apple', 'pear', 'stone', 'river', 'cloud', 'lamp', 'horse', 'paper', 'window', 'garden'])
      n == 1 ? word : '$word$n',
  ];

  Map<String, Object?> get _backupStatus => {'phrase': phraseKept, 'saved': savedDay, 'ask': asks};

  Future<(int, Object?)> answerBackup(String what, Object? asked) async {
    backupLog.add((what, asked));
    await holds[what]?.future;
    if (refuses.remove(what) case final no?) return no;
    const need = (409, {'detail': 'Make your recovery phrase first.'});
    switch (what) {
      case 'GET ':
        return (200, _backupStatus);
      case 'POST /phrase':
        if (phraseKept) return (409, {'detail': 'You already have a recovery phrase.'});
        unconfirmed = wordsOf(++phrases);
        return (
          200,
          {
            'words': unconfirmed,
            'positions': [3, 7],
          },
        );
      case 'POST /phrase/confirm':
        if (phraseKept) return (409, {'detail': 'You already have a recovery phrase.'});
        final words = unconfirmed;
        if (words == null) return need;
        if (asked case {'w1': final w1, 'w2': final w2} when w1 == words[2] && w2 == words[6]) {
          phraseKept = true;
          unconfirmed = null;
          return (200, {'ok': true});
        }
        return (400, {'detail': "Those aren't the two words. Look at what you wrote down and try again."});
      case 'GET /phrase':
        return phraseKept ? (200, {'words': wordsOf(max(phrases, 1))}) : (404, need.$2);
      case 'POST ':
        if (!phraseKept) return need;
        return (200, {'name': offered = 'Sanguity-backup-$today.sanguity'});
      case 'POST /done':
        final done = asked as Map;
        if (offered != null && done['name'] == offered) {
          if (done['saved'] == true) {
            savedDay = today;
            asks = false;
          }
          offered = null;
        }
        return (200, _backupStatus);
    }
    return (404, {'detail': brokeSaid});
  }
}
