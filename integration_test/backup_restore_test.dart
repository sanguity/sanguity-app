/// On a simulated iPhone, with the real engine and key storage: brings back what backup_make_test.dart saved, from the app's
/// Documents folder, where scripts/test_iphone.sh put it. In one of two states:
///   - the app was removed and installed again, so there are no records, but an iPhone keeps the app's key
///   - with --dart-define=RECORDS_THERE=true the records are still there and their key is gone. The backup's keys open them,
///     so they're kept. A profile the backup doesn't have, which the first run added, shows that they weren't replaced
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'around.dart';

/// Added after the backup was made.
const added = 'Ada Test';

const recordsThere = bool.fromEnvironment('RECORDS_THERE');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const phone = RealPhone();

  Future<List<String>> bringBack(WidgetTester tester, String documents) async {
    await tester.tapOn('Choose the file');
    await tester.shown(find.byType(TextField));
    final words = File('$documents/$wordsFile').readAsStringSync();
    await tester.enterText(find.byType(TextField), words);
    await tester.tapOn('Bring them back');
    await tester.shownHome('Zoë 🌻');
    expect(find.textContaining('Backup: saved on '), findsOneWidget);
    return words.split(' ');
  }

  testWidgets('no records and an old key: the welcome, then the backup and its key', (tester) async {
    final before = await phone.readKeys();
    expect(before, isA<KeyThere>(), reason: "an iPhone keeps an app's key when the app is removed");
    // It's the backup's own, so bringing it back would show nothing of the key. Another takes its place, as after a start
    // over
    final other = base64.encode(List.filled(32, 3));
    await phone.keepKeys([other]);

    final asker = SaysYes();
    final documents = await startApp(tester, asker);
    await tester.shown(find.text('Welcome to Sanguity'), seconds: 90);
    expect(asker.asked, 1); // there's a key, so the lock comes first
    await tester.tapOn('I have a backup');
    final words = await bringBack(tester, documents);

    final after = await phone.readKeys();
    expect(
      after is KeyThere && after.keys.join() == (before as KeyThere).keys.join(),
      isTrue,
      reason: "the backup's key alone",
    );
    await tester.tapOn('Show my recovery phrase');
    expect((await tester.tenWords()).join() == words.join(), isTrue, reason: 'the same ten words'); // never said here
    expect(asker.asked, 2);

    // For the next run. The app has no screen for it yet
    await engine.post('/api/profiles', {'name': added});
    final me = await engine.get('/api/me') as Map;
    expect([
      for (final profile in me['profiles'] as List) (profile as Map)['name'],
    ], unorderedEquals(['Zoë 🌻', added]));
  }, skip: recordsThere);

  testWidgets('records without their key: their own backup gives it back, and they stay', (tester) async {
    expect(await phone.readKeys(), isA<KeyNone>());
    final documents = await startApp(tester, SaysYes());
    await tester.shown(find.text("The key to your records isn't on this phone"), seconds: 90);
    await tester.tapOn('I have a backup');
    await tester.tapOn('Use the backup');
    await bringBack(tester, documents);
    expect(
      find.textContaining('Your recovery phrase opened the records that were already on this phone'),
      findsOneWidget,
    );
    expect(find.text(added), findsOneWidget); // so they're the phone's, not the backup's
    expect(await phone.readKeys(), isA<KeyThere>());
  }, skip: !recordsThere);
}
