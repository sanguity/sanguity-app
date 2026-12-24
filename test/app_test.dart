import 'dart:async';
import 'dart:io';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/couldnt_open_screen.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/home_screen.dart';
import 'package:sanguity_app/screens/restore_screen.dart';

import 'fake_asker.dart';
import 'fake_channel.dart';
import 'fake_phone.dart';
import 'fake_world.dart';
import 'small_phone.dart';

void main() {
  late World world;
  late FakeAsker asker;
  late Lock lock;
  late Duration now;
  final key = newKey();

  setUp(() async {
    await appIs(AppLifecycleState.resumed);
    world = World();
    asker = FakeAsker();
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
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Away for an hour, and back.
  Future<void> away(WidgetTester tester) async {
    await appIs(AppLifecycleState.paused);
    now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  /// The name on the Overview. The bar over it has the name too.
  Finder whose(String name, {bool skipOffstage = true}) => find.descendant(
    of: find.byType(HomeScreen, skipOffstage: skipOffstage),
    matching: find.text(name, skipOffstage: skipOffstage),
    skipOffstage: skipOffstage,
  );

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
    expect(find.text('Ben'), findsOneWidget);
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

  testWidgets('a new phone: Welcome, a name, and Home with it', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tap(tester, 'Start');
    expect(find.text('Records kept on this phone'), findsOneWidget);
    expect(whose('Zoë'), findsOneWidget);
    expect([find.byType(TextField).evaluate(), asker.asked], [isEmpty, 0]);
  });

  testWidgets('a new phone: I have a backup, and the file: that is all', (tester) async {
    await open(tester);
    await tap(tester, 'I have a backup');
    expect(world.pickedTo, '/app/sanguity/tmp/incoming.sanguity');
    expect([find.byType(RestoreScreen).evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('a backup with a password: asked for once the file is picked', (tester) async {
    world.filePassword = 'right';
    await open(tester);
    await tap(tester, 'I have a backup');
    expect(find.text('This backup has a password'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'wrong');
    await tap(tester, 'Open the backup');
    expect(find.text(wrongSaid), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'right');
    await tap(tester, 'Open the backup');
    expect([find.byType(RestoreScreen).evaluate(), whose('Ben').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('the file sheet cancelled: Welcome, as it was left, and it can be opened again', (tester) async {
    world.picks = false;
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Zo');
    await tap(tester, 'I have a backup');
    expect([find.byType(RestoreScreen).evaluate(), find.text('Zo').evaluate().length], [isEmpty, 1]);
    expect(world.log.contains('/host/restore'), isFalse);
    world.picks = true;
    await tap(tester, 'I have a backup');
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

    testWidgets('a new screen where the process was kept: it stays, as the engine may be reading it', (tester) async {
      await open(tester, folder: folder);
      expect([find.text('I have a backup').evaluate().length, copy.existsSync()], [1, true]);
    });

    testWidgets("an ended run's that can't be deleted: the app opens", (tester) async {
      copy.deleteSync();
      File('${copy.path}/in the way').createSync(recursive: true); // a folder that isn't empty
      await open(tester, folder: folder, newProcess: true);
      expect(find.text('I have a backup'), findsOneWidget);
    });

    testWidgets('refused, and Back: it is there until then, and gone after', (tester) async {
      world.foreign = true;
      await open(tester, folder: folder);
      await tap(tester, 'I have a backup');
      expect([find.text('Choose another file').evaluate().length, copy.existsSync()], [1, true]);
      await back(tester);
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('the sheet cancelled: one that is there is an earlier screen\'s, which the engine may be reading', (
      tester,
    ) async {
      world.picks = false;
      await open(tester, folder: folder);
      await tap(tester, 'I have a backup');
      expect([find.byType(RestoreScreen).evaluate(), copy.existsSync()], [isEmpty, true]);
    });

    testWidgets('its password is not typed after all: gone', (tester) async {
      world.filePassword = 'right';
      await open(tester, folder: folder);
      await tap(tester, 'I have a backup');
      expect(copy.existsSync(), isTrue);
      await back(tester);
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('busy to the end: the engine may be reading it for an earlier screen, so it stays, also after another '
        'visit', (tester) async {
      world.noRestore = (409, {'detail': 'Busy.', 'why': 'busy'});
      await open(tester, folder: folder);
      await tap(tester, 'I have a backup');
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      await back(tester);
      expect(copy.existsSync(), isTrue);
      world.picks = false;
      await tap(tester, 'I have a backup');
      expect([find.byType(RestoreScreen).evaluate(), copy.existsSync()], [isEmpty, true]);
    });

    testWidgets('the engine says that it failed in the middle: it may still be at it, so it stays', (tester) async {
      world.restoring = Completer();
      await open(tester, folder: folder);
      await tester.ensureVisible(find.text('I have a backup'));
      await tester.tap(find.text('I have a backup'));
      await tester.pumpAndSettle();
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

  testWidgets('no key, and a backup whose keys open the records here: they show, and Home says why, once', (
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
      tester.getTopLeft(find.text('Make a backup')).dy, // the part about backups is there too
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
    await tester.tap(find.text('Ada').first);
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
    await tap(tester, 'More');
    await tap(tester, 'Backups');
    await tap(tester, 'Make a backup');
    expect([find.text('Backups').evaluate().length, find.textContaining('Saved on 23').evaluate().length], [1, 1]);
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
    await tap(tester, 'Overview');
    expect(whose('Ben'), findsOneWidget);
  });

  /// A page about one of the shown one's records, with a field.
  Future<void> openLab(WidgetTester tester, {String typed = ''}) async {
    unawaited(
      RecordPage.open(
        tester.element(find.byType(HomeScreen)),
        profile: tester.widget<Frame>(find.byType(Frame)).profiles.first,
        title: 'Ferritin',
        body: (profile) => Column(
          children: [
            Text("${profile.name}'s ferritin"),
            Builder(
              builder: (context) => TextField(onChanged: (text) => RecordPage.holdsUnsaved(context, text.isNotEmpty)),
            ),
          ],
        ),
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
    final overview = tester.element(find.byType(HomeScreen));
    await openLab(tester);
    tester.widget<Frame>(find.byType(Frame, skipOffstage: false)).place.show(FrameTab.labs);
    world.keys = KeyThere([other]);
    await openAnew(tester, Kept(other, ['Cleo', 'Dora']));
    expect([lab.evaluate(), whose('Cleo').evaluate().length], [isEmpty, 1]);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
    expect(tester.element(find.byType(HomeScreen)), isNot(overview));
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
    ask(find.byType(HomeScreen));
    await tester.pumpAndSettle();
    await openAnew(tester, Kept(key, ['Ben', 'Cleo'], ids: [2, 3]));
    expect(find.text('Sure?'), findsOneWidget);
    await openAnew(tester, Kept(key, ['Cleo'], ids: [3]));
    expect(find.text('Sure?'), findsNothing);
  });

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
      'the list of profiles',
      'Whose records?',
      (tester) async {
        await tester.tap(find.text('Ada').first);
        await tester.pumpAndSettle();
      },
    ),
    (
      "More's page about the lock",
      'Lock again after',
      (tester) async {
        await tap(tester, 'More');
        await tap(tester, 'Lock');
      },
    ),
    ("a record's page", "Ada's ferritin", openLab),
    (
      'the licenses',
      'Powered by Flutter',
      (tester) async {
        await tap(tester, 'More');
        await tap(tester, 'About Sanguity');
        await tester.tap(find.text('Licenses'));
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
    await tap(tester, 'I have a backup');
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
      await tester.pump(const Duration(seconds: 10)); // for what comes next
      await tester.pump();
      expect(find.text(iphone ? failedSaid : keyUnreadSaid.first), findsOneWidget);
      expect(world.channels, iphone ? 0 : 1); // Python isn't started before the folder is out of backups
      silent.complete();
      await tap(tester, 'Try again');
      expect(whose('Zoë'), findsOneWidget);
    });
  }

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
    world.picking = Completer();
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
    await tester.enterText(find.byType(TextField), 'Zo');
    asker.answer = Asked.no;
    await away(tester);
    expect([lock.state, find.text('Zo').evaluate()], [LockState.locked, isEmpty]);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Zo'), findsOneWidget);

    world.filePassword = 'right';
    await tap(tester, 'I have a backup');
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
      await tester.ensureVisible(find.text('I have a backup'));
      await tester.pump();
      await tester.tap(find.text('I have a backup'));
      await tester.tap(find.text('I have a backup')); // twice is once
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

  testWidgets('Home: a backup is made from there, with one tap', (tester) async {
    world
      ..data = Kept(key, ['Ben'])
      ..keys = KeyThere([key]);
    await open(tester);
    expect(find.text('Backup: none yet'), findsOneWidget);
    await tap(tester, 'Make a backup');
    expect(find.textContaining('Saved on 23 December'), findsOneWidget);
    expect(
      [world.savedFrom.single, whose('Ben').evaluate().length],
      ['/app/sanguity/tmp/backup/Sanguity-backup-2026-12-23.sanguity', 1],
    );
  });

  everyoneCanUse(
    'opened, with the lock over it',
    last: 'Make a backup',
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
    expect(toldOf(tester), ['Welcome to Sanguity']);
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tap(tester, 'Start');
    expect(toldOf(tester), ['Overview']);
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
}
