import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/changes.dart';
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart' show ReminderPhone, Reminders;
import 'package:sanguity_app/screens/doses_around.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/overview_screen.dart';

import 'fake_asker.dart';
import 'fake_labs.dart' show FakeLabs;
import 'fake_meds.dart';
import 'fake_world.dart';
import 'fake_reminder_phone.dart';
import 'labs_app.dart' as app;
import 'small_phone.dart';

export 'labs_app.dart' show Taps, asker, called, engine, lock, tab, theList, world;

// The whole app on its Overview, for the tests of what's there.

/// What the engine has for one with these answers: "bens" or "many".
FakeMeds bookOf(String book) => FakeMeds({'GET overview': '$book.overview', 'GET medications': '$book.meds'});

/// The app opened, with these people's records, on the Overview.
Future<void> openOverview(
  WidgetTester tester,
  FakeMeds has, {
  List<String> names = const ['Ben'],
  DateTime Function()? now,
  void Function()? as,
  bool settles = true,
  ReminderPhone? reminders,
}) async {
  await tester.pumpWidget(const SizedBox()); // another one's app goes first
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  app.world = World()
    ..data = Kept(key, [...names])
    ..keys = KeyThere([key])
    ..labs = FakeLabs({for (final (index, _) in names.indexed) index + 1: 'ben'})
    ..meds = has;
  app.asker = FakeAsker();
  app.lock = newLock(app.asker, app.world.sinceStart);
  as?.call();
  Engine engine() => app.engine = app.world.engine();
  await tester.pumpWidget(
    SanguityApp(
      open: engine,
      phone: app.world,
      lock: app.lock,
      folder: '/app',
      cache: '/nowhere',
      reminders: reminders ?? FakeReminderPhone(),
      now: now ?? DateTime.now,
    ),
  );
  if (settles) return tester.pumpAndSettle().then((_) {});
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The Overview by itself, as the app would make it with these.
Future<void> alongside(
  WidgetTester tester, {
  bool kept = false,
  void Function(int import)? openAdded,
  VoidCallback? add,
}) async {
  final it = tester.widget<OverviewScreen>(find.byType(OverviewScreen));
  final place = Place(), changes = Changes(), engine = app.world.engine(), reminders = Reminders(FakeReminderPhone());
  addTearDown(engine.close);
  await engine.open((app.world.keys as KeyThere).keys);
  await tester.pumpWidget(
    alone(
      Scaffold(
        body: DosesAround(
          engine: engine,
          profile: it.profile,
          changes: changes,
          reminders: reminders,
          told: it.told,
          child: OverviewScreen(
            engine: engine,
            profile: it.profile,
            place: place,
            lock: app.lock,
            changes: changes,
            phone: it.phone,
            told: it.told,
            reminders: reminders,
            kept: kept,
            openAdded: openAdded == null ? null : (news) => openAdded(news.import),
            add: add,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(changes.dispose);
  addTearDown(reminders.dispose);
}

/// An answer like the one called [like], with these in it, under the [name].
void answers(String name, String like, Map<String, Object?> its) => recorded[name] = {
  'status': 200,
  'answer': {...answered(like), ...its},
};
