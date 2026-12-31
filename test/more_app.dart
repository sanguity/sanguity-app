import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/frame.dart' show PersonButton;

import 'fake_asker.dart';
import 'fake_labs.dart' show FakeLabs;
import 'fake_more.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'labs_app.dart' as app;
import 'labs_app.dart' show Taps, world;
import 'ways.dart';

export 'labs_app.dart' show Taps, asker, called, lock, theList, world;
export 'ways.dart';

// The whole app with what's behind the initial open, for the tests of its pages.

late FakeReminderPhone reminders;

/// "Also saved" with other names than the recorded ones have: the one place in the tests with its fields' names. A list that's
/// null is one it can't tell, and then [counts] can have how many there are. [reactions]: to what, which, and how bad that is.
void alsoSays({
  List<(String, String?)>? allergies = const [],
  List<(String, String?)>? conditions = const [],
  String? allergiesSaid,
  String? conditionsSaid,
  bool noneKnown = false,
  List<String> counts = const [],
  bool others = true,
  Map<String, (String?, String?)>? reactions,
}) {
  List<Object?>? are(List<(String, String?)>? ones) => ones == null
      ? null
      : [
          for (final (name, day) in ones)
            {
              'name': name,
              'day': day == null ? null : '2019-05-04',
              'day_said': day,
              if (reactions?[name] case (final said, final level)?) ...{'reactions_said': said, 'severity_said': level},
            },
        ];
  final now = answeredMore('ben.also');
  final kinds = [
    for (final said in counts) {'kind': 'allergies', 'n': 1, 'said': said},
    if (others) ...now['kinds'] as List,
  ];
  recordedMore['names.also'] = {
    'status': 200,
    'answer': {
      ...now,
      'said': kinds.isEmpty ? null : now['said'],
      'kinds': kinds,
      'allergies': are(allergies),
      'allergies_said': allergiesSaid,
      'allergies_none': noneKnown,
      'conditions': are(conditions),
      'conditions_said': conditionsSaid,
    },
  };
  world.more.shows['GET phone/also'] = 'names.also';
}

/// The app opened, with these people's records, and the sheet behind the initial. What the engine has of them is [book]'s; [as] is done before;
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
  if (goes && find.byType(PersonButton).evaluate().isNotEmpty) await tester.goes('Ways');
  return more;
}

bool there(String said) => find.text(said).evaluate().isNotEmpty;
bool saidIn(Pattern said) => find.textContaining(said).evaluate().isNotEmpty;

extension MoreTaps on WidgetTester {
  /// A row of the sheet, or a button, by its words.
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
