import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/hospital/whose_page.dart';

import 'hospital_app.dart';
import 'small_phone.dart';

const maya = Profile(1, 'Maya'), ben = Profile(2, 'Ben');

void main() {
  late List<Object?> said;
  late Completer<String?> answer;

  Future<void> show(
    WidgetTester tester, {
    String name = 'Ben Fairweather',
    DateTime? born,
    Profile? same,
    List<Profile> people = const [maya],
    bool reads = true,
  }) async {
    said = [];
    answer = Completer();
    await tester.pumpWidget(
      alone(
        WhosePage(
          hospital: willowbrook,
          name: name,
          born: born,
          people: people,
          same: same,
          add: () {
            said.add('new');
            return answer.future;
          },
          choose: said.add,
          leave: () => said.add(null),
        ),
      ),
    );
    if (reads) await tester.pump(justNow);
    await tester.pumpAndSettle();
  }

  bool there(String text) => find.text(text).evaluate().isNotEmpty;
  double top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

  testWidgets('whose they are as the hospital has it, and a new person comes first', (tester) async {
    await show(tester, born: DateTime(2015, 3, 3));
    for (final text in ['Whose records are these?', 'Ben Fairweather', 'Born Mar 3, 2015', 'From Willowbrook Health']) {
      expect(there(text), isTrue, reason: text);
    }
    expect(top(tester, 'Add Ben as a new person'), lessThan(top(tester, "Add to Maya's records")));
    await tester.tap(find.text("Add to Maya's records"));
    await tester.tap(find.text("Don't add"));
    expect(said, [maya, null]);
  });

  testWidgets('somebody of that name and birth date who is here already comes before a new one', (tester) async {
    await show(tester, people: [maya, ben], same: ben);
    expect(top(tester, "Add to Ben's records"), lessThan(top(tester, 'Add Ben as a new person')));
    expect(there("Add to Maya's records"), isTrue);
    await tester.tap(find.text("Add to Ben's records"));
    expect(said, [ben]);
  });

  testWidgets('two of one name are told apart by nothing but the question', (tester) async {
    await show(tester, people: [ben]);
    expect(there("The hospital didn't say when they were born."), isTrue);
    expect(top(tester, 'Add Ben as a new person'), lessThan(top(tester, "Add to Ben's records")));
  });

  testWidgets('a hospital that gives no name', (tester) async {
    await show(tester, name: '', born: DateTime(2015, 3, 3));
    expect([there("The hospital didn't say their name."), there('Add a new person')], [true, true]);
  });

  testWidgets('why a new person was not taken is said, and nothing else is taken meanwhile', (tester) async {
    await show(tester);
    await tester.tap(find.text('Add Ben as a new person'));
    await tester.tap(find.text('Add Ben as a new person'));
    await tester.pump();
    await tester.tap(find.text("Add to Maya's records"), warnIfMissed: false);
    expect(said, ['new']);
    answer.complete('There is a Ben already.');
    await tester.pumpAndSettle();
    expect(there('There is a Ben already.'), isTrue);
    await tester.tap(find.text("Add to Maya's records"));
    expect(said, ['new', maya]);
  });

  testWidgets('a tap meant for what was there before it is no answer', (tester) async {
    await show(tester, reads: false);
    await tester.tap(find.text('Add Ben as a new person'), warnIfMissed: false);
    expect(said, isEmpty);
    await tester.pump(justNow);
  });

  everyoneCanUse(
    'whose records',
    last: "Don't add",
    show: (tester) => show(
      tester,
      name: 'Bartholomew Wolfeschlegelsteinhausen',
      born: DateTime(2015, 3, 3),
      people: [maya, ben],
      same: ben,
    ),
  );
}
