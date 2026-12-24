/// Pictures of the app's screens, for people to look at; nothing is compared. In the folder given:
/// `PICTURES=/some/folder flutter test test/pictures.dart`
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_meds.dart';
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
  late Engine engine;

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
      SanguityApp(
        open: () => engine = world.engine(),
        phone: world,
        lock: newLock(asker),
        folder: '/app',
        cache: '/nowhere',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// The Medications tab, with these answers of the engine.
  Future<void> meds(WidgetTester tester, FakeMeds has) async {
    await open(tester, names: ['Ben'], as: () => world.meds = has);
    await tester.tap(find.text('Meds'));
    await tester.pumpAndSettle();
  }

  /// The page of one, and what's tapped there.
  Future<void> med(WidgetTester tester, FakeMeds has, String name, [List<String> then = const []]) async {
    await meds(tester, has);
    for (final what in [name, ...then]) {
      await tap(tester, what);
    }
  }

  /// "Log a dose" on Dec 11, left open or with one logged; and then it's the next day.
  Future<void> overnight(WidgetTester tester, {required bool logs}) async {
    final has = FakeMeds({'GET medications': 'since.list'})
      ..has(page: 'since.page', lines: 'since.lines')
      ..next.add('since.form');
    await med(tester, has, 'Metformin 500 mg', ['Log a dose', if (logs) 'Save']);
    final then = logs ? 'newday.logged' : 'newday';
    has
      ..shows['GET medications'] = 'since.list.$then'
      ..has(page: 'since.page.$then', lines: 'since.lines');
    if (logs) await tester.tap(find.byTooltip('Back'));
    engine.onZone!();
    await tester.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.bySemanticsLabel(RegExp(label)));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp(label)));
    await tester.pump(const Duration(milliseconds: 300));
  }

  final screens = <String, Future<void> Function(WidgetTester)>{
    'meds': (tester) => meds(tester, bensMeds()),
    'meds-lower': (tester) async {
      await meds(tester, bensMeds());
      await tap(tester, 'Ended');
      await tester.ensureVisible(find.text('Cetirizine 10 mg'));
      await tester.pumpAndSettle();
    },
    'meds-saving': (tester) async {
      final has = bensMeds();
      await meds(tester, has);
      has.holds = Completer();
      await tapLabel(tester, '^Mark taken: Metformin.*8:00');
    },
    'meds-refused': (tester) async {
      await meds(tester, bensMeds()..next.add('ben.evening.unseen'));
      await tapLabel(tester, '^Mark taken: Metformin.*6:00');
      await tester.pumpAndSettle();
    },
    'meds-more': (tester) async {
      await meds(tester, bensMeds());
      await tapLabel(tester, '^More for Metformin.*8:00');
      await tester.pumpAndSettle();
    },
    'meds-rules': (tester) => meds(tester, FakeMeds({'GET medications': 'rules.list'})),
    'meds-long': (tester) => meds(tester, FakeMeds({'GET medications': 'long.list'})),
    'meds-none': (tester) => meds(tester, FakeMeds({'GET medications': 'none.list'})),
    'meds-broken': (tester) => meds(tester, FakeMeds({})),
    'meds-told': (tester) => overnight(tester, logs: true),
    'med': (tester) => med(tester, bensMeds(), 'Lisinopril 10 mg'),
    'med-schedule': (tester) async {
      await med(tester, bensMeds(), 'Lisinopril 10 mg');
      await tester.ensureVisible(find.text('Add another line'));
      await tester.pumpAndSettle();
    },
    'med-long': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'long.list'})..has(page: 'long.page', lines: 'long.lines'),
      answered('long.page')['name'] as String,
    ),
    'med-told': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'told.list'})
        ..has(page: 'told.page', lines: 'told.lines.paused')
        ..next.add('told.resumed'),
      'Metformin 500 mg',
      ['Resume'],
    ),
    'dose-form': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Log a dose']),
    'dose-newday': (tester) => overnight(tester, logs: false),
    'schedule-form': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Change']),
    'schedule-time': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Change', 'Time 1']),
    'schedule-day': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Change', 'Until (optional)']),
    'schedule-refused': (tester) =>
        med(tester, bensMeds()..next.add('plan.no.amount'), 'Metformin 500 mg', ['Change', 'Save']),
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
