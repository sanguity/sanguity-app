import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/look.dart';

import 'adding_app.dart' show AddTaps, openAdding;
import 'around_app.dart' show Around, aNewPhone;
import 'fake_adding.dart' show but;
import 'fake_meds.dart';
import 'labs_app.dart' as labs show openLabs;
import 'meds_app.dart';
import 'overview_app.dart' show bookOf, openOverview;
import 'small_phone.dart';
import 'ways.dart';

// With letters twice as large, on the narrowest phone.

void main() {
  setUpAll(realLetters);
  void narrow(WidgetTester tester) {
    smallPhone(tester, text: 2);
    tester.view.physicalSize = const Size(320, 640);
  }

  testWidgets('on a small phone the three ways on from the first page are in sight at once', (tester) async {
    smallPhone(tester);
    await aNewPhone();
    await tester.opens();
    for (final said in ['Get started', 'Look around first', 'I have a backup']) {
      expect(find.text(said).hitTestable(), findsOneWidget, reason: said);
      expect(tester.getRect(find.text(said)).bottom, lessThan(640), reason: said);
    }
  });

  for (final headline in ['8,769 records added', '1,338,769 records added']) {
    testWidgets('no word is torn once they are added: $headline', (tester) async {
      narrow(tester);
      await openAdding(tester);
      await tester.toReview(but('mychart.review.saved', {'headline': headline}));
      expect(find.text(headline), findsOneWidget);
      expect(torn(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  final screens = <String, Future<void> Function(WidgetTester)>{
    'the Overview': (tester) => openOverview(tester, bookOf('bens')),
    'Medications': (tester) => openMeds(tester, bensMeds()),
    'no medications': (tester) => openMeds(tester, FakeMeds({'GET medications': 'none.list'})),
    "a medication's page": (tester) async {
      await openMeds(tester, bensMeds());
      await tester.tapOn(find.text('Lisinopril 10 mg').last);
    },
    "a schedule's form": (tester) async {
      await openMeds(tester, bensMeds());
      await tester.tapOn(find.text('Metformin 500 mg').last);
      await tester.tapOn(find.text('Add another schedule'));
    },
    'the first page': (tester) async {
      await aNewPhone();
      await tester.opens();
    },
    'the made-up records': (tester) async {
      await aNewPhone();
      await tester.looksAround();
    },
    'More': (tester) async {
      await openMeds(tester, bensMeds());
      await tester.go('Ways');
      await tester.pumpAndSettle();
    },
    'Labs': (tester) => labs.openLabs(tester, ['ben']),
  };
  for (final MapEntry(:key, :value) in screens.entries) {
    testWidgets('no word is torn: $key', (tester) async {
      narrow(tester);
      await value(tester);
      expect(torn(tester), isEmpty);
    });
  }

  testWidgets(
    'a heading keeps its size where a line can end after a hyphen; a word too wide for the page makes it smaller',
    (tester) async {
      smallPhone(tester);
      late double hyphen, short, long;
      double size(BuildContext context, String said) => Look.headlineOf(context, said).fontSize!;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              short = size(context, 'Hemoglobin');
              hyphen = size(context, 'Fictional-Hemoglobin antibodies');
              long = size(context, 'Fictionalhemoglobin antibodies');
              return const SizedBox();
            },
          ),
        ),
      );
      expect([hyphen, long < short], [short, true]);
    },
  );
}
