import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_labs.dart' show FakeLabs;
import 'fake_more.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'labs_app.dart' as app;
import 'labs_app.dart' show Taps, tab, world;

export 'labs_app.dart' show Taps, asker, called, lock, tab, theList, world;

// The whole app on More, for the tests of its pages.

late FakeReminderPhone reminders;

/// The app opened, with these people's records, on More. What the engine has of them is [book]'s; [as] is done before;
/// without [goes] it stays where it opened.
Future<FakeMore> openMore(
  WidgetTester tester, {
  String book = 'ben',
  List<String> names = const ['Ben'],
  void Function()? as,
  String folder = '/app',
  bool goes = true,
}) async {
  await tester.pumpWidget(const SizedBox()); // another one's app goes first
  await appIs(AppLifecycleState.resumed);
  final key = newKey(), more = FakeMore(book);
  app.world = World()
    ..data = Kept(key, [...names])
    ..keys = KeyThere([key])
    ..labs = FakeLabs({for (final (index, _) in names.indexed) index + 1: 'ben'})
    ..more = more;
  app.asker = FakeAsker();
  app.lock = newLock(app.asker, app.world.sinceStart);
  reminders = FakeReminderPhone();
  as?.call();
  await tester.pumpWidget(
    SanguityApp(
      open: () => app.engine = app.world.engine(),
      phone: app.world,
      lock: app.lock,
      folder: folder,
      cache: '/nowhere',
      reminders: reminders,
    ),
  );
  await tester.pumpAndSettle();
  if (goes && tab('More').evaluate().isNotEmpty) await tester.tapOn(tab('More'));
  return more;
}

bool there(String said) => find.text(said).evaluate().isNotEmpty;
bool saidIn(Pattern said) => find.textContaining(said).evaluate().isNotEmpty;

extension MoreTaps on WidgetTester {
  /// A row of More's, or a button, by its words.
  Future<void> on(String said) => tapOn(find.text(said).last);

  /// The row of the person's profile, which is named after them.
  Future<void> openProfile([String name = 'Ben']) => tapOn(find.widgetWithText(ListTile, "$name's profile"));

  /// What takes no tap for a moment does by now.
  Future<void> waits() async {
    await pump(justNow);
    await pumpAndSettle();
  }

  /// Behind the lock and then open again, an hour later.
  Future<void> locksAndOpens() => awayFor(const Duration(hours: 1));

  /// The button's, whether it can be tapped.
  bool takes(String said) => widget<ButtonStyleButton>(
    find.ancestor(of: find.text(said), matching: find.byWidgetPredicate((it) => it is ButtonStyleButton)).last,
  ).enabled;
}

/// The engine's log of what was asked of one address.
int askedOf(String path) => world.log.where((step) => step == path).length;
