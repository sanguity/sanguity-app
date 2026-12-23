import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/lock/lock_screen.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/backup_screen.dart';
import 'package:sanguity_app/screens/home_screen.dart';

import 'fake_asker.dart';
import 'fake_backups.dart';
import 'fake_world.dart';
import 'small_phone.dart';

const none = 'Backup: none yet', saved = 'Backup: saved on 23 December';
const savedSaid =
    "Saved on 23 December. Sanguity can't see whether the file is still there, so keep it somewhere safe.";
const make = 'Make a backup', show = 'Show my recovery phrase', making = 'Making your backup…';
const written = "I've written them down", again = 'Show the words again', stop = 'Stop waiting';
const wrong = "Those aren't the two words. Look at what you wrote down and try again.";
const newWords = "These words are new. If you wrote down others before, they don't count.";
const oldFiles = 'These are new words. Backups you saved before still open only with the old ones.';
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
  late DateTime today;

  setUp(() {
    final key = newKey();
    world = World()
      ..data = Kept(key, ['Zoë'])
      ..keys = KeyThere([key]);
    asker = FakeAsker();
    today = DateTime(2026, 12, 24);
    cache = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => cache.deleteSync(recursive: true));
  });

  List<String> notes() => [for (final file in cache.listSync()) (file as File).readAsStringSync()];

  /// The app's screen, new, with the engine there is: Home, behind the lock.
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
        theme: ThemeData.light(),
        darkTheme: ThemeData.dark(),
        builder: (context, child) => LockCover(lock: lock, child: child!),
        home: BackupScreen(
          engine: engine,
          phone: world,
          lock: lock,
          folder: '/app',
          cache: cache.path,
          now: () => today,
          home: (backup) => HomeScreen(names: const ['Zoë'], lock: lock, backup: backup),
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

  Future<void> type(WidgetTester tester, String w1, String w2) async {
    await tester.enterText(find.widgetWithText(TextField, 'Word 3'), w1);
    await tester.enterText(find.widgetWithText(TextField, 'Word 7'), w2);
    await tap(tester, 'Check');
  }

  /// The words of the phrase made as number [n], each with its number, or none of any.
  void expectWords(int n) {
    final words = FakeBackups.wordsOf(n);
    for (var i = 0; i < 10; i++) {
      expect(find.text('${i + 1}. ${words[i]}'), findsOneWidget);
    }
  }

  void expectNoWords() {
    for (final n in [1, 2]) {
      for (final word in FakeBackups.wordsOf(n)) {
        expect(find.textContaining('. $word', skipOffstage: false), findsNothing);
      }
    }
  }

  void expectDone((String, Object?) asked, Map<String, Object> what) =>
      expect([asked.$1, asked.$2], ['POST /done', what]);

  /// A screen reader says it as it comes.
  void expectLive(WidgetTester tester, String text) =>
      expect(tester.getSemantics(find.text(text)), isSemantics(isLiveRegion: true), reason: text);

  group('the first backup', () {
    testWidgets('ten numbered words, then two of them, then the sheet; then it says saved', (tester) async {
      world.asks = true;
      await open(tester);
      expect([has(none), has("You have records that aren't in any backup."), has(show)], [true, true, false]);
      await tap(tester, make);
      expect(find.text('Your recovery phrase'), findsOneWidget);
      expect(
        find.text(
          'These ten words are the only way to open your backups. Write them down and keep them away from this phone. '
          'Nobody can open a backup without them, not even the people who make Sanguity.',
        ),
        findsOneWidget,
      );
      expectWords(1);
      expect([asker.asked, has(newWords)], [0, true]); // the lock has just been passed
      await tap(tester, written);
      expect(find.text('Type words 3 and 7'), findsOneWidget);
      expectNoWords();
      await type(tester, 'stone', 'horse');
      expect([has(savedSaid), has(saved), has(show)], [true, true, true]);
      expect(has("You have records that aren't in any backup."), isFalse);
      expect(world.savedFrom, ['/app/sanguity/tmp/backup/$name']);
      expect(world.saved, [name]);
      expect(world.backupLog.last.$2, {'name': name, 'saved': true});
    });

    testWidgets('wrong words: asked again, with what was typed; they can be seen again, and are the same', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      await type(tester, 'stone', 'house');
      expect([has(wrong), has('house'), world.savedFrom], [true, true, isEmpty]);
      await tap(tester, again);
      expectWords(1);
      await tap(tester, written);
      expect([has(wrong), has('house')], [false, false]);
      await type(tester, 'stone', 'horse');
      expect(has(savedSaid), isTrue);
    });

    testWidgets('Back: from the two words to the ten, then Home', (tester) async {
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectWords(1);
      await tester.tap(find.byTooltip('Back')); // an iPhone has no other
      await tester.pumpAndSettle();
      expect(has(none), isTrue);
      await tap(tester, make);
      expect(has(newWords), isTrue);
      expectWords(2);
    });

    testWidgets('the app ended at the ten words: the next ones are new, and it says so', (tester) async {
      await open(tester);
      await tap(tester, make);
      world
        ..unconfirmed = null
        ..restart();
      await open(tester);
      await tap(tester, make);
      expect(has(newWords), isTrue);
      expectWords(2);
    });

    testWidgets('the same words shown again: not called new over the paper they were just written on', (tester) async {
      await open(tester);
      await tap(tester, make);
      expect(has(newWords), isTrue);
      await tap(tester, written);
      await tap(tester, again);
      expectWords(1);
      expect(has(newWords), isFalse);
      await tap(tester, written);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expectWords(1);
      expect(has(newWords), isFalse);

      world.savedDay = '2026-12-20'; // and a phrase that can't be read any more
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      await tap(tester, again);
      expectWords(2);
      expect(has(oldFiles), isTrue); // still so
    });

    testWidgets('the engine did not say at first whether there are old files: it is asked before new words are shown', (
      tester,
    ) async {
      world
        ..savedDay = '2026-12-20'
        ..refuses['GET '] = (500, {'detail': brokeSaid});
      await open(tester);
      await tap(tester, make);
      expect([has(oldFiles), has(newWords)], [true, false]);
    });

    testWidgets('while the two words are checked: Back stays where it is, and is off', (tester) async {
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      final title = tester.getTopLeft(find.text('Type words 3 and 7'));
      final hold = world.holds['POST /phrase/confirm'] = Completer();
      await type(tester, 'stone', 'house');
      expect(tester.getTopLeft(find.text('Type words 3 and 7')), title);
      expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(has('Type words 3 and 7'), isTrue);
      hold.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNotNull);
    });

    testWidgets('the engine forgot the words: new ones, and it says so', (tester) async {
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      world.unconfirmed = null;
      await type(tester, 'stone', 'horse');
      expect(has(newWords), isTrue);
      expectWords(2);
      await tap(tester, written);
      await type(tester, 'stone2', 'horse2');
      expect(has(savedSaid), isTrue);
    });

    testWidgets('a phrase is kept already: straight to the backup', (tester) async {
      await open(tester);
      world.phraseKept = true; // since it was last asked
      await tap(tester, make);
      expect(world.backupAsked, ['GET ', 'POST /phrase', 'POST ', 'sheet', 'POST /done']);
      expect(has(savedSaid), isTrue);
    });

    testWidgets('the kept phrase cannot be read any more: a new one, and the old files keep the old words', (
      tester,
    ) async {
      world.savedDay = '2026-12-20';
      await open(tester);
      for (var i = 0; i < 2; i++) {
        await tap(tester, make);
        expect(has(oldFiles), isTrue);
        expect(has(newWords), isFalse); // the old ones do count
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('refused words, and an engine that is gone: said, and nothing hangs', (tester) async {
      await open(tester);
      world.refuses['POST /phrase'] = (500, {});
      await tap(tester, make);
      expect([has(brokeSaid), has(none), isOn(tester, make)], [true, true, true]);
      await tap(tester, make);
      await tap(tester, written);
      world.refuses['POST /phrase/confirm'] = (500, {});
      await type(tester, 'stone', 'horse');
      expect([has(brokeSaid), has('stone'), isOn(tester, 'Check')], [true, true, true]);
    });
  });

  group('the words and leaving the app', () {
    testWidgets('left while they show: Home on the return, at once, and new ones the next time', (tester) async {
      await open(tester);
      await tap(tester, make);
      await leave(tester);
      await comeBack(tester, after: const Duration(seconds: 1), first: expectNoWords);
      expect([lock.state, has(none)], [LockState.open, true]);
      expectNoWords();
      await tap(tester, make);
      expect(has(newWords), isTrue);
      expectWords(2);
    });

    testWidgets('left before they came: they do not show', (tester) async {
      await open(tester);
      final hold = world.holds['POST /phrase'] = Completer();
      await tap(tester, make);
      await leave(tester);
      hold.complete();
      await comeBack(tester);
      expect(has(none), isTrue);
      expectNoWords();
    });

    testWidgets('only covered, as by the control centre: they stay', (tester) async {
      await open(tester);
      await tap(tester, make);
      await appIs(AppLifecycleState.inactive);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectWords(1);
    });

    testWidgets('left at the two words: still asked, what was typed is gone, and the ten are not shown again', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      await tester.enterText(find.widgetWithText(TextField, 'Word 3'), 'stone');
      await leave(tester);
      await comeBack(tester);
      expect([has('Type words 3 and 7'), has('stone')], [true, false]);
      await tap(tester, again);
      expect(has(newWords), isTrue);
      expectWords(2);
      await tap(tester, written);
      await leave(tester);
      await comeBack(tester);
      await type(tester, 'stone2', 'horse2'); // those on the paper still count
      expect(has(savedSaid), isTrue);
    });
  });

  group('the words again', () {
    setUp(() => world.phraseKept = true);

    testWidgets('only after the phone says yes, each time, and nothing to confirm', (tester) async {
      await open(tester);
      asker.answer = Asked.no;
      await tap(tester, show);
      expect([asker.asked, has(none), world.backupAsked.contains('GET /phrase')], [1, true, false]);
      asker.answer = Asked.yes;
      for (final asked in [2, 3]) {
        await tap(tester, show);
        expectWords(1);
        expect([asker.asked, has(written), has(newWords), has(oldFiles)], [asked, false, false, false]);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expectNoWords();
      }
    });

    testWidgets('while the phone asks, both buttons are off; two taps ask once', (tester) async {
      await open(tester);
      final up = asker.up = Completer();
      await tester.ensureVisible(find.text(show));
      await tester.pump();
      await tester.tap(find.text(show));
      await tester.tap(find.text(show));
      await tester.pump();
      expect([asker.asked, isOn(tester, show), isOn(tester, make)], [1, false, false]);
      up.complete(Asked.no);
      await tester.pumpAndSettle();
      expect([isOn(tester, show), isOn(tester, make)], [true, true]);
    });

    testWidgets('left: gone at once, and Home on the return, within the minute too', (tester) async {
      await open(tester);
      await tap(tester, show);
      await leave(tester);
      await comeBack(tester, after: const Duration(seconds: 1), first: expectNoWords);
      expect([lock.state, has(show)], [LockState.open, true]);
      expectNoWords();
    });

    testWidgets('left after the yes, before they came: they do not show', (tester) async {
      await open(tester);
      final hold = world.holds['GET /phrase'] = Completer();
      await tap(tester, show);
      await leave(tester);
      hold.complete();
      await comeBack(tester);
      expect(has(show), isTrue);
      expectNoWords();
    });

    for (final held in [false, true]) {
      for (final (away, shows) in [
        (const Duration(seconds: 1), true),
        (const Duration(seconds: 59), true),
        (const Duration(seconds: 60), false),
        (const Duration(minutes: 4), false),
      ]) {
        testWidgets('a prompt that is a screen of its own, back after ${away.inSeconds} s, the yes '
            '${held ? 'held back until then' : 'given at once'}: ${shows ? 'the words' : 'Home'}', (tester) async {
          await open(tester);
          final up = asker.up = Completer();
          await tap(tester, show);
          await leave(tester);
          if (!held) up.complete(Asked.yes);
          await tester.pumpAndSettle();
          expect(world.backupAsked.contains('GET /phrase'), isFalse); // not while it's away
          world.now += away;
          await appIs(AppLifecycleState.inactive);
          if (held) up.complete(Asked.yes);
          await tester.pump();
          await appIs(AppLifecycleState.resumed);
          await tester.pumpAndSettle();
          expect(lock.state, LockState.open);
          shows ? expectWords(1) : expectNoWords();
          expect(has(show), !shows);
        });
      }
    }

    testWidgets('they cannot be read: said', (tester) async {
      await open(tester);
      world.refuses['GET /phrase'] = (404, {'detail': 'Make your recovery phrase first.'});
      await tap(tester, show);
      expect([has('Make your recovery phrase first.'), has(make)], [true, true]);
    });

    testWidgets('a screen reader reads each word with its number, and they cannot be selected', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await tap(tester, show);
      for (final (i, word) in FakeBackups.wordsOf(1).indexed) {
        expect(find.semantics.byLabel('${i + 1}. $word'), findsOne);
      }
      expect([find.byType(SelectableText).evaluate(), find.byType(SelectionArea).evaluate()], [isEmpty, isEmpty]);
      semantics.dispose();
    });
  });

  group('a later backup', () {
    setUp(() => world.phraseKept = true);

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
      expect([has(saveSaid), has('Backup: saved on 31 December 2025'), notes()], [true, true, isEmpty]);
    });

    testWidgets('no room for it: its words, and no sheet', (tester) async {
      await open(tester);
      world.refuses['POST '] = (507, {'detail': "There isn't enough space on this phone."});
      await tap(tester, make);
      expect([has("There isn't enough space on this phone."), has(none), world.savedFrom], [true, true, isEmpty]);
    });

    for (final (what, answer) in [
      ('an error', (500, {'detail': brokeSaid})),
      ('no day', (200, {'phrase': true, 'saved': null, 'ask': false})),
      ('nothing it knows', (200, {'saved': 5})),
    ]) {
      testWidgets('saved, and the engine answers $what: never "saved", and the date there was', (tester) async {
        world.savedDay = '2026-12-01';
        await open(tester);
        world.refuses['POST /done'] = answer;
        await tap(tester, make);
        expect([has(brokeSaid), find.textContaining('Saved on').evaluate()], [true, isEmpty]);
        expect(find.textContaining('saved on 23'), findsNothing);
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
      expect([lock.state, world.savedFrom, notes()], [LockState.locked, isEmpty, isEmpty]);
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
    setUp(() => world.phraseKept = true);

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
        expect([has('Backup: saved on 1 December'), has(stillSaving), isOn(tester, make)], [true, true, false]);
        expect(notes(), [name]); // so that it's said if the app ends now
        final asked = world.backupLog.length;
        answer == null ? sheet.completeError(PhoneFailed(saveSaid)) : sheet.complete(answer);
        await tester.pumpAndSettle();
        expect([world.backupLog.length, has('Backup: saved on 1 December')], [asked, true]);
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

      // The engine may be the same one, with that file still there: it's told before it makes another
      world
        ..sheet = null
        ..backupLog.clear();
      await tap(tester, make);
      expectDone(world.backupLog.first, {'name': name, 'saved': false});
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
        expect(has(day == null ? none : 'Backup: saved on 1 November'), isTrue);
      });
    }

    testWidgets('asked again on the return', (tester) async {
      await open(tester);
      world.asks = true;
      await leave(tester);
      await comeBack(tester);
      expect(has("You have records that aren't in any backup."), isTrue);
    });

    testWidgets('an answer from before a backup was saved comes after it: it changes nothing', (tester) async {
      world.phraseKept = true;
      await open(tester);
      final hold = world.holds['GET '] = Completer();
      await leave(tester);
      await comeBack(tester);
      await tap(tester, make);
      world.refuses['GET '] = (200, {'phrase': true, 'saved': null, 'ask': true});
      hold.complete();
      await tester.pumpAndSettle();
      expect([has(saved), has(none)], [true, false]);
    });

    testWidgets('the engine does not say: its words, never "none yet", and a backup can still be made', (tester) async {
      world.refuses['GET '] = (500, {'detail': brokeSaid});
      await open(tester);
      expect([has(brokeSaid), has(none), isOn(tester, make)], [true, false, true]);
      world.phraseKept = true;
      await tap(tester, make);
      expect(has(savedSaid), isTrue);
    });
  });

  testWidgets('the two words: the keyboard corrects, suggests and learns nothing', (tester) async {
    await open(tester);
    await tap(tester, make);
    await tap(tester, written);
    for (final field in ['Word 3', 'Word 7']) {
      await tester.showKeyboard(find.widgetWithText(TextField, field));
      final keyboard = tester.testTextInput.setClientArgs!;
      for (final what in ['autocorrect', 'enableSuggestions', 'enableIMEPersonalizedLearning']) {
        expect(keyboard[what], isFalse, reason: what);
      }
      expect(keyboard['autofill'], isNull);
      expect(tester.widget<TextField>(find.widgetWithText(TextField, field)).restorationId, isNull);
    }
  });

  everyoneCanUse(
    'Home with all it can say of backups',
    last: '15 minutes',
    show: (tester) async {
      world
        ..phraseKept = true
        ..asks = true
        ..savedDay = '2025-09-30'
        ..refuses['GET '] = (200, {'phrase': true, 'saved': '2025-09-30', 'ask': true});
      File('${cache.path}/saving').writeAsStringSync(name);
      await open(tester);
      await tap(tester, show);
      await tester.binding.handlePopRoute();
    },
  );
  everyoneCanUse(
    'Home after a save',
    last: savedSaid,
    show: (tester) async {
      world.phraseKept = true;
      await open(tester);
      await tap(tester, make);
    },
  );
  everyoneCanUse(
    'the ten words, new ones',
    last: written,
    show: (tester) async {
      await open(tester);
      await tap(tester, make);
      await leave(tester);
      await comeBack(tester);
      await tap(tester, make);
      expect(has(newWords), isTrue);
    },
  );
  everyoneCanUse(
    'the two words, wrong',
    last: again,
    show: (tester) async {
      await open(tester);
      await tap(tester, make);
      await tap(tester, written);
      await type(tester, 'stone', 'house');
    },
  );
  everyoneCanUse(
    'a save that does not end',
    last: stop,
    show: (tester) async {
      world
        ..phraseKept = true
        ..sheet = Completer();
      await open(tester);
      await tap(tester, make);
      await tester.pump(const Duration(seconds: 20));
    },
  );
}
