import 'dart:async';
import 'dart:io';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart' show Tap;
import 'package:sanguity_app/screens/couldnt_open_screen.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/meds/meds_screen.dart';
import 'package:sanguity_app/screens/today_screen.dart';
import 'package:sanguity_app/screens/restore_screen.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_meds.dart' show bensMeds;
import 'fake_phone.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'small_phone.dart';
import 'ways.dart';

/// A folder with two files, of which the phone won't delete the first.
class _Stuck extends Fake implements Directory {
  _Stuck(File first, this._last) : _first = _StuckFile(first.uri);
  final File _first, _last;

  @override
  List<FileSystemEntity> listSync({bool recursive = false, bool followLinks = true}) => [_first, _last];
}

class _StuckFile extends Fake implements File {
  _StuckFile(this.uri);
  @override
  final Uri uri;

  @override
  void deleteSync({bool recursive = false}) => throw const FileSystemException();
}

void main() {
  late World world;
  late FakeAsker asker;
  late FakeReminderPhone reminders;
  late Lock lock;
  late Duration now;
  final key = newKey();

  setUp(() async {
    await appIs(AppLifecycleState.resumed);
    world = World();
    asker = FakeAsker();
    reminders = FakeReminderPhone();
    now = const Duration(hours: 1);
  });

  Future<void> open(WidgetTester tester, {String folder = '/app', bool newProcess = false}) async {
    lock = newLock(asker, () async => now);
    await tester.pumpWidget(
      SanguityApp(
        open: world.engine,
        phone: world,
        lock: lock,
        folder: folder,
        cache: '/nowhere',
        newProcess: newProcess,
        reminders: reminders,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.reads(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// From the first page: somebody's first name, and on.
  Future<void> starts(WidgetTester tester, String name) async {
    await tap(tester, 'Get started');
    await tester.enterText(find.byType(TextField), name);
    await tap(tester, 'Go on');
  }

  /// From the first page: to the phone's picker of files, by the page before it.
  Future<void> picks(WidgetTester tester) async {
    await tap(tester, 'I have a backup');
    await tap(tester, 'Choose the file');
  }

  /// Away for an hour, and back.
  Future<void> away(WidgetTester tester) async {
    await appIs(AppLifecycleState.paused);
    now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  /// The Overview, of this person.
  Finder whose(String name, {bool skipOffstage = true}) =>
      find.byWidgetPredicate((it) => it is TodayScreen && it.profile.name == name, skipOffstage: skipOffstage);

  testWidgets('opening: it says so, with a spinner; one engine, closed with the screen', (tester) async {
    final channel = FakeChannel();
    var opened = 0;
    Engine engine() {
      opened++;
      return Engine(channel);
    }

    final lock = newLock();
    final app = SanguityApp(open: engine, phone: FakePhone(), lock: lock, folder: '/app', cache: '/nowhere');
    await tester.pumpWidget(app);
    await tester.pump();
    expect(find.text('Opening your records…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(
      SanguityApp(open: engine, phone: FakePhone(), lock: lock, folder: '/app', cache: '/nowhere'),
    ); // drawn again
    expect([opened, channel.closed], [1, false]);
    await tester.pumpWidget(const SizedBox());
    expect(channel.closed, isTrue);
  });

  testWidgets("back to the app: a new time zone is the first that Python gets, and the page stays", (tester) async {
    world.data = Kept(key, ['Ben']);
    world.keys = KeyThere([key]);
    await open(tester);
    expect(whose('Ben'), findsOneWidget);
    world.log.clear();
    await away(tester);
    expect(world.log.where((it) => it.startsWith('zone')), isEmpty);
    world.zone = 'Asia/Tokyo';
    world.log.clear();
    await away(tester);
    expect(world.log.first, 'zone Asia/Tokyo');
    expect(world.log.skip(1), contains(startsWith('/api/phone/backup')));
    expect(world.log.where((it) => it.startsWith('/host/') || it == 'engine'), isEmpty);
    world.log.clear();
    await away(tester);
    expect(world.log.where((it) => it.startsWith('zone')), isEmpty);
  });

  testWidgets('an engine that says nothing for a minute: it says so', (tester) async {
    await tester.pumpWidget(
      SanguityApp(
        open: () => Engine(FakeChannel()),
        phone: FakePhone(),
        lock: newLock(),
        folder: '/app',
        cache: '/nowhere',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(find.text(tooSlowSaid), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('a new phone: the first page, a name, and Home with it', (tester) async {
    await open(tester);
    await starts(tester, 'Zoë');
    expect(find.text('There are no records here yet'), findsOneWidget);
    expect(find.text(bringInSaid), findsOneWidget);
    expect(whose('Zoë'), findsOneWidget);
    expect([find.byType(TextField, skipOffstage: false).evaluate(), asker.asked], [isEmpty, 0]);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a new phone: a name refused, then one that is taken, and Go on tapped twice: one profile', (
    tester,
  ) async {
    await open(tester);
    await starts(tester, '');
    expect([find.text('Type a name.').evaluate().length, world.data!.names], [1, isEmpty]);
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(world.data!.names, ['Zoë']);
    expect(whose('Zoë'), findsOneWidget);
  });

  testWidgets('a new phone: the page for the name left again, and a backup picked instead', (tester) async {
    await open(tester);
    await starts(tester, '');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await picks(tester);
    expect(
      [whose('Ben').evaluate().length, world.data!.names],
      [
        1,
        ['Ben'],
      ],
    );
  });

  testWidgets('the app is closed on the page for the name: the first page comes again, and no profile was made', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Get started');
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tester.pumpWidget(const SizedBox());
    world.restart();
    await open(tester);
    expect([find.text('Get started').evaluate().length, world.data], [1, null]);
  });

  testWidgets('closed as the name is on its way: the profile that was made is there, once', (tester) async {
    await open(tester);
    await tap(tester, 'Get started');
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tester.pumpAndSettle();
    world.made = () => world.made = null;
    await tester.tap(find.text('Go on'));
    while (world.made != null) {
      await tester.pump();
    }
    await tester.pumpWidget(const SizedBox());
    world.restart();
    await open(tester);
    expect(world.data!.names, ['Zoë']);
    expect(whose('Zoë'), findsOneWidget);
  });

  testWidgets('the engine fails as the name is on its way: it is said, and nothing lies over that', (tester) async {
    await open(tester);
    await tap(tester, 'Get started');
    await tester.enterText(find.byType(TextField), 'Zoë');
    world.fail();
    await tap(tester, 'Go on');
    expect(find.byType(CouldntOpenScreen), findsOneWidget);
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
    await tap(tester, 'Try again');
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets('records turn up while the page for the name is open: they show', (tester) async {
    await open(tester);
    await tap(tester, 'Get started');
    world
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key]);
    world.tellAgain();
    await tester.pumpAndSettle();
    expect(whose('Ben'), findsOneWidget);
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
  });

  testWidgets(
    'a new phone says what comes back with a backup before a file is picked, and picks none until it is told to',
    (tester) async {
      await open(tester);
      await tap(tester, 'I have a backup');
      expect(find.text(schedulesComeBackSaid).hitTestable(), findsOneWidget);
      expect([world.pickedTo, world.log.contains('/host/restore')], [null, false]);
      await tester.pump(const Duration(minutes: 1));
      expect(world.pickedTo, isNull);
      await tap(tester, 'Choose the file');
      expect([world.pickedTo != null, whose('Ben').evaluate().length], [true, 1]);
    },
  );

  testWidgets('a new phone: I have a backup, and the file: that is all', (tester) async {
    await open(tester);
    await picks(tester);
    expect(world.pickedTo, '/app/sanguity/tmp/incoming.sanguity');
    expect([find.byType(RestoreScreen).evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('a backup with a password: asked for once the file is picked', (tester) async {
    world.filePassword = 'right';
    await open(tester);
    await picks(tester);
    expect(find.text('This backup has a password'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'wrong');
    await tap(tester, 'Open the backup');
    expect(find.text(wrongSaid), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'right');
    await tap(tester, 'Open the backup');
    expect([find.byType(RestoreScreen).evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('the file sheet cancelled: the page before it, from where it can be opened again, or left', (
    tester,
  ) async {
    world.picks = false;
    await open(tester);
    await picks(tester);
    expect([world.pickedTo != null, world.log.contains('/host/restore')], [true, false]);
    expect([find.text(schedulesComeBackSaid).evaluate().length, whose('Ben').evaluate()], [1, isEmpty]);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);
    world.picks = true;
    await picks(tester);
    expect(whose('Ben'), findsOneWidget);
  });

  group("the app's copy of the file", () {
    late File copy;
    late String folder;
    setUp(() {
      final made = Directory.systemTemp.createTempSync('sanguity-app-test-');
      addTearDown(() => made.deleteSync(recursive: true));
      folder = made.path;
      copy = File('$folder/sanguity/tmp/incoming.sanguity')
        ..createSync(recursive: true)
        ..writeAsStringSync('Ben');
    });

    /// The app, and then a file as the phone's picker leaves it there: a screen that starts deletes what it finds.
    Future<void> openWithOne(WidgetTester tester) async {
      await open(tester, folder: folder);
      copy.writeAsStringSync('Ben');
    }

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(RestoreScreen), findsNothing);
    }

    testWidgets("an ended run's is gone before the engine starts; one picked after that stays", (tester) async {
      final lock = newLock();
      final there = <bool>[];
      Engine engine() {
        there.add(copy.existsSync());
        return Engine(FakeChannel());
      }

      Widget app() => SanguityApp(
        open: engine,
        phone: FakePhone(),
        lock: lock,
        folder: folder,
        cache: '/nowhere',
        newProcess: true,
      );
      await tester.pumpWidget(app());
      expect(copy.existsSync(), isFalse); // on the first screen
      await tester.pump();
      expect(there, [false]);
      copy.writeAsStringSync('Zoë');
      await tester.pumpWidget(app()); // drawn again
      await tester.pump();
      expect(copy.existsSync(), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'a new screen where the process was kept: gone too. The engine may be reading it for an earlier screen: '
      'that restore ends as it would or is refused, and the records here stay as they were',
      (tester) async {
        await open(tester, folder: folder);
        expect([find.text('I have a backup').evaluate().length, copy.existsSync()], [1, false]);
      },
    );

    for (final (what, noMe, stands) in [
      ('Welcome, with nobody left', null, find.text('I have a backup')),
      (
        "records that couldn't open",
        (409, {'detail': 'They are damaged.', 'damaged': true}),
        find.byType(CouldntOpenScreen),
      ),
    ]) {
      testWidgets('a new screen on an engine that is still open, back to $what: gone', (tester) async {
        world
          ..data = Kept(key, noMe == null ? [] : ['Ben'])
          ..keys = KeyThere([key])
          ..noMe = noMe;
        await openWithOne(tester);
        expect([stands.evaluate().length, copy.existsSync()], [1, true]);
        await tester.pumpWidget(const SizedBox());
        await open(tester, folder: folder);
        expect([stands.evaluate().length, copy.existsSync()], [1, false]);
      });
    }

    testWidgets('a new screen with the records open: it is gone, as no restore reads it then', (tester) async {
      world
        ..data = Kept(key, ['Ben'])
        ..keys = KeyThere([key]);
      asker.answer = Asked.no;
      await open(tester, folder: folder);
      expect([lock.state, copy.existsSync()], [LockState.locked, false]);
    });

    testWidgets('picked to replace damaged records, and locked meanwhile: there until it was used', (tester) async {
      world
        ..data = Kept(key, ['Ben'])
        ..keys = KeyThere([key])
        ..opensFail.add('damaged!')
        ..fileNames = ['Zoë']
        ..fileKeys = [newKey()];
      await open(tester, folder: folder);
      await tap(tester, 'Bring back a backup');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final picking = world.picking = Completer();
      await tester.tap(find.text("Replace what's on this phone"));
      await tester.pump(const Duration(seconds: 1));
      copy.writeAsStringSync('Zoë');
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      picking.complete();
      await tester.pump(const Duration(seconds: 1));
      expect([lock.state, copy.existsSync(), world.replaces], [LockState.locked, true, isEmpty]);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect([copy.existsSync(), world.replaces], [true, isEmpty]); // it's asked about first
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, 'Replace with this backup');
      expect(whose('Zoë'), findsOneWidget);
      expect(
        [copy.existsSync(), world.replaces],
        [
          false,
          [true],
        ],
      );
    });

    for (final newProcess in [true, false]) {
      testWidgets("a document's copy is gone on the first screen, locked and before the engine, "
          '${newProcess ? 'in a new process' : 'also where the process was kept'}; only that', (tester) async {
        final its = File('$folder/sanguity/tmp/document/2026-12-09 Zoë.txt')
          ..createSync(recursive: true)
          ..writeAsStringSync('Zoë');
        final beside = File('$folder/sanguity/tmp/other')..writeAsStringSync('Zoë');
        final there = <bool>[];
        await tester.pumpWidget(
          SanguityApp(
            open: () {
              there.add(its.existsSync());
              return Engine(FakeChannel());
            },
            phone: FakePhone(),
            lock: newLock(FakeAsker()..answer = Asked.no),
            folder: folder,
            cache: '/nowhere',
            newProcess: newProcess,
          ),
        );
        expect([its.parent.existsSync(), beside.existsSync()], [false, true]);
        await tester.pump();
        expect(there, [false]);
        await tester.pumpWidget(const SizedBox());
      });
    }

    group('what an ended run left of a file as it was picked', () {
      late Directory cache;
      setUp(() {
        cache = Directory.systemTemp.createTempSync('sanguity-app-test-');
        addTearDown(() => cache.deleteSync(recursive: true));
      });

      File part(String name) => File('${cache.path}/$name')..writeAsStringSync('Zoë');

      Future<void> starts(WidgetTester tester, {required bool newProcess, String? its}) async {
        await tester.pumpWidget(
          SanguityApp(
            open: world.engine,
            phone: world,
            lock: newLock(asker, () async => now),
            folder: folder,
            cache: its ?? cache.path,
            newProcess: newProcess,
            reminders: reminders,
          ),
        );
      }

      testWidgets('is gone at the start, however many, and nothing else is', (tester) async {
        // As Android names them (PhoneFiles.kt)
        final kotlin = File('android/app/src/main/kotlin/com/sanguity/app/PhoneFiles.kt').readAsStringSync();
        expect(kotlin, contains('const val PART = "$pickedPart"'));
        final parts = [part('${pickedPart}123.tmp'), part('${pickedPart}456.tmp')], other = part('other.tmp');
        await starts(tester, newProcess: true);
        expect(
          [
            for (final it in [...parts, other]) it.existsSync(),
          ],
          [false, false, true],
        );
        await tester.pumpAndSettle();
      });

      testWidgets("so is what a hospital had sent, also where the records don't open", (tester) async {
        File sent() => File('${cache.path}/hospital/abc/records.json')
          ..createSync(recursive: true)
          ..writeAsStringSync('{}');
        for (final keys in [KeyUnreadable(), KeyNone()]) {
          world.keys = keys;
          final its = sent();
          await starts(tester, newProcess: true);
          expect(its.existsSync(), isFalse, reason: '$keys');
          await tester.pumpWidget(const SizedBox());
        }
        final its = sent();
        await starts(tester, newProcess: false); // it may be on its way still
        expect(its.existsSync(), isTrue);
        await tester.pumpAndSettle();
      });

      testWidgets('stays where only the screen is new, as it can be on its way still', (tester) async {
        final its = part('${pickedPart}123.tmp');
        await starts(tester, newProcess: false);
        await tester.pumpAndSettle();
        expect(its.existsSync(), isTrue);
      });

      testWidgets("one that's made after the start stays, however often the app is drawn anew", (tester) async {
        await starts(tester, newProcess: true);
        await tester.pumpAndSettle();
        final its = part('${pickedPart}123.tmp');
        await starts(tester, newProcess: true);
        await appIs(AppLifecycleState.paused);
        await appIs(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(its.existsSync(), isTrue);
      });

      testWidgets("one that can't be deleted, or no such folder: the app opens, and the rest goes", (tester) async {
        final [first, last] = [part('${pickedPart}1.tmp'), part('${pickedPart}2.tmp')];
        final elsewhere = Zone.root.bindUnaryCallback(Directory.new);
        await IOOverrides.runZoned(
          () => starts(tester, newProcess: true),
          createDirectory: (path) => path == cache.path ? _Stuck(first, last) : elsewhere(path),
        );
        await tester.pumpAndSettle();
        expect([first.existsSync(), last.existsSync()], [true, false]);
        await tester.pumpWidget(const SizedBox());
        await starts(tester, newProcess: true, its: '${cache.path}/none');
        await tester.pumpAndSettle();
        expect(find.text('I have a backup'), findsOneWidget);
      });
    });

    testWidgets("an ended run's that can't be deleted: the app opens", (tester) async {
      copy.deleteSync();
      File('${copy.path}/in the way').createSync(recursive: true); // a folder that isn't empty
      await open(tester, folder: folder, newProcess: true);
      expect(find.text('I have a backup'), findsOneWidget);
    });

    testWidgets('refused, and Back: it is there until then, and gone after', (tester) async {
      world.foreign = true;
      await openWithOne(tester);
      await picks(tester);
      expect([find.text('Choose another file').evaluate().length, copy.existsSync()], [1, true]);
      await back(tester);
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('the sheet cancelled: one that is there is an earlier screen\'s, which the engine may be reading', (
      tester,
    ) async {
      world.picks = false;
      await openWithOne(tester);
      await picks(tester);
      await back(tester);
      expect(copy.existsSync(), isTrue);
    });

    testWidgets('its password is not typed after all: gone', (tester) async {
      world.filePassword = 'right';
      await openWithOne(tester);
      await picks(tester);
      expect(copy.existsSync(), isTrue);
      await back(tester);
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('busy to the end: the engine may be reading it for an earlier screen, so it stays, also after another '
        'visit', (tester) async {
      world.noRestore = (409, {'detail': 'Busy.', 'why': 'busy'});
      await openWithOne(tester);
      await picks(tester);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      await back(tester);
      expect(copy.existsSync(), isTrue);
      world.picks = false;
      await picks(tester);
      await back(tester);
      expect(copy.existsSync(), isTrue);
    });

    testWidgets('the engine says that it failed in the middle: it may still be at it, so it stays', (tester) async {
      world.restoring = Completer();
      await openWithOne(tester);
      await picks(tester);
      expect(copy.existsSync(), isTrue);
      world.fail();
      await tester.pumpAndSettle();
      expect([find.byType(CouldntOpenScreen).evaluate().length, copy.existsSync()], [1, true]);
    });
  });

  testWidgets('no key: the question first, and a no changes nothing', (tester) async {
    world.data = Kept(key, ['Zoë']);
    await open(tester);
    expect(find.text("The key to your records isn't on this phone"), findsOneWidget);
    await tap(tester, 'I have a backup');
    await tap(tester, 'Cancel');
    expect(
      [world.pickedTo, find.byType(RestoreScreen).evaluate(), world.data!.names],
      [
        null,
        isEmpty,
        ['Zoë'],
      ],
    );
    await tap(tester, 'I have a backup');
    await tap(tester, 'Use the backup');
    expect(whose('Ben'), findsOneWidget);
  });

  testWidgets('no key, and a backup whose keys open the records here: they show, and the Overview says why, once', (
    tester,
  ) async {
    world
      ..data = Kept(key, ['Zoë'])
      ..fileKeys = [key];
    await open(tester);
    await tap(tester, 'I have a backup');
    await tap(tester, 'Use the backup');
    expect([whose('Zoë').evaluate().length, find.text(keptSaid).evaluate().length, asker.asked], [1, 1, 0]);
    expect(
      tester.getTopLeft(find.text('There are no records here yet')).dy,
      greaterThan(tester.getBottomLeft(find.text(keptSaid)).dy),
    );
    await tester.pumpWidget(const SizedBox());
    world.restart();
    await open(tester);
    expect([whose('Zoë').evaluate().length, find.text(keptSaid).evaluate().length], [1, 0]);
  });

  testWidgets('the profile looked at last is the one the next opening shows', (tester) async {
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    world
      ..data = Kept(key, ['Ada', 'Ben'])
      ..keys = KeyThere([key]);
    await open(tester, folder: folder.path);
    expect([whose('Ada').evaluate().length, whose('Ben').evaluate()], [1, isEmpty]);
    await tester.tap(find.byType(PersonButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ben'));
    await tester.pumpAndSettle();
    expect(whose('Ben'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    world.restart();
    await open(tester, folder: folder.path);
    expect(whose('Ben'), findsOneWidget);
  });

  testWidgets('a backup made, and a password seen, from More: it comes back there', (tester) async {
    world
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key])
      ..password = 'three blue spoons';
    await open(tester);
    await tester.goes('Ways');
    await tap(tester, 'Backups');
    await tap(tester, 'Make a backup');
    expect([find.text('Backups').evaluate().length, find.textContaining('Saved on Dec 23').evaluate().length], [1, 1]);
    await tap(tester, 'Show my password');
    expect(find.text('three blue spoons'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect([find.text('Backups').evaluate().length, find.text('three blue spoons').evaluate()], [1, isEmpty]);
    await tap(tester, 'Show my password');
    await appIs(AppLifecycleState.paused);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('three blue spoons', skipOffstage: false), findsNothing);
    expect(find.text('Backups'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(whose('Ben'), findsOneWidget);
  });

  /// One that says whether it holds something, as a form's do.
  Widget field(String name) => Builder(
    builder: (context) =>
        TextField(key: ValueKey(name), onChanged: (text) => OpenPages.holdsUnsaved(context, name, text.isNotEmpty)),
  );

  /// A page about one of the shown one's records, with a field.
  Future<void> openLab(WidgetTester tester, {String typed = ''}) async {
    unawaited(
      RecordPage.open(
        tester.element(find.byType(TodayScreen)),
        profile: tester.widget<Frame>(find.byType(Frame)).profiles.first,
        title: 'Ferritin',
        body: (profile) => Column(children: [Text("${profile.name}'s ferritin"), field('note')]),
      ),
    );
    await tester.pumpAndSettle();
    if (typed.isNotEmpty) await tester.enterText(find.byType(TextField), typed);
  }

  /// The engine says that it isn't open any more, and has [now].
  Future<void> openAnew(WidgetTester tester, Kept now) async {
    world
      ..data = now
      ..openKey = null
      ..tellAgain();
    await tester.pumpAndSettle();
  }

  Future<void> openAdaAndBen(WidgetTester tester) async {
    world
      ..data = Kept(key, ['Ada', 'Ben'])
      ..keys = KeyThere([key]);
    await open(tester);
  }

  final lab = find.textContaining("'s ferritin", skipOffstage: false);
  const lost = "What you typed wasn't saved";

  for (final (what, names, ids, fails) in <(String, List<String>, List<int>, void Function()?)>[
    ('nothing else', ['Ada', 'Ben'], [1, 2], null),
    ('another one renamed', ['Ada', 'Bob'], [1, 2], null),
    ('another one added', ['Ada', 'Ben', 'Cleo'], [1, 2, 3], null),
    ('another one gone', ['Ada'], [1], null),
    ('they are renamed', ['Zoe', 'Ben'], [1, 2], null),
    ('the phone did not give the key once', ['Ada', 'Ben'], [1, 2], () => world.readsAs.add(KeyUnreadable())),
    ('they did not open once', ['Ada', 'Ben'], [1, 2], () => world.opensFail.add('failed')),
    ('the names did not come once', ['Ada', 'Ben'], [1, 2], () => world.noNamesOnce = true),
  ]) {
    testWidgets("the records open anew, $what: someone's page stays, with what was typed", (tester) async {
      await openAdaAndBen(tester);
      await openLab(tester, typed: 'iron');
      fails?.call();
      await openAnew(tester, Kept(key, names, ids: ids));
      expect(find.text("${names.first}'s ferritin"), findsOneWidget);
      expect(find.descendant(of: find.byType(BackBar), matching: find.text(names.first)), findsOneWidget);
      expect([find.text('iron').evaluate().length, find.text(lost).evaluate()], [1, isEmpty]);
      expect([world.readsAs, world.opensFail, world.noNamesOnce], [isEmpty, isEmpty, false]);
    });
  }

  for (final typed in ['iron', '']) {
    final said = typed.isEmpty ? 'nothing typed, nothing said' : 'and that what was typed is lost is said';
    testWidgets("someone isn't there any more: their page goes; $said", (tester) async {
      await openAdaAndBen(tester);
      await openLab(tester, typed: typed);
      await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
      expect([lab.evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
      expect(find.text(lost), typed.isEmpty ? findsNothing : findsOneWidget);
      if (typed.isEmpty) return;
      await tap(tester, 'OK');
      expect(find.text(lost), findsNothing);
    });

    testWidgets('the records close: the page goes; $said', (tester) async {
      await openAdaAndBen(tester);
      await openLab(tester, typed: typed);
      world.opensFail.addAll(['failed', 'failed']);
      await openAnew(tester, Kept(key, ['Ada', 'Ben']));
      expect([lab.evaluate(), find.text(failedSaid).evaluate().length], [isEmpty, 1]);
      expect(find.text(lost), typed.isEmpty ? findsNothing : findsOneWidget);
      if (typed.isNotEmpty) await tap(tester, 'OK');
      await tap(tester, 'Try again');
      expect([lab.evaluate(), whose('Ada').evaluate().length], [isEmpty, 1]);
    });
  }

  testWidgets("typed and then saved: nothing is lost, so nothing's said", (tester) async {
    await openAdaAndBen(tester);
    await openLab(tester, typed: 'iron');
    await tester.enterText(find.byType(TextField), '');
    await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
    expect([lab.evaluate(), find.text(lost).evaluate()], [isEmpty, isEmpty]);
  });

  testWidgets("other people's records, with the same numbers: the page goes, and the tabs start afresh", (
    tester,
  ) async {
    final other = newKey();
    await openAdaAndBen(tester);
    final overview = tester.element(find.byType(TodayScreen));
    await openLab(tester);
    tester.widget<Frame>(find.byType(Frame, skipOffstage: false)).place.open(RecordsPage.labs);
    world.keys = KeyThere([other]);
    await openAnew(tester, Kept(other, ['Cleo', 'Dora']));
    expect([lab.evaluate(), whose('Cleo').evaluate().length], [isEmpty, 1]);
    expect(tester.place.spot, FrameTab.today);
    expect(tester.element(find.byType(TodayScreen)), isNot(overview));
    expect(find.textContaining('Ada', skipOffstage: false), findsNothing);
  });

  testWidgets('a question on a page goes with it; one over the tabs stays while whose tabs they are is there', (
    tester,
  ) async {
    await openAdaAndBen(tester);
    await openLab(tester);
    void ask(Finder where) => unawaited(
      showDialog<void>(
        context: tester.element(where),
        builder: (_) => const AlertDialog(title: Text('Sure?')),
      ),
    );
    ask(find.byType(TextField));
    await tester.pumpAndSettle();
    await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
    expect([lab.evaluate(), find.text('Sure?').evaluate()], [isEmpty, isEmpty]);
    ask(find.byType(TodayScreen));
    await tester.pumpAndSettle();
    await openAnew(tester, Kept(key, ['Ben', 'Cleo'], ids: [2, 3]));
    expect(find.text('Sure?'), findsOneWidget);
    await openAnew(tester, Kept(key, ['Cleo'], ids: [3]));
    expect(find.text('Sure?'), findsNothing);
  });

  const ask = 'Leave without saving?';
  final note = find.byKey(const ValueKey('note'));

  /// A route with two fields, over what's there.
  final routes = <String, void Function(BuildContext)>{
    'a dialog': (context) => unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          content: Column(mainAxisSize: MainAxisSize.min, children: [field('name'), field('day')]),
        ),
      ),
    ),
    'a sheet': (context) => unawaited(
      showModalBottomSheet<void>(
        context: context,
        enableDrag: false,
        builder: (_) => Column(children: [field('name'), field('day')]),
      ),
    ),
    'a page': (context) => unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: Column(children: [field('name'), field('day')])),
        ),
      ),
    ),
  };
  final name = find.byKey(const ValueKey('name')), day = find.byKey(const ValueKey('day'));

  for (final MapEntry(key: what, value: push) in routes.entries) {
    testWidgets("$what over someone's page with something typed in it, and they are gone: it's said", (tester) async {
      await openAdaAndBen(tester);
      await openLab(tester);
      push(tester.element(note));
      await tester.pumpAndSettle();
      await tester.enterText(name, 'iron');
      await tester.enterText(day, 'x');
      await tester.enterText(day, ''); // the other one still has something
      await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
      expect([lab.evaluate(), name.evaluate(), find.text(lost).evaluate().length], [isEmpty, isEmpty, 1]);
    });

    testWidgets('$what with something typed in it: Back asks; Cancel, Leave, and nothing typed', (tester) async {
      await openAdaAndBen(tester);
      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      push(tester.element(find.byType(TodayScreen)));
      await tester.pumpAndSettle();
      await tester.enterText(name, 'iron');
      await tester.enterText(day, 'x');
      await tester.enterText(day, '');
      await back();
      expect(find.text(ask), findsOneWidget);
      await tap(tester, 'Cancel');
      expect([find.text(ask).evaluate(), find.text('iron').evaluate().length], [isEmpty, 1]);
      await back();
      await back(); // from the question: not left
      expect([find.text(ask).evaluate(), find.text('iron').evaluate().length], [isEmpty, 1]);
      await back();
      await tap(tester, 'Leave');
      expect([find.text(ask).evaluate(), name.evaluate(), whose('Ada').evaluate().length], [isEmpty, isEmpty, 1]);

      push(tester.element(find.byType(TodayScreen)));
      await tester.pumpAndSettle();
      await tester.enterText(name, 'iron');
      await tester.enterText(name, '');
      await back();
      expect([find.text(ask).evaluate(), name.evaluate()], [isEmpty, isEmpty]);
    });
  }

  testWidgets("a tap beside a dialog, and a page's own Back, ask too", (tester) async {
    await openAdaAndBen(tester);
    await openLab(tester, typed: 'iron');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(ask), findsOneWidget);
    await tap(tester, 'Leave');
    expect(lab, findsNothing);
    routes['a dialog']!(tester.element(find.byType(TodayScreen)));
    await tester.pumpAndSettle();
    await tester.enterText(name, 'iron');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect([find.text(ask).evaluate().length, name.evaluate().length], [1, 1]);
  });

  testWidgets("an iPhone's swipe asks where something is typed, and only then", (tester) async {
    await openAdaAndBen(tester);
    for (final push in <Future<void> Function(BuildContext)>[
      (_) => openLab(tester),
      (context) async => routes['a page']!(context),
    ]) {
      await push(tester.element(find.byType(TodayScreen)));
      await tester.pumpAndSettle();
      final typing = find.byType(TextField).first;
      Future<void> swipe([double from = 5]) async {
        await tester.dragFrom(Offset(from, 500), const Offset(600, 0));
        await tester.pumpAndSettle();
      }

      await tester.enterText(typing, 'iron');
      await swipe(100);
      expect(find.text(ask), findsNothing);
      await swipe();
      expect([find.text(ask).evaluate().length, typing.evaluate().length], [1, 1]);
      await swipe(); // the question has none
      expect(find.text(ask), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(find.text('iron'), findsOneWidget);
      await tester.enterText(typing, '');
      await swipe();
      expect([find.text(ask).evaluate(), find.byType(TextField).evaluate()], [isEmpty, isEmpty]);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('they are gone while the app asks: the question goes too, and what was typed is said to be lost', (
    tester,
  ) async {
    await openAdaAndBen(tester);
    await openLab(tester, typed: 'iron');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
    expect([find.text(ask).evaluate(), lab.evaluate(), find.text(lost).evaluate().length], [isEmpty, isEmpty, 1]);
    await tap(tester, 'OK');
    expect(whose('Ben'), findsOneWidget);
  });

  testWidgets('a field that is on no route over the tabs fails', (tester) async {
    await openAdaAndBen(tester);
    expect(() => OpenPages.holdsUnsaved(tester.element(find.byType(TodayScreen)), 'name', true), throwsAssertionError);
    expect(() => OpenPages.holdsUnsaved(tester.element(find.byType(Navigator)), 'name', true), throwsAssertionError);
  });

  testWidgets('a sheet that a drag closes without asking takes no field', (tester) async {
    await openAdaAndBen(tester);
    unawaited(
      showModalBottomSheet<void>(context: tester.element(find.byType(TodayScreen)), builder: (_) => field('name')),
    );
    await tester.pumpAndSettle();
    expect(() => OpenPages.holdsUnsaved(tester.element(name), 'name', true), throwsAssertionError);
  });

  testWidgets("a page put in another's place goes with its person, and is all that goes", (tester) async {
    await openAdaAndBen(tester);
    await openLab(tester, typed: 'iron');
    unawaited(
      Navigator.of(tester.element(note))
          .pushReplacement(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text("Ada's iron")))),
    );
    await tester.pumpAndSettle();
    await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
    expect([find.text("Ada's iron").evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
    expect([tester.takeException(), find.text(lost).evaluate()], [isNull, isEmpty]);
  });

  for (final (what, names, ids, stays) in [
    ('nothing changed', ['Ada', 'Ben'], [1, 2], true),
    ('one is renamed', ['Ada', 'Bob'], [1, 2], false),
    ('one is gone and another added', ['Ada', 'Cleo'], [1, 3], false),
    ('they come in another order', ['Ben', 'Ada'], [2, 1], false),
  ]) {
    testWidgets('the list of profiles is open, and $what: it ${stays ? 'stays' : 'closes'}', (tester) async {
      await openAdaAndBen(tester);
      await tester.tap(find.byType(PersonButton));
      await tester.pumpAndSettle();
      await openAnew(tester, Kept(key, names, ids: ids));
      expect(find.text('Whose records?'), stays ? findsOneWidget : findsNothing);
    });
  }

  everyoneCanUse(
    'the question before leaving',
    last: 'Leave',
    show: (tester) async {
      await openAdaAndBen(tester);
      await openLab(tester, typed: 'iron');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
    },
  );

  testWidgets('a page that goes while the app is locked is not there for a moment after', (tester) async {
    await openAdaAndBen(tester);
    await openLab(tester);
    asker.answer = Asked.no;
    await away(tester);
    await openAnew(tester, Kept(key, ['Ben'], ids: [2]));
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(lab, findsNothing);
    }
    expect(whose('Ben'), findsOneWidget);
  });

  /// Everything a person can read on the screen.
  List<String> read(WidgetTester tester) => [
    for (final text in tester.widgetList<RichText>(find.byType(RichText))) text.text.toPlainText(),
  ];

  for (final (what, there, opens) in <(String, String, Future<void> Function(WidgetTester))>[
    (
      "More's page about the lock",
      'Lock again after',
      (tester) async {
        await tester.goes('Ways');
        await tap(tester, 'Lock');
      },
    ),
    ("a record's page", "Ada's ferritin", openLab),
    (
      'the licenses',
      'Powered by Flutter',
      (tester) async {
        await tester.goes('Ways');
        await tap(tester, 'About Sanguity');
        await tester.ensureVisible(find.text('Licenses of its parts'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Licenses of its parts'));
        await tester.pump();
        for (var i = 0; i < 100 && find.text('Inter (letters)').evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); // read from files
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
      },
    ),
    (
      'a question',
      'Turn off the password?',
      (tester) async {
        await tester.goes('Ways');
        await tap(tester, 'Backups');
        await tester.ensureVisible(find.byType(Switch));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
      },
    ),
  ]) {
    testWidgets('locked over $what: only the lock shows and is read out; unlocked, it is all there again', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      world
        ..data = Kept(key, ['Ada', 'Ben'])
        ..keys = KeyThere([key])
        ..password = 'three blue spoons';
      await open(tester);
      await opens(tester);
      expect(find.text(there), findsOneWidget);
      final before = read(tester);
      asker.answer = Asked.no;
      await away(tester);
      expect(read(tester), ['Sanguity is locked', 'Unlock']);
      final heard = find.semantics.byPredicate((node) => node.label.isNotEmpty).evaluate().map((node) => node.label);
      expect(heard.toSet(), {'Sanguity is locked', 'Unlock'});
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      expect(read(tester), before);
      semantics.dispose();
    });
  }

  testWidgets('a backup brought back: its first profile and the Overview, whoever was looked at before', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    File('${folder.path}/profile.json').writeAsStringSync('{"profile":2}');
    world.fileNames = ['Cleo', 'Dora'];
    await open(tester, folder: folder.path);
    await picks(tester);
    expect(whose('Cleo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    world.restart();
    await open(tester, folder: folder.path);
    expect(whose('Cleo'), findsOneWidget);
  });

  for (final iphone in [false, true]) {
    testWidgets("${iphone ? 'an iPhone' : 'an Android phone'} silent about the key: not blank, and Try again once it "
        'answers', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('sanguity/phone');
      final silent = Completer<void>();
      var queue = Future<void>.value(); // one after the other, so that the first holds up the rest
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'readKey' || iphone && call.method == 'keepOutOfBackups') {
          await (queue = queue.then((_) => silent.future));
        }
        return call.method == 'readKey' ? key : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      world.data = Kept(key, ['Zoë']);
      lock = newLock(asker, () async => now);
      await tester.pumpWidget(
        SanguityApp(open: world.engine, phone: const RealPhone(), lock: lock, folder: '/app', cache: '/nowhere'),
      );
      await tester.pump(const Duration(seconds: 10)); // for the lock
      expect([lock.state, asker.asked], [LockState.open, 1]);
      await tester.pump(Duration(seconds: iphone ? 60 : 10)); // for what comes next
      await tester.pump();
      expect(find.text(iphone ? tooSlowSaid : keyUnreadSaid.first), findsOneWidget);
      expect(world.channels, iphone ? 0 : 1); // Python isn't started before the folder is out of backups
      silent.complete();
      await tap(tester, 'Try again');
      expect(whose('Zoë'), findsOneWidget);
    });
  }

  // A simulated iPhone's was, at its very first opening, as local_auth asked whether it has a lock
  testWidgets('a phone whose main thread is stuck for 35 seconds: the app waits, and opens', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('sanguity/phone');
    final stuck = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'readKey') await stuck.future;
      return null; // no key yet
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    lock = newLock(asker, () async => now);
    await tester.pumpWidget(
      SanguityApp(open: world.engine, phone: const RealPhone(), lock: lock, folder: '/app', cache: '/nowhere'),
    );
    await tester.pump(const Duration(seconds: 35));
    expect(find.text('Opening your records…'), findsOneWidget);
    expect(world.channels, 0); // Python isn't started before the folder is out of backups
    stuck.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets('restored records that do not open: the question comes there too', (tester) async {
    world
      ..waiting = Kept(key, ['Ben'], unopened: true)
      ..keys = KeyThere([key])
      ..opensFail.add('failed!');
    await open(tester);
    expect(find.text(failedSaid), findsOneWidget);
    await tap(tester, 'I have a backup');
    expect(find.text('Use the backup instead?'), findsOneWidget);
  });

  testWidgets('two quick taps on "I have a backup" open one screen', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('I have a backup'));
    await tester.pump();
    await tester.tap(find.text('I have a backup'));
    await tester.tap(find.text('I have a backup'));
    await tester.pumpAndSettle();
    expect(find.byType(RestoreScreen, skipOffstage: false), findsOneWidget);
  });

  testWidgets('a key that cannot be read: its words, no way to a backup, and Try again', (tester) async {
    world
      ..data = Kept(key, ['Zoë'])
      ..keys = KeyThere([key])
      ..unreadable = true;
    await open(tester);
    expect(find.textContaining("Your phone didn't give Sanguity the key"), findsOneWidget);
    expect(find.text('I have a backup'), findsNothing);
    world.unreadable = false;
    await tap(tester, 'Try again');
    expect(whose('Zoë'), findsOneWidget);
  });

  testWidgets('locked: the records are opened behind it, and nothing of them shows until it is unlocked', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    asker.answer = Asked.no;
    world
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key]);
    await open(tester);
    expect([lock.state, find.text('Unlock').evaluate().length], [LockState.locked, 1]);
    expect(world.openKey, key);
    expect(whose('Ben'), findsNothing);
    expect(whose('Ben', skipOffstage: false), findsOneWidget);
    expect(find.semantics.byLabel('Ben'), findsNothing);

    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(whose('Ben'), findsOneWidget);
    expect(world.log.where((step) => step == '/host/open'), hasLength(1));
    semantics.dispose();
  });

  testWidgets('locked and unlocked in the middle: what was typed is still there, and where', (tester) async {
    await open(tester);
    await tap(tester, 'Get started');
    await tester.enterText(find.byType(TextField), 'Zo');
    asker.answer = Asked.no;
    await away(tester);
    expect([lock.state, find.text('Zo').evaluate()], [LockState.locked, isEmpty]);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Zo'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    world.filePassword = 'right';
    await picks(tester);
    await tester.enterText(find.byType(TextField), 'right');
    await away(tester);
    expect(find.text('right'), findsOneWidget);
    await tap(tester, 'Open the backup');
    expect(whose('Ben'), findsOneWidget);
  });

  testWidgets(
    'locked while the file is picked: it is brought back once it is unlocked, with nothing said to be wrong',
    (tester) async {
      await open(tester);
      final picking = world.picking = Completer();
      await tap(tester, 'I have a backup');
      await tester.tap(find.text('Choose the file'));
      await tester.tap(find.text('Choose the file')); // twice is once
      await tester.pumpAndSettle();
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      now += const Duration(hours: 1);
      world.unreadable = true; // as an iPhone's key is, to an app that isn't in front
      picking.complete();
      await tester.pump();
      world.unreadable = false;
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect([lock.state, world.log.contains('/host/restore')], [LockState.locked, false]);
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      expect([find.byType(RestoreScreen).evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
      expect(world.log.where((step) => step == '/host/restore'), hasLength(1));
    },
  );

  testWidgets('a backup is made from the page the Overview leads to, with one tap there', (tester) async {
    world
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key]);
    await open(tester);
    const none = 'No backup yet. If you lose this phone, the records on it are gone.';
    expect(find.text(none), findsOneWidget);
    await tap(tester, none);
    await tap(tester, 'Make a backup');
    expect(find.textContaining('Saved on Dec 23, 2026'), findsOneWidget);
    expect(world.savedFrom.single, '/app/sanguity/tmp/backup/Sanguity-backup-2026-12-23.sanguity');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(whose('Ben'), findsOneWidget);
  });

  everyoneCanUse(
    'opened, with the lock over it',
    last: 'No backup yet. If you lose this phone, the records on it are gone.',
    show: (tester) async {
      world
        ..data = Kept(key, ['Ben'])
        ..keys = KeyThere([key]);
      await open(tester);
    },
  );

  /// The pages a screen reader has been told of since the last call, by their names: it says one as it comes, which it knows
  /// by its being another part than before.
  final told = <int>{};
  List<String> toldOf(WidgetTester tester) => [
    for (final page in find.semantics.byFlag(SemanticsFlag.namesRoute).evaluate())
      if (told.add(page.id)) page.label,
  ];

  testWidgets('a screen reader is told of each change of what the app shows', (tester) async {
    final semantics = tester.ensureSemantics();
    told.clear();
    world.picks = false;
    final channel = FakeChannel();
    lock = newLock(asker, () async => now);
    var engines = 0;
    await tester.pumpWidget(
      SanguityApp(
        open: () => engines++ == 0 ? Engine(channel) : world.engine(),
        phone: world,
        lock: lock,
        folder: '/app',
        cache: '/nowhere',
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(toldOf(tester), ['Opening your records…']);
    channel.say({'event': 'failed', 'said': 'Out of space.'});
    await tester.pumpAndSettle();
    expect(toldOf(tester), ["Sanguity couldn't open"]);
    await tap(tester, 'Try again');
    expect(toldOf(tester), ['Your health, in one place.']);
    await tap(tester, 'Get started');
    expect(toldOf(tester), ["What's your first name?"]);
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tap(tester, 'Go on');
    expect(toldOf(tester), ['Today']);
    semantics.dispose();
  });

  testWidgets('a screen reader is told that the key is gone, or cannot be read', (tester) async {
    final semantics = tester.ensureSemantics();
    told.clear();
    world
      ..data = Kept(key, ['Zoë'])
      ..keys = KeyThere([key])
      ..unreadable = true;
    await open(tester);
    expect(toldOf(tester), ["Sanguity couldn't open"]);
    world
      ..unreadable = false
      ..keys = KeyNone();
    await tap(tester, 'Try again');
    expect(toldOf(tester), ["The key to your records isn't on this phone"]);
    semantics.dispose();
  });

  testWidgets('a screen reader is told that it could not open for another reason than before', (tester) async {
    final semantics = tester.ensureSemantics();
    told.clear();
    world
      ..data = Kept(key, ['Zoë'])
      ..keys = KeyThere([key])
      ..unreadable = true;
    await open(tester);
    expect(toldOf(tester), ["Sanguity couldn't open"]);
    world
      ..unreadable = false
      ..opensFail.add('failed');
    await appIs(AppLifecycleState.inactive);
    await appIs(AppLifecycleState.resumed); // the key is read again by itself
    await tester.pumpAndSettle();
    expect(find.text(failedSaid), findsOneWidget);
    expect(toldOf(tester), ["Sanguity couldn't open"]);
    semantics.dispose();
  });

  for (final (news, logged) in [
    ({'event': 'ready', 'engine': 'abc'}, ['sanguity: ready']),
    ({'event': 'failed', 'said': 'Out of space.'}, <String>[]),
  ]) {
    test('${news['event']}: the log has $logged', () async {
      final log = <String?>[], before = debugPrint;
      debugPrint = (line, {wrapWidth}) => log.add(line);
      addTearDown(() => debugPrint = before);
      final channel = FakeChannel();
      final engine = saysReady(Engine(channel));
      addTearDown(engine.close);
      await pumpEventQueue();
      expect(log, isEmpty); // not before it's so
      channel.say(news);
      channel.say(news); // it can be said again
      await pumpEventQueue();
      expect(log, logged);
    });
  }

  testWidgets(
    'a file from another app, while it is locked: taken from the phone once it is open, and not named before',
    (tester) async {
      world
        ..data = Kept(key, ['Zoë'])
        ..keys = KeyThere([key])
        ..send(['MyChart.zip']);
      asker.answer = Asked.no;
      await open(tester);
      expect([lock.state, world.unsent.length], [LockState.locked, 1]);
      expect(find.textContaining('MyChart', findRichText: true, skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      expect(
        [world.unsent, world.mosts],
        [
          isEmpty,
          [2 << 30],
        ],
      );
    },
  );

  testWidgets(
    'back to the app by a file from another one, in a new time zone: the zone is the first that Python gets',
    (tester) async {
      world
        ..data = Kept(key, ['Ben'])
        ..keys = KeyThere([key]);
      await open(tester);
      world
        ..zone = 'Asia/Tokyo'
        ..log.clear()
        ..send(['visits.zip']);
      await away(tester);
      expect(world.log.first, 'zone Asia/Tokyo');
      expect(world.log.where((it) => it.startsWith('zone') || it.startsWith('/host/') || it == 'engine'), hasLength(1));
      expect(
        [world.unsent, world.mosts],
        [
          isEmpty,
          [2 << 30],
        ],
      );
      expect(whose('Ben'), findsOneWidget);
    },
  );

  group('a reminder', () {
    const far = '2099-12-12T01:00:00Z';
    setUp(() {
      world.data = Kept(key, ['Ada', 'Ben']);
      world.keys = KeyThere([key]);
      world.reminders = (200, answerOf([due('a', far, profile: 2)]));
      world.meds = bensMeds();
    });

    Future<void> taps(WidgetTester tester, Tap tap) async {
      reminders.tap = tap;
      reminders.tapped();
      await tester.pumpAndSettle();
    }

    /// Whose tabs show, and which of them: its heading.
    void shows(String name, String heading) {
      expect(find.text(name), findsWidgets);
      expect(find.text(heading).hitTestable(), findsWidgets);
      // (the Overview has a "Today" too)
      expect(find.byType(MedsScreen).hitTestable(), findsOneWidget);
    }

    testWidgets('they are set once the records are open, and again when the app is left and returned to', (
      tester,
    ) async {
      await open(tester);
      expect(reminders.last, ['a']);
      final before = world.remindersAsked;
      await away(tester);
      expect(world.remindersAsked, greaterThan(before));
    });

    testWidgets('behind the lock they are set too, and nothing of them is drawn', (tester) async {
      asker.answer = Asked.no;
      await open(tester);
      expect(reminders.last, ['a']);
      expect(find.text('Unlock'), findsOneWidget);
      expect(find.textContaining('dose').hitTestable(), findsNothing);
    });

    testWidgets('no records any more: they are all taken away', (tester) async {
      world.data = null;
      world.keys = KeyNone();
      await open(tester);
      expect([reminders.told.last.all, reminders.told.last.due], [isEmpty, isEmpty]);
      expect(world.remindersAsked, 0);
    });

    testWidgets('records whose key is gone: what is set stays', (tester) async {
      world.keys = KeyNone();
      await open(tester);
      expect([reminders.told, world.remindersAsked], [isEmpty, 0]);
    });

    testWidgets('a backup brought back: the old ones go before its records open, then come its own', (tester) async {
      world.keys = KeyNone();
      await open(tester);
      await tap(tester, 'I have a backup');
      await tap(tester, 'Use the backup');
      expect(whose('Ben'), findsOneWidget);
      expect([for (final it in reminders.told.take(2)) it.all.length], [0, 1]);
    });

    testWidgets("a backup that opens the records already here: they're the same ones, and what is set stays", (
      tester,
    ) async {
      world.keys = KeyNone();
      world.fileKeys = [key];
      await open(tester);
      await tap(tester, 'I have a backup');
      await tap(tester, 'Use the backup');
      expect(find.text(keptSaid), findsOneWidget);
      expect(reminders.told, isNotEmpty);
      expect(reminders.told.where((it) => it.all.isEmpty), isEmpty);
    });

    testWidgets("a tap while the records can't be opened: it counts no more, whosever come next", (tester) async {
      world.keys = KeyNone();
      world.fileNames = ['Zoe', 'Maya'];
      await open(tester);
      await taps(tester, (profile: 2, at: null)); // Ben's then
      await tap(tester, 'I have a backup');
      await tap(tester, 'Use the backup');
      expect(whose('Zoe'), findsOneWidget);
      expect(find.byType(RestoreScreen), findsNothing);
    });

    testWidgets('nor one just before others take their place', (tester) async {
      world.keys = KeyNone();
      world.fileNames = ['Zoe', 'Maya'];
      world.filePassword = 'right';
      await open(tester);
      await tap(tester, 'I have a backup');
      await tap(tester, 'Use the backup');
      await tester.enterText(find.byType(TextField), 'right');
      world.restoring = Completer();
      await tester.tap(find.text('Open the backup'));
      await tester.pump();
      reminders.tap = (profile: 2, at: null);
      reminders.tapped();
      await tester.pump();
      world.restoring!.complete();
      await tester.pumpAndSettle();
      expect(whose('Zoe'), findsOneWidget);
    });

    testWidgets('a tap where the app failed to open: it counts no more', (tester) async {
      world.opensFail.add('failed');
      await open(tester);
      await taps(tester, (profile: 2, at: null));
      await tap(tester, 'Try again');
      expect(whose('Ada'), findsOneWidget);
    });

    testWidgets('a tap while an iPhone gives no key yet: kept until the records open', (tester) async {
      world.unreadable = true;
      await open(tester);
      await taps(tester, (profile: 2, at: null));
      expect(find.text('Today'), findsNothing);
      world.unreadable = false;
      await appIs(AppLifecycleState.paused); // for a moment, so the lock stays open
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      shows('Ben', 'Today');
    });

    testWidgets('a tap with no records: it counts no more once there are some', (tester) async {
      world.data = null;
      world.keys = KeyNone();
      await open(tester);
      await taps(tester, (profile: 1, at: null));
      await starts(tester, 'Zoe');
      expect(whose('Zoe'), findsOneWidget);
    });

    testWidgets('the page that brings a backup back, closed by the app as its file sheet closes: nothing else goes', (
      tester,
    ) async {
      await open(tester);
      final picked = Completer<bool>();
      final pages = Navigator.of(tester.element(find.byType(TodayScreen)));
      for (final page in [
        const Scaffold(body: Text('Under it')),
        RestoreScreen(pickFile: () => picked.future, useBackup: (_) async => false, lock: newLock(), drop: () {}),
      ]) {
        unawaited(pages.push(MaterialPageRoute<void>(builder: (_) => page)));
        await tester.pumpAndSettle();
      }
      final page = tester.element(find.byType(RestoreScreen));
      pages.removeRoute(ModalRoute.of(page)!);
      picked.complete(false);
      await tester.idle();
      expect(page.mounted, isTrue); // closed, and still there until the next frame
      await tester.pumpAndSettle();
      expect([find.byType(RestoreScreen).evaluate(), find.text('Under it').evaluate().length], [isEmpty, 1]);
    });

    testWidgets("the phone's zone is another: the engine has it before it's asked, whichever way that's heard of", (
      tester,
    ) async {
      await open(tester);
      world.zone = 'Asia/Tokyo';
      reminders.clock();
      await tester.pumpAndSettle();
      expect(world.remindersZones.last, 'Asia/Tokyo');
      await appIs(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      world.zone = 'Europe/London';
      world.remindersZones.clear();
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(world.remindersZones.toSet(), {'Europe/London'});
    });

    testWidgets('a backup that does not open: what is set stays', (tester) async {
      world.keys = KeyNone();
      world.filePassword = 'right';
      await open(tester);
      await tap(tester, 'I have a backup');
      await tap(tester, 'Use the backup');
      await tester.enterText(find.byType(TextField), 'wrong');
      await tap(tester, 'Open the backup');
      expect(find.text(wrongSaid), findsOneWidget);
      expect(reminders.told, isEmpty);
    });

    testWidgets('someone is no longer there: they are set again', (tester) async {
      await open(tester);
      world.data!.names.removeLast();
      world.data!.ids?.removeLast();
      final before = reminders.told.length;
      world.tellAgain();
      world.openKey = null;
      world.tellAgain();
      await tester.pumpAndSettle();
      expect(reminders.told.length, greaterThan(before));
    });

    testWidgets("the tap that opened the app: that person's Medications, with the records", (tester) async {
      reminders.tap = (profile: 2, at: null);
      await open(tester);
      shows('Ben', 'Today');
      expect(find.textContaining('Ada'), findsNothing);
    });

    testWidgets('a tap waits until the app is unlocked', (tester) async {
      asker.answer = Asked.no;
      reminders.tap = (profile: 2, at: null);
      await open(tester);
      expect(find.text('Unlock'), findsOneWidget);
      expect(find.text('Today').hitTestable(), findsNothing);
      expect(find.textContaining('Ada', skipOffstage: false), findsWidgets); // under the lock all is as it was
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      shows('Ben', 'Today');
    });

    testWidgets('a tap while the app is behind, for longer than it stays open', (tester) async {
      await open(tester);
      await appIs(AppLifecycleState.paused);
      now += const Duration(hours: 1);
      asker.answer = Asked.no;
      await taps(tester, (profile: 2, at: null));
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(MedsScreen, skipOffstage: false), findsNothing);
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      shows('Ben', 'Today');
    });

    testWidgets('a tap for someone who is not there: the app stays as it is, then and later', (tester) async {
      await open(tester);
      await tester.tap(find.byType(PersonButton)); // the list of profiles
      await tester.pumpAndSettle();
      await taps(tester, (profile: 3, at: null));
      await tap(tester, 'Whose records?'); // open still
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(whose('Ada'), findsOneWidget);
      world.data!.names.add('Cleo');
      await away(tester);
      expect(whose('Ada'), findsOneWidget);
    });

    testWidgets('someone who is gone by the time what is not saved was asked about: the app stays', (tester) async {
      await open(tester);
      unawaited(
        RecordPage.open(
          tester.element(find.byType(TodayScreen)),
          profile: const Profile(1, 'Ada'),
          title: 'A page of Ada',
          body: (_) => Builder(
            builder: (context) =>
                TextButton(onPressed: () => OpenPages.holdsUnsaved(context, 'it', true), child: const Text('Type')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Type');
      await taps(tester, (profile: 2, at: null));
      expect(find.text('Leave'), findsOneWidget);
      world.data!.names.removeLast();
      world.openKey = null;
      world.tellAgain();
      await tester.pumpAndSettle();
      await tap(tester, 'Leave');
      expect(whose('Ada'), findsOneWidget);
    });

    testWidgets("a backup's: Backups", (tester) async {
      await open(tester);
      await taps(tester, (profile: null, at: null));
      expect(find.text('Backups').hitTestable(), findsOneWidget);
      expect(find.text('Make a backup').hitTestable(), findsOneWidget);
    });

    testWidgets('what is open over the tabs closes for it; what is not saved asks first', (tester) async {
      await open(tester);
      Future<void> page({required bool unsaved}) async {
        unawaited(
          RecordPage.open(
            tester.element(find.byType(TodayScreen)),
            profile: const Profile(1, 'Ada'),
            title: 'A page of Ada',
            body: (_) => Builder(
              builder: (context) => TextButton(
                onPressed: () => OpenPages.holdsUnsaved(context, 'it', unsaved),
                child: const Text('Type'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, 'Type');
      }

      await page(unsaved: true);
      await taps(tester, (profile: 2, at: null));
      await tap(tester, 'Cancel');
      expect(find.text('A page of Ada'), findsOneWidget);
      await taps(tester, (profile: 2, at: null));
      await tap(tester, 'Leave');
      expect(find.text('A page of Ada'), findsNothing);
      shows('Ben', 'Today');
    });

    testWidgets('and what has nothing unsaved closes without a question', (tester) async {
      await open(tester);
      await tester.tap(find.byType(PersonButton)); // the list of profiles
      await tester.pumpAndSettle();
      expect(find.text('Whose records?'), findsOneWidget);
      await taps(tester, (profile: 2, at: null));
      expect(find.text('Whose records?'), findsNothing);
      shows('Ben', 'Today');
    });
  });
}
