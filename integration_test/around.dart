/// What the backup's tests share: the app as main.dart starts it, with the real engine and the phone's real key storage. Only
/// the two file sheets, which no test can tap, are copies to and from the app's Documents folder.
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/home_screen.dart';

/// Two backups, the first of which has no password. scripts/test_iphone.sh takes both out of the app's Documents folder, and
/// puts them back.
const openFile = 'open.sanguity', lockedFile = 'locked.sanguity';

/// The one that's saved or picked next.
var backupFile = openFile;

/// Words that no line of an iPhone's own has. scripts/test_iphone.sh reads it here, and looks for its parts in what a run
/// leaves.
const password = 'snorvik47quelbast83dromple';

class CopyingPhone implements Phone {
  CopyingPhone(this._documents);
  final String _documents;
  static const _real = RealPhone();

  /// The name the engine gave the last file saved.
  static String? savedAs;

  @override
  Future<bool> saveFile(String path, String name) async {
    savedAs = name;
    await File(path).copy('$_documents/$backupFile');
    return true;
  }

  @override
  Future<bool> pickFile(String to) async {
    await File('$_documents/$backupFile').copy(to);
    return true;
  }

  @override
  Future<KeyRead> readKeys() => _real.readKeys();
  @override
  Future<void> keepKeys(List<String> keys) => _real.keepKeys(keys);
  @override
  Future<Copied?> pickToAdd({required int most}) => _real.pickToAdd(most: most);
  @override
  Stream<Copied> sent({required int most}) => _real.sent(most: most);
  @override
  ValueListenable<bool> get copying => _real.copying;
  @override
  Future<void> stopCopying() => _real.stopCopying();
  @override
  Future<Duration> sinceStart() => _real.sinceStart();
  @override
  Future<void> keepOutOfBackups() => _real.keepOutOfBackups();
  @override
  Future<({String version, String phone})> about() => _real.about();
  @override
  Future<void> openIssues() => _real.openIssues();
}

/// In the place of the phone's prompt, which nothing can answer on a simulated iPhone.
class SaysYes implements Asker {
  int asked = 0;

  @override
  Future<bool> get phoneHasLock async => true;
  @override
  Future<Asked> ask() async {
    asked++;
    return Asked.yes;
  }

  @override
  Future<void> stop() async {}
}

/// The app's engine: the last one it made.
late Engine engine;

/// Starts the app; the folder the files are in.
Future<String> startApp(WidgetTester tester, Asker asker) async {
  final documents = (await getApplicationDocumentsDirectory()).path;
  final folder = (await getApplicationSupportDirectory()).path, cache = (await getTemporaryDirectory()).path;
  final phone = CopyingPhone(documents);
  await tester.pumpWidget(
    SanguityApp(
      open: () => engine = saysReady(openEngine()),
      phone: phone,
      lock: Lock(asker, phone.sinceStart, File('$folder/lock.json')),
      folder: folder,
      cache: cache,
    ),
  );
  return documents;
}

/// The name where the Overview says whose records they are. The bar over it has it too.
Finder onOverview(String name) => find.descendant(of: find.byType(HomeScreen), matching: find.text(name));

extension OnThePhone on WidgetTester {
  Iterable<String> get _texts => widgetList<Text>(find.byType(Text)).map((text) => text.data ?? '');

  /// Waits until the screen has what [finder] looks for, or says what it has instead, but for the password.
  Future<void> shown(Finder finder, {int seconds = 60}) async {
    final waited = Stopwatch()..start();
    while (finder.evaluate().isEmpty) {
      if (waited.elapsed.inSeconds >= seconds) {
        final said = 'No ${finder.describeMatch(Plurality.one)} after $seconds s. On the screen: ${_texts.join(' | ')}';
        fail(said.replaceAll(password, '(the password)'));
      }
      await pump(const Duration(milliseconds: 100));
    }
  }

  /// Taps it once it takes a tap and has stayed in its place for a second: a page that scrolls by itself, as it does when the
  /// keyboard comes, takes none.
  Future<void> tapOn(String text) async {
    final it = find.text(text), waited = Stopwatch()..start();
    await shown(it);
    await ensureVisible(it);
    Offset? was;
    for (var still = 0; still < 10;) {
      if (waited.elapsed.inSeconds >= 60) fail('"$text" takes no tap, or never stays in its place');
      await pump(const Duration(milliseconds: 100));
      final at = it.hitTestable().evaluate().isEmpty ? null : getCenter(it);
      still = at != null && at == was ? still + 1 : 0;
      was = at;
    }
    await tap(it);
    await pump();
  }

  /// Types it into the field, and again if it isn't there or doesn't stay for a second. On a simulated iPhone a field once
  /// didn't have what was typed; its own keyboard is the likely cause, but nobody has shown that. So each repeat is said, as
  /// it could also be the app's fault, but never what was typed.
  Future<void> typeIn(Finder field, String text) async {
    await shown(field);
    bool has() =>
        state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText)))
            .textEditingValue
            .text ==
        text;
    for (var tries = 0; tries < 5; tries++) {
      if (tries > 0) {
        debugPrint('typed again, try ${tries + 1}');
        // The iPhone can take its keyboard away, and then only a tap brings it back: enterText does nothing for a field that
        // it had last
        await ensureVisible(field);
        await tap(field);
        await pump();
      }
      await enterText(field, text);
      var still = 0;
      while (still < 10 && has()) {
        await pump(const Duration(milliseconds: 100));
        still++;
      }
      if (has()) return;
    }
    fail('What was typed never landed in the field');
  }

  Future<void> shownHome(String name) async {
    await shown(find.text('Records kept on this phone'), seconds: 120);
    await pump(const Duration(seconds: 1)); // the page over it may still be going
    expect(onOverview(name), findsOneWidget);
    // Not findsNothing, which says what's in a field
    expect(find.byType(TextField).evaluate().isEmpty, isTrue, reason: 'there is a text field');
  }
}
