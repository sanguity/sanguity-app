import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/typing.dart';

import 'fake_typing.dart';
import 'small_phone.dart';
import 'typing_app.dart';

void main() {
  final start = recordedTyping['meds.added']!['body'] as Map;

  /// The list has it once it's saved.
  Future<void> open(WidgetTester tester, {List<String> names = const ['Ben']}) async {
    await openTyping(tester, book: 'meds', names: names);
    typing.saved = () => meds
      ..shows['GET medications'] = 'meds.list.1'
      ..has(page: 'meds.page.1', lines: 'meds.schedule.1');
  }

  /// As the engine was sent it.
  Future<void> chooseStart(WidgetTester tester) => tester.chooseDay('Started', 2);

  Future<void> fill(WidgetTester tester) async {
    await tester.type('Name', start['name'] as String);
    await tester.type('Strength', start['strength'] as String);
    await tester.type('Dose and instructions', start['dose'] as String);
    await tester.type('Prescribed by', start['prescriber'] as String);
  }

  testWidgets("from Medications' own button: it's saved, and ends on its page, where its schedule can be set", (
    tester,
  ) async {
    await open(tester);
    await tester.on('Meds');
    await tester.on('Add a medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    expect(typing.all('med').single.body, start);
    expect(there('Your own entry'), isTrue);
    expect(there('Add a schedule'), isTrue);
    await tester.tapOn(find.byTooltip('Back'));
    expect(there('Taking now'), isTrue);
  });

  testWidgets('from "+" on another tab too', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    await tester.on('Save');
    expect(there('Your own entry'), isTrue);
  });

  testWidgets("what the engine won't take is said, and what was typed stays", (tester) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await tester.on('Save');
    expect(there('Give the date it started.'), isTrue);
    expect(textOf(tester, 'Name'), 'Fictionamide');
    await chooseStart(tester);
    await tester.on('Save');
    expect(there('Your own entry'), isTrue);
  });

  testWidgets('an answer that got lost: sent again with the same key it is one medication, and its page is found', (
    tester,
  ) async {
    await open(tester);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    typing.next['med'] = [FakeTyping.lost];
    await tester.on('Save');
    expect(there(unsureSaid), isTrue);
    await tester.on('Save');
    expect({for (final ask in typing.all('med')) ask.once}, hasLength(1));
    expect(there('Your own entry'), isTrue);
  });

  testWidgets("it stays the one's it was typed for, and goes to no page once it was left", (tester) async {
    await open(tester, names: ['Ben', 'Ada']);
    await tester.toType('A medication');
    await fill(tester);
    await chooseStart(tester);
    final slow = typing.holds['med'] = Completer();
    await tester.tapOn(find.text('Save'), settles: false);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Leave'));
    await tester.pump(const Duration(milliseconds: 300));
    slow.complete();
    await tester.pumpAndSettle();
    expect(there('Your own entry'), isFalse);
    expect(there('What you typed is saved.'), isTrue);
    expect(typing.all('med').single.profile, '1');
  });

  testWidgets('why it stopped is asked only where it did, and goes with it', (tester) async {
    await open(tester);
    await tester.toType('A medication');
    expect(there('Why it stopped'), isFalse);
    await tester.on('Stopped');
    await tester.on('OK');
    await tester.type('Why it stopped', 'It made me dizzy');
    await tester.on('No end date');
    expect(there('Why it stopped'), isFalse);
    typing.next['med'] = ['meds.nostart'];
    await tester.on('Save');
    expect([typing.all('med').single.body['stop'], typing.all('med').single.body['reason']], ['', '']);
  });

  everyoneCanUse(
    'the form for a medication',
    last: 'Cancel',
    show: (tester) async {
      await open(tester);
      await tester.toType('A medication');
      await fill(tester);
      await tester.on('Save');
    },
  );
  everyoneCanUse(
    'the sheet with what can be typed',
    last: 'A medication',
    show: (tester) async {
      await open(tester);
      await tester.tapOn(find.byTooltip('Add records'));
      await tester.on('Type it in');
    },
  );
}
