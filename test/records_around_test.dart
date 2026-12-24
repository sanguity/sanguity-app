import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/corrections.dart';
import 'package:sanguity_app/engine/answer.dart';
import 'package:sanguity_app/records.dart';
import 'package:sanguity_app/screens/home_screen.dart';
import 'package:sanguity_app/screens/records_around.dart';

import 'fake_records.dart';
import 'timeline_app.dart';

void main() {
  bool there(String text) => find.text(text).evaluate().isNotEmpty;
  final visit = idOf('clinic.list', 'Office visit');

  testWidgets('any tab opens a record; hidden from there, its Undo is there, until the tab is left', (tester) async {
    final records = clinic()
      ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
    await openTimeline(tester, records);
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    final home = tester.element(find.byType(HomeScreen));
    RecordsAround.of(home).open(home, id: visit, title: 'Office visit');
    await tester.pumpAndSettle();
    await tester.correct('Hide');
    await tester.later();
    expect([there('Records kept on this phone'), there('Hidden: “Office visit”'), there('Undo')], everyElement(isTrue));
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    expect([there('Undo'), there('Office visit'), there('After-visit letter')], [false, false, true]);
  });

  test("a page that can't show what came of one doesn't stop the next", () async {
    final answers = _Answers(), corrections = Corrections(answers, () {});
    addTearDown(corrections.dispose);
    final it = readAnswer(answered('clinic.record.$visit'), RecordWords.new);
    await expectLater(corrections.rename(it, 'One', () => throw StateError('no page')), throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(corrections.takes, isTrue);
    expect((await corrections.rename(it, 'Two', () async {}))!.done, isTrue);
  });
}

class _Answers implements Records {
  @override
  Future<int> rename(int id, String title) async => 1;
  @override
  dynamic noSuchMethod(Invocation what) => super.noSuchMethod(what);
}
