import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/screens/steady.dart';

import 'small_phone.dart';

// A list whose rows move by themselves takes no tap that was meant for what was there before.

void main() {
  late StateSetter set;
  late double above, words;
  late List<String> rows, taps;
  late ScrollController scroll;

  Future<void> show(WidgetTester tester) async {
    smallPhone(tester);
    above = words = 0;
    rows = ['A', 'B', 'C', for (var n = 0; n < 20; n++) 'row $n'];
    taps = [];
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Steady(
            child: SingleChildScrollView(
              controller: scroll,
              child: StatefulBuilder(
                builder: (context, setState) {
                  set = setState;
                  return Column(
                    children: [
                      SizedBox(height: above),
                      Placed(
                        Placed.list,
                        child: Column(
                          children: [
                            for (final row in rows) ...[
                              Placed(
                                row,
                                key: ValueKey(row),
                                child: InkWell(
                                  onTap: () => taps.add(row),
                                  child: SizedBox(height: 48, width: 200, child: Text(row)),
                                ),
                              ),
                              SizedBox(height: row == 'A' ? words : 0),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Offset of(WidgetTester tester, String row) => tester.getCenter(find.text(row));

  Future<void> changes(WidgetTester tester, VoidCallback what) async {
    set(what);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a list that has just come takes a tap, and a row that stays where it is', (tester) async {
    await show(tester);
    await tester.tapAt(of(tester, 'B'));
    await changes(tester, () => rows.insert(3, 'new'));
    await tester.tapAt(of(tester, 'B'));
    expect(taps, ['B', 'B']);
  });

  final moves = <String, VoidCallback>{
    'words come at a row': () => words = 48,
    'a row goes': () => rows.remove('A'),
    'something comes above': () => above = 48,
  };
  for (final MapEntry(key: how, value: move) in moves.entries) {
    testWidgets('$how: no tap where another one was, until a moment later', (tester) async {
      await show(tester);
      final at = of(tester, 'C');
      await changes(tester, move);
      await tester.tapAt(at);
      expect(taps, isEmpty);
      await tester.pump(justNow);
      await tester.tapAt(at);
      expect(taps, [how == 'a row goes' ? 'row 0' : 'B']);
    });
  }

  testWidgets('everything moved, to where no button was: no tap either, as it can have been meant for a note', (
    tester,
  ) async {
    await show(tester);
    await changes(tester, () => above = 400);
    await tester.pump(justNow);
    await changes(tester, () => above = 0);
    await tester.tapAt(of(tester, 'A'));
    expect(taps, isEmpty);
  });

  testWidgets('a row that moved to where no other was takes one: it is meant', (tester) async {
    await show(tester);
    await changes(tester, () => words = 300);
    await tester.pump(justNow);
    await changes(tester, () => words = 100);
    await tester.tapAt(of(tester, 'B'));
    expect(taps, ['B']);
  });

  testWidgets('what a person scrolls takes one at once; the end that comes up as the list gets shorter does not', (
    tester,
  ) async {
    await show(tester);
    await tester.drag(find.text('C'), const Offset(0, -150));
    await tester.pump();
    await tester.tapAt(of(tester, 'row 4'));
    expect(taps, ['row 4']);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.pump(justNow);
    final at = of(tester, 'row 15');
    await changes(tester, () => rows.removeRange(rows.length - 2, rows.length));
    await tester.tapAt(at);
    expect(taps, ['row 4']);
  });

  testWidgets("a screen reader's tap is of the button, wherever it was", (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    await changes(tester, () => words = 48);
    tester.semantics.tap(find.semantics.byLabel('B'));
    expect(taps, ['B']);
    semantics.dispose();
  });
}
