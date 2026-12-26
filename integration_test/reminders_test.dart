/// On a simulated Android phone, with the real engine: a dose that's logged isn't reminded of, and one whose log is taken back
/// is. scripts/test_android.sh runs it; scripts/test_android_reminders.sh sees reminders come.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sanguity_app/engine/bridge.dart';
import 'package:sanguity_app/reminders.dart';

import 'reminders_backup.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a logged dose is not reminded of; taken back, it is again', (tester) async {
    await tester.runAsync(() async {
      final folder = await getApplicationSupportDirectory();
      final engine = openEngine();
      await engine.loaded;
      File('${folder.path}/sanguity/tmp/incoming.sanguity')
        ..createSync(recursive: true)
        ..writeAsBytesSync(base64.decode(remindersBackup));
      final (:keys, :kept, records: _) = await engine.restore();
      expect(kept, isFalse);
      await engine.open(keys);

      final me = await engine.get('/api/me') as Map;
      final ben = (me['profiles'] as List).cast<Map>().singleWhere((it) => it['name'] == 'Ben')['id'] as int;
      final path = '/api/profiles/$ben/phone';
      Future<Map> asked(String what) async => await engine.get('$path/$what') as Map;
      Future<List> today() async => (await asked('medications'))['today'] as List;

      // What Android's side keeps, and brings
      final file = File('${folder.parent.path}/no_backup/reminders.json');
      Future<Set<Object?>> ids(bool Function(Set<Object?>) until, String what) async {
        var now = <Object?>{};
        for (var wait = 0; wait < 100; wait++) {
          if (file.existsSync()) {
            now = {for (final it in (jsonDecode(file.readAsStringSync()) as Map)['all'] as List) (it as Map)['id']};
          }
          if (until(now)) {
            return now;
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        return fail('$what: ${now.length} are kept');
      }

      // A dose that's still to come today, whenever this runs, but for the day's last minute
      const last = '23:59';
      final med =
          '$path/medications/${((await asked('medications'))['now'] as List).cast<Map>().single['key']}/schedule';
      await engine.post(med, {
        ...((await engine.get(med) as Map)['new'] as Map),
        'times': [
          {'at': last, 'amount': '', 'unit': ''},
        ],
        'on': true,
      });
      final told = ((await engine.get('/api/phone/reminders') as Map)['reminders'] as List).cast<Map>();
      final now = DateTime.now(), at = DateTime(now.year, now.month, now.day, 23, 59).toUtc();
      final id = told.singleWhere((it) => DateTime.parse(it['at'] as String) == at)['id'];

      final reminders = Reminders(const RealReminderPhone())..opened(engine);
      final all = await ids((it) => it.length == mostReminders && it.contains(id), 'set');
      final row = (await today()).cast<Map>().singleWhere((it) => it['at'] == last);
      // (hours ahead of it for most of the day, which the engine asks about first)
      final dose = {'dose': row['id'], 'state': 'taken', 'seen': row['seen'], 'early': true};
      final logged = await engine.post('$path/doses', dose) as Map;
      reminders.changed();
      await ids((it) => it.length == mostReminders && !it.contains(id), 'logged');
      await engine.delete('$path/doses/${logged['logged_id']}');
      reminders.changed();
      expect(await ids((it) => it.contains(id), 'taken back'), all);
      reminders.dispose();
      engine.close();
    });
  });
}
