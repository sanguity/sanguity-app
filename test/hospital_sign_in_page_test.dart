import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospitals.dart';
import 'package:sanguity_app/screens/hospital/sign_in_page.dart';
import 'package:sanguity_app/screens/hospital/words.dart' show onlyOnceSaid;

import 'hospital_app.dart';
import 'small_phone.dart';

void main() {
  late Completer<bool> answer;
  late int opened, lefts;
  late VoidCallback back;

  Future<void> show(WidgetTester tester, {Hospital? hospital, bool updates = true}) async {
    opened = lefts = 0;
    await tester.pumpWidget(alone(const Scaffold(body: Text('before'))));
    unawaited(
      Navigator.of(tester.element(find.text('before'))).push(
        MaterialPageRoute<void>(
          builder: (_) => SignInPage(
            hospital ?? willowbrook,
            updates: updates,
            left: () => lefts++,
            signIn: (isBack) {
              back = isBack;
              opened++;
              return (answer = Completer()).future;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool there(String said) => find.text(said).evaluate().isNotEmpty;

  /// Taps, and the hospital's page is on its way.
  Future<void> goes(WidgetTester tester) async {
    await tester.ensureVisible(find.text(goToSignInSaid));
    await tester.pumpAndSettle();
    await tester.tap(find.text(goToSignInSaid));
    await tester.pump();
  }

  testWidgets('it says where they sign in, who sees the password, and what to choose', (tester) async {
    await show(tester);
    for (final said in ['Willowbrook Health', 'Omaha, NE', onItsPageSaid, neverSeesSaid, chooseYearSaid]) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
    expect(there(onlyOnceSaid), isFalse);
  });

  testWidgets("where the app doesn't update it says that the records come once", (tester) async {
    await show(tester, updates: false);
    expect([there(neverSeesSaid), there(chooseYearSaid), there(onlyOnceSaid)], [true, false, true]);
  });

  testWidgets('two quick taps open one page, and until it comes back there is no way to leave', (tester) async {
    await show(tester);
    await tester.tap(find.text(goToSignInSaid));
    await tester.tap(find.text(goToSignInSaid));
    await tester.pump();
    expect([opened, there(openingSaid), there(goToSignInSaid)], [1, true, false]);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(there('Willowbrook Health'), isTrue);
    answer.complete(false);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect([there('before'), there('Willowbrook Health')], [true, false]);
  });

  testWidgets('back from there signed in, it says so, and there is a way back', (tester) async {
    await show(tester);
    await goes(tester);
    back();
    await tester.pump();
    expect([there(signsInSaid), there(openingSaid), lefts], [true, false, 0]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect([there('before'), lefts], [true, 1]);
    answer.complete(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('back with nothing: one line, and it can be tried again', (tester) async {
    await show(tester);
    await goes(tester);
    answer.complete(false);
    await tester.pumpAndSettle();
    expect(there(notFinishedSaid), isTrue);
    await goes(tester);
    expect([there(notFinishedSaid), opened], [false, 2]);
    answer.complete(true);
    await tester.pumpAndSettle();
    expect(there(notFinishedSaid), isFalse);
  });

  testWidgets('each fault in its own words, and one nobody knows in the app\'s', (tester) async {
    await show(tester);
    for (final (fault, said) in <(Object, String)>[
      (
        const HospitalFault("Your phone's clock is wrong by about 2 hours.", Trouble.clock),
        "Your phone's clock is wrong by about 2 hours.",
      ),
      (const Passing(notThereSaid), notThereSaid),
      (StateError('of Maya Fairweather'), brokeSaid),
    ]) {
      await goes(tester);
      answer.completeError(fault);
      await tester.pumpAndSettle();
      expect(find.text(said), findsOneWidget);
    }
  });

  testWidgets('an answer that comes once the page is gone breaks nothing', (tester) async {
    await show(tester);
    await goes(tester);
    await tester.pumpWidget(const SizedBox());
    answer.completeError(const HospitalFault(notThereSaid));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  everyoneCanUse(
    'before signing in',
    last: goToSignInSaid,
    show: (tester) => show(tester, hospital: longest),
  );
  everyoneCanUse(
    'not signed in',
    last: goToSignInSaid,
    show: (tester) async {
      await show(tester);
      await goes(tester);
      answer.complete(false);
    },
  );
}
