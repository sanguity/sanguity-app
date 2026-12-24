/// On a phone without the app, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones.
/// A page is scanned, saved, and shown under Documents; its words are read, and a search finds it by one of them. The page is a
/// photo of a made-up letter (PAGE), in the place of what an iPhone's own scanner comes back with: a simulated one has none. On
/// Android the camera is tried first, the simulated phone's own with its made-up picture, and the script allows it. As nothing can be
/// read in that, the letter comes after it.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/screens/documents/document_page.dart';
import 'package:sanguity_app/screens/scan_screen.dart';

import 'around.dart';

/// The scripts look for a word of each in the phone's log, where none may be.
const photo = 'Quorvelin photo', title = 'Quorvelin letter', searched = 'colleague';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // (Its name goes to a log that mustn't have a document's)
  testWidgets('a page is scanned, saved, shown and found by a word on it, and no picture of it is left', (
    tester,
  ) async {
    await startApp(tester, SaysYes());
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.typeIn(find.byType(TextField), 'Ben');
    await tester.tapOn('Start');
    await tester.shownHome('Ben');

    if (Platform.isAndroid) {
      await tester.tapOnIt(find.byTooltip('Add records'));
      await tester.tapOn('Scan a page');
      debugPrint('Allow: the camera');
      final takes = find.descendant(
        of: find.byType(ScanScreen),
        matching: find.byWidgetPredicate((it) => it is FilledButton && it.onPressed != null),
      );
      await tester.shown(takes, seconds: 120);
      await tester.picture('scan-camera');
      await tester.tapOnIt(takes);
      await tester.tapOn('Done');
      await tester.savesAs(photo);
    }
    CopyingPhone.toScan = [await File(const String.fromEnvironment('PAGE')).readAsBytes()];
    await tester.tapOnIt(find.byTooltip('Add records'));
    await tester.tapOn('Scan a page');
    await tester.savesAs(title, picture: 'scan-page');

    await tester.tapOn('More');
    await tester.tapOn('Documents');
    if (Platform.isAndroid) {
      await tester.opens(photo);
      await tester.tapOnIt(find.byTooltip('Back'));
    }
    await tester.opens(title);
    await tester.picture('scan-document');
    await tester.tapOnIt(find.byTooltip('Back'));

    // The engine reads the words by itself, a while after it's saved. No title has this one
    final waited = Stopwatch()..start();
    do {
      if (waited.elapsed.inMinutes >= 5) fail("Its words weren't read in 5 minutes, or they aren't right");
      await tester.typeIn(find.byType(TextField), '');
      await tester.shown(find.text(title));
      await tester.typeIn(find.byType(TextField), searched);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    } while (find.text(title).evaluate().isEmpty);
    expect(find.text(photo), findsNothing);

    final tmp = Directory('${(await getApplicationSupportDirectory()).path}/sanguity/tmp');
    for (final name in ['scan', 'scanning']) {
      final folder = Directory('${tmp.path}/$name');
      expect(folder.existsSync() ? folder.listSync() : const <Object>[], isEmpty, reason: name);
    }
    final photos = (await getTemporaryDirectory()).listSync().where((it) => it.path.endsWith('.jpg'));
    expect(photos, isEmpty);
  });
}

extension on WidgetTester {
  /// The one page that was scanned, saved.
  Future<void> savesAs(String title, {String? picture}) async {
    await shown(find.text('1 page'), seconds: 120);
    await typeIn(find.byType(TextField), title);
    if (picture != null) await this.picture(picture);
    await tapOn('Save');
    await shown(find.text('Saved'), seconds: 120);
    await tapOn('Done');
  }

  /// A document's page, from the list. The engine's reader opens it and draws its page.
  Future<void> opens(String title) async {
    await tapOn(title);
    await shown(find.byType(DocumentPage));
    await shown(find.byWidgetPredicate((it) => it is RawImage && it.image != null), seconds: 120);
  }
}
