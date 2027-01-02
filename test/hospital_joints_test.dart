import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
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
import 'package:sanguity_app/screens/hospital/words.dart' show connectAgainSaid;

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_asker.dart';
import 'fake_connections.dart';
import 'fake_more.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'hospital_app.dart';
import 'ways.dart';

// The whole app with a hospital: whose records go where, whatever happens on the way.

final _bensDay = DateTime(1980, 4, 30);

/// Ben, of whom the hospital and the app have the same name; here he was born that day once [bensDaySet].
final ben = at(willowbrook, name: 'Ben', born: _bensDay);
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

/// The app opened on the same phone, with what's kept there. [isOnlyScreen]: Android had closed that and kept the process.
Future<void> again(WidgetTester tester, {bool updates = false, bool restarts = true, bool isOnlyScreen = false}) async {
  await tester.pumpWidget(const SizedBox());
  if (restarts || isOnlyScreen) {
    if (!isOnlyScreen) world.restart();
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
      newProcess: restarts && !isOnlyScreen,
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

extension HospitalTaps on WidgetTester {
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

  /// The same, where something goes round and round under it.
  Future<void> answersOver(String said) async {
    await pump(const Duration(seconds: 1, milliseconds: 1));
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
    await tester.answers('Add Maya as a new person');
    expect(
      [world.data!.names, there("Getting Maya's records.")],
      [
        ['Ben', 'Zoë'],
        true,
      ],
    );
    expect(
      [kept, given],
      [
        ['p2 of null'],
        isEmpty,
      ],
    );
    world.more.next.add('ben.birth.set');
    hospitals.coming!.complete();
    await tester.moves();
    expect(
      [world.data!.names, kept],
      [
        ['Ben', 'Zoë', 'Maya'],
        ['p2 of 3'],
      ],
    );
    await tester.nextLook();
    expect([given.single, there('18 records added'), there("In Maya's records now.")], ['3', true, true]);
    await tester.answers('Done');
    await tester.pumpAndSettle();
    expect(greets('Maya'), findsOneWidget);
  });

  testWidgets(
    "one who is here already: the birth date goes in once the records are there, and only where there's none",
    (tester) async {
      await open(tester, names: ['Ben', 'Zoë']);
      bensDaySet();
      await tester.signIn(maya);
      await tester.answers("Add to Ben's records");
      await tester.nextLook();
      expect([given.single, added, world.more.sent], ['1', 1, isEmpty]);

      await open(tester, names: ['Ben', 'Zoë']);
      world.more.next.add('ben.birth.set');
      await tester.signIn(maya);
      final read = adding.says['GET jobs/1/review']!;
      adding.says['GET jobs/1/review'] = 'mychart.reading';
      await tester.answers("Add to Zoë's records");
      expect([given.single, world.more.sent], ['2', isEmpty]);
      adding.says['GET jobs/1/review'] = read;
      await tester.nextLook();
      await tester.nextLook();
      expect([added, world.more.sent.length], [1, 1]);
    },
  );

  testWidgets("the birth date isn't taken over from records that weren't added, or brought nothing new", (
    tester,
  ) async {
    await open(tester, says: {'GET jobs/1/review': stops('mychart.review'), 'POST jobs/1/discard': 'mychart.discard'});
    await tester.signIn(maya);
    await tester.answers("Add to Ben's records");
    await tester.nextLook();
    await tester.answers("Don't add");
    await tester.answers('Stop adding');
    await tester.pumpAndSettle();
    expect([given.length, added, world.more.sent], [1, 0, isEmpty]);
    await open(tester, says: {'GET jobs/1/review': 'mychart.again'});
    await tester.signIn(maya);
    await tester.answers("Add to Ben's records");
    await tester.nextLook();
    expect([there('Nothing new'), world.more.sent], [true, isEmpty]);
  });

  group('who it is', () {
    final lopez = at(lakeside, patient: 'p8', name: 'Maria Jose Lopez', born: _bensDay, whose: 1, lastGood: tuesday);
    Connection twin(String name, {String patient = 'p2'}) =>
        at(willowbrook, patient: patient, name: name, born: _bensDay);

    testWidgets("somebody of that first name and birth date is asked about, and comes first: it can be a twin", (
      tester,
    ) async {
      for (final kept in [
        <Connection>[],
        [lopez],
      ]) {
        await open(tester, names: ['Maria'], kept: kept);
        bensDaySet();
        await tester.signIn(twin('Maria Fernanda Lopez'));
        expect([find.byType(WhosePage).evaluate().length, hospitals.fetches, given], [1, isEmpty, isEmpty]);
        double top(String said) => tester.getTopLeft(find.text(said)).dy;
        expect(top("Add to Maria's records"), lessThan(top('Add Maria as a new person')));
      }
    });

    testWidgets('by the whole name nobody is asked: of the person here, or of one of their connections', (
      tester,
    ) async {
      for (final (here, kept) in [
        ('Lopez Maria jose', <Connection>[]),
        ('Maria', [lopez]),
      ]) {
        await open(tester, names: [here], kept: kept);
        bensDaySet();
        await tester.signIn(twin('LOPEZ, MARIA JOSE'));
        expect(
          [find.byType(WhosePage).evaluate(), given],
          [
            isEmpty,
            ['1'],
          ],
          reason: here,
        );
      }
      await open(tester, names: ['Maria'], kept: [lopez]);
      await tester.signIn(twin('Maria Jose Lopez'));
      expect(find.byType(WhosePage), findsOneWidget, reason: 'no birth date here');
    });

    testWidgets("another patient's records at the same hospital are no update: asked, fetched and looked at first", (
      tester,
    ) async {
      final there1 = changed(
        twin('Maria Jose Lopez', patient: 'p1'),
        whose: () => 1,
        lastGood: () => tuesday,
      );
      await open(tester, names: ['Maria'], kept: [there1]);
      bensDaySet();
      await tester.signIn(twin('Maria Fernanda Lopez'));
      await tester.answers("Add to Maria's records");
      await tester.nextLook();
      expect(
        [there('already here'), given, added, there('Add 18 records')],
        [
          false,
          ['1'],
          0,
          true,
        ],
      );

      // Another number for who it surely is, is one
      await open(tester, names: ['Maria'], kept: [there1]);
      bensDaySet();
      await tester.signIn(twin('Lopez, Maria Jose'));
      await tester.answers("Add to Maria's records");
      await tester.pumpAndSettle();
      expect([there('already here'), hospitals.fetches], [true, isEmpty]);
    });
  });

  group('the page of a fetch', () {
    testWidgets("goes with its end, also where something else opened over it, which stays", (tester) async {
      await open(tester);
      bensDaySet();
      hospitals.coming = Completer();
      await tester.signIn(ben);
      world.send(['scan.pdf']);
      await tester.moves();
      expect(there('scan.pdf'), isTrue);
      hospitals.coming!.complete();
      await tester.moves();
      await tester.nextLook();
      expect(
        [there('scan.pdf'), given],
        [
          true,
          ['1'],
        ],
      );
      await tester.answersOver("Don't add");
      await tester.pumpAndSettle();
      await tester.nextLook();
      expect(find.byType(GettingPage, skipOffstage: false), findsNothing);
      expect(
        [there('Ready to check: Willowbrook Health'), kept],
        [
          true,
          ['p1 of 1'],
        ],
      );
    });

    testWidgets("is there again once it was said whose they are, so that a fault has its way out", (tester) async {
      await open(tester);
      hospitals.fetchBrings = maya;
      await tester.signIn(at(willowbrook, name: ''));
      Directory('${folder.path}/fetched').deleteSync(recursive: true); // as a phone empties its cache
      await tester.answers("Add to Ben's records");
      expect([find.byType(WhosePage).evaluate(), there(didntFinishSaid), given], [isEmpty, true, isEmpty]);
      expect(there('space'), isFalse); // it isn't that
      await tester.pushes('Close');
      await tester.pumpAndSettle();
      expect([greets('Ben').evaluate().length, find.byType(GettingPage).evaluate()], [1, isEmpty]);
    });

    testWidgets('can be left while the records wait for another file to be taken in', (tester) async {
      await open(tester);
      hospitals
        ..coming = Completer()
        ..fetchBrings = maya;
      await tester.signIn(at(willowbrook, name: ''));
      final held = adding.holds['POST phone/add'] = Completer();
      world.send(['scan.pdf']);
      await tester.moves();
      await tester.answersOver('Add');
      await tester.binding.handlePopRoute();
      await tester.moves();
      hospitals.coming!.complete();
      await tester.moves();
      await tester.answers("Add to Ben's records");
      expect(
        [given, there('Getting your records.')],
        [
          ['1'],
          true,
        ],
      ); // that's the other file
      await tester.pushes('Cancel');
      await tester.pumpAndSettle();
      expect([find.byType(GettingPage).evaluate(), hospitals.all], [isEmpty, isEmpty]);
      held.complete();
      await tester.moves();
      expect(given, ['1']);
    });
  });

  testWidgets("a new person whose fetch is cancelled, or whose name isn't given after all, isn't there", (
    tester,
  ) async {
    await open(tester);
    hospitals.coming = Completer();
    await tester.signIn(maya);
    await tester.answers('Add Maya as a new person');
    await tester.pushes('Cancel');
    await tester.pumpAndSettle();
    expect(
      [world.data!.names, hospitals.all, given],
      [
        ['Ben'],
        isEmpty,
        isEmpty,
      ],
    );

    hospitals.coming = null;
    await tester.signIn(maya);
    world.noProfile = (400, {'detail': 'There is a Maya already.'});
    await tester.answers('Add Maya as a new person');
    await tester.moves();
    expect(there('There is a Maya already.'), isTrue);
    await tester.pushes('Cancel');
    await tester.pumpAndSettle();
    expect(
      [world.data!.names, hospitals.all, given],
      [
        ['Ben'],
        isEmpty,
        isEmpty,
      ],
    );
    expect([find.byType(GettingPage).evaluate(), greets('Ben').evaluate().length], [isEmpty, 1]);
  });

  testWidgets("a new person whose records couldn't be taken in is made once, however often it's tried", (tester) async {
    await open(tester);
    await tester.signIn(maya);
    world.made = () => Directory('${folder.path}/fetched').deleteSync(recursive: true);
    await tester.answers('Add Maya as a new person');
    expect(
      [there(didntFinishSaid), given, kept],
      [
        true,
        isEmpty,
        ['p2 of 2'],
      ],
    );
    await tester.pushes('Try again');
    await tester.nextLook();
    expect(
      [world.data!.names, given, there('18 records added')],
      [
        ['Ben', 'Maya'],
        ['2'],
        true,
      ],
    );
  });

  group('in What you added', () {
    final done = at(willowbrook, name: 'Ben', lastGood: tuesday, whose: 1, jobs: {1});
    Future<void> opens(WidgetTester tester) async {
      await tester.openPersons();
      await tester.pushes('What you added');
      await tester.pumpAndSettle();
    }

    testWidgets("what came from a hospital has its name, and so has the question before Undo", (tester) async {
      await open(tester, kept: [done], says: {'GET imports': 'mychart.imports'});
      await opens(tester);
      expect([there('MyChart'), there('From your hospital')], [false, true]);
      await tester.pushes('Willowbrook Health');
      await tester.pumpAndSettle();
      expect([there('From your hospital'), there('MyChart')], [true, false]);
      await tester.pushes('Undo');
      await tester.pumpAndSettle();
      expect([there("What came from Willowbrook Health goes from Ben's records."), there('file')], [true, false]);
    });

    testWidgets('and after a disconnect, or with files picked by hand, it says what it can tell', (tester) async {
      (int, Object?) of(String file, String label) => but('mychart.imports', {
        'imports': [
          {...((answered('mychart.imports')['imports'] as List).single as Map), 'file': file, 'label': label},
        ],
      });
      for (final (file, label, title) in [
        ('records.json and 3 more', 'Health records file', 'Records from a hospital'),
        ('records.json', 'Health records file', 'Records from a hospital'),
        ('records.json', 'Lab results spreadsheet', 'records.json'),
        ('my records.json', 'Health records file', 'my records.json'),
      ]) {
        await open(tester, says: {'GET imports': () => of(file, label)});
        await opens(tester);
        expect(there(title), isTrue, reason: title);
        await tester.pushes(title);
        await tester.pumpAndSettle();
        await tester.pushes('Undo');
        await tester.pumpAndSettle();
        expect(there('You can add the file again.'), title == file, reason: title);
      }
      await open(tester, isThere: false, says: {'GET imports': () => of('records.json', 'Health records file')});
      await opens(tester);
      expect(there('records.json'), isTrue);
    });
  });

  testWidgets('an empty chart is said in words, not in the engine\'s', (tester) async {
    await open(
      tester,
      says: {
        'GET jobs/1/review': () => but('failed.unknown', {
          'title': 'Health records file',
          'said': 'This FHIR export has no records Sanguity can show yet (it holds Patient (1)). Nothing was saved.',
        }),
      },
    );
    bensDaySet();
    await tester.signIn(ben);
    await tester.nextLook();
    expect([there('Willowbrook Health has no records for you yet.'), there('FHIR')], [true, false]);
  });

  testWidgets('records that wait at the check since an earlier run are opened, not fetched again', (tester) async {
    await open(tester);
    await tester.signIn(maya);
    adding.says['GET jobs/1/review'] = stops('mychart.review');
    await tester.answers("Add to Ben's records");
    await tester.nextLook();
    expect([given.length, there('Add 18 records')], [1, true]);
    adding.says['GET jobs?state=preview'] = 'mychart.jobs.waiting';
    await again(tester);
    await tester.nextLook();
    await tester.openHospital();
    await tester.pushes('Get the records');
    await tester.moves();
    expect([hospitals.fetches, there('Add 18 records')], [isEmpty, true]);
  });

  testWidgets("a second one of the same name gets another: the name is asked for, and why", (tester) async {
    await open(tester);
    await tester.signIn(ben);
    world.noProfile = (400, {'detail': 'There is a Ben already.'});
    await tester.answers('Add Ben as a new person');
    await tester.moves();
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

  testWidgets('going back while it signs them in leaves nothing, and nothing opens afterwards', (tester) async {
    await open(tester);
    bensDaySet();
    hospitals.registering = Completer();
    await tester.signIn(ben);
    expect(there('Signing you in…'), isTrue);
    await tester.back();
    await tester.back();
    expect(greets('Ben'), findsOneWidget);
    hospitals.registering!.complete();
    await tester.moves();
    expect([hospitals.all, hospitals.fetches, greets('Ben').evaluate().length], [isEmpty, isEmpty, 1]);
  });

  testWidgets('going back while it signs them in ends that, so that they can begin anew at once', (tester) async {
    await open(tester);
    bensDaySet();
    hospitals.registering = Completer(); // a hospital that never answers
    await tester.signIn(ben);
    await tester.back();
    hospitals.registering = null;
    await tester.goThere();
    await tester.nextLook();
    expect(
      [there(signingInSaid), given, there('18 records added')],
      [
        false,
        ['1'],
        true,
      ],
    );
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
      // By another of the hospital's numbers for them neither, and of several people it says whose
      await open(tester, names: ['Ben', 'Zoë'], kept: [done], says: {'GET imports': 'mychart.imports'});
      await tester.signIn(at(willowbrook, patient: 'p7', name: 'Ben Fairweather'));
      await tester.answers("Add to Ben's records");
      await tester.pumpAndSettle();
      expect(
        [there("Ben's records from Willowbrook Health are already here."), hospitals.fetches, kept],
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

    testWidgets('and so it is where the screen was closed while they were being read', (tester) async {
      await open(tester, kept: [done], says: {'GET imports': 'mychart.imports'});
      bensDaySet();
      await tester.openHospital();
      await tester.pushes('Disconnect');
      await tester.pumpAndSettle();
      await tester.answers('Disconnect');
      await tester.pumpAndSettle();
      adding.says['GET jobs/1/review'] = 'mychart.reading';
      await tester.signIn(ben);
      adding.says['GET jobs/1'] = 'mychart.jobs.reading';
      await again(tester, isOnlyScreen: true);
      await tester.tap(find.textContaining('Reading ').first);
      await tester.moves();
      adding.says['GET jobs/1/review'] = 'mychart.review';
      await tester.nextLook();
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
      for (final said in ['What you added', 'Willowbrook Health', 'Undo']) {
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

    group('and all of them were taken out again:', () {
      final fernanda = at(willowbrook, name: 'Maria Fernanda Lopez', born: _bensDay, whose: 1, lastGood: tuesday);
      Future<void> opens(WidgetTester tester) async {
        await open(
          tester,
          names: ['Maria', 'Zoë'],
          kept: [
            changed(fernanda, jobs: {1}),
          ],
          says: {'GET imports': 'mychart.imports.undone'},
        );
        bensDaySet();
        expect(there('Willowbrook Health: no records yet'), isTrue);
      }

      testWidgets('signing in there again asks whose they are, as the first time', (tester) async {
        await opens(tester);
        hospitals.registering = Completer();
        await tester.signIn(fernanda);
        await tester.back(); // they think better of it: then it's as it was
        expect(kept, ['p1 of 1']);
        hospitals.registering = null;
        await tester.goThere();
        expect([find.byType(WhosePage).evaluate().length, hospitals.fetches, given], [1, isEmpty, isEmpty]);
        await tester.answers("Add to Zoë's records");
        await tester.nextLook();
        expect(
          [kept, given],
          [
            ['p1 of 2'],
            ['2'],
          ],
        );
      });

      testWidgets("signing in at another asks too: the name that came with them isn't this person's", (tester) async {
        await opens(tester);
        await tester.signIn(at(lakeside, patient: 'p8', name: 'Maria Fernanda Lopez', born: _bensDay));
        expect([find.byType(WhosePage).evaluate().length, hospitals.fetches, given], [1, isEmpty, isEmpty]);
      });

      testWidgets("from its own page too, and that page isn't there any more where they want none", (tester) async {
        await opens(tester);
        hospitals
          ..all = [changed(hospitals.all.single, signInNeeded: true)]
          ..signsIn = fernanda;
        await tester.openHospital();
        await tester.pushes('Sign in again');
        await tester.pumpAndSettle();
        await tester.pushes('Go to sign in');
        expect(find.byType(WhosePage), findsOneWidget);
        await tester.answers("Don't add");
        await tester.pumpAndSettle();
        expect([greets('Maria').evaluate().length, hospitals.all, there('Willowbrook')], [1, isEmpty, false]);
      });
    });

    testWidgets('and none of them were ever added, as by "Don\'t add" at the check: signing in asks again', (
      tester,
    ) async {
      final fernanda = at(willowbrook, name: 'Maria Fernanda Lopez', born: _bensDay, whose: 1);
      await open(tester, names: ['Maria', 'Zoë'], kept: [fernanda]);
      bensDaySet();
      await tester.signIn(fernanda);
      expect([find.byType(WhosePage).evaluate().length, hospitals.fetches, given], [1, isEmpty, isEmpty]);
      await tester.answers("Don't add");
      await tester.pumpAndSettle();
      await tester.signIn(at(lakeside, patient: 'p8', name: 'Maria Fernanda Lopez', born: _bensDay));
      expect([find.byType(WhosePage).evaluate().length, hospitals.fetches, given], [1, isEmpty, isEmpty]);
    });

    group('the birth date that came with them', () {
      const sets = 'PUT phone/profile {"key":"birthDate","value":"1980-04-30"}';
      const empties = 'PUT phone/profile {"key":"birthDate","value":""}';
      final undo = recorded['mychart.undo']!['asked'] as String;

      /// Ben's, whose profile has none, and then has the hospital's.
      Future<void> comes(WidgetTester tester, {List<Connection> kept = const []}) async {
        await open(tester, kept: kept);
        world.more.next.add('ben.birth.set');
        await tester.signIn(ben);
        await tester.answers("Add to Ben's records");
        await tester.nextLook();
        expect(world.more.sentSaid, [sets]);
        bensDaySet();
        await tester.answers('Done');
        await tester.pumpAndSettle();
      }

      Future<void> undoes(WidgetTester tester) async {
        adding.says['GET imports'] = 'mychart.imports';
        adding.says[undo] = () {
          adding.says['GET imports'] = 'mychart.imports.undone';
          return 'mychart.undo';
        };
        await tester.openPersons();
        for (final said in ['What you added', 'Willowbrook Health', 'Undo']) {
          await tester.pushes(said);
          await tester.pumpAndSettle();
        }
        await tester.answers('Undo');
        await tester.pumpAndSettle();
      }

      testWidgets("goes with them, and where the engine can't just then, later", (tester) async {
        await comes(tester);
        world.more.next.addAll([FakeMore.lost, 'none.profile']);
        await undoes(tester);
        await again(tester);
        expect(world.more.sentSaid.skip(1).toSet(), {empties});
        final n = world.more.sent.length;
        await again(tester);
        expect([world.more.sent.length, hospitals.all.single.gaveBorn], [n, isNull]);
      });

      testWidgets('stays where somebody has set another one since', (tester) async {
        await comes(tester);
        final day = jsonDecode(jsonEncode(answeredMore('ben.birth.set'))) as Map<String, Object?>;
        ((day['fields']! as List)[1] as Map)['value'] = '1980-05-01';
        world.more.shows['1 GET phone/profile'] = 'other.birth';
        recordedMore['other.birth'] = {'status': 200, 'answer': day};
        addTearDown(() => recordedMore.remove('other.birth'));
        await undoes(tester);
        expect(world.more.sentSaid, [sets]);
      });

      testWidgets('stays as long as another hospital of theirs says the same', (tester) async {
        final other = at(lakeside, patient: 'p8', born: _bensDay, whose: 1, lastGood: tuesday, jobs: {9});
        await comes(tester, kept: [other]);
        await undoes(tester);
        expect(world.more.sentSaid, [sets]);
        expect(hospitals.all.firstWhere((it) => it.patient == 'p8').gaveBorn, _bensDay);
      });

      testWidgets("stays where it was there before they came", (tester) async {
        await open(tester);
        bensDaySet();
        await tester.signIn(ben);
        await tester.nextLook();
        await tester.answers('Done');
        await tester.pumpAndSettle();
        await undoes(tester);
        expect([hospitals.all.single.isPaused, world.more.sent], [true, isEmpty]);
      });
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
      expect(kept, ['p1 of 1', 'p2 of null']); // nobody's, and not shown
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
        expect(there(connectAgainSaid), !holdsOn); // not before they've ended
        await again(tester);
        expect([kept, there('Willowbrook'), note.existsSync()], [isEmpty, false, false]);
        expect(there(connectAgainSaid), holdsOn);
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

    testWidgets("no backup is brought back where the app can't note first that it's at it", (tester) async {
      await open(tester, kept: [bens]);
      world
        ..incoming = true
        ..fileNames = ['Robin'];
      final inTheWay = Directory('${folder.path}/hospitals-ending')..createSync(); // no file can be written there
      await tester.bringsBack();
      expect(
        [world.replaces, kept, there(brokeSaid)],
        [
          [],
          ['p1 of 1'],
          true,
        ],
      );
      inTheWay.deleteSync();
      await again(tester);
      expect(
        [greets('Ben').evaluate().length, kept],
        [
          1,
          ['p1 of 1'],
        ],
      );
    });

    testWidgets("with a backup, and it's said that they have to be connected again", (tester) async {
      const said = 'After bringing back a backup, hospitals have to be connected again.';
      await open(tester, kept: [bens]);
      world
        ..incoming = true
        ..fileNames = ['Robin'];
      await tester.bringsBack();
      expect([greets('Robin').evaluate().length, there(said)], [1, true]);
      await open(tester);
      world.incoming = true;
      await tester.bringsBack();
      expect(there(said), isFalse); // there were none
    });

    testWidgets("with a backup, and the phone holds on to it: signing in there again isn't the old one", (
      tester,
    ) async {
      await open(tester, kept: [bens]);
      hospitals.holdsOn = true;
      world
        ..incoming = true
        ..fileNames = ['Robin'];
      await tester.bringsBack();
      await tester.signIn(at(willowbrook));
      expect([there('already here'), hospitals.signedIn, there("couldn't get at")], [false, 0, true]);
      hospitals.holdsOn = false;
      await tester.pushes('Go to sign in');
      expect([find.byType(WhosePage).evaluate().length, hospitals.fetches], [1, isEmpty]);
    });

    testWidgets('that the person wanted nothing of, also if the phone holds on to it', (tester) async {
      await open(tester);
      hospitals
        ..coming = Completer()
        ..holdsOn = true;
      await tester.signIn(maya);
      await tester.answers("Add to Ben's records");
      await tester.pushes('Cancel');
      await tester.pumpAndSettle();
      expect(there('Willowbrook'), isFalse);
      await again(tester);
      expect([hospitals.all, there('Willowbrook')], [isEmpty, false]);
    });

    testWidgets('with a phone that had none of these records, as after the app was put on it anew', (tester) async {
      await open(tester, names: [], kept: [bens]);
      expect(kept, isEmpty);
    });
  });
}
