import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/hospitals.dart';
import 'package:sanguity_app/screens/adding/add_sheet.dart' show AddWay;
import 'package:sanguity_app/screens/hospital/find_page.dart';
import 'package:sanguity_app/screens/hospital/words.dart' show noTownSaid;
import 'package:sanguity_app/screens/search_field.dart' show searchPause;
import 'package:sanguity_app/screens/shape.dart';

import 'hospital_app.dart';
import 'small_phone.dart';

void main() {
  late List<String> asked;
  late List<Object> chosen;
  late Map<String, Object> has; // what's found, or a Completer, or a fault

  Future<void> show(WidgetTester tester, {Hospital? practice}) async {
    asked = [];
    chosen = [];
    await tester.pumpWidget(
      alone(
        FindPage(
          find: (typed) async {
            asked.add(typed);
            final it = has[typed] ?? const <Hospital>[];
            if (it is Completer<Found>) return it.future;
            if (it is Exception) throw it;
            return it is Found ? it : (found: it as List<Hospital>, more: false);
          },
          choose: chosen.add,
          other: chosen.add,
          practice: practice,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> types(WidgetTester tester, String typed, {bool waits = true}) async {
    await tester.enterText(find.byType(TextField), typed);
    await tester.pump(waits ? searchPause : Duration.zero);
    await tester.pump();
  }

  setUp(() => has = {});
  bool there(String said) => find.text(said).evaluate().isNotEmpty;

  testWidgets('it opens with the keyboard, and says what it has', (tester) async {
    await show(tester);
    expect([there('Hospital, clinic or town'), there(mostAreHereSaid)], [true, true]);
    expect([tester.testTextInput.isVisible, asked], [true, isEmpty]);
  });

  testWidgets('each has its name, its site, and its town, or that none is given', (tester) async {
    has['wil'] = [willowbrook, noTown, stateOnly];
    await show(tester);
    await types(tester, 'wil');
    for (final said in ['Willowbrook Health', 'Willowbrook Clinic', 'Omaha, NE', 'Willow Community Health', 'IA']) {
      expect(find.text(said), findsOneWidget, reason: said);
    }
    expect([there(noTownSaid), there(mostAreHereSaid), there(notOnListSaid)], [true, false, false]);
    await tester.tap(find.text('Willow Community Health'));
    await tester.tap(find.text('Willow Community Health'));
    expect(chosen, [noTown, noTown]); // (whoever opens the next page sees to it that there's one)
  });

  testWidgets('it asks once the typing stops, and only the last answer counts', (tester) async {
    final slow = Completer<Found>();
    has.addAll({
      'om': slow,
      'oma': [willowbrook],
    });
    await show(tester);
    await types(tester, 'o', waits: false);
    await types(tester, 'om');
    await types(tester, 'oma');
    slow.complete((found: [noTown], more: false));
    await tester.pumpAndSettle();
    expect(asked, ['om', 'oma']);
    expect([there('Willowbrook Health'), there('Willow Community Health')], [true, false]);
    await types(tester, '  ');
    expect([there('Willowbrook Health'), there(mostAreHereSaid), asked.length], [false, true, 2]);
  });

  testWidgets('the first time it has its shape until the list is read', (tester) async {
    final slow = has['om'] = Completer<Found>();
    await show(tester);
    await types(tester, 'om');
    expect(find.byType(GreyShape), findsOneWidget);
    slow.complete((found: [willowbrook], more: false));
    await tester.pumpAndSettle();
    expect([find.byType(GreyShape).evaluate(), there('Willowbrook Health')], [isEmpty, true]);
  });

  testWidgets('not there: what to try, and the other ways', (tester) async {
    await show(tester);
    await types(tester, 'nowhere');
    await tester.pumpAndSettle();
    expect([there(notOnListSaid), there(tryNameSaid)], [true, true]);
    for (final way in AddWay.values) {
      await tester.ensureVisible(find.text(way.said));
      await tester.pumpAndSettle();
      await tester.tap(find.text(way.said));
    }
    expect(chosen, AddWay.values);
  });

  testWidgets('of more than it shows it says so', (tester) async {
    has['a'] = (found: List.filled(50, willowbrook), more: true);
    await show(tester);
    await types(tester, 'a');
    expect(find.text(typeMoreSaid), findsOneWidget);
  });

  testWidgets("a list that can't be read isn't a hospital that's missing", (tester) async {
    has['om'] = const NoHospitals();
    await show(tester);
    await types(tester, 'om');
    await tester.pumpAndSettle();
    expect([there(noHospitalsSaid), there(notOnListSaid)], [true, false]);
    has['om'] = [willowbrook];
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect([there('Willowbrook Health'), there(noHospitalsSaid)], [true, false]);
  });

  testWidgets("Epic's practice hospital is there only in a build for trying", (tester) async {
    await show(tester);
    expect(there('Practice hospital'), isFalse);
    await show(tester, practice: practice);
    await tester.tap(find.text('Practice hospital'));
    expect(chosen, [practice]);
  });

  testWidgets('a screen reader gets each of them as one button', (tester) async {
    final semantics = tester.ensureSemantics();
    has['wil'] = [willowbrook];
    await show(tester);
    await types(tester, 'wil');
    await tester.pumpAndSettle();
    expect(
      find.semantics.byLabel('Willowbrook Health\nWillowbrook Clinic\nOmaha, NE'),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  everyoneCanUse(
    'hospitals found',
    last: typeMoreSaid,
    cut: 'Hospital, clinic or town',
    show: (tester) async {
      has['a'] = (found: [willowbrook, noTown, longest], more: true);
      await show(tester);
      await types(tester, 'a');
    },
  );
  everyoneCanUse(
    'none found',
    last: AddWay.values.last.about,
    cut: 'Hospital, clinic or town',
    show: (tester) async {
      await show(tester);
      await types(tester, 'nowhere');
    },
  );
}
