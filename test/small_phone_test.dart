import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/page.dart';

import 'small_phone.dart';

/// The check every screen has to pass has to see what's wrong.
void main() {
  Widget button(double width, double height) => Align(
    alignment: Alignment.topLeft,
    child: Material(
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: () {},
        child: SizedBox(width: width, height: height, child: const Text('X')),
      ),
    ),
  );
  Widget page(List<Widget> children) => Scaffold(
    body: SafeArea(child: PageBody(children: children)),
  );

  final small = <String, Widget>{
    'in a clip of its own': Scaffold(
      body: Padding(padding: const EdgeInsets.all(50), child: button(30, 30)),
    ),
    'in a clip of its own on a page': page([const Text('Above'), button(30, 30)]),
    'at the top of a card': page([
      const Text('Above'),
      Group(
        padding: EdgeInsets.zero,
        child: Align(
          alignment: Alignment.topLeft,
          child: InkWell(
            onTap: () {},
            child: const SizedBox(width: 30, height: 30, child: Text('X')),
          ),
        ),
      ),
    ]),
    "at the screen's edge": Scaffold(body: button(360, 30)),
    'far down a page': page([const Text('Above'), const SizedBox(height: 2000), button(30, 30), const Text('Below')]),
  };
  for (final MapEntry(key: where, value: screen) in small.entries) {
    testWidgets('a button that is too small is seen, $where', (tester) async {
      smallPhone(tester);
      await tester.pumpWidget(alone(screen));
      await expectLater(
        everyoneCanUseIt(tester, last: 'X'),
        throwsA(isA<TestFailure>().having((it) => '$it', 'said', contains('Too small to tap'))),
      );
    });
  }

  testWidgets('big ones pass, also half scrolled away', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(
      alone(page([for (var i = 0; i < 30; i++) FilledButton(onPressed: () {}, child: Text('Button $i'))])),
    );
    await everyoneCanUseIt(tester, last: 'Button 15');
  });
}
