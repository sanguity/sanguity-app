import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/lock/lock_screen.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/backup_screen.dart';
import 'package:sanguity_app/screens/page.dart';

import 'fake_asker.dart';
import 'fake_backups.dart';
import 'fake_world.dart';
import 'small_phone.dart';

const none = 'Backup: none yet', saved = 'Backup: saved on Dec 23, 2026';
const savedSaid =
    "Saved on Dec 23, 2026. If it's only on this phone, it's lost if the phone is: keep a copy somewhere else too. "
    "Sanguity can't see whether the file is still there.";
const make = 'Make a backup', show = 'Show my password', making = 'Making your backup…', stop = 'Stop waiting';
const anyone = 'Anyone with this file can read your records. Save it where only you can get to it.';
const onlyWith = 'New backups open only with your password.';
const addIt = 'Add a password', its = 'Off by default. New backups then open only with it.';
const about =
    "You'll type it to open a backup on another phone. It can't be reset: if you forget it and lose this phone, nobody "
    'can open the backup.';
const older = "Backups you've already saved don't change: each still opens the way it did when you saved it.";
const change = 'Change your password';
const turnsOff = 'New backups will open without it. Any you saved with it still need it.';
const differ = "Those two aren't the same.";
const right = 'three blue spoons';
const unfinished =
    'Your last backup may not have been saved. If you find a file from it, delete it and make a new one.';
const stillSaving =
    "Your last save hasn't ended yet. Wait a little. If it doesn't end, close Sanguity and open it again to make another "
    'backup.';
const name = 'Sanguity-backup-2026-12-23.sanguity';

void main() {
  late World world;
  late FakeAsker asker;
  late Lock lock;
  late Directory cache;

  setUp(() {
    final key = newKey();
    world = World()
      ..data = Kept(key, ['Zoë'])
      ..keys = KeyThere([key]);
    asker = FakeAsker();
    cache = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => cache.deleteSync(recursive: true));
  });

  List<String> notes() => [for (final file in cache.listSync()) (file as File).readAsStringSync()];

  /// The app's screen, new, with the engine there is: Home, behind the lock.
  var bringsBack = 0;
  Future<void> open(WidgetTester tester, {bool locked = false}) async {
    await tester.pumpWidget(const SizedBox());
    await appIs(AppLifecycleState.resumed);
    asker.answer = locked ? Asked.no : Asked.yes;
    lock = newLock(asker, world.sinceStart);
    await lock.start(needed: locked);
    final engine = world.engine();
    await engine.open((world.keys as KeyThere).keys);
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.light.theme,
        darkTheme: Look.dark.theme,
        builder: (context, child) => LockCover(lock: lock, child: child!),
        home: BackupScreen(
          engine: engine,
          phone: world,
          lock: lock,
          folder: '/app',
          cache: cache.path,
          bringBack: () => bringsBack++,
          home: (backup) => Scaffold(body: TabBody('Backups', children: [backup])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    asker
      ..answer = Asked.yes
      ..asked = 0;
  }

  bool has(String text) => find.text(text).evaluate().isNotEmpty;
  bool isOn(WidgetTester tester, String button) => tester
      .widget<ButtonStyleButton>(find.ancestor(of: find.text(button), matching: find.bySubtype<ButtonStyleButton>()))
      .enabled;

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> leave(WidgetTester tester) async {
    await appIs(AppLifecycleState.paused);
    await tester.pump();
  }

  /// [first] is looked at in the first picture on the return; none is drawn while it's away.
  Future<void> comeBack(
    WidgetTester tester, {
    Duration after = const Duration(seconds: 10),
    VoidCallback? first,
  }) async {
    world.now += after;
    await appIs(AppLifecycleState.resumed);
    await tester.pump();
    first?.call();
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String one, [String? two]) async {
    await tester.enterText(find.widgetWithText(TextField, 'Password'), one);
    await tester.enterText(find.widgetWithText(TextField, 'The same again'), two ?? one);
    await tester.pump();
  }

  Future<void> tapSwitch(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
  }

  bool switchIsOn(WidgetTester tester) => tester.widget<Switch>(find.byType(Switch)).value;
  String typedIn(WidgetTester tester, String field) =>
      tester.widget<TextField>(find.widgetWithText(TextField, field)).controller!.text;
  bool isHidden(WidgetTester tester, String field) =>
      tester.widget<TextField>(find.widgetWithText(TextField, field)).obscureText;

  /// What the phone's password manager was told that the typing came to: true is to be kept.
  List<Object?> autofillEnds(WidgetTester tester) => [
    for (final call in tester.testTextInput.log)
      if (call.method == 'TextInput.finishAutofillContext') call.arguments,
  ];

  void expectDone((String, Object?) asked, Map<String, Object> what) =>
      expect([asked.$1, asked.$2], ['POST /done', what]);

  void expectSet(String typed) {
    final (asked, what) = world.backupLog.last;
    expect(
      [asked, what, world.password],
      [
        'POST /password',
        {'password': typed},
        typed,
      ],
    );
  }

  /// A screen reader says it as it comes.
  void expectLive(WidgetTester tester, String text) =>
      expect(tester.getSemantics(find.text(text)), isSemantics(isLiveRegion: true), reason: text);

  void expectNotLive(WidgetTester tester, String text) =>
      expect(tester.getSemantics(find.text(text)), isSemantics(isLiveRegion: false), reason: text);

  testWidgets('it says what becomes of records that are in no backup, before there is one and after', (tester) async {
    const gone = "If you lose this phone or remove the app, your records are gone unless you've saved a backup.";
    await open(tester);
    expect([has(none), has(gone)], [true, true]);
    world.savedDay = '2026-12-20';
    await open(tester);
    expect([has(none), has(gone)], [false, true]);
    await tap(tester, make);
    expect([has(savedSaid), has(gone)], [true, false]); // what's said of the one just saved is more
  });

  group('the first backup', () {
    for (final password in [null, right]) {
      testWidgets('${password == null ? 'no' : 'a'} password: one tap and the sheet; then it says saved', (
        tester,
      ) async {
        world
          ..asks = true
          ..password = password;
        await open(tester);
        expect([has(none), has("You have records that aren't in any backup.")], [true, true]);
        expect([has(anyone), has(onlyWith)], [password == null, password != null]);
        expect(
          [has(addIt), has(its), switchIsOn(tester), has(show)],
          [true, password == null, password != null, password != null],
        );
        expectNotLive(tester, password == null ? anyone : onlyWith); // nothing has changed
        await tap(tester, make);
        expect(world.backupAsked, ['GET ', 'POST ', 'sheet', 'POST /done']);
        expect([has(savedSaid), has(saved), asker.asked], [true, true, 0]);
        expect(has("You have records that aren't in any backup."), isFalse);
        expect(world.savedFrom, ['/app/sanguity/tmp/backup/$name']);
        expect(world.saved, [name]);
        expect(world.backupLog.last.$2, {'name': name, 'saved': true});
      });
    }
  });

  group('adding a password', () {
    testWidgets('the switch, typed twice, Save: then Home says so, and the switch is on', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      expect([has(addIt), has(about), has('At least 12 characters'), has(older)], [true, true, true, false]);
      expect([has(make), world.password], [false, null]); // nothing is set yet
      await type(tester, right);
      tester.testTextInput.log.clear();
      await tap(tester, 'Save');
      expectSet(right);
      expect([has(onlyWith), has(anyone), switchIsOn(tester), has(show)], [true, false, true, true]); // once
      expectLive(tester, onlyWith);
      expect(autofillEnds(tester).first, isTrue); // the password manager may offer to keep it
      await tap(tester, make);
      expect(has(savedSaid), isTrue);
      expectNotLive(tester, onlyWith);
    });

    testWidgets("a backup was saved before: it says that that one doesn't change", (tester) async {
      world.savedDay = '2026-12-20';
      await open(tester);
      await tapSwitch(tester);
      expect(has(older), isTrue);
    });

    testWidgets('the two differ: said, the engine is not asked, and what was typed stays', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await type(tester, right, 'three blue spoon');
      await tap(tester, 'Save');
      expectLive(tester, differ);
      expect([typedIn(tester, 'Password'), typedIn(tester, 'The same again')], [right, 'three blue spoon']);
      expect(world.backupAsked, ['GET ']);
      await type(tester, '$right ', right); // the engine leaves a space at the end out
      await tap(tester, 'Save');
      expect([has(onlyWith), world.password], [true, right]);
    });

    testWidgets("the engine's no: said on this page, what was typed stays, and another can be tried", (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await type(tester, 'short');
      tester.testTextInput.log.clear();
      await tap(tester, 'Save');
      expectLive(tester, shortSaid);
      expect([typedIn(tester, 'Password'), typedIn(tester, 'The same again')], ['short', 'short']);
      expect([autofillEnds(tester), isOn(tester, 'Save')], [isEmpty, true]); // nothing to keep
      world.refuses['POST /password'] = (500, {});
      await type(tester, right);
      await tap(tester, 'Save');
      expect([has(brokeSaid), has(shortSaid), typedIn(tester, 'Password')], [true, false, right]);
      await tap(tester, 'Save');
      expect(has(onlyWith), isTrue);
    });

    testWidgets('set, but answered with an error: said, what was typed stays, and Home then has it', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await type(tester, right);
      world.breaks.add('POST /password');
      await tap(tester, 'Save');
      expect([has(brokeSaid), typedIn(tester, 'Password'), typedIn(tester, 'The same again')], [true, right, right]);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect([has(onlyWith), has(anyone), switchIsOn(tester)], [true, false, true]);
      expectLive(tester, onlyWith);
    });

    testWidgets('an error, and then the engine does not say: Save again is harmless, and Back leads to a Home that '
        'claims neither', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await type(tester, right);
      for (var i = 0; i < 2; i++) {
        world
          ..breaks.add('POST /password')
          ..refuses['GET '] = (500, {});
        await tap(tester, 'Save');
        expect([has(brokeSaid), typedIn(tester, 'Password'), world.password], [true, right, right]);
      }
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect([has(onlyWith), has(anyone), find.byType(Switch).evaluate()], [false, false, isEmpty]);
      await tap(tester, make); // it has a password, so there's nothing to say first
      expect([has(savedSaid), has(onlyWith)], [true, true]);
    });

    testWidgets('an answer from before it was set comes after it: it changes nothing', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      final hold = world.holds['GET '] = Completer();
      await leave(tester);
      await comeBack(tester);
      await type(tester, right);
      await tap(tester, 'Save');
      world.refuses['GET '] = (200, {'password': false, 'saved': null, 'ask': false});
      hold.complete();
      await tester.pumpAndSettle();
      expect(world.refuses, isEmpty); // it came
      expect([has(onlyWith), has(anyone), switchIsOn(tester)], [true, false, true]);
    });

    testWidgets("Done on the keyboard is Save; two at once are one, and until the answer it's all off", (tester) async {
      await open(tester);
      await tapSwitch(tester);
      final hold = world.holds['POST /password'] = Completer();
      await type(tester, right);
      await tester.showKeyboard(find.widgetWithText(TextField, 'The same again'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(isOn(tester, 'Save'), isFalse);
      expect(
        tester
            .widget<IconButton>(find.ancestor(of: find.byTooltip('Back'), matching: find.byType(IconButton)))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(has(about), isTrue);
      hold.complete();
      await tester.pumpAndSettle();
      expect(world.backupAsked.where((asked) => asked == 'POST /password'), hasLength(1));
      expect(has(onlyWith), isTrue);
    });

    testWidgets('Back: Home, no password, and nothing for the password manager to keep', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await type(tester, right, 'other');
      await tap(tester, 'Save');
      tester.testTextInput.log.clear();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect([has(anyone), has(differ), switchIsOn(tester), world.password], [true, false, false, null]);
      expect(autofillEnds(tester), [false]);
      await tapSwitch(tester);
      expect(typedIn(tester, 'Password'), '');
    });

    for (final locks in [false, true]) {
      testWidgets('left for a password manager${locks ? ', and locked meanwhile' : ''}: what was typed is still there, '
          'hidden again', (tester) async {
        await open(tester);
        await tapSwitch(tester);
        await type(tester, right, 'three b');
        await tester.tap(find.byTooltip('Show what you typed').first);
        await tester.pump();
        expect([isHidden(tester, 'Password'), isHidden(tester, 'The same again')], [false, true]);
        await leave(tester);
        if (locks) asker.answer = Asked.no;
        await comeBack(
          tester,
          after: locks ? const Duration(hours: 1) : const Duration(seconds: 10),
          first: () => expect(find.byWidgetPredicate((it) => it is TextField && !it.obscureText), findsNothing),
        );
        if (locks) {
          expect(lock.state, LockState.locked);
          asker.answer = Asked.yes;
          await tap(tester, 'Unlock');
        }
        expect([typedIn(tester, 'Password'), typedIn(tester, 'The same again')], [right, 'three b']);
        expect([isHidden(tester, 'Password'), world.password], [true, null]);
        await type(tester, right);
        await tap(tester, 'Save');
        expect(has(onlyWith), isTrue);
      });
    }
  });

  group('Save, where the app was left since the page opened', () {
    const mine = 'four green spoons';
    for (final (what, had) in [('adding one', null), ('Change it', right)]) {
      Future<void> toFields(WidgetTester tester) async {
        world.password = had;
        await open(tester);
        if (had == null) return tapSwitch(tester);
        await tap(tester, show);
        await tap(tester, 'Change it');
      }

      testWidgets('$what: the phone is asked again; a no leaves the page and what was typed', (tester) async {
        await toFields(tester);
        await leave(tester);
        await comeBack(tester, after: const Duration(seconds: 5));
        expect([lock.state, asker.asked], [LockState.open, 1]);
        await type(tester, mine);
        asker.answer = Asked.no;
        await tap(tester, 'Save');
        expect([asker.asked, world.password, has(about)], [2, had, true]);
        expect([typedIn(tester, 'Password'), typedIn(tester, 'The same again')], [mine, mine]);
        expect([world.backupAsked.contains('POST /password'), isOn(tester, 'Save')], [false, true]);
        asker.answer = Asked.yes;
        await tap(tester, 'Save');
        expect([asker.asked, world.password, has(onlyWith)], [3, mine, true]);
      });

      testWidgets('$what, and not left: it is not asked again', (tester) async {
        await toFields(tester);
        await type(tester, mine);
        await tap(tester, 'Save');
        expect([asker.asked, world.password], [1, mine]);
      });
    }

    testWidgets('after a yes the engine refuses it: the next Save asks only if it was left again', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await leave(tester);
      await comeBack(tester, after: const Duration(seconds: 5));
      await type(tester, 'short');
      await tap(tester, 'Save');
      expect([asker.asked, has(shortSaid)], [2, true]);
      await type(tester, mine);
      await tap(tester, 'Save');
      expect([asker.asked, world.password], [2, mine]);
    });
  });

  group('turning it off', () {
    setUp(() => world.password = right);

    testWidgets('it asks first, and says what that means; Cancel, or a tap beside it, keeps it', (tester) async {
      await open(tester);
      for (final no in ['Cancel', 'beside', 'Back']) {
        await tapSwitch(tester);
        expect([has('Turn off the password?'), switchIsOn(tester)], [true, true]);
        expect(has(turnsOff), isTrue);
        switch (no) {
          case 'beside':
            await tester.tapAt(const Offset(5, 5));
          case 'Back':
            await tester.binding.handlePopRoute();
          default:
            await tester.tap(find.text(no));
        }
        await tester.pumpAndSettle();
        expect([has('Turn off the password?'), switchIsOn(tester), world.password], [false, true, right]);
      }
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect(world.backupAsked, ['GET ', 'DELETE /password']);
      expect([switchIsOn(tester), has(anyone), has(onlyWith), has(show)], [false, true, false, false]);
      expect(has(its), isTrue);
      expectLive(tester, anyone);
    });

    testWidgets('two quick taps on the switch ask once', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.byType(Switch));
      await tester.pump();
      await tester.tap(find.byType(Switch));
      await tester.tap(find.byType(Switch), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Turn off the password?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(has('Turn off the password?'), isFalse);
    });

    testWidgets('it cannot be turned off: said, and it is still on', (tester) async {
      await open(tester);
      world.refuses['DELETE /password'] = (500, {});
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect([has(brokeSaid), switchIsOn(tester), has(onlyWith)], [true, true, true]);
    });

    testWidgets('turned off, but answered with an error: said, and Home is as it is now', (tester) async {
      await open(tester);
      world.breaks.add('DELETE /password');
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect([has(brokeSaid), has(anyone), has(onlyWith), switchIsOn(tester)], [true, true, false, false]);
      expectLive(tester, brokeSaid);
      expectLive(tester, anyone);
    });

    testWidgets('an error, and then the engine does not say: Home claims neither', (tester) async {
      await open(tester);
      world
        ..breaks.add('DELETE /password')
        ..refuses['GET '] = (500, {});
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect(
        [has(brokeSaid), has(anyone), has(onlyWith), find.byType(Switch).evaluate()],
        [true, false, false, isEmpty],
      );
      await tap(tester, make); // without a password, so it's said first
      expect([has(anyone), world.savedFrom], [true, isEmpty]);
    });

    testWidgets('an answer from before it was turned off comes after it: it changes nothing', (tester) async {
      await open(tester);
      final hold = world.holds['GET '] = Completer();
      await leave(tester);
      await comeBack(tester);
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      world.refuses['GET '] = (200, {'password': true, 'saved': null, 'ask': false});
      hold.complete();
      await tester.pumpAndSettle();
      expect(world.refuses, isEmpty); // it came
      expect([has(anyone), has(onlyWith), switchIsOn(tester)], [true, false, false]);
    });

    testWidgets('an answer from before it was turned off, with nothing known then nor now: it changes nothing', (
      tester,
    ) async {
      world.refuses['GET '] = (500, {});
      await open(tester);
      final hold = world.holds['GET '] = Completer();
      await leave(tester);
      await comeBack(tester);
      world.holds.clear(); // only that one takes long
      await tap(tester, make);
      world
        ..breaks.add('DELETE /password')
        ..refuses['GET '] = (500, {});
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNothing);
      world.refuses['GET '] = (200, {'password': true, 'saved': null, 'ask': false});
      hold.complete();
      await tester.pumpAndSettle();
      expect(world.refuses, isEmpty); // it came
      expect([has(onlyWith), has(anyone), find.byType(Switch).evaluate()], [false, false, isEmpty]);
    });

    testWidgets('one that cannot be read: said for a backup and for showing it, and it can be turned off', (
      tester,
    ) async {
      world.passwordUnreadable = true;
      await open(tester);
      await tap(tester, make);
      expect([has(unreadableSaid), world.savedFrom, switchIsOn(tester)], [true, isEmpty, true]); // never an open file
      await tap(tester, show);
      expect([has(unreadableSaid), switchIsOn(tester)], [true, true]);
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
      expect([has(unreadableSaid), switchIsOn(tester)], [false, false]);
      await tap(tester, make);
      expect(has(savedSaid), isTrue);
    });
  });

  group('what is said of saved backups is true of each of them', () {
    Future<void> setsIt(WidgetTester tester, String password) async {
      expect(has(older), isTrue);
      await type(tester, password);
      await tap(tester, 'Save');
    }

    Future<void> turnsItOff(WidgetTester tester) async {
      await tapSwitch(tester);
      expect(has(turnsOff), isTrue);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
    }

    testWidgets('saved open, then a password added and changed', (tester) async {
      await open(tester);
      await tap(tester, make);
      await tapSwitch(tester);
      await setsIt(tester, right);
      await tap(tester, show);
      await tap(tester, 'Change it');
      await setsIt(tester, 'four green spoons');
      expect(has(onlyWith), isTrue);
    });

    testWidgets('saved open, then a password added and turned off', (tester) async {
      await open(tester);
      await tap(tester, make);
      await tapSwitch(tester);
      await setsIt(tester, right);
      await turnsItOff(tester);
      expect([has(anyone), has(its)], [true, true]);
    });

    testWidgets('saved with a password, then that turned off and one added again', (tester) async {
      world.password = right;
      await open(tester);
      await tap(tester, make);
      await turnsItOff(tester);
      await tapSwitch(tester);
      await setsIt(tester, right);
      expect(has(onlyWith), isTrue);
    });
  });

  group("the password's changes ask the phone's lock first", () {
    Future<void> sureToTurnOff(WidgetTester tester) async {
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1)); // until then a tap could be the switch's, once more
      await tester.tap(find.text('Turn it off'));
      await tester.pumpAndSettle();
    }

    for (final (what, no) in [('refused', Asked.no), ('tried too often', Asked.tooMany), ('broken off', null)]) {
      testWidgets('adding one, $what: Home, and the switch is off still; yes: its page, and Save asks no more', (
        tester,
      ) async {
        await open(tester);
        asker.answer = no;
        await tapSwitch(tester);
        expect([asker.asked, has(about), switchIsOn(tester), has(anyone)], [1, false, false, true]);
        expect(
          [has(brokeSaid), world.backupAsked],
          [
            false,
            ['GET '],
          ],
        );
        asker.answer = Asked.yes;
        await tapSwitch(tester);
        await type(tester, right);
        await tap(tester, 'Save');
        expect([asker.asked, world.password, switchIsOn(tester)], [2, right, true]);
      });

      testWidgets('turning it off, $what: it is on still, and new backups open only with it', (tester) async {
        world.password = right;
        await open(tester);
        asker.answer = no;
        await sureToTurnOff(tester);
        expect([asker.asked, switchIsOn(tester), has(onlyWith), has(show)], [1, true, true, true]);
        expect(
          [world.password, world.backupAsked, isOn(tester, make)],
          [
            right,
            ['GET '],
            true,
          ],
        );
        asker.answer = Asked.yes;
        await sureToTurnOff(tester);
        expect([asker.asked, switchIsOn(tester), world.password], [2, false, null]);
      });
    }

    testWidgets('a phone without a lock has nothing to ask with: each is done', (tester) async {
      asker.hasLock = false;
      await open(tester);
      await tapSwitch(tester);
      await type(tester, right);
      await tap(tester, 'Save');
      expect(world.password, right);
      await sureToTurnOff(tester);
      expect([world.password, switchIsOn(tester)], [null, false]);
    });

    testWidgets('while the phone asks nothing else goes on, and nothing is done yet', (tester) async {
      world.password = right;
      await open(tester);
      final up = asker.up = Completer();
      await sureToTurnOff(tester);
      expect([asker.asked, isOn(tester, show), isOn(tester, make), world.password], [1, false, false, right]);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      up.complete(Asked.yes);
      await tester.pumpAndSettle();
      expect([world.password, isOn(tester, make)], [null, true]);
    });

    testWidgets("the phone's prompt is a screen of its own, and too long ago as the app is back: nothing is done", (
      tester,
    ) async {
      world.password = right;
      await open(tester);
      final up = asker.up = Completer();
      await sureToTurnOff(tester);
      await leave(tester);
      up.complete(Asked.yes);
      await tester.pumpAndSettle();
      expect(world.password, right);
      asker
        ..up = null
        ..answer = Asked.no;
      await comeBack(tester, after: const Duration(hours: 1));
      expect([lock.state, world.password], [LockState.locked, right]);
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      expect([switchIsOn(tester), world.password], [true, right]);
    });
  });

  group('showing the password', () {
    setUp(() => world.password = right);
    void expectPassword() => expect(find.text(right), findsOneWidget);
    void expectNoPassword() => expect(find.textContaining(right, skipOffstage: false), findsNothing);

    testWidgets('only after the phone says yes, each time', (tester) async {
      await open(tester);
      asker.answer = Asked.no;
      await tap(tester, show);
      expect([asker.asked, has(none), world.backupAsked.contains('GET /password')], [1, true, false]);
      asker.answer = Asked.yes;
      for (final asked in [2, 3]) {
        await tap(tester, show);
        expectPassword();
        expect([asker.asked, has('Your password')], [asked, true]);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expectNoPassword();
      }
    });

    // So neither the app switcher has it, nor a return so soon that the phone never hid the app
    testWidgets('no longer in front: gone while the app can still be seen, and on the return', (tester) async {
      await open(tester);
      await tap(tester, show);
      expectPassword();
      await appIs(AppLifecycleState.inactive);
      await tester.pump();
      expectNoPassword();
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectNoPassword();
      expect([lock.state, has(show)], [LockState.open, true]);
    });

    testWidgets("behind the phone's prompt, and the yes comes before the app is in front: it shows only then", (
      tester,
    ) async {
      await open(tester);
      final up = asker.up = Completer();
      await tap(tester, show);
      await appIs(AppLifecycleState.inactive);
      up.complete(Asked.yes);
      await tester.pumpAndSettle();
      expectNoPassword();
      expect(world.backupAsked.contains('GET /password'), isFalse);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectPassword();
    });

    testWidgets('no longer in front after the yes, before it came: it does not show', (tester) async {
      await open(tester);
      final hold = world.holds['GET /password'] = Completer();
      await tap(tester, show);
      await appIs(AppLifecycleState.inactive);
      hold.complete();
      await tester.pumpAndSettle();
      expectNoPassword();
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectNoPassword();
      expect(isOn(tester, show), isTrue);
    });

    testWidgets('while the phone asks, the rest is off; two taps ask once', (tester) async {
      await open(tester);
      final up = asker.up = Completer();
      await tester.ensureVisible(find.text(show));
      await tester.pump();
      await tester.tap(find.text(show));
      await tester.tap(find.text(show));
      await tester.pump();
      expect([asker.asked, isOn(tester, show), isOn(tester, make)], [1, false, false]);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      up.complete(Asked.no);
      await tester.pumpAndSettle();
      expect([isOn(tester, show), isOn(tester, make)], [true, true]);
    });

    testWidgets('left: gone at once, and Home on the return, within the minute too', (tester) async {
      await open(tester);
      await tap(tester, show);
      await leave(tester);
      await comeBack(tester, after: const Duration(seconds: 1), first: expectNoPassword);
      expect([lock.state, has(show)], [LockState.open, true]);
      expectNoPassword();
    });

    testWidgets('left after the yes, before it came: it does not show', (tester) async {
      await open(tester);
      final hold = world.holds['GET /password'] = Completer();
      await tap(tester, show);
      await leave(tester);
      hold.complete();
      await comeBack(tester);
      expect(has(show), isTrue);
      expectNoPassword();
    });

    for (final held in [false, true]) {
      for (final (away, shows) in [
        (const Duration(seconds: 1), true),
        (const Duration(seconds: 59), true),
        (const Duration(seconds: 60), false),
        (const Duration(minutes: 4), false),
      ]) {
        testWidgets('a prompt that is a screen of its own, back after ${away.inSeconds} s, the yes '
            '${held ? 'held back until then' : 'given at once'}: ${shows ? 'the password' : 'Home'}', (tester) async {
          await open(tester);
          final up = asker.up = Completer();
          await tap(tester, show);
          await leave(tester);
          if (!held) up.complete(Asked.yes);
          await tester.pumpAndSettle();
          expect(world.backupAsked.contains('GET /password'), isFalse); // not while it's away
          world.now += away;
          await appIs(AppLifecycleState.inactive);
          if (held) up.complete(Asked.yes);
          await tester.pump();
          await appIs(AppLifecycleState.resumed);
          await tester.pumpAndSettle();
          expect(lock.state, LockState.open);
          shows ? expectPassword() : expectNoPassword();
          expect(has(show), !shows);
        });
      }
    }

    testWidgets('a screen reader reads it, and the page is named without it', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await tap(tester, show);
      expect(find.semantics.byLabel(right), findsOne);
      expect(find.semantics.byLabel('Your password'), findsWidgets);
      semantics.dispose();
    });

    testWidgets('Change it: the page for a new one, which nothing of the old is in; then it is that', (tester) async {
      world.savedDay = '2026-12-20';
      await open(tester);
      await tap(tester, show);
      await tap(tester, 'Change it');
      expect([has(change), has(about), has(older), has(addIt)], [true, true, true, false]);
      expectNoPassword();
      expect(typedIn(tester, 'Password'), '');
      await type(tester, 'four green spoons');
      await tap(tester, 'Save');
      expect([has(onlyWith), world.password, asker.asked], [true, 'four green spoons', 1]);
      expectLive(tester, onlyWith);
    });

    testWidgets('Change it, with no backup saved: nothing is said of any', (tester) async {
      await open(tester);
      await tap(tester, show);
      await tap(tester, 'Change it');
      expect([has(change), has(older)], [true, false]);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect([has(show), world.password], [true, right]);
    });
  });

  group('one that lacks something', () {
    final lacksSaid = lacksOf('gone');
    const anyway = 'Save it anyway';
    setUp(() => world.lacks = lacksSaid);

    testWidgets('it says so before the sheet; saved anyway, it says so beside the day, until a whole one is saved', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, make);
      expect([has(lacksSaid), has(anyway), world.savedFrom], [true, true, isEmpty]);
      await tester.tap(find.text(anyway)); // a second tap on what was there before
      await tester.pumpAndSettle();
      expect([has(anyway), world.savedFrom], [true, isEmpty]);
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, anyway);
      expect(world.backupAsked, ['GET ', 'POST ', 'sheet', 'POST /done']);
      expect([has(anyway), has(saved), has(savedSaid), has(lacksSaid), notes()], [false, true, true, true, isEmpty]);
      await open(tester);
      expect([has(saved), has(lacksSaid)], [true, true]);
      world.lacks = null;
      await tap(tester, make);
      expect([has(savedSaid), has(lacksSaid)], [true, false]);
    });

    for (final (how, no) in [
      ('Cancel', (WidgetTester tester) => tester.tap(find.text('Cancel'))),
      ('a tap beside it', (WidgetTester tester) => tester.tapAt(const Offset(2, 2))),
      ('Back', (WidgetTester tester) => tester.binding.handlePopRoute()),
    ]) {
      testWidgets('$how: no sheet, the engine is told, and all is as it was', (tester) async {
        world.savedDay = '2025-12-31';
        await open(tester);
        await tap(tester, make);
        await no(tester);
        await tester.pumpAndSettle();
        expect(world.backupAsked, ['GET ', 'POST ', 'POST /done']);
        expectDone(world.backupLog.last, {'name': name, 'saved': false});
        expect([world.savedFrom, world.offered, notes()], [isEmpty, null, isEmpty]);
        expect([has('Backup: saved on Dec 31, 2025'), has(lacksSaid), isOn(tester, make)], [true, false, true]);
      });
    }

    testWidgets('the engine\'s own answers: a whole one, one with a file gone, one with damaged ones too', (
      tester,
    ) async {
      Object body(String name) => recordedBackups[name]!['answer'] as Map;
      await open(tester);
      for (final (name, asks) in [('whole', false), ('gone', true), ('both', true)]) {
        world.lacks = null;
        world.backupLog.clear();
        world.refuses['POST '] = (200, body('$name.made'));
        world.refuses['POST /done'] = (200, body('$name.done'));
        world.refuses['GET '] = (200, body('$name.status'));
        await tap(tester, make);
        expect(has(anyway), asks, reason: name);
        if (asks) {
          expect([has("This backup isn't complete"), has(lacksOf(name))], [true, true]); // some is damaged, not missing
          await tester.pump(const Duration(seconds: 1));
          await tap(tester, anyway);
        }
        expect([has('Backup: saved on Dec 20, 2026'), asks && has(lacksOf(name))], [true, asks], reason: name);
        world.refuses.clear();
      }
      expect(has(lacksOf('gone')), isFalse); // only the last one's
    });

    testWidgets('cancelled, and the engine cannot be told: it is, before it makes the next', (tester) async {
      await open(tester);
      await tap(tester, make);
      world.refuses['POST /done'] = (500, {'detail': 'Not now.'});
      await tap(tester, 'Cancel');
      expect([has('Not now.'), isOn(tester, make)], [true, true]);
      world
        ..lacks = null
        ..backupLog.clear();
      await tap(tester, make);
      expect(world.backupAsked, ['POST /done', 'POST ', 'sheet', 'POST /done']);
    });

    testWidgets('locked while it is asked: nothing of it shows, and it is asked still once unlocked', (tester) async {
      await open(tester);
      await tap(tester, make);
      await leave(tester);
      asker.answer = Asked.no;
      await comeBack(tester, after: const Duration(hours: 1));
      expect([lock.state, find.text(lacksSaid).hitTestable().evaluate()], [LockState.locked, isEmpty]);
      expect(world.savedFrom, isEmpty);
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, anyway);
      expect([world.savedFrom.length, has(savedSaid)], [1, true]);
    });

    testWidgets('an older engine, which says nothing of it: straight to the sheet', (tester) async {
      world.older = true;
      await open(tester);
      await tap(tester, make);
      expect([has(anyway), has(savedSaid)], [false, true]);
    });

    testWidgets('something it does not know in its place: never saved as if it were whole', (tester) async {
      world.lacks = 5;
      await open(tester);
      await tap(tester, make);
      expect([has(brokeSaid), has(anyway), world.savedFrom, world.offered], [true, false, isEmpty, null]);
    });
  });

  group('making one', () {
    testWidgets('straight to the sheet; two quick taps make one', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.text(make));
      await tester.pump();
      await tester.tap(find.text(make));
      await tester.tap(find.text(make));
      await tester.pumpAndSettle();
      expect(world.backupAsked, ['GET ', 'POST ', 'sheet', 'POST /done']);
      expect(has(savedSaid), isTrue);
    });

    testWidgets('cancelled: the engine is told so, and Home says none yet', (tester) async {
      world.saves = false;
      await open(tester);
      await tap(tester, make);
      expectDone(world.backupLog.last, {'name': name, 'saved': false});
      expect([has(none), has(savedSaid), isOn(tester, make), notes()], [true, false, true, isEmpty]);
    });

    testWidgets('it cannot be saved there: its words, and the date there was', (tester) async {
      world
        ..saveFails = true
        ..savedDay = '2025-12-31';
      await open(tester);
      await tap(tester, make);
      expect(world.backupLog.last.$2, {'name': name, 'saved': false});
      expectLive(tester, saveSaid);
      expect([has(saveSaid), has('Backup: saved on Dec 31, 2025'), notes()], [true, true, isEmpty]);
    });

    testWidgets('no room for it: its words, and no sheet', (tester) async {
      await open(tester);
      world.refuses['POST '] = (507, {'detail': "There isn't enough space on this phone."});
      await tap(tester, make);
      expect([has("There isn't enough space on this phone."), has(none), world.savedFrom], [true, true, isEmpty]);
    });

    for (final (what, answer) in [
      ('an error', (500, {'detail': brokeSaid})),
      ('no day', (200, {'password': false, 'saved': null, 'ask': false})),
      ('nothing it knows', (200, {'saved': 5})),
    ]) {
      testWidgets('saved, and the engine answers $what: never "saved", and the date there was', (tester) async {
        world.savedDay = '2026-12-01';
        await open(tester);
        world.refuses['POST /done'] = answer;
        await tap(tester, make);
        expect([has(brokeSaid), find.textContaining('Saved on').evaluate()], [true, isEmpty]);
        expect(find.textContaining('saved on Dec 23'), findsNothing);
      });
    }

    testWidgets('the engine is told of one file before it makes the next, or it makes none', (tester) async {
      await open(tester);
      world.refuses['POST /done'] = (500, {'detail': brokeSaid});
      await tap(tester, make);
      world
        ..refuses['POST /done'] = (500, {'detail': 'Still not.'})
        ..backupLog.clear();
      await tap(tester, make);
      expect(
        [world.backupAsked, has('Still not.'), has(none)],
        [
          ['POST /done'],
          true,
          true,
        ],
      );
      world
        ..saves = false
        ..backupLog.clear();
      await tap(tester, make);
      expect(world.backupAsked, ['POST /done', 'POST ', 'sheet', 'POST /done']);
      expect(world.backupLog.first.$2, {'name': name, 'saved': true}); // it was
      expect(world.backupLog.last.$2, {'name': name, 'saved': false});
      expect([has(saved), has(savedSaid)], [true, false]); // the first one
    });

    testWidgets('while it is made: it says so, Back does nothing, and there is no button', (tester) async {
      await open(tester);
      world.holds['POST '] = Completer();
      await tap(tester, make);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump(const Duration(minutes: 1));
      expect([has(making), has(stop), has(make), has(show)], [true, false, false, false]);
      expectLive(tester, making);
    });

    testWidgets('locked and unlocked while it is made: no sheet over the lock, then one, and it was made once', (
      tester,
    ) async {
      await open(tester);
      final hold = world.holds['POST '] = Completer();
      await tap(tester, make);
      await leave(tester);
      hold.complete();
      await tester.pumpAndSettle();
      expect(world.savedFrom, isEmpty); // Android would show none, and never answer
      asker.answer = Asked.no;
      await comeBack(tester, after: const Duration(hours: 1));
      expect(
        [lock.state, world.savedFrom, notes()],
        [
          LockState.locked,
          isEmpty,
          [name],
        ],
      );
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      expect(has(savedSaid), isTrue);
      expect(world.backupAsked.where((asked) => asked == 'POST '), hasLength(1));
      expect(world.savedFrom, hasLength(1));
    });

    testWidgets('locked behind the sheet: Unlock first, then what came of it', (tester) async {
      await open(tester);
      final sheet = world.sheet = Completer();
      await tap(tester, make);
      await leave(tester);
      asker.answer = Asked.no;
      await comeBack(tester, after: const Duration(hours: 1));
      sheet.complete(true);
      await tester.pumpAndSettle();
      expect([lock.state, has(savedSaid)], [LockState.locked, false]);
      asker.answer = Asked.yes;
      await tap(tester, 'Unlock');
      expect(has(savedSaid), isTrue);
      expect(world.backupAsked.where((asked) => asked == 'POST '), hasLength(1));
    });
  });

  group('a save that does not end', () {
    late Completer<bool> sheet;

    /// Home, and a sheet that doesn't answer by itself. Made in the test: it goes by the test's clock.
    Future<void> openSlow(WidgetTester tester) {
      sheet = world.sheet = Completer();
      return open(tester);
    }

    testWidgets('a way out 20 seconds after the sheet has closed, not before', (tester) async {
      await openSlow(tester);
      await tap(tester, make);
      await leave(tester);
      await tester.pump(const Duration(minutes: 5)); // choosing a place
      await comeBack(tester);
      await tester.pump(const Duration(seconds: 19));
      expect([has(making), has(stop)], [true, false]);
      await tester.pump(const Duration(seconds: 1));
      expect(has(stop), isTrue);
    });

    for (final (what, answer) in [('yes', true), ('no', false), ('an error', null)]) {
      testWidgets('Stop waiting: not saved, no second sheet; $what after that changes nothing', (tester) async {
        world.savedDay = '2026-12-01';
        await openSlow(tester);
        await tap(tester, make);
        await tester.pump(const Duration(seconds: 20));
        await tap(tester, stop);
        expectDone(world.backupLog.last, {'name': name, 'saved': false});
        expect([has('Backup: saved on Dec 1, 2026'), has(stillSaving), isOn(tester, make)], [true, true, false]);
        expect(notes(), [name]); // so that it's said if the app ends now
        final asked = world.backupLog.length;
        answer == null ? sheet.completeError(PhoneFailed(saveSaid)) : sheet.complete(answer);
        await tester.pumpAndSettle();
        expect([world.backupLog.length, has('Backup: saved on Dec 1, 2026')], [asked, true]);
        expect(find.textContaining('Saved on'), findsNothing);
        expect([has(stillSaving), isOn(tester, make), notes()], [false, true, isEmpty]);
      });
    }

    testWidgets('it ends by itself before anyone stops it: saved', (tester) async {
      await openSlow(tester);
      await tap(tester, make);
      await tester.pump(const Duration(seconds: 30));
      sheet.complete(true);
      await tester.pumpAndSettle();
      expect([has(savedSaid), has(stop)], [true, false]);
    });

    testWidgets('the screen ends and the engine goes on: it is told at once, so that the file goes', (tester) async {
      await openSlow(tester);
      await tap(tester, make);
      world.backupLog.clear();
      await open(tester);
      expectDone(world.backupLog.single, {'name': name, 'saved': false}); // its answer is the status too
      expect([world.offered, has(unfinished), has(none), has(anyone)], [null, true, true, true]);
    });

    testWidgets('it cannot be told then: it is told before it makes another', (tester) async {
      await openSlow(tester);
      await tap(tester, make);
      world.refuses['POST /done'] = (500, {});
      await open(tester);
      expect([has(brokeSaid), has(none), world.backupAsked.last], [false, true, 'GET ']);
      sheet.complete(false); // the phone has one at a time
      await tester.pumpAndSettle();
      world
        ..sheet = null
        ..backupLog.clear();
      await tap(tester, make);
      expectDone(world.backupLog.first, {'name': name, 'saved': false});
      expect([world.backupAsked.length, has(savedSaid)], [4, true]);
    });

    testWidgets('made while the app is away, and its screen ends there: the next one has the file go', (tester) async {
      await open(tester);
      final hold = world.holds['POST '] = Completer();
      await tester.ensureVisible(find.text(make));
      await tester.tap(find.text(make));
      await tester.pump();
      await leave(tester);
      hold.complete();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(
        [world.offered, notes(), world.savedFrom],
        [
          name,
          [name],
          isEmpty,
        ],
      );
      world.backupLog.clear();
      await appIs(AppLifecycleState.inactive); // nothing is drawn before, so nothing could end
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      expectDone(world.backupLog.first, {'name': name, 'saved': false});
      expect([world.offered, notes()], [null, isEmpty]);
    });

    testWidgets('the app ends meanwhile: said once at the next opening, once it is unlocked', (tester) async {
      await openSlow(tester);
      await tap(tester, make);
      expect(notes(), [name]); // its name, and nothing else
      await open(tester, locked: true);
      expect(
        [has(unfinished), notes()],
        [
          false,
          [name],
        ],
      ); // nobody has seen it yet
      await tap(tester, 'Unlock');
      expect([has(unfinished), has(none), notes()], [true, true, isEmpty]);

      world.backupLog.clear();
      await open(tester);
      expect(has(unfinished), isFalse);
    });

    testWidgets('no note can be left: the backup is made all the same', (tester) async {
      cache = Directory('${cache.path}/none');
      await openSlow(tester);
      await tap(tester, make);
      sheet.complete(true);
      await tester.pumpAndSettle();
      expect(has(savedSaid), isTrue);
      cache = cache.parent;
    });
  });

  group('asking for one', () {
    for (final (day, asks, said) in [
      (null, true, "You have records that aren't in any backup."),
      ('2026-11-01', true, 'There are new records since your last backup.'),
      (null, false, null),
      ('2026-11-01', false, null),
    ]) {
      testWidgets('last saved $day, asks: $asks', (tester) async {
        world
          ..savedDay = day
          ..asks = asks;
        await open(tester);
        for (final line in [
          "You have records that aren't in any backup.",
          'There are new records since your last backup.',
        ]) {
          expect(has(line), line == said);
        }
        expect(has(day == null ? none : 'Backup: saved on Nov 1, 2026'), isTrue);
      });
    }

    testWidgets('asked again on the return', (tester) async {
      await open(tester);
      world.asks = true;
      await leave(tester);
      await comeBack(tester);
      expect(has("You have records that aren't in any backup."), isTrue);
      expectNotLive(tester, anyone); // it was there before
    });

    testWidgets('known only on the return: who can open a backup is read out, and the next tap makes one', (
      tester,
    ) async {
      world.refuses['GET '] = (500, {});
      await open(tester);
      expect(has(anyone), isFalse);
      await leave(tester);
      await comeBack(tester);
      expectLive(tester, anyone);
      await tap(tester, make);
      expect(has(savedSaid), isTrue);
    });

    testWidgets('an answer from before a backup was saved comes after it: it changes nothing', (tester) async {
      await open(tester);
      final hold = world.holds['GET '] = Completer();
      await leave(tester);
      await comeBack(tester);
      await tap(tester, make);
      world.refuses['GET '] = (200, {'password': false, 'saved': null, 'ask': true});
      hold.complete();
      await tester.pumpAndSettle();
      expect([has(saved), has(none)], [true, false]);
    });

    testWidgets(
      'the engine does not say: its words, never "none yet", and who can open one is said before it is made',
      (tester) async {
        world.refuses['GET '] = (500, {'detail': brokeSaid});
        await open(tester);
        expect([has(brokeSaid), has(none), isOn(tester, make)], [true, false, true]);
        expect([has(anyone), has(onlyWith), find.byType(Switch).evaluate()], [false, false, isEmpty]); // it isn't known
        world.backupLog.clear();
        await tap(tester, make);
        expect(
          [world.backupAsked, has(anyone), has(brokeSaid), isOn(tester, make)],
          [
            ['GET '],
            true,
            false,
            true,
          ],
        );
        expectLive(tester, anyone);
        await tap(tester, make);
        expect([has(savedSaid), world.savedFrom.length], [true, 1]);
      },
    );

    testWidgets('it did not say, and a password is kept: asked, and the backup is made with that tap', (tester) async {
      world
        ..password = right
        ..refuses['GET '] = (500, {});
      await open(tester);
      world.backupLog.clear();
      await tap(tester, make);
      expect(world.backupAsked, ['GET ', 'POST ', 'sheet', 'POST /done']);
      expect([has(savedSaid), has(onlyWith)], [true, true]);
    });

    testWidgets('it still does not say: said, and nothing is made', (tester) async {
      world.refuses['GET '] = (500, {});
      await open(tester);
      world
        ..refuses['GET '] = (500, {'detail': 'Still not.'})
        ..backupLog.clear();
      await tap(tester, make);
      expect(
        [world.backupAsked, has('Still not.'), has(anyone), isOn(tester, make)],
        [
          ['GET '],
          true,
          false,
          true,
        ],
      );
    });
  });

  testWidgets('both fields: told to the password manager as a new password, and the keyboard changes nothing', (
    tester,
  ) async {
    await open(tester);
    await tapSwitch(tester);
    for (final (field, action) in [('Password', 'next'), ('The same again', 'done')]) {
      await tester.showKeyboard(find.widgetWithText(TextField, field));
      final keyboard = tester.testTextInput.setClientArgs!;
      expect((keyboard['autofill'] as Map)['hints'], ['newPassword']);
      expect((keyboard['fields'] as List).length, 2); // they're filled in together
      expect(keyboard['inputAction'], 'TextInputAction.$action');
    }
  });

  everyoneCanUse(
    'Home with all it can say of backups',
    last: show,
    show: (tester) async {
      world
        ..password = right
        ..asks = true
        ..savedDay = '2025-09-30'
        ..refuses['GET '] = (200, {'password': true, 'saved': '2025-09-30', 'ask': true});
      File('${cache.path}/saving').writeAsStringSync(name);
      await open(tester);
      await tap(tester, show);
      await tester.binding.handlePopRoute();
    },
  );
  everyoneCanUse(
    'Home that has just heard who can open a backup',
    last: anyone,
    show: (tester) async {
      world.refuses['GET '] = (500, {});
      await open(tester);
      await tap(tester, make);
    },
  );
  everyoneCanUse(
    'Home after a save',
    last: savedSaid,
    show: (tester) async {
      await open(tester);
      await tap(tester, make);
    },
  );
  everyoneCanUse(
    'a password to add, refused',
    last: 'Save',
    cut: 'The same again',
    show: (tester) async {
      world.savedDay = '2025-09-30';
      await open(tester);
      await tapSwitch(tester);
      await type(tester, 'short');
      await tap(tester, 'Save');
    },
  );
  everyoneCanUse(
    'Home with a new password',
    last: show,
    show: (tester) async {
      await open(tester);
      await tapSwitch(tester);
      await type(tester, right);
      await tap(tester, 'Save');
    },
  );
  everyoneCanUse(
    'the password shown, a long one',
    last: 'Change it',
    show: (tester) async {
      world.password = 'Bartholomew-${'Featherstonehaugh' * 10}';
      await open(tester);
      await tap(tester, show);
    },
  );
  everyoneCanUse(
    'a backup that lacks something',
    last: 'Save it anyway',
    show: (tester) async {
      world.lacks = 'Missing on this phone, so not in this backup: 12 uploaded files, 3 photos of your journal.';
      await open(tester);
      await tap(tester, make);
      await tester.pump(const Duration(seconds: 1));
    },
  );
  everyoneCanUse(
    'what the last backup lacks',
    last: addIt,
    show: (tester) async {
      world
        ..savedDay = '2026-12-20'
        ..savedLacks = 'Missing on this phone, so not in this backup: 12 uploaded files, 3 photos of your journal.';
      await open(tester);
    },
  );
  everyoneCanUse(
    'the password to be turned off',
    last: 'Turn it off',
    show: (tester) async {
      world.password = right;
      await open(tester);
      await tapSwitch(tester);
      await tester.pump(const Duration(seconds: 1));
    },
  );
  everyoneCanUse(
    'a save that does not end',
    last: stop,
    show: (tester) async {
      world.sheet = Completer();
      await open(tester);
      await tap(tester, make);
      await tester.pump(const Duration(seconds: 20));
    },
  );
}
