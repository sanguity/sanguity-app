import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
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

  /// The app's own folder, where the files of [toAdd] and of what's sent are then put; null: nowhere.
  String? home;
  int _lots = 0;

  Copied _copied(List<String> names, {required bool picked}) {
    final folder = 'adding-${(_lots++).toRadixString(16).padLeft(36, '0')}';
    if (home case final home?) {
      for (final (index, name) in names.indexed) {
        File('$home/sanguity/tmp/$folder/$index')
          ..createSync(recursive: true)
          ..writeAsStringSync(name);
      }
    }
    return Copied(folder, names, picked: picked);
  }

  /// What picking files to add comes to: their names, or null for none; or [addFails]. While [adding] is set it goes on.
  List<String>? toAdd;
  PhoneFailed? addFails;
  Completer<void>? adding;

  /// The limits files were asked for with, and how often the copying was stopped.
  final mosts = <int>[];
  int stops = 0;

  @override
  final ValueNotifier<bool> copying = ValueNotifier(false);

  /// What other apps sent and nobody took yet: names, or a failure.
  final unsent = <Object>[];
  StreamController<Copied>? _sent;

  void send(Object sent, {bool picked = false}) {
    unsent.add(picked ? (sent as List<String>, picked: true) : sent);
    _deliver();
  }

  void _deliver() {
    while (unsent.isNotEmpty && (_sent?.hasListener ?? false) && !_sent!.isPaused) {
      switch (unsent.removeAt(0)) {
        case final List<String> names:
          _sent!.add(_copied(names, picked: false));
        case (final List<String> names, picked: true):
          _sent!.add(_copied(names, picked: true));
        case final failure:
          _sent!.addError(failure);
      }
    }
  }

  @override
  Stream<Copied> sent({required int most}) {
    mosts.add(most);
    return (_sent = StreamController(sync: true, onListen: _deliver, onResume: _deliver)).stream;
  }

  @override
  Future<Copied?> pickToAdd({required int most}) async {
    mosts.add(most);
    await adding?.future;
    if (addFails case final failure?) throw failure;
    return toAdd == null ? null : _copied(toAdd!, picked: true);
  }

  @override
  Future<void> stopCopying() async => stops++;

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

  /// The pages the browser was asked for.
  final opened = <String>[];
  bool browserFails = false;

  @override
  Future<void> openPage(String page) async {
    if (browserFails) throw PhoneFailed(browserSaid);
    opened.add(page);
  }

  @override
  Future<Duration> sinceStart() async => now;

  @override
  Future<void> keepOutOfBackups() async {
    if (backupsFail) throw PhoneFailed('It went wrong.');
    keptOut++;
  }

  /// Whether it has a page of its own for scanning, and what comes of each time that's asked for: the pages, null for left, or a
  /// failure.
  @override
  bool scansItself = false;
  final scanned = <Object?>[];
  int scansAsked = 0;

  /// Whether the folder for the pages was there as that page opened: if the app ends then, it's what tells of it.
  bool? hadFolder;

  @override
  Future<int?> scanPages(String folder) async {
    scansAsked++;
    hadFolder = Directory(folder).existsSync();
    final came = scanned.removeAt(0);
    if (came is Completer<List<Uint8List>?>) return _placed(await came.future, folder);
    if (came is PhoneFailed) throw came;
    return _placed(came as List<Uint8List>?, folder);
  }

  /// Whether its page for that is out of sight.
  bool isHidden = false;
  @override
  Future<void> hideScan({required bool hidden}) async => isHidden = hidden;

  int? _placed(List<Uint8List>? pages, String folder) {
    if (pages == null) return null;
    Directory(folder).createSync(recursive: true);
    for (final (index, page) in pages.indexed) {
      File('$folder/$index').writeAsBytesSync(page);
    }
    return pages.length;
  }

  /// The parts pages were made of; and why the next one can't be.
  final cuts = <Rect>[];
  PhoneFailed? cutFails;

  @override
  Future<void> cutPage(String photo, String to, {required Rect part}) async {
    cuts.add(part);
    await cutting?.future;
    if (!File(to).parent.existsSync()) throw PhoneFailed(photoSaid);
    if (cutFails case final failure?) throw failure;
    File(photo).copySync(to);
  }

  /// While it's set, making a page takes that long.
  Completer<void>? cutting;

  bool roomForPage = true;
  @override
  Future<bool> hasRoomForPage() async => roomForPage;

  int settingsOpened = 0;
  bool settingsFail = false;

  @override
  Future<void> openSettings() async {
    settingsOpened++;
    if (settingsFail) throw PhoneFailed(settingsSaid);
  }

  /// Whether the phone says what it is, and how often the browser was asked for the page to report a fault.
  bool aboutFails = false;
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
