/// Pictures of the app's screens, for people to look at; nothing is compared. In the folder given:
/// `PICTURES=/some/folder flutter test test/pictures.dart`
library;

import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart';
import 'package:sanguity_app/screens/page.dart';
import 'package:sanguity_app/screens/reminders.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'small_phone.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';

void main() {
  final folder = Platform.environment['PICTURES'];
  if (folder == null) throw StateError('Where to? PICTURES=<folder> flutter test test/pictures.dart');
  Directory(folder).createSync(recursive: true);
  WidgetsApp.debugAllowBannerOverride = false;
  setUpAll(realLetters);

  late World world;
  late FakeAsker asker;

  /// The app, with these profiles; none is a new phone. By what [as] sets before it opens.
  Future<void> open(WidgetTester tester, {List<String> names = const [], void Function()? as}) async {
    await appIs(AppLifecycleState.resumed);
    final key = newKey();
    world = World();
    asker = FakeAsker();
    if (names.isNotEmpty) {
      world
        ..data = Kept(key, [...names])
        ..keys = KeyThere([key]);
    }
    as?.call();
    await tester.pumpWidget(
      SanguityApp(open: world.engine, phone: world, lock: newLock(asker), folder: '/app', cache: '/nowhere'),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// What stands on top of Medications, on a page of its own.
  Future<void> reminders(WidgetTester tester, Allowed allowed, {bool asks = false}) async {
    final channel = FakeChannel(), engine = Engine(channel);
    channel.ready();
    final theirs = Reminders(FakeReminderPhone()..answer = allowed)..opened(engine);
    await tester.pumpWidget(
      alone(
        Scaffold(
          body: SafeArea(
            child: TabBody('Medications', children: [const Heading('Medications'), ReminderNotes(theirs)]),
          ),
        ),
      ),
    );
    channel.answer(
      channel.sent.last.$1['id'],
      200,
      answerOf(
        [due('a', '2099-01-01T08:00:00Z')],
        notices: ['Not every reminder for Ben could be worked out. Open Medications to check the schedule.'],
      ),
    );
    await tester.pumpAndSettle();
    if (asks) await tap(tester, 'Allow reminders');
    theirs.dispose();
    engine.close();
  }

  final screens = <String, Future<void> Function(WidgetTester)>{
    'welcome': open,
    'welcome-refused': (tester) async {
      await open(tester);
      await tap(tester, 'Start');
    },
    'lock': (tester) => open(tester, names: ['Ben'], as: () => asker.answer = null),
    'no-key': (tester) => open(tester, names: ['Ben'], as: () => world.keys = KeyNone()),
    'couldnt-open': (tester) => open(tester, names: ['Ben'], as: () => world.unreadable = true),
    'restore-password': (tester) async {
      await open(tester, as: () => world.filePassword = 'right');
      await tap(tester, 'I have a backup');
      await tester.enterText(find.byType(TextField), 'wrong');
      await tap(tester, 'Open the backup');
    },
    'overview': (tester) => open(tester, names: ['Ben'], as: () => world.asks = true),
    'overview-no-lock': (tester) => open(tester, names: ['Ada', long, 'Ben'], as: () => asker.hasLock = false),
    'overview-long-name': (tester) => open(tester, names: [long, 'Ben']),
    'profiles': (tester) async {
      await open(tester, names: ['Ada', 'Ben', long]);
      await tester.tap(find.text('Ada').first);
      await tester.pumpAndSettle();
    },
    'reminders-no': (tester) => reminders(tester, Allowed.no),
    'reminders-not-asked': (tester) => reminders(tester, Allowed.notAsked),
    'reminders-question': (tester) => reminders(tester, Allowed.notAsked, asks: true),
    'labs': (tester) async {
      await open(tester, names: ['Ben']);
      await tap(tester, 'Labs');
    },
    'more': (tester) async {
      await open(tester, names: ['Ada', 'Ben']);
      await tap(tester, 'More');
    },
    'backups': (tester) async {
      await open(tester, names: ['Ada', 'Ben'], as: () => world.password = 'three blue spoons');
      await tap(tester, 'More');
      await tap(tester, 'Backups');
      await tap(tester, 'Make a backup');
    },
    'turn-off': (tester) async {
      await open(tester, names: ['Ben'], as: () => world.password = 'three blue spoons');
      await tap(tester, 'Add a password');
    },
    'new-password': (tester) async {
      await open(tester, names: ['Ben']);
      await tap(tester, 'Add a password');
    },
    'more-lock': (tester) async {
      await open(tester, names: ['Ada', 'Ben']);
      await tap(tester, 'More');
      await tap(tester, 'Lock');
    },
    'about': (tester) async {
      await open(tester, names: ['Ada', 'Ben']);
      await tap(tester, 'More');
      await tap(tester, 'About Sanguity');
    },
    'licenses': (tester) async {
      await open(tester, names: ['Ada', 'Ben']);
      await tap(tester, 'More');
      await tap(tester, 'About Sanguity');
      await tester.ensureVisible(find.text('Licenses'));
      await tester.tap(find.text('Licenses'));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    },
  };

  for (final MapEntry(key: name, value: show) in screens.entries) {
    for (final (size, text) in [
      (const Size(390, 844), 1.0),
      (const Size(360, 640), 1.0),
      (const Size(360, 640), 2.0),
    ]) {
      for (final brightness in Brightness.values) {
        final file = '$name-${size.width.round()}${text == 1 ? '' : '-large'}-${brightness.name}.png';
        testWidgets(file, (tester) async {
          smallPhone(tester, brightness: brightness, text: text);
          tester.view
            ..devicePixelRatio = 2
            ..physicalSize = size * 2;
          await show(tester);
          final drawn = tester.binding.renderViews.first;
          final picture = (drawn.debugLayer! as OffsetLayer).toImageSync(Offset.zero & size * 2);
          await tester.runAsync(() async {
            final bytes = await picture.toByteData(format: ImageByteFormat.png);
            File('$folder/$file').writeAsBytesSync(bytes!.buffer.asUint8List());
          });
          picture.dispose();
        });
      }
    }
  }
}
