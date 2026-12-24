/// On a phone without the app, with the real engine: scripts/test_android.sh and scripts/test_iphone.sh run it on simulated ones.
/// A page is scanned, saved, and shown under Documents. On Android the camera is the simulated phone's own, with its made-up
/// picture, and the script allows it. A simulated iPhone has none, so there a photo of a made-up letter (PAGE) stands in for what
/// its own scanner comes back with.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/screens/documents/document_page.dart';
import 'package:sanguity_app/screens/scan_screen.dart';

import 'around.dart';

/// The scripts look for a word of it in the phone's log, where it may not be.
const title = 'Quorvelin letter';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a page is scanned, saved and shown, and no picture of it is left', (tester) async {
    if (Platform.isIOS) {
      CopyingPhone.toScan = [await File(const String.fromEnvironment('PAGE')).readAsBytes()];
    }
    await startApp(tester, SaysYes());
    await tester.shown(find.text('Who are these records for?'), seconds: 90);
    await tester.typeIn(find.byType(TextField), 'Ben');
    await tester.tapOn('Start');
    await tester.shownHome('Ben');

    await tester.tapOnIt(find.byTooltip('Add records'));
    await tester.tapOn('Scan a page');
    if (Platform.isAndroid) {
      debugPrint('Allow: the camera');
      final takes = find.descendant(
        of: find.byType(ScanScreen),
        matching: find.byWidgetPredicate((it) => it is FilledButton && it.onPressed != null),
      );
      await tester.shown(takes, seconds: 120);
      await tester.picture('scan-camera');
      await tester.tapOnIt(takes);
      await tester.tapOn('Done');
    }
    await tester.shown(find.text('1 page'), seconds: 120);
    await tester.typeIn(find.byType(TextField), title);
    await tester.picture('scan-page');
    await tester.tapOn('Save');
    await tester.shown(find.text('Saved'), seconds: 120);
    await tester.tapOn('Done');

    await tester.tapOn('More');
    await tester.tapOn('Documents');
    await tester.tapOn(title);
    await tester.shown(find.byType(DocumentPage));
    // The engine's reader opened it and drew its page
    await tester.shown(find.byWidgetPredicate((it) => it is RawImage && it.image != null), seconds: 120);
    await tester.picture('scan-document');

    final tmp = Directory('${(await getApplicationSupportDirectory()).path}/sanguity/tmp');
    for (final name in ['scan', 'scanning']) {
      final folder = Directory('${tmp.path}/$name');
      expect(folder.existsSync() ? folder.listSync() : const <Object>[], isEmpty, reason: name);
    }
    final photos = (await getTemporaryDirectory()).listSync().where((it) => it.path.endsWith('.jpg'));
    expect(photos, isEmpty);
  });
}
