import 'dart:async';
import 'dart:io';

import 'package:sanguity_app/phone/phone.dart';

/// The phone, played by the test: set what it answers, look at what it was asked.
class FakePhone implements Phone {
  /// What reading the key comes to; [keepKeys] sets it, as on a phone.
  KeyRead keys = KeyNone();
  Duration now = const Duration(hours: 1);

  /// What the sheets come to: true, or false for cancelled. [picked] is the file that's then copied.
  bool saves = true, picks = true;
  List<int> picked = const [];

  /// Whether that call throws [PhoneFailed].
  bool keepFails = false, saveFails = false, pickFails = false, backupsFail = false;

  /// The names files were saved under, and how often the folder was kept out of backups.
  final saved = <String>[];
  int keptOut = 0;

  @override
  Future<KeyRead> readKeys() async => keys;

  @override
  Future<void> keepKeys(List<String> keys) async {
    if (keepFails) throw PhoneFailed(keepSaid);
    this.keys = KeyThere([...keys]);
  }

  @override
  Future<bool> saveFile(String path, String name) async {
    if (saveFails) throw PhoneFailed(saveSaid);
    if (saves) saved.add(name);
    return saves;
  }

  @override
  Future<bool> pickFile(String to) async {
    if (pickFails) throw PhoneFailed(pickSaid);
    if (picks) File(to).writeAsBytesSync(picked); // at once: a widget test's clock doesn't wait for the disk
    return picks;
  }

  @override
  Future<Duration> sinceStart() async => now;

  @override
  Future<void> keepOutOfBackups() async {
    if (backupsFail) throw PhoneFailed('It went wrong.');
    keptOut++;
  }

  /// Whether the phone says what it is, and opens its browser; and how often it was asked for that.
  bool aboutFails = false, browserFails = false;
  int issuesOpened = 0;

  /// The browser comes only once this is complete.
  Completer<void>? browserComes;

  @override
  Future<({String version, String phone})> about() async {
    if (aboutFails) throw PhoneFailed('It went wrong.');
    return (version: '1.2.3', phone: 'Google Pixel 7, Android 15');
  }

  @override
  Future<void> openIssues() async {
    issuesOpened++;
    await browserComes?.future;
    if (browserFails) throw PhoneFailed(issuesSaid);
  }
}
