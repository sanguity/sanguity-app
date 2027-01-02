/// What the tests with a backup share: the app as main.dart starts it, with the real engine and the phone's real key
/// storage. Only the two file sheets, which no test can tap, are copies to and from the app's Documents folder.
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
import 'package:sanguity_app/screens/adding/add_sheet.dart' show AddSheet;
import 'package:sanguity_app/screens/frame.dart' show FootBar, PersonButton;
import 'package:sanguity_app/screens/restore_screen.dart' show schedulesComeBackSaid;
import 'package:sanguity_app/screens/today_screen.dart';
import 'package:sanguity_app/screens/records_screen.dart';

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

  /// What's picked next to add: a file's name and what's in it. null: the phone's own picker.
  static (String, List<int>)? toAdd;

  @override
  Future<Copied?> pickToAdd({required int most}) async {
    final (name, bytes) = toAdd ?? (null, null);
    if (name == null) return _real.pickToAdd(most: most);
    // Where, and as, the phone puts them
    final lot = 'adding-${'1' * 36}', app = (await getApplicationSupportDirectory()).path;
    final folder = await Directory('$app/sanguity/tmp/$lot').create(recursive: true);
    await File('${folder.path}/0').writeAsBytes(bytes!);
    return Copied(lot, [name], picked: true);
  }

  @override
  Stream<Copied> sent({required int most}) => _real.sent(most: most);
  @override
  ValueListenable<bool> get copying => _real.copying;
  @override
  Future<void> stopCopying() => _real.stopCopying();

  /// The pages an iPhone's own scanner comes back with next: a simulated one has no camera, and nothing can tap that page. On Android
  /// they come in the camera's place, whose made-up picture has no words. null: the phone's own way.
  static List<List<int>>? toScan;

  @override
  bool get scansItself => toScan != null || _real.scansItself;
  @override
  Future<int?> scanPages(String folder) async {
    final pages = toScan;
    if (pages == null) return _real.scanPages(folder);
    await Directory(folder).create(recursive: true);
    for (final (index, page) in pages.indexed) {
      await File('$folder/$index').writeAsBytes(page);
    }
    return pages.length;
  }

  @override
  Future<void> hideScan({required bool hidden}) => _real.hideScan(hidden: hidden);
  @override
  Future<void> cutPage(String photo, String to, {required Rect part}) => _real.cutPage(photo, to, part: part);
  @override
  Future<bool> hasRoomForPage() => _real.hasRoomForPage();
  @override
  Future<void> openSettings() => _real.openSettings();
  @override
  Future<Duration> sinceStart() => _real.sinceStart();
  @override
  Future<void> keepOutOfBackups() => _real.keepOutOfBackups();
  @override
  Future<void> openPage(String page) => _real.openPage(page);
  @override
  Future<({String version, String phone})> about() => _real.about();
  @override
  Future<void> openIssues() => _real.openIssues();
}

/// In the place of the phone's prompt, which nothing can answer on a simulated iPhone.
class SaysYes implements Asker {
  int asked = 0;

  /// The next answer is a no.
  bool refusesOnce = false;

  @override
  Future<bool> get phoneHasLock async => true;
  @override
  Future<Asked> ask() async {
    asked++;
    final refuses = refusesOnce;
    refusesOnce = false;
    return refuses ? Asked.no : Asked.yes;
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

/// The Overview, of this person.
Finder onOverview(String name) => find.byWidgetPredicate((it) => it is TodayScreen && it.profile.name == name);

/// The greeting on Today with that name, which is the only place there that has it.
Finder greets(String name) =>
    find.textContaining(RegExp('^Good (morning|afternoon|evening), ${RegExp.escape(name)}\$'));

/// "+", at the foot.
final plus = find.byTooltip('Add something');

extension OnThePhone on WidgetTester {
  Iterable<String> get _texts =>
      widgetList<Text>(find.byWidgetPredicate((it) => it is Text)).map((text) => text.data ?? '');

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

  /// Waits until there's exactly one of it: while one page slides over another, which takes an iPhone longer, both are there.
  Future<void> alone(Finder it) async {
    await shown(it);
    final waited = Stopwatch()..start();
    while (it.evaluate().length != 1) {
      if (waited.elapsed.inSeconds >= 60) {
        fail(
          '${it.evaluate().length} on the screen after 60 s: ${it.describeMatch(Plurality.many)}'.replaceAll(
            password,
            '(the password)',
          ),
        );
      }
      await pump(const Duration(milliseconds: 100));
    }
  }

  /// Taps it once it takes a tap and has stayed in its place for a second: a page that scrolls by itself, as it does when the
  /// keyboard comes to a field just typed in, takes none, and may put it off the screen again.
  Future<void> tapOn(String text) => tapOnIt(find.text(text));

  Future<void> tapOnIt(Finder it) async {
    final waited = Stopwatch()..start();
    await alone(it);
    await ensureVisible(it);
    Offset? was;
    for (var still = 0; still < 10;) {
      if (waited.elapsed.inSeconds >= 60) {
        final at = it.evaluate().isEmpty ? 'gone' : 'at ${getRect(it)}';
        fail('${it.describeMatch(Plurality.one)}, $at: it takes no tap, or never stays in its place');
      }
      await pump(const Duration(milliseconds: 100));
      final at = it.hitTestable().evaluate().isEmpty ? null : getCenter(it);
      if (at == null && it.evaluate().isNotEmpty) await ensureVisible(it);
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
    await alone(field);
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

  /// From the first page of an app without records, once it's there: the first person, by this name.
  Future<void> startsAs(String name, {int seconds = 90}) async {
    await shown(find.text('Get started'), seconds: seconds);
    await tapOn('Get started');
    await typeIn(find.byType(TextField), name);
    await tapOn('Go on');
  }

  /// From the first page, once it's there: the backup that's picked next ([backupFile]). The page before the picker says first
  /// what comes back with it.
  Future<void> bringsBack() async {
    await shown(find.text('Get started'), seconds: 90);
    await tapOn('I have a backup');
    await shown(find.text(schedulesComeBackSaid));
    await tapOn('Choose the file');
  }

  /// Ticks a dose, by the button that does it, until [done] is there. Whether it's more than two hours ahead depends on when this
  /// runs; it's asked about then, and was taken.
  Future<void> ticks(Finder it, {required Finder done}) async {
    await tapOnIt(it);
    final yes = find.text('Yes, I took it'), waited = Stopwatch()..start();
    while (done.evaluate().isEmpty && yes.evaluate().isEmpty && waited.elapsed.inSeconds < 60) {
      await pump(const Duration(milliseconds: 100));
    }
    if (yes.evaluate().isNotEmpty) await tapOnIt(yes);
    await shown(done);
  }

  /// The script that runs the test takes a picture of the screen now, as it reads this. Never of a real person's records.
  Future<void> picture(String name) async {
    debugPrint('Picture: $name');
    for (var i = 0; i < 40; i++) {
      await pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shownHome(String name) async {
    // (the greeting is there before any answer; the engine's own headline comes with whatever else it says there)
    await shown(find.descendant(of: onOverview(name), matching: find.byKey(TodayScreen.headline)), seconds: 120);
    expect(greets(name), findsOneWidget);
    await pump(const Duration(seconds: 1)); // the page over it may still be going
    expect(find.descendant(of: onOverview(name), matching: find.byType(Text)), findsWidgets);
    // Not findsNothing, which says what's in a field
    expect(find.byType(TextField).evaluate().isEmpty, isTrue, reason: 'there is a text field');
  }

  /// The one page that was scanned, saved.
  Future<void> savesAs(String title, {String? picture}) async {
    await shown(find.text('1 page'), seconds: 120);
    await typeIn(find.byType(TextField), title);
    if (picture != null) await this.picture(picture);
    await tapOn('Save');
    await tapOn("I don't know"); // what date is on it
    await shown(find.text('Saved'), seconds: 120);
    await tapOn('Done');
  }

  /// The two places at the foot, also from a page that has them only behind it.
  Future<void> _toFoot(String said) async {
    final it = find.descendant(of: find.byType(FootBar), matching: find.text(said)), back = find.byTooltip('Back');
    for (var i = 0; i < 4; i++) {
      final isThere = await _whichever({it: '"$said" at the foot', back: 'a way back'}) == it;
      await tapOnIt(isThere ? it : back);
      if (isThere) return;
    }
    fail('Four ways back, and still no "$said" at the foot');
  }

  /// The first of these that takes a tap, once the same one has taken it for a second and stayed in its place: a page that's
  /// closing still covers what's under it, and has a way back that's about to go.
  Future<Finder> _whichever(Map<Finder, String> ways) async {
    final waited = Stopwatch()..start();
    (Finder, Offset)? was;
    for (var still = 0; ;) {
      final it = ways.keys.where((way) => way.hitTestable().evaluate().isNotEmpty).firstOrNull;
      final now = it == null ? null : (it, getCenter(it.hitTestable().first));
      still = now != null && now == was ? still + 1 : 0;
      if (it != null && still >= 10) return it;
      was = now;
      if (waited.elapsed.inSeconds >= 60) {
        final said =
            'After 60 s none of these takes a tap and stays in its place: ${ways.values.join(', ')}. '
            'On the screen: ${_texts.join(' | ')}';
        fail(said.replaceAll(password, '(the password)'));
      }
      await pump(const Duration(milliseconds: 100));
    }
  }

  /// "+", and one of the ways in its sheet, by its name: Today has the same ones where there are no records.
  Future<void> adds(String way) async {
    await tapOnIt(plus);
    await tapOnIt(find.descendant(of: find.byType(AddSheet), matching: find.text(way)));
  }

  Future<void> toToday() => _toFoot('Today');

  /// Records itself: where a page of it is open still, which has a way back, a second tap leads there.
  Future<void> toRecords() async {
    final itself = find.byType(RecordsScreen), ways = {itself: 'Records', find.byTooltip('Back'): 'a way back'};
    await _toFoot('Records');
    if (await _whichever(ways) == itself) return;
    await _toFoot('Records');
    if (await _whichever(ways) != itself) fail('Records tapped twice, and a page of it still shows');
  }

  /// One of the pages of Records, by its name there: Labs, Medicines, Papers.
  Future<void> to(String page) async {
    await toRecords();
    await tapOn(page);
    await _leftRecords();
  }

  /// Until Records itself is out of sight: its latest have the same words as the page that comes over it.
  Future<void> _leftRecords() async {
    final waited = Stopwatch()..start();
    while (find.byType(RecordsScreen).evaluate().isNotEmpty) {
      if (waited.elapsed.inSeconds >= 60) fail('60 s after a tap Records itself shows still');
      await pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> toTimeline() async {
    await toRecords();
    await tapOn('See all');
    await _leftRecords();
  }

  /// Whose records these are, and what's behind their initial: [said] is a row of that sheet.
  Future<void> toPerson() => tapOnIt(find.byType(PersonButton));
  Future<void> behindInitial(String said) async {
    await toPerson();
    await tapOnIt(find.widgetWithText(ListTile, said));
  }

  Future<void> toBackups() async {
    await behindInitial('Backups');
    await shown(find.text('Make a backup'));
  }
}
