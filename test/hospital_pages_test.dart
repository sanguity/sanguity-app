import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/hospital/their_hospitals.dart' show AtHospital;
import 'package:sanguity_app/screens/hospital/hospital_page.dart';
import 'package:sanguity_app/screens/hospital/hospitals_page.dart';
import 'package:sanguity_app/screens/hospital/words.dart';
import 'package:sanguity_app/screens/hospital/sent_page.dart';

import 'hospital_app.dart';
import 'small_phone.dart';

const maya = Profile(1, 'Maya');

void main() {
  late List<Object> did;
  setUp(() => did = []);
  bool there(String said) => find.textContaining(said).evaluate().isNotEmpty;

  Future<void> show(
    WidgetTester tester,
    Connection it, {
    bool updates = true,
    bool failed = false,
    bool isUpdating = false,
    List<String> refused = const [],
  }) async {
    await tester.pumpWidget(
      alone(
        HospitalPage(
          (connection: it, failed: failed, isUpdating: isUpdating),
          profile: maya,
          now: now,
          updates: updates,
          refused: refused,
          update: () => did.add('update'),
          signIn: () => did.add('sign in'),
          disconnect: () => did.add('disconnect'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('when it was updated, and Update', (tester) async {
    await show(tester, at(willowbrook, lastGood: tuesday), refused: ['vitals', 'notes']);
    for (final said in [
      'Willowbrook Health',
      'Last updated Tuesday',
      "Maya's records",
      'Lab results, vitals, reports',
    ]) {
      expect(there(said), isTrue, reason: said);
    }
    expect(there("It didn't give these, or not all of them: vitals, notes."), isTrue);
    expect(there('Until'), isFalse);
    await tester.tap(find.text('Update'));
    expect(did, ['update']);
  });

  testWidgets('until when is said only where somebody knows it', (tester) async {
    await show(tester, at(willowbrook, lastGood: tuesday, until: DateTime(2027, 3, 3)));
    expect(there('Until Mar 3, 2027'), isTrue);
    for (final until in [now.add(const Duration(minutes: 50)), DateTime(2026, 12, 3)]) {
      await show(tester, at(willowbrook, lastGood: tuesday, until: until));
      expect(there('Until'), isFalse, reason: '$until');
    }
  });

  testWidgets('ended, failed, and under way', (tester) async {
    await show(tester, at(willowbrook, lastGood: tuesday, signInNeeded: true));
    expect([there('Update'), there("Maya's records stay.")], [false, true]);
    await tester.tap(find.text('Sign in again'));
    expect(did, ['sign in']);
    await show(tester, at(willowbrook, lastGood: tuesday), failed: true);
    expect(there("The last try didn't work."), isTrue);
    await show(tester, at(willowbrook, lastGood: tuesday), isUpdating: true);
    await tester.tap(find.text('Updating…'), warnIfMissed: false);
    expect(did, ['sign in']);
  });

  testWidgets("where the app doesn't update there is no button for it, but the first fetch can be tried again", (
    tester,
  ) async {
    await show(tester, at(willowbrook, lastGood: tuesday, signInNeeded: true), updates: false, failed: true);
    expect([there('Update'), there('Sign in again'), there("didn't work")], [false, false, false]);
    expect([there('Records from Dec 29, 2026, 6:00'), there('updated'), there(onlyOnceSaid)], [true, false, true]);
    await show(tester, at(willowbrook), updates: false);
    expect([there('No records yet'), there(onlyOnceSaid)], [true, false]);
    await tester.tap(find.text('Get the records'));
    await show(tester, at(willowbrook, signInNeeded: true), updates: false);
    await tester.tap(find.text('Sign in again'));
    expect(did, ['update', 'sign in']);
  });

  final sent = {
    tuesday: {'connect', 'code', 'register', 'access', 'Patient'},
    thisMorning: {'Patient', 'Observation', 'Observation laboratory', 'Binary'},
  };

  testWidgets('what was sent opens from there, the latest first', (tester) async {
    await show(tester, at(willowbrook, lastGood: tuesday, sent: sent));
    await tester.ensureVisible(find.text('What was sent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('What was sent'));
    await tester.pumpAndSettle();
    for (final said in [
      'All of it went to ${willowbrook.server.host}.',
      'Asked for name, birth date and contact details, lab results, papers.',
      'You signed in.',
      'Sanguity registered this phone there, to stay connected.',
    ]) {
      expect(there(said), isTrue, reason: said);
    }
    double top(String said) => tester.getTopLeft(find.textContaining(said)).dy;
    expect(top('9:12'), lessThan(top('Dec 29')));
  });

  testWidgets('before anything was sent the list says so', (tester) async {
    await tester.pumpWidget(alone(SentPage(at(willowbrook), profile: maya, now: now)));
    await tester.pumpAndSettle();
    expect(there('Nothing on the list yet.'), isTrue);
  });

  testWidgets('disconnecting says that the records stay, and a no changes nothing', (tester) async {
    await show(tester, at(willowbrook, lastGood: tuesday));
    Future<void> asks() async {
      await tester.ensureVisible(find.text('Disconnect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
    }

    await asks();
    expect([there('Disconnect from Willowbrook Health?'), there("The records that came from it stay")], [true, true]);
    expect(there('The hospital may still list Sanguity among your connected apps. You can take it off there.'), isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(did, isEmpty);
    await asks();
    await tester.reads(find.text('Disconnect').last);
    await tester.tap(find.text('Disconnect').last);
    await tester.pumpAndSettle();
    expect(did, ['disconnect']);
  });

  testWidgets('disconnecting where nothing came, or it only waits at the check, speaks of no records', (tester) async {
    for (final jobs in [
      <int>{},
      {1},
    ]) {
      await show(tester, at(willowbrook, jobs: jobs));
      await tester.ensureVisible(find.text('Disconnect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect([there('Disconnect from Willowbrook Health?'), there('that came from it stay')], [true, false]);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  Future<void> list(WidgetTester tester, List<AtHospital> all, {bool updates = true}) async {
    await tester.pumpWidget(
      alone(HospitalsPage(all, profile: maya, now: now, updates: updates, open: did.add, find: () => did.add('find'))),
    );
    await tester.pumpAndSettle();
  }

  testWidgets("a person's hospitals, each to its page, and the way to another", (tester) async {
    final one = at(willowbrook, lastGood: thisMorning), other = at(lakeside, lastGood: tuesday, signInNeeded: true);
    await list(tester, [
      for (final it in [one, other]) (connection: it, failed: false, isUpdating: false),
    ]);
    expect([there('Updated 9:12'), there('Sign in again to update')], [true, true]);
    await tester.tap(find.text("Lakeside Children's Hospital"));
    await tester.tap(find.text('Find another hospital'));
    expect(did, [other, 'find']);
  });

  testWidgets("where the app doesn't update, each says since when its records are here", (tester) async {
    await list(tester, [
      (connection: at(willowbrook, lastGood: thisMorning, signInNeeded: true), failed: false, isUpdating: false),
      (connection: at(lakeside), failed: true, isUpdating: false),
    ], updates: false);
    expect(
      [there('Records from Jan 1'), there('No records yet'), there('pdated'), there('Sign in again')],
      [true, true, false, false],
    );
  });

  testWidgets('with none there is the way to the first', (tester) async {
    await list(tester, []);
    expect(there('No hospital yet'), isTrue);
    await tester.tap(find.text('Find my hospital'));
    expect(did, ['find']);
  });

  everyoneCanUse(
    "a hospital's page",
    last: 'Disconnect',
    show: (tester) => show(
      tester,
      at(longest, lastGood: tuesday, signInNeeded: true),
      failed: true,
      refused: ['allergies', 'medicines', 'names of medicines'],
    ),
  );
  everyoneCanUse(
    'what was sent',
    last: 'The last 20 times are listed, until you disconnect.',
    show: (tester) async {
      await tester.pumpWidget(
        alone(
          SentPage(
            at(longest, sent: sent),
            profile: maya,
            now: now,
          ),
        ),
      );
      await tester.pumpAndSettle();
    },
  );
  everyoneCanUse(
    "a person's hospitals",
    last: 'Find another hospital',
    show: (tester) => list(tester, [
      for (final it in [longest, lakeside]) (connection: at(it, lastGood: tuesday), failed: false, isUpdating: false),
    ]),
  );
}
