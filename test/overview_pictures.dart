import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/meds/today_card.dart' show yourMedicinesSaid;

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

/// Today at that hour of Ben's day, with his doses logged so.
Future<FakeMeds> _today(
  WidgetTester tester,
  List<String?> states,
  int hour, {
  List<String> names = const ['Ben'],
}) async {
  dosesAre('pictured', timedAs(states));
  final has = bookOf('bens')..shows['GET overview'] = 'pictured';
  await openOverview(tester, has, now: () => DateTime(2026, 12, 11, hour), names: names);
  return has;
}

const _third = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';

/// Those of the page as it is through a day.
final todayPictures = <String, Future<void> Function(WidgetTester)>{
  'today-left': (tester) => _today(tester, ['taken', null, null], 7),
  'today-overdue': (tester) => _today(tester, ['taken', null, 'taken'], 19),
  'today-done': (tester) => _today(tester, ['taken', 'skipped', 'late'], 21),
  'today-none': (tester) => openOverview(tester, bookOf('fine'), now: () => DateTime(2026, 12, 11, 14)),
  'today-no-times': (tester) async {
    dosesAre(
      'pictured',
      const [],
      untimed: [untimedAs('Any time', 'Lisinopril 10 mg'), untimedAs('Any time', 'Oat syrup')],
    );
    await openOverview(tester, bookOf('bens')..shows['GET overview'] = 'pictured');
  },
  'today-needed': (tester) async {
    dosesAre('pictured', const []);
    final has = bookOf('bens')..shows['GET overview'] = 'pictured';
    await openOverview(tester, has, now: () => DateTime(2026, 12, 11, 14));
  },
  'today-saving': (tester) async {
    final has = await _today(tester, ['taken', null, null], 9);
    has.holds = Completer();
    await tester.tapOn(called('Mark taken: Metformin 500 mg, 1 tablet at 8:00'), settles: false);
  },
  'today-failed': (tester) async {
    final has = await _today(tester, ['taken', null, null], 9);
    has.next.add(FakeMeds.lost);
    await tester.tapOn(called('Mark taken: Metformin 500 mg, 1 tablet at 8:00'));
  },
  'today-undone': (tester) async {
    final has = await _today(tester, ['taken', 'taken', null], 9);
    dosesAre('open again', timedAs(['taken', null, null]));
    answers('open again.undone', 'bens.undone', {
      'today': timedAs(['taken', null, null]),
    });
    has.next.add(() {
      has.shows['GET overview'] = 'open again';
      return 'open again.undone';
    });
    await tester.tapOn(called('Undo: Metformin 500 mg, 1 tablet at 8:00'));
  },
  'today-empty': (tester) => openOverview(tester, bookOf('none'), now: () => DateTime(2026, 12, 11, 9)),
  'today-three': (tester) => _today(tester, ['taken', null, null], 7, names: ['Ben', 'Ada', _third]),
  'today-long-name': (tester) => _today(tester, ['taken', null, null], 7, names: [_third, 'Ben']),
  'today-results': (tester) async {
    await _today(tester, ['taken', null, null], 7);
    await tester.ensureVisible(find.text('All labs'));
    await tester.pumpAndSettle();
  },
  'today-end': (tester) async {
    await _today(tester, ['taken', null, null], 7);
    await _down(tester, 4000);
  },
};

final overviewPictures = <String, Future<void> Function(WidgetTester)>{
  'overview': (tester) => openOverview(tester, bookOf('bens'), names: ['Ben', 'Ada']),
  'overview-allergies': (tester) async {
    answers('allergic', 'bens.overview', {'allergies': answered('manyallergies.overview')['allergies']});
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
    await tester.ensureVisible(find.text(yourMedicinesSaid));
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
    await tester.ensureVisible(find.text(yourMedicinesSaid));
    await tester.pumpAndSettle();
  },
  'overview-add': (tester) async {
    await openOverview(tester, bookOf('none'));
    await alongside(tester, add: (_) {});
  },
  'overview-waiting': (tester) => openOverview(tester, bookOf('bens')..holds = Completer(), settles: false),
  'overview-broken': (tester) => openOverview(tester, FakeMeds({})),
};
