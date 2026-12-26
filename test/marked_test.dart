import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/screens/adding/asks.dart';

import 'fake_typing.dart';
import 'small_phone.dart';
import 'typing_app.dart';

// What's marked on a form: Save leads to the first of it, for the eye and for a screen reader; and a result without its unit.

const asksUnit = 'Last time Hemoglobin A1c was in %. Is this one too?', yes = 'Yes, in %', no = 'No unit';
final _wrong = recordedTyping['unitless.wrong.noday.refused']!['answer'] as Map;
final markedSaid = _wrong['detail'] as String;
String _problem(String field) =>
    (_wrong['problems'] as List).firstWhere((it) => (it as Map)['field'] == field)['said'] as String;
final dayWrong = _problem('day'), valueWrong = _problem('value');

/// What the engine reads back of the result, as it says it under this [name].
String line(String name) => ((recordedTyping['unitless.$name']!['answer'] as Map)['said'] as List)[1] as String;

void main() {
  /// Where a screen reader's focus was put, each time, by what's there.
  List<String> focused(WidgetTester tester) {
    final all = <String>[];
    String at(int id) {
      String? found;
      bool look(SemanticsNode node) {
        if (node.id == id) found = node.getSemanticsData().label;
        node.visitChildren(look);
        return true;
      }

      look(tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
      return found ?? 'nothing there';
    }

    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
      message,
    ) async {
      if (message case {'type': 'focus', 'nodeId': final int id}) all.add(at(id));
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility,
        null,
      ),
    );
    return all;
  }

  group('Save, with large letters on a small phone, leads to the first thing that is marked:', () {
    testWidgets('the day, though what is wrong further down was found first', (tester) async {
      final semantics = tester.ensureSemantics(), read = focused(tester);
      smallPhone(tester, text: 2);
      await openTyping(tester, book: 'unitless');
      await tester.toType('Lab results');
      await tester.result('a1c', '6,56,5');
      await tester.readBack();
      await tester.on('Save');
      expect(there(markedSaid), isTrue);
      expect(find.text(dayWrong).hitTestable(), findsOneWidget);
      expect(read.last, dayWrong);
      expect(tester.testTextInput.isVisible, isFalse);
      semantics.dispose();
    });

    testWidgets('a field', (tester) async {
      final semantics = tester.ensureSemantics(), read = focused(tester);
      smallPhone(tester, text: 2);
      await openTyping(tester, book: 'unitless');
      await tester.toType('Lab results');
      await tester.chooseDay('Day', 18);
      await tester.result('a1c', '6,56,5');
      await tester.on('Save'); // not read before: this has it read
      expect(find.text(valueWrong).hitTestable(), findsOneWidget);
      expect(read.last, valueWrong);
      semantics.dispose();
    });

    testWidgets("a visit's day, and that of a medication", (tester) async {
      final semantics = tester.ensureSemantics(), read = focused(tester);
      smallPhone(tester, text: 2);
      await openTyping(tester, book: 'unitless');
      await tester.toType('A visit');
      await tester.type('Note', 'Checkup');
      await tester.on('Save');
      expect(find.text(dayWrong).hitTestable(), findsOneWidget);
      expect(read, [dayWrong]);

      await openTyping(tester);
      await tester.toType('A medication');
      await tester.type('Name', 'Fictionamide');
      typing.next['med'] = ['meds.nostart'];
      await tester.on('Save');
      final said = (recordedTyping['meds.nostart']!['answer'] as Map)['detail'] as String;
      expect(find.text(said).hitTestable(), findsOneWidget);
      expect(read.last, said);
      semantics.dispose();
    });
  });

  group('a result without its unit, of a test that had one last time:', () {
    Future<void> asked(WidgetTester tester) async {
      await openTyping(tester, book: 'unitless');
      await tester.toType('Lab results');
      await tester.chooseDay('Day', 18);
      await tester.result('a1c', '6,5');
      await tester.readBack();
      expect(there(asksUnit), isTrue);
    }

    List<String?> picked(WidgetTester tester) => [
      for (final group in tester.widgetList<RadioGroup<String>>(
        find.descendant(of: find.byType(AskCard), matching: find.byType(RadioGroup<String>)),
      ))
        group.groupValue,
    ];

    testWidgets('it is asked, with nothing picked; Save leads to the question and saves nothing', (tester) async {
      final semantics = tester.ensureSemantics(), read = focused(tester);
      smallPhone(tester, text: 2);
      await asked(tester);
      expect([there(asksUnit), there(yes), there(no), there('Answer this first')], everyElement(isTrue));
      expect(picked(tester), [null]);
      await tester.on('Save 1 result');
      expect(
        [there('Saved'), picked(tester)],
        [
          false,
          [null],
        ],
      );
      expect(find.text(asksUnit).hitTestable(), findsOneWidget);
      expect(read.last, asksUnit);
      semantics.dispose();
    });

    for (final (answer, value) in [(yes, 'yes'), (no, 'no')]) {
      testWidgets('$answer: that goes back, is read back, and is saved', (tester) async {
        await asked(tester);
        await tester.on(answer);
        expect((typing.all('read').last.body['answers'] as Map).values, [value]);
        expect(
          [there(line(value)), picked(tester)],
          [
            true,
            [value],
          ],
        );
        await tester.readBack();
        await tester.on('Save 1 result');
        expect((typing.all('save').single.body['answers'] as Map).values, [value]);
        expect([there('Saved'), there(line(value))], [true, true]);
        expect(line(value).endsWith('It starts another chart of this lab.'), value == 'no');
      });
    }

    testWidgets('of a test in two units: which one, and nothing more is asked', (tester) async {
      await openTyping(tester, book: 'units');
      await tester.toType('Lab results');
      await tester.chooseDay('Day', 18);
      await tester.result('Neutrophils', '3.4');
      await tester.readBack();
      const all = ['You have Neutrophils in K/µL and in %. Which unit is it in?', 'In K/µL', 'In %', no];
      expect([for (final said in all) there(said)], everyElement(isTrue));
      expect(picked(tester), [null]);
      await tester.on('In K/µL');
      await tester.readBack();
      expect(there('Neutrophils (K/uL) 3.4 K/µL, no reference range'), isTrue);
      expect([find.byType(AskCard).evaluate().length, tester.takes('Save 1 result')], [1, true]);
      await tester.on('In %');
      await tester.readBack();
      expect([find.byType(AskCard).evaluate().length, tester.takes('Save 1 result')], [1, true]);
    });

    everyoneCanUse('the question', last: 'Cancel', show: asked);

    group('of two tests by one name:', () {
      String saidOf(String name) => ((recordedTyping[name]!['answer'] as Map)['said'] as List)[1] as String;
      String wrongOf(String name) =>
          (((recordedTyping[name]!['answer'] as Map)['problems'] as List).single as Map)['said'] as String;
      Future<void> types(WidgetTester tester, {bool twice = false, String book = 'which'}) async {
        await openTyping(tester, book: book);
        await tester.toType('Lab results');
        await tester.chooseDay('Day', 18);
        await tester.result('Creatinine', '1.1', unit: 'g/L');
        if (twice) {
          await tester.on('Add another result');
          await tester.result('Creatinine', '1.1', unit: 'g/L', n: 2);
        }
        await tester.readBack();
      }

      testWidgets('which one it is, and it is read back as that', (tester) async {
        await types(tester);
        expect(there('You have more than one lab called “Creatinine”. Which one is it?'), isTrue);
        for (final (n, said) in ['Creatinine: 1.0 mg/dL, Feb 1, 2026', 'Creatinine: 1.4 g/L, Mar 2, 2026'].indexed) {
          await tester.on(said);
          await tester.readBack();
          expect([there(saidOf('which.one.$n')), tester.takes('Save 1 result')], [true, true]);
        }
      });

      testWidgets('two alike: the way out is said at the second, also once one is picked', (tester) async {
        await types(tester, twice: true);
        expect(there(wrongOf('which.alike')), isTrue);
        await tester.on('Creatinine: 1.4 g/L, Mar 2, 2026');
        await tester.readBack();
        expect([there(wrongOf('which.alike.picked')), there(wrongOf('which.alike'))], [true, false]);
      });

      testWidgets('one that is in another unit: Save leads to the unit, and the other one can be picked', (
        tester,
      ) async {
        await types(tester, book: 'coded');
        await tester.on('Creatinine: 1.0 mg/dL, Feb 1, 2026');
        await tester.readBack();
        smallPhone(tester, text: 2);
        await tester.on('Save');
        expect(field('Unit').hitTestable(), findsOneWidget);
        expect([wrongAt(tester, 'Unit'), there('Saved')], [wrongOf('coded.one.0'), false]);
        await tester.on('Creatinine: 1.4 g/L, Mar 2, 2026');
        await tester.readBack();
        expect(tester.takes('Save 1 result'), isTrue);
      });

      testWidgets('two charts of one test in one unit: which one', (tester) async {
        await openTyping(tester, book: 'twocharts');
        await tester.toType('Lab results');
        await tester.chooseDay('Day', 18);
        await tester.result('Lipoprotein (a)', '52', unit: 'nmol/L');
        await tester.readBack();
        expect(there('You have more than one lab called “Lipoprotein (a)”. Which one is it?'), isTrue);
        for (final (n, said) in ['Lipoprotein (a) (nmol/L)', 'Lipoprotein (a)'].indexed) {
          await tester.on('$said: 9 nmol/L, Feb 1, 2026');
          await tester.readBack();
          expect([there(saidOf('twocharts.one.$n')), tester.takes('Save 1 result')], [true, true]);
        }
      });

      everyoneCanUse('two alike', last: 'Cancel', show: (tester) => types(tester, twice: true));
    });
  });

  testWidgets('the hint is the engine\'s, and says that it is the range', (tester) async {
    const hint = 'Range last time: 4–5.6 %';
    await openTyping(tester, book: 'unitless');
    await tester.toType('Lab results');
    await tester.type('Test', 'a1c');
    await tester.pumpAndSettle();
    expect(there(hint), isTrue); // below the suggestion
    await tester.on('Hemoglobin A1c');
    expect(there(hint), isTrue);
    expect([textOf(tester, 'Low end'), textOf(tester, 'Unit')], ['', '']);
  });

  testWidgets('what "Route" is stands below it, until something is wrong with it', (tester) async {
    await openTyping(tester);
    await tester.toType('A medication');
    expect(
      find.descendant(of: field('Route'), matching: find.text('How it\'s taken, like “by mouth”')),
      findsOneWidget,
    );
  });
}
