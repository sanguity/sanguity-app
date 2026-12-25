import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'fake_meds.dart';
import 'overview_app.dart';

// What pictures.dart shows of the Overview.

const _notices = {
  'notices': [
    {'id': 'one', 'said': 'A file you added is not in the records yet: it could not be read. It is kept under More.'},
  ],
};

Future<void> _down(WidgetTester tester, double by) async {
  await tester.drag(theList, Offset(0, -by));
  await tester.pumpAndSettle();
}

final overviewPictures = <String, Future<void> Function(WidgetTester)>{
  'overview': (tester) => openOverview(tester, bookOf('bens'), names: ['Ben', 'Ada']),
  'overview-allergies': (tester) async {
    answers('allergic', 'bens.overview', {
      'allergies': {'said': 'Allergies: Latex, Penicillin, Zinc and 2 more'},
    });
    await openOverview(tester, bookOf('bens')..shows['GET overview'] = 'allergic', names: ['Ben', 'Ada', 'Zoë']);
    await tester.ensureVisible(find.textContaining('Allergies: '));
    await tester.pumpAndSettle();
  },
  'overview-doses': (tester) async {
    await openOverview(tester, bookOf('bens'));
    await _down(tester, 420);
  },
  'overview-end': (tester) async {
    await openOverview(tester, bookOf('bens'));
    await _down(tester, 4000);
  },
  'overview-saving': (tester) async {
    final has = bookOf('bens');
    await openOverview(tester, has);
    has.holds = Completer();
    await tester.tapOn(called('Mark taken: Metformin 500 mg, 1 tablet at 8:00'), settles: false);
  },
  'overview-refused': (tester) async {
    final has = bookOf('bens');
    await openOverview(tester, has);
    has.next.add(() {
      has.shows['GET overview'] = 'bens.overview.evening';
      return 'bens.morning.unseen';
    });
    await tester.tapOn(called('Mark taken: Metformin 500 mg, 1 tablet at 8:00'));
  },
  'overview-notice': (tester) {
    answers('bens.noticed', 'bens.overview', _notices);
    return openOverview(tester, bookOf('bens')..shows['GET overview'] = 'bens.noticed');
  },
  'overview-flight': (tester) => openOverview(tester, bookOf('flight')),
  'overview-flight-doses': (tester) async {
    await openOverview(tester, bookOf('flight'));
    await tester.ensureVisible(find.text('Today'));
    await tester.pumpAndSettle();
  },
  'overview-kept': (tester) async {
    await openOverview(tester, bookOf('bens'));
    await alongside(tester, kept: true);
  },
  for (final book in ['ada', 'fine', 'unsure', 'nolabs', 'notyet', 'held', 'none', 'many', 'all', 'saved'])
    'overview-$book': (tester) => openOverview(tester, bookOf(book)),
  for (final book in ['many', 'all', 'unsure'])
    'overview-$book-end': (tester) async {
      await openOverview(tester, bookOf(book));
      await _down(tester, 9000);
    },
  'overview-all-doses': (tester) async {
    await openOverview(tester, bookOf('all'));
    await tester.ensureVisible(find.text('Today'));
    await tester.pumpAndSettle();
  },
  'overview-add': (tester) async {
    await openOverview(tester, bookOf('none'));
    await alongside(tester, add: () {});
  },
  'overview-waiting': (tester) => openOverview(tester, bookOf('bens')..holds = Completer(), settles: false),
  'overview-broken': (tester) => openOverview(tester, FakeMeds({})),
};
