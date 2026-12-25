import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import 'fake_meds.dart';
import 'meds_app.dart';
import 'small_phone.dart';

// The morning's six doses, ticked from the top, each where its box is by then. With the app's own letters, as the rows are as high
// as those make them.

const many = 6;

/// Today with so many of the six taken.
String _list(int taken) {
  final name = 'six.$taken', row = (answered('ben.list')['today'] as List).last as Map;
  recorded[name] = {
    ...recorded['ben.list']!,
    'answer': {
      ...answered('ben.list'),
      'today': [
        for (var n = 0; n < many; n++)
          {
            ...row,
            'id': 'six.$n',
            'key': 'six$n',
            'name': 'Fictionamide $n',
            'at_said': '8:00\u00a0AM',
            'what': 'Fictionamide $n',
            if (n < taken) ...{
              'state': 'taken',
              'said': 'Taken · 8:05\u00a0AM · 1 tablet',
              'logged_id': n + 1,
              'logged_at': '2026-12-11T08:05',
              'seen': [n + 1],
            },
          },
      ],
    },
  };
  return name;
}

void main() {
  setUpAll(realLetters);
  tearDownAll(() => recorded.removeWhere((name, _) => name.startsWith('six.')));

  Future<FakeMeds> open(WidgetTester tester, double text) async {
    smallPhone(tester, text: text);
    tester.view.physicalSize = const Size(360, 4000);
    final meds = bensMeds()..shows['GET medications'] = _list(0);
    for (var n = 1; n <= many; n++) {
      final list = _list(n);
      recorded['six.done.$n'] = {
        ...recorded['ben.taken']!,
        'answer': {...answered('ben.taken'), 'id': n, 'today': answered(list)['today']},
      };
      meds.next.add(() {
        meds.shows['GET medications'] = list;
        return 'six.done.$n';
      });
    }
    await openMeds(tester, meds);
    await tester.later();
    return meds;
  }

  Finder box(int n) => called('Mark taken: Fictionamide $n');

  for (final text in [1.0, 1.3, 2.0]) {
    for (final pace in [300, 400, 500, 600, 900]) {
      for (final (said, takes) in [('at once', 0), ('after 150 ms', 150), ('after 400 ms', 400), ('late', null)]) {
        testWidgets('one every $pace ms, text at ${text * 100}%, answers $said: each counts', (tester) async {
          final meds = await open(tester, text), hold = Completer<void>();
          if (takes == null) meds.holdsChanges = hold;
          if (takes != null && takes > 0) meds.takes = Duration(milliseconds: takes);
          for (var n = 0; n < many; n++) {
            await tester.tapAt(tester.getCenter(box(n)));
            for (var ms = 0; ms < pace; ms += 50) {
              await tester.pump(const Duration(milliseconds: 50));
            }
          }
          hold.complete();
          await tester.pumpAndSettle();
          expect([for (final it in meds.changes) (it.body as Map)['dose']], [for (var n = 0; n < many; n++) 'six.$n']);
        });
      }
    }

    testWidgets('neither a tick nor its answer moves a row, nor does the tap that undoes it, text at ${text * 100}%', (
      tester,
    ) async {
      final meds = await open(tester, text), hold = meds.holdsChanges = Completer<void>();
      List<Offset> places() => [for (var n = 1; n < many; n++) tester.getCenter(box(n))];
      final before = places();
      await tester.tap(box(0));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(places(), before);
      expect(find.text('8:00\u00a0AM · 1 tablet').hitTestable(), findsNWidgets(many)); // in sight all the while
      hold.complete();
      await tester.pumpAndSettle();
      await tester.later();
      expect(places(), before);
      final again = meds.holdsChanges = Completer<void>();
      await tester.tap(called('Undo: Fictionamide 0'));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(places(), before);
      again.complete();
      await tester.pumpAndSettle();
      await tester.later();
    });
  }
}
