import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospital/updating.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/hospital/getting_page.dart';
import 'package:sanguity_app/screens/hospital/hospital_line.dart';
import 'package:sanguity_app/screens/hospital/whose_page.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_asker.dart';
import 'fake_connections.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'hospital_app.dart';
import 'ways.dart';

// The whole app with a hospital: whose records go where, whatever happens on the way.

final _bensDay = DateTime(1980, 4, 30);

/// Ben as the hospital has him; here he was born that day once [bensDaySet].
final ben = at(willowbrook, name: 'Ben Fairweather', born: _bensDay);
final maya = at(willowbrook, patient: 'p2');

late FakeConnections hospitals;
late FakeReminderPhone reminders;

/// The engine is at it when it's asked first.
Object Function() _read(Object as) {
  var isAsked = false;
  return () {
    if (isAsked) return as;
    isAsked = true;
    return 'mychart.reading';
  };
}

/// A phone with these people's records, or a new one.
Future<void> open(
  WidgetTester tester, {
  List<String> names = const ['Ben'],
  List<Connection> kept = const [],
  bool updates = false,
  bool isThere = true,
  Completer<void>? coming,
  Map<String, Object> says = const {},
}) async {
  await appIs(AppLifecycleState.resumed);
  final its = folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
  addTearDown(() => its.deleteSync(recursive: true));
  final key = newKey();
  world = World()
    ..home = folder.path
    ..imports = FakeAdding({
      'POST jobs/1/add': 'mychart.review.saved',
      for (final MapEntry(:key, :value) in {'GET jobs/1/review': 'mychart.review', ...says}.entries)
        key: key.endsWith('/review') ? _read(value) : value,
    });
  if (names.isNotEmpty) {
    world
      ..data = Kept(key, [...names])
      ..keys = KeyThere([key]);
  }
  asker = FakeAsker();
  newCameras();
  hospitals = FakeConnections(Directory('${folder.path}/fetched'), isThere: isThere)
    ..practice = willowbrook
    ..coming = coming
    ..all = [...kept];
  await again(tester, updates: updates, restarts: false);
}

/// The app opened on the same phone, with what's kept there.
Future<void> again(WidgetTester tester, {bool updates = false, bool restarts = true}) async {
  await tester.pumpWidget(const SizedBox());
  if (restarts) {
    world.restart();
    final before = hospitals;
    hospitals = FakeConnections(before.cache)
      ..practice = willowbrook
      ..isLocked = before.isLocked
      ..all = before.all;
  }
  lock = newLock(asker, world.sinceStart);
  await tester.pumpWidget(
    SanguityApp(
      key: UniqueKey(),
      open: world.engine,
      phone: world,
      lock: lock,
      folder: folder.path,
      cache: cameras.folder,
      newProcess: restarts,
      reminders: reminders = FakeReminderPhone(),
      camera: cameras.call,
      connections: (_, _) => hospitals,
      updates: updates,
      now: () => now,
    ),
  );
  await tester.moves();
}

/// Ben's birth date is in his profile.
void bensDaySet() => world.more.shows['1 GET phone/profile'] = 'ben.birth.set';

bool there(String said) => find.textContaining(said).evaluate().isNotEmpty;

/// Whose records what came was given to, each time.
List<String> get given => [for (final ask in adding.all('POST phone/add')) ask.profile];
int get added => adding.all('POST jobs/1/add').length;
List<String> get kept => [for (final one in hospitals.all) '${one.patient} of ${one.whose}'];

extension on WidgetTester {
  /// From "+" to the page before the hospital's own, and its button; [as] signs in there.
  Future<void> signIn([Connection? as]) async {
    hospitals.signsIn = as;
    await tap(plus);
    await pumpAndSettle();
    await tap(find.text('Find my hospital').last);
    await pumpAndSettle();
    await goThere();
  }

  /// From the list on.
  Future<void> goThere() async {
    await tap(find.text('Willowbrook Health'));
    await pumpAndSettle();
    await pushes('Go to sign in');
  }

  /// As [pushes], once it takes a tap: what comes by itself doesn't at once.
  Future<void> answers(String said) async {
    await later();
    await pushes(said);
  }

  Future<void> leaves(Duration time) async {
    await appIs(AppLifecycleState.paused);
    world.now += time;
    await moves();
  }

  Future<void> comesBack() async {
    await appIs(AppLifecycleState.resumed);
    await moves();
  }

  Future<void> openPersons() async {
    await tap(find.byType(PersonButton));
    await pumpAndSettle();
  }

  /// By its line on Today.
  Future<void> openHospital() async {
    await tap(find.byType(HospitalLine));
    await pumpAndSettle();
  }

  /// From the initial to a backup in the place of what's here.
  Future<void> bringsBack({(int, Object)? no}) async {
    await openPersons();
    await pushes('Backups');
    await pumpAndSettle();
    await pushes('Bring back a backup');
    await pumpAndSettle();
    world.picks = true;
    await pushes("Replace what's on this phone");
    await pumpAndSettle();
    world.noRestore = no;
    await answers('Replace with this backup');
    await pumpAndSettle();
  }
}

void main() {
  testWidgets('a new phone: from the first page to the records, with a profile of who the hospital says it is', (
    tester,
  ) async {
    await open(tester, names: []);
    hospitals
      ..signsIn = maya
      ..coming = Completer();
    await tester.pushes('Find my hospital');
    await tester.pumpAndSettle();
    await tester.goThere();
    expect(there('Hi Maya. Getting your records.'), isTrue);
    hospitals.told!('lab results', 7);
    await tester.pump();
    expect([there('7'), there('Lab results')], [true, true]);
    expect([world.data?.names ?? [], given], [isEmpty, isEmpty]);
    world.more.next.add('ben.birth.set');
    hospitals.coming!.complete();
    await tester.moves();
    expect(world.data!.names, ['Maya']);
    expect(world.more.sentSaid, ['PUT phone/profile {"key":"birthDate","value":"1987-09-12"}']);
    expect(given, ['1']);
    await tester.nextLook();
    expect([there('18 records added'), there('Willowbrook Health'), added], [true, true, 1]);
    expect(find.byType(GettingPage), findsNothing);
    expect(
      [kept, hospitals.dones],
      [
        ['p2 of 1'],
        [(true, null)],
      ],
    );
    await tester.answers('Done');
    await tester.pumpAndSettle();
    expect([find.byType(HospitalLine).evaluate().length, there('From Willowbrook Health, Jan 1')], [1, true]);
    await tester.pushes('From Willowbrook Health, Jan 1');
    await tester.pumpAndSettle();
    expect([there('Records from Jan 1, 9:30'), there('Update'), there('Sign in again')], [true, false, false]);
  });

  testWidgets('a build without a number of its own is as it was', (tester) async {
    await open(tester, names: [], isThere: false);
    expect([there('Get started'), there('Find my hospital'), there('only there')], [true, false, true]);
    await open(tester, isThere: false);
    expect(there('Find my hospital'), isFalse);
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect([there('A file'), there('Find my hospital')], [true, false]);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.openPersons();
    expect([there('Backups'), there('Hospitals')], [true, false]);
    expect(File('${folder.path}/hospitals-ending').existsSync(), isFalse);
  });

  test('records are fetched again only in a build for trying', () {
    expect(updatesRecords, const bool.fromEnvironment('EPIC_PRACTICE'));
  });

  testWidgets('who shows, by name and birth date: nobody is asked', (tester) async {
    await open(tester);
    bensDaySet();
    await tester.signIn(ben);
    await tester.nextLook();
    expect([find.byType(WhosePage).evaluate(), given.single, there('18 records added')], [isEmpty, '1', true]);
    expect(
      [kept, world.more.sent],
      [
        ['p1 of 1'],
        isEmpty,
      ],
    );
  });

  testWidgets("a child's records, signed in to while another shows, go to whom was chosen", (tester) async {
    await open(tester, names: ['Ben', 'Zoë']);
    bensDaySet();
    await tester.signIn(maya);
    expect([find.byType(WhosePage).evaluate().length, hospitals.fetches, given], [1, isEmpty, isEmpty]);
    hospitals.coming = Completer();
    world.more.next.add('ben.birth.set');
    await tester.answers('Add Maya as a new person');
    expect(
      [world.data!.names, there("Getting Maya's records.")],
      [
        ['Ben', 'Zoë', 'Maya'],
        true,
      ],
    );
    expect(
      [kept, given],
      [
        ['p2 of 3'],
        isEmpty,
      ],
    );
    hospitals.coming!.complete();
    await tester.moves();
    await tester.nextLook();
    expect([given.single, there('18 records added'), there("In Maya's records now.")], ['3', true, true]);
    await tester.answers('Done');
    await tester.pumpAndSettle();
    expect(greets('Maya'), findsOneWidget);
  });

  testWidgets("one who is here already: the birth date goes in only where there's none", (tester) async {
    await open(tester, names: ['Ben', 'Zoë']);
    bensDaySet();
    await tester.signIn(maya);
    await tester.answers("Add to Ben's records");
    expect([given.single, world.more.sent], ['1', isEmpty]);

    await open(tester, names: ['Ben', 'Zoë']);
    world.more.next.add('ben.birth.set');
    await tester.signIn(maya);
    await tester.answers("Add to Zoë's records");
    expect([given.single, world.more.sent.length], ['2', 1]);
  });

  testWidgets("a second one of the same name gets another: the name is asked for, and why", (tester) async {
    await open(tester);
    await tester.signIn(ben);
    world.noProfile = (400, {'detail': 'There is a Ben already.'});
    await tester.answers('Add Ben as a new person');
    await tester.pumpAndSettle();
    expect([there('Who are these records for?'), there('There is a Ben already.')], [true, true]);
    await tester.enterText(find.byType(TextField), 'Ben F');
    await tester.pushes('Add');
    await tester.moves();
    expect(
      [world.data!.names, given.single],
      [
        ['Ben', 'Ben F'],
        '2',
      ],
    );
  });

  testWidgets("where the hospital couldn't say who it is, that's asked with the records, before any is added", (
    tester,
  ) async {
    final nobody = at(willowbrook, name: '');
    await open(tester);
    hospitals.fetchBrings = maya;
    await tester.signIn(nobody);
    expect([find.byType(WhosePage).evaluate().length, there('Maya Fairweather')], [1, true]);
    expect([hospitals.fetches.length, given, hospitals.dones], [1, isEmpty, isEmpty]);
    await tester.answers("Don't add");
    await tester.pumpAndSettle();
    expect(
      [given, hospitals.dones, hospitals.all, world.data!.names],
      [
        isEmpty,
        [(false, null)],
        isEmpty,
        ['Ben'],
      ],
    );
    expect(find.byType(WhosePage), findsNothing);

    await open(tester, names: []);
    hospitals.signsIn = nobody;
    await tester.pushes('Find my hospital');
    await tester.pumpAndSettle();
    await tester.goThere();
    expect([there('Who are these records for?'), given], [true, isEmpty]);
    await tester.enterText(find.byType(TextField), 'Zoë');
    await tester.pushes('Add');
    await tester.moves();
    expect(
      [world.data!.names, given.single, kept],
      [
        ['Zoë'],
        '1',
        ['p1 of 1'],
      ],
    );
  });

  testWidgets('Cancel leaves nothing', (tester) async {
    await open(tester);
    bensDaySet();
    hospitals.coming = Completer();
    await tester.signIn(ben);
    await tester.pushes('Cancel');
    await tester.pumpAndSettle();
    expect([find.byType(GettingPage).evaluate(), hospitals.all, given], [isEmpty, isEmpty, isEmpty]);
    expect(greets('Ben'), findsOneWidget);
  });

  testWidgets("it didn't finish: why, and again without signing in; the next one is the one that counts", (
    tester,
  ) async {
    await open(tester);
    bensDaySet();
    hospitals.fetchFault = const HospitalFault('The hospital took too long to answer. Try again later.');
    await tester.signIn(ben);
    expect([there(didntFinishSaid), there('took too long'), given], [true, true, isEmpty]);
    hospitals.fetchFault = null;
    await tester.pushes('Try again');
    await tester.nextLook();
    expect([given.length, hospitals.signedIn, there('18 records added')], [1, 1, true]);
  });

  testWidgets('a sign-in that comes back behind the lock waits for it, and is not lost', (tester) async {
    await open(tester);
    hospitals.signing = Completer();
    await tester.signIn(maya);
    await tester.leaves(const Duration(hours: 1));
    asker.answer = Asked.no;
    hospitals.signing!.complete();
    await tester.comesBack();
    expect([lock.state, find.byType(WhosePage).evaluate()], [LockState.locked, isEmpty]);
    asker.answer = Asked.yes;
    await tester.pushes('Unlock');
    await tester.pumpAndSettle();
    expect([lock.state, find.byType(WhosePage).evaluate().length], [LockState.open, 1]);
  });

  testWidgets('what comes behind the lock is given to the engine only once it is open, and to the same person', (
    tester,
  ) async {
    await open(tester, names: ['Ben', 'Zoë']);
    bensDaySet();
    hospitals.coming = Completer();
    await tester.signIn(ben);
    await tester.leaves(const Duration(hours: 1));
    asker.answer = Asked.no;
    hospitals.coming!.complete();
    await tester.comesBack();
    expect([lock.state, given], [LockState.locked, isEmpty]);
    asker.answer = Asked.yes;
    await tester.pushes('Unlock');
    await tester.moves();
    await tester.nextLook();
    expect([given.single, there('18 records added')], ['1', true]);
  });

  testWidgets('another person shows by the time it comes: it goes to whom it was fetched for, and waits there', (
    tester,
  ) async {
    await open(tester, names: ['Ben', 'Zoë']);
    bensDaySet();
    hospitals.coming = Completer();
    await tester.signIn(ben);
    reminders
      ..tap = (profile: 2, at: null)
      ..tapped();
    await tester.moves();
    expect(find.byType(GettingPage), findsNothing);
    hospitals.coming!.complete();
    await tester.moves();
    expect([given.single, added, there('records added')], ['1', 0, false]);
    expect(there('Ready to check'), isFalse); // that's on Ben's tabs
  });

  testWidgets('their person is removed meanwhile: nothing goes to anybody, and the connection ends', (tester) async {
    await open(tester, names: ['Zoë', 'Ben']);
    world.more.shows['2 GET phone/profile'] = 'ben.birth.set';
    hospitals.coming = Completer();
    await tester.signIn(ben);
    await tester.answers("Add to Ben's records");
    expect(kept, ['p1 of 2']);
    world
      ..data = (Kept(world.data!.key, ['Zoë'])..ids = [1])
      ..openKey = null
      ..tellAgain();
    await tester.moves();
    if (!hospitals.coming!.isCompleted) hospitals.coming!.complete();
    await tester.moves();
    expect(
      [given, hospitals.all, hospitals.gone],
      [
        isEmpty,
        isEmpty,
        ['p1'],
      ],
    );
  });

  group('once the records are here', () {
    final done = at(willowbrook, name: 'Ben Fairweather', lastGood: tuesday, whose: 1, jobs: {1});

    testWidgets('signing in again is no second fetch: it says so', (tester) async {
      await open(tester, kept: [done], says: {'GET imports': 'mychart.imports'});
      await tester.signIn(done);
      await tester.pumpAndSettle();
      expect([hospitals.fetches, given, hospitals.gone], [isEmpty, isEmpty, isEmpty]);
      expect(
        there('Your records from Willowbrook Health are already here. Updating them comes with a later version.'),
        isTrue,
      );
      // By another of the hospital's numbers, for the same person here, neither
      await tester.pushes('OK');
      await tester.pumpAndSettle();
      await tester.signIn(maya);
      await tester.answers("Add to Ben's records");
      await tester.pumpAndSettle();
      expect(
        [there('are already here'), hospitals.fetches, kept],
        [
          true,
          isEmpty,
          ['p1 of 1'],
        ],
      );
    });

    testWidgets('after a disconnect what comes is looked at first', (tester) async {
      await open(tester, kept: [done], says: {'GET imports': 'mychart.imports'});
      bensDaySet();
      await tester.openHospital();
      await tester.pushes('Disconnect');
      await tester.pumpAndSettle();
      await tester.answers('Disconnect');
      await tester.pumpAndSettle();
      expect(
        [hospitals.gone, find.byType(HospitalLine).evaluate()],
        [
          ['p1'],
          isEmpty,
        ],
      );
      await tester.signIn(ben);
      await tester.nextLook();
      expect([given.length, added, there('Add 18 records')], [1, 0, true]);
    });

    testWidgets("where the engine doesn't say what's here, it's looked at first", (tester) async {
      await open(tester, says: {'GET imports': FakeAdding.lost});
      bensDaySet();
      await tester.signIn(ben);
      await tester.nextLook();
      expect([given.length, added, there('Add 18 records')], [1, 0, true]);
    });

    testWidgets("another hospital's records don't count as this one's", (tester) async {
      final other = at(lakeside, patient: 'p9', name: 'Ben Fairweather', lastGood: tuesday, whose: 1, jobs: {1});
      await open(
        tester,
        kept: [other],
        says: {
          'GET imports': 'mychart.imports',
          'POST phone/add': (202, {'id': 3}),
          'GET jobs/3/review': 'mychart.review',
          'POST jobs/3/add': 'mychart.review.saved',
        },
      );
      bensDaySet();
      await tester.signIn(ben);
      await tester.nextLook();
      expect([adding.all('POST jobs/3/add').length, there('18 records added')], [1, true]);
    });

    testWidgets('taken out again: nothing comes by itself, and the person can have it once more', (tester) async {
      for (final updates in [false, true]) {
        await open(
          tester,
          updates: updates,
          kept: [done],
          says: {
            'GET imports': 'mychart.imports.undone',
            'POST phone/add': (202, {'id': 3}),
            'GET jobs/3/review': 'mychart.review',
            'POST jobs/3/add': 'mychart.review.saved',
          },
        );
        expect([there('Willowbrook Health: no records yet'), hospitals.fetches], [true, isEmpty]);
        expect(hospitals.all.single.isPaused, isTrue);
        await tester.openHospital();
        await tester.pushes('Get the records');
        await tester.nextLook();
        expect([hospitals.fetches.length, there('18 records added')], [1, true]);
        expect(hospitals.all.single.isPaused, isFalse);
        expect(world.more.sent, isEmpty); // nobody said anew that it's them
      }
    });

    testWidgets('taken out while the app is open: its line says so at once, and what was on its way is dropped', (
      tester,
    ) async {
      final undo = recorded['mychart.undo']!['asked'] as String;
      await open(tester, updates: true, kept: [done], coming: Completer(), says: {'GET imports': 'mychart.imports'});
      expect(hospitals.fetches, hasLength(1)); // it's days old

      adding.says[undo] = () {
        adding.says['GET imports'] = 'mychart.imports.undone';
        return 'mychart.undo';
      };
      await tester.openPersons();
      for (final said in ['What you added', 'MyChart.zip', 'Undo']) {
        await tester.pushes(said);
        await tester.pumpAndSettle();
      }
      await tester.answers('Undo');
      await tester.pumpAndSettle();
      expect([hospitals.all.single.isPaused, hospitals.all.single.lastGood], [true, isNull]);
      await tester.back();
      await tester.back();
      await tester.goes('Today');
      hospitals.coming!.complete();
      await tester.nextLook();
      expect(
        [there('Willowbrook Health: no records yet'), given, hospitals.dones],
        [
          true,
          isEmpty,
          [(false, null)],
        ],
      );
    });

    testWidgets('the app ended before the word that they were added: the engine has them', (tester) async {
      await open(
        tester,
        kept: [
          at(willowbrook, name: 'Ben Fairweather', whose: 1, jobs: {1}),
        ],
        says: {'GET imports': 'mychart.imports'},
      );
      expect([there('no records yet'), there('From Willowbrook Health')], [false, true]);
    });

    testWidgets("nothing new counts as there, and it's said as of a hospital", (tester) async {
      await open(tester, says: {'GET jobs/1/review': 'mychart.again'});
      bensDaySet();
      await tester.signIn(ben);
      await tester.nextLook();
      expect(
        [there('Nothing new'), hospitals.dones],
        [
          true,
          [(true, null)],
        ],
      );
      expect([there('Noticed while reading these records'), there('reading these files')], [true, false]);
    });
  });

  group('in a build that fetches again', () {
    final done = at(willowbrook, name: 'Ben Fairweather', lastGood: thisMorning, whose: 1, jobs: {7});
    final old = changed(done, lastGood: () => tuesday);

    testWidgets("what's new is never added before it was looked at", (tester) async {
      await open(tester, updates: true, kept: [done]);
      expect(hospitals.fetches, isEmpty); // it's of today
      await tester.openHospital();
      await tester.pushes('Update');
      await tester.nextLook();
      expect([given.length, added, there('Add 18 records')], [1, 0, true]);
    });

    testWidgets("a day later it's asked by itself, and where nothing is new nobody hears of it", (tester) async {
      await open(
        tester,
        updates: true,
        kept: [old],
        says: {'GET jobs/1/review': 'mychart.again', 'POST jobs/1/discard': 'mychart.discard'},
      );
      await tester.nextLook();
      expect(
        [hospitals.fetches.length, hospitals.dones],
        [
          1,
          [(true, null)],
        ],
      );
      await tester.nextLook();
      expect([there('Nothing new'), there('Nothing to add')], [false, false]);
      expect(there('Willowbrook Health, updated 9:30'), isTrue);
    });

    testWidgets("a day later with something new: a line on their tabs", (tester) async {
      await open(tester, updates: true, kept: [old]);
      await tester.nextLook();
      await tester.nextLook();
      expect([added, there('Ready to check: Willowbrook Health')], [0, true]);
    });

    testWidgets(
      'behind the lock nothing of it goes to the engine, and what another app sent meanwhile is still asked about',
      (tester) async {
        await open(tester, updates: true, kept: [done]);
        hospitals.coming = Completer();
        await tester.openHospital();
        await tester.pushes('Update');
        await tester.leaves(const Duration(hours: 1));
        asker.answer = Asked.no;
        hospitals.coming!.complete();
        await tester.comesBack();
        expect([lock.state, given], [LockState.locked, isEmpty]);
        world.send(['scan.pdf']);
        asker.answer = Asked.yes;
        await tester.pushes('Unlock');
        await tester.pumpAndSettle();
        await tester.moves();
        expect(
          [given, added],
          [
            ['1'],
            0,
          ],
        );
        await tester.nextLook();
        await tester.back();
        await tester.moves();
        expect(there('scan.pdf'), isTrue);
      },
    );

    testWidgets('one that has ended, or whose records were taken out, is not asked', (tester) async {
      await open(
        tester,
        updates: true,
        kept: [
          changed(old, signInNeeded: true),
          changed(at(lakeside, patient: 'p8', whose: 1, lastGood: tuesday), isPaused: true),
        ],
      );
      expect([hospitals.fetches, there('Willowbrook Health: sign in again to update')], [isEmpty, true]);
    });
  });

  group('a connection goes', () {
    final bens = at(willowbrook, whose: 1, lastGood: tuesday), zoes = at(lakeside, patient: 'p2', whose: 2);

    testWidgets('with its person, or at the next start', (tester) async {
      await open(tester, names: ['Ben', 'Zoë'], kept: [bens, zoes]);
      hospitals.holdsOn = true;
      world
        ..data = (Kept(world.data!.key, ['Ben'])..ids = [1])
        ..openKey = null
        ..tellAgain();
      await tester.moves();
      expect(kept, ['p1 of 1', 'p2 of 2']);
      await again(tester);
      expect(kept, ['p1 of 1']);
    });

    testWidgets("where nobody has said whose it is, as the app ended before that", (tester) async {
      await open(tester, kept: [maya, bens]);
      expect(kept, ['p1 of 1']);
      expect(there('From Willowbrook Health'), isTrue);
    });

    testWidgets("with the records that a backup took the place of, also if the phone won't just then", (tester) async {
      for (final holdsOn in [false, true]) {
        await open(tester, kept: [bens]);
        hospitals.holdsOn = holdsOn;
        // As the app does it, with the engine at it
        final note = File('${folder.path}/hospitals-ending');
        world
          ..incoming = true
          ..fileNames = ['Robin'];
        await tester.bringsBack();
        expect(greets('Robin'), findsOneWidget);
        expect([there('Willowbrook'), note.existsSync()], [false, holdsOn]);
        await again(tester);
        expect([kept, there('Willowbrook'), note.existsSync()], [isEmpty, false, false]);
      }
    });

    testWidgets("and stays where a backup wasn't taken; where nobody knows, it goes", (tester) async {
      for (final (status, stays) in [(400, true), (500, false)]) {
        await open(tester, kept: [bens]);
        world.incoming = true;
        await tester.bringsBack(no: (status, {'detail': 'The backup was not taken.', 'why': 'file'}));
        expect(
          [world.replaces, kept],
          [
            [],
            ['p1 of 1'],
          ],
        );
        expect(File('${folder.path}/hospitals-ending').existsSync(), !stays);
        world.noRestore = null;
        await again(tester);
        expect(
          [greets('Ben').evaluate().length, kept],
          [
            1,
            stays ? ['p1 of 1'] : isEmpty,
          ],
        );
      }
    });

    testWidgets('with a phone that had none of these records, as after the app was put on it anew', (tester) async {
      await open(tester, names: [], kept: [bens]);
      expect(kept, isEmpty);
    });
  });
}
