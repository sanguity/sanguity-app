/// On a simulated iPhone, with the real engine and key storage: brings back what backup_make_test.dart saved, from the app's
/// Documents folder, where scripts/test_iphone.sh put it. In one of two states:
///   - the app was removed and installed again, so there are no records, but an iPhone keeps the app's key. The backup without
///     a password is brought back, from the file alone
///   - with --dart-define=RECORDS_THERE=true the records are still there and their key is gone. The backup with a password
///     gives it back. Its keys open the records, so they're kept. A profile the backup doesn't have, which the first run
///     added, and that they have no password, show that they weren't replaced
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/backup.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/overview_screen.dart';

import 'around.dart';

/// Added after the backup was made.
const added = 'Ada Test';

const recordsThere = bool.fromEnvironment('RECORDS_THERE');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();

  /// Backups have no password, and one was saved. From the Overview.
  Future<void> noPassword(WidgetTester tester) async {
    await tester.toBackups();
    await tester.shown(find.textContaining('Backup: saved on '));
    expect(find.text(anyoneSaid), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
    expect(find.text('Show my password'), findsNothing);
  }

  testWidgets('no records and an old key: the welcome, then the backup from its file alone, and its key', (
    tester,
  ) async {
    final before = await phone.readKeys();
    expect(before, isA<KeyThere>(), reason: "an iPhone keeps an app's key when the app is removed");
    // It's the backup's own, so bringing it back would show nothing of the key. Another takes its place, as after a start
    // over
    final other = base64.encode(List.filled(32, 3));
    await phone.keepKeys([other]);

    final asker = SaysYes();
    backupFile = openFile;
    await startApp(tester, asker);
    await tester.shown(find.text('Welcome to Sanguity'), seconds: 90);
    expect(asker.asked, 1); // there's a key, so the lock comes first
    await tester.tapOn('I have a backup');
    await tester.shownHome('Zoë 🌻'); // nothing was asked
    await noPassword(tester);

    final after = await phone.readKeys();
    expect(
      after is KeyThere && after.keys.join() == (before as KeyThere).keys.join(),
      isTrue,
      reason: "the backup's key alone",
    );
    expect(asker.asked, 1); // not again

    // For the next run. The app has no screen for it yet, and lists it from the next opening on
    await engine.post('/api/profiles', {'name': added});
    final me = await engine.get('/api/me') as Map;
    expect([
      for (final profile in me['profiles'] as List) (profile as Map)['name'],
    ], unorderedEquals(['Zoë 🌻', added]));
  }, skip: recordsThere);

  testWidgets('records without their key: their own backup, with a password, gives it back, and they stay', (
    tester,
  ) async {
    expect(await phone.readKeys(), isA<KeyNone>());
    backupFile = lockedFile;
    await startApp(tester, SaysYes());
    await tester.shown(find.text("The key to your records isn't on this phone"), seconds: 90);
    await tester.tapOn('I have a backup');
    await tester.tapOn('Use the backup');
    await tester.shown(find.text('This backup has a password'));
    final field = find.byType(TextField);
    await tester.typeIn(field, '${password}x');
    await tester.tapOn('Open the backup');
    await tester.shown(find.textContaining("That password doesn't open this backup."));
    final typed = tester.widget<TextField>(field).controller!.text;
    expect(typed == '${password}x', isTrue, reason: 'what was typed is in the field still'); // never said here
    await tester.typeIn(field, password);
    await tester.tapOn('Open the backup');
    await tester.shownHome(added); // first by name. The backup doesn't have it, so these are the phone's own
    expect(find.text(keptSaid), findsOneWidget);
    await tester.tap(find.text(added).first); // in the bar
    await tester.tapOn('Zoë 🌻');
    await tester.shown(onOverview('Zoë 🌻'));
    await noPassword(tester); // as they had none
    expect(await phone.readKeys(), isA<KeyThere>());
  }, skip: !recordsThere);
}
