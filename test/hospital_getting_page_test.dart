import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/fetching.dart' show noRoomForRecordsSaid;
import 'package:sanguity_app/hospital/sender.dart';
import 'package:sanguity_app/hospital/signing_in.dart' show signInAgainSaid;
import 'package:sanguity_app/screens/hospital/getting_page.dart';

import 'hospital_app.dart';
import 'small_phone.dart';

void main() {
  late List<String> did;

  Future<void> show(
    WidgetTester tester, {
    String name = 'Maya Fairweather',
    bool isNew = true,
    Map<String, int> came = const {},
    HospitalFault? fault,
    bool isStopping = false,
  }) async {
    did = [];
    // (its line goes round and round otherwise)
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      alone(
        GettingPage(
          hospital: willowbrook,
          name: name,
          isTheirs: isNew,
          came: came,
          fault: fault,
          isStopping: isStopping,
          cancel: () => did.add('cancel'),
          tryAgain: () => did.add('again'),
          signIn: () => did.add('sign in'),
          close: () => did.add('close'),
        ),
      ),
    );
    await tester.pump();
  }

  bool there(String said) => find.text(said).evaluate().isNotEmpty;

  testWidgets('it greets them, counts up in one number, and names the kinds as they come', (tester) async {
    await show(tester);
    expect([there('Hi Maya. Getting your records.'), there('0')], [true, false]);
    await show(tester, came: {'lab results': 200, 'vitals': 0, 'visits': 1014});
    expect([there('1,214'), there('so far'), there('Lab results, visits')], [true, true, true]);
    await tester.tap(find.text('Cancel'));
    expect(did, ['cancel']);
  });

  testWidgets("somebody else's are called so, and with no name there's no greeting", (tester) async {
    await show(tester, name: 'Ben Fairweather', isNew: false);
    expect(there("Getting Ben's records."), isTrue);
    await show(tester, name: '');
    expect(there('Getting your records.'), isTrue);
    await show(tester, name: '', isNew: false);
    expect(there('Getting the records.'), isTrue);
  });

  testWidgets('a screen reader hears the start, and not each number', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, came: {'lab results': 200});
    expect(find.semantics.byLabel('200 so far'), isSemantics(isLiveRegion: false));
    expect(find.semantics.byLabel('Hi Maya. Getting your records.'), findsAtLeast(1));
    semantics.dispose();
  });

  testWidgets('Back is Cancel, once', (tester) async {
    await show(tester);
    await tester.binding.handlePopRoute();
    expect(did, ['cancel']);
    await show(tester, isStopping: true);
    await tester.binding.handlePopRoute();
    await tester.tap(find.text('Stopping…'), warnIfMissed: false);
    expect(did, isEmpty);
  });

  testWidgets('what went wrong, that nothing was added, and what helps', (tester) async {
    await show(tester, fault: const Passing(tooSlowToSaid));
    expect([there(didntFinishSaid), there(tooSlowToSaid), there(nothingAddedSaid)], [true, true, true]);
    await tester.tap(find.text('Try again'));
    await tester.tap(find.text('Close'));
    expect(did, ['again', 'close']);

    await show(tester, fault: const HospitalFault(signInAgainSaid, Trouble.signIn));
    expect(there('Try again'), isFalse);
    await tester.tap(find.text('Sign in again'));
    expect(did, ['sign in']);

    await show(tester, fault: const HospitalFault(strangeSaid));
    expect(there(nothingAddedSaid), isFalse, reason: 'its own words say so');
  });

  everyoneCanUse(
    'getting records',
    last: 'Cancel',
    show: (tester) => show(
      tester,
      name: 'Wolfeschlegelsteinhausenberger',
      came: {
        for (final kind in ['lab results', 'vitals', 'reports', 'medicines', 'pharmacy fills', 'visits']) kind: 9999,
      },
    ),
  );
  everyoneCanUse(
    'records that did not come',
    last: 'Close',
    show: (tester) => show(tester, fault: const HospitalFault(noRoomForRecordsSaid)),
  );
}
