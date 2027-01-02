import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospitals.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/adding/add_sheet.dart' show AddSheet;
import 'package:sanguity_app/screens/frame.dart' show PersonButton;
import 'package:sanguity_app/screens/greeting.dart';
import 'package:sanguity_app/screens/hospital/find_page.dart';
import 'package:sanguity_app/screens/hospital/getting_page.dart';
import 'package:sanguity_app/hospital/their_hospitals.dart' show AtHospital;
import 'package:sanguity_app/screens/hospital/hospital_line.dart';
import 'package:sanguity_app/screens/hospital/hospital_page.dart';
import 'package:sanguity_app/screens/hospital/hospitals_page.dart';
import 'package:sanguity_app/screens/hospital/sent_page.dart';
import 'package:sanguity_app/screens/hospital/sign_in_page.dart';
import 'package:sanguity_app/screens/hospital/whose_page.dart';
import 'package:sanguity_app/screens/over.dart' show openSheet;
import 'package:sanguity_app/screens/person_sheet.dart';
import 'package:sanguity_app/screens/search_field.dart' show searchPause;
import 'package:sanguity_app/screens/welcome_screen.dart';

import 'adding_app.dart' show AddTaps, world;
import 'fake_asker.dart';
import 'hospital_app.dart';
import 'hospital_came_test.dart' show cameFrom;
import 'hospital_joints_test.dart' show HospitalTaps, open;
import 'small_phone.dart';

// What pictures.dart shows of connecting to a hospital. All of it is made up.

const _maya = Profile(1, 'Maya'), _ben = Profile(2, 'Ben');
const _clock =
    "Your phone's clock is wrong by about 2 hours, so the hospital didn't let Sanguity in. Have your phone set its "
    'date and time by itself, in its settings, then try again.';

/// These pages by themselves, with the movement of a phone that's asked for none, so that a picture has an end.
Future<void> _page(WidgetTester tester, Widget page) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  await tester.pumpWidget(alone(page));
  await tester.pumpAndSettle();
}

Future<void> _find(WidgetTester tester, String typed, Object answer) async {
  tester.view.viewInsets = FakeViewPadding(bottom: 260 * tester.view.devicePixelRatio); // the keyboard's
  await _page(
    tester,
    FindPage(find: (_) async => answer is Exception ? throw answer : answer as Found, choose: (_) {}, other: (_) {}),
  );
  await tester.enterText(find.byType(TextField), typed);
  await tester.pump(searchPause);
  await tester.pumpAndSettle();
}

Future<void> _signIn(WidgetTester tester, {Object? ends, bool updates = true, Hospital? hospital}) async {
  await _page(
    tester,
    SignInPage(
      hospital ?? willowbrook,
      updates: updates,
      left: () {},
      signIn: (_) async => ends is Exception ? throw ends : false,
    ),
  );
  if (ends == null) return;
  await tester.ensureVisible(find.text(goToSignInSaid));
  await tester.tap(find.text(goToSignInSaid));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(goToSignInSaid));
  await tester.pumpAndSettle();
}

Future<void> _whose(WidgetTester tester, {String name = 'Ben Fairweather', DateTime? born, Profile? same}) async {
  await _page(
    tester,
    WhosePage(
      hospital: willowbrook,
      name: name,
      born: born,
      people: [_maya, ?same],
      same: same,
      add: () {},
      choose: (_) {},
      leave: () {},
    ),
  );
  await tester.pump(justNow);
}

Future<void> _getting(WidgetTester tester, {Map<String, int> came = const {}, HospitalFault? fault, String? name}) =>
    _page(
      tester,
      GettingPage(
        hospital: willowbrook,
        name: name ?? 'Maya Fairweather',
        isTheirs: name == null,
        came: came,
        fault: fault,
        cancel: () {},
        tryAgain: () {},
        signIn: () {},
        close: () {},
      ),
    );

/// Today's head as it is there, and the line under it.
Future<void> _today(WidgetTester tester, List<AtHospital> all, {bool updates = true}) => _page(
  tester,
  Builder(
    builder: (context) => Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(Look.edge, 4, Look.edge - 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: Look.largest,
                      child: Greeting('Maya', now: () => now, beside: PersonButton.wide - 4),
                    ),
                  ),
                  PersonButton(_maya, open: () {}),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 0),
              child: HospitalLine(all, now: now, updates: updates, open: () {}),
            ),
          ],
        ),
      ),
    ),
  ),
);

/// While the phone gets to know the hospital.
Future<void> _signsIn(WidgetTester tester) async {
  Future<bool> signs(void Function() isBack) {
    isBack();
    return Completer<bool>().future;
  }

  await _page(tester, SignInPage(willowbrook, left: () {}, signIn: signs));
  await tester.ensureVisible(find.text(goToSignInSaid));
  await tester.tap(find.text(goToSignInSaid));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(signsInSaid));
  await tester.pumpAndSettle();
}

final _done = at(willowbrook, whose: 1, lastGood: tuesday, jobs: {1});

Future<void> _added(WidgetTester tester) async {
  await open(tester, kept: [_done], says: {'GET imports': 'mychart.imports'});
  await tester.openPersons();
  await tester.pushes('What you added');
  await tester.pumpAndSettle();
}

/// Today, after a backup took the place of records with a hospital.
Future<void> _broughtBack(WidgetTester tester) async {
  await open(tester, kept: [_done]);
  world
    ..incoming = true
    ..fileNames = ['Robin'];
  await tester.bringsBack();
}

AtHospital _is(Connection it, {bool failed = false}) => (connection: it, failed: failed, isUpdating: false);

Future<void> _hospital(
  WidgetTester tester,
  Connection it, {
  bool updates = true,
  bool failed = false,
  List<String> refused = const ['vitals', 'notes'],
}) => _page(
  tester,
  HospitalPage(
    _is(it, failed: failed),
    profile: _maya,
    now: now,
    updates: updates,
    refused: refused,
    update: () {},
    signIn: () {},
    disconnect: () {},
  ),
);

Future<void> _sheet(WidgetTester tester, Widget sheet) async {
  await _page(tester, const Scaffold(body: Text('')));
  final context = tester.element(find.text(''));
  openSheet<Object>(context, ground: Look.of(context).page, builder: (_) => sheet).ignore();
  await tester.pumpAndSettle();
}

final _mayas = [_is(at(willowbrook, lastGood: thisMorning)), _is(at(lakeside, lastGood: tuesday, signInNeeded: true))];

final hospitalPictures = <String, Future<void> Function(WidgetTester)>{
  'hospital-1-first-page': (tester) =>
      _page(tester, WelcomeScreen(start: (_) async => null, lookAround: () {}, useBackup: () {}, findHospital: (_) {})),
  'hospital-1-plus': (tester) => _sheet(tester, AddSheet(_maya, findHospital: () {})),
  'hospital-2-find': (tester) => _find(tester, '', (found: <Hospital>[], more: false)),
  'hospital-2-found': (tester) => _find(tester, 'will', (found: [willowbrook, noTown, longest], more: false)),
  'hospital-2-not-there': (tester) => _find(tester, 'nowhere', (found: <Hospital>[], more: false)),
  'hospital-2-no-list': (tester) => _find(tester, 'will', const NoHospitals()),
  'hospital-3-sign-in': _signIn,
  'hospital-3-sign-in-once': (tester) => _signIn(tester, updates: false),
  'hospital-3-long-name': (tester) => _signIn(tester, hospital: longest),
  'hospital-3-not-finished': (tester) => _signIn(tester, ends: false),
  'hospital-3-clock': (tester) => _signIn(tester, ends: const HospitalFault(_clock, Trouble.clock)),
  'hospital-3-signing-in': _signsIn,
  'hospital-4-whose': (tester) => _whose(tester, born: DateTime(2015, 3, 3)),
  'hospital-4-whose-known': (tester) => _whose(tester, born: DateTime(2015, 3, 3), same: _ben),
  'hospital-4-whose-nobody': (tester) => _whose(tester, name: ''),
  'hospital-5-getting-start': _getting,
  'hospital-5-getting': (tester) =>
      _getting(tester, came: {'lab results': 148, 'vitals': 41, 'visits': 19, 'medicines': 6}),
  'hospital-5-getting-theirs': (tester) => _getting(tester, came: {'lab results': 12}, name: 'Ben Fairweather'),
  'hospital-5-not-finished': (tester) => _getting(tester, fault: const Passing(tooSlowToSaid)),
  'hospital-6-came': cameFrom,
  'hospital-6-came-no-allergies': (tester) =>
      cameFrom(tester, refused: ['allergies', 'notes'], skipped: 3, papersLeft: 2, namesLeft: 1),
  'hospital-6-came-details': (tester) async {
    await cameFrom(tester, refused: ['allergies', 'notes'], skipped: 3, papersLeft: 2, namesLeft: 1);
    await tester.ensureVisible(find.text('Details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('or not all of them: allergies'));
    await tester.pumpAndSettle();
  },
  'hospital-7-today': (tester) => _today(tester, [_is(at(willowbrook, lastGood: thisMorning))]),
  'hospital-7-today-two': (tester) => _today(tester, [_mayas.first, _is(at(lakeside, lastGood: tuesday))]),
  'hospital-7-today-ended': (tester) => _today(tester, [_is(at(willowbrook, lastGood: tuesday, signInNeeded: true))]),
  'hospital-7-today-failed': (tester) => _today(tester, [_is(at(willowbrook, lastGood: tuesday), failed: true)]),
  'hospital-7-today-brought-back': _broughtBack,
  'hospital-8-page': (tester) => _hospital(tester, at(willowbrook, lastGood: thisMorning)),
  'hospital-8-page-once': (tester) => _hospital(tester, at(willowbrook, lastGood: thisMorning), updates: false),
  'hospital-8-page-ended': (tester) => _hospital(tester, at(willowbrook, lastGood: tuesday, signInNeeded: true)),
  'hospital-8-sent': (tester) => _page(
    tester,
    SentPage(
      at(
        willowbrook,
        sent: {
          tuesday: {'connect', 'code', 'register', 'access', 'Patient'},
          thisMorning: {
            'Patient',
            'Observation laboratory',
            'Observation vital-signs',
            'MedicationRequest',
            'Practitioner',
            'Binary',
          },
        },
      ),
      profile: _maya,
      now: now,
    ),
  ),
  'hospital-8-disconnect': (tester) async {
    await _hospital(tester, at(willowbrook, lastGood: thisMorning));
    await tester.ensureVisible(find.text('Disconnect'));
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
  },
  'hospital-8-all': (tester) =>
      _page(tester, HospitalsPage(_mayas, profile: _maya, now: now, updates: true, open: (_) {}, find: () {})),
  'hospital-8-what-you-added': _added,
  'hospital-8-initial': (tester) => _sheet(
    tester,
    PersonSheet(const [_maya, _ben], _maya, lock: newLock(FakeAsker()), adds: true, hasTheirs: true, hospitals: () {}),
  ),
};
