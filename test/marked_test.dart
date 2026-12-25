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
const markedSaid = "Look at what's marked first. Nothing was saved.";
const dayWrong = 'Choose the day.', valueWrong = "This can't be read as a number. Write it like 11.4.";

/// An answer to what was typed, under the [name].
void says(
  String name, {
  int status = 200,
  List<(int?, String, String)> problems = const [],
  String? picked,
  bool asks = false,
  String line = 'Hemoglobin A1c 6.5, no reference range',
  int? import,
  String? detail,
}) => recordedTyping[name] = {
  'status': status,
  'answer': {
    'problems': [
      for (final (row, field, said) in problems) {'row': row, 'field': field, 'said': said},
    ],
    'said': [
      if (problems.isEmpty) ...['Nov 18, 2026, 2 days ago', line],
    ],
    'flags': [
      if (problems.isEmpty) ...[null, null],
    ],
    'asks': [
      if (asks)
        {
          'id': 'no-unit:1',
          'said': asksUnit,
          'why': null,
          'must': true,
          'many': false,
          'options': [
            {'value': 'yes', 'said': yes, 'own': true},
            {'value': 'no', 'said': no, 'own': true},
          ],
          'picked': picked,
        },
    ],
    'already': null,
    'button': problems.isEmpty && import == null ? 'Save 1 result' : null,
    'can_save': problems.isEmpty && (!asks || picked != null),
    'mark': name,
    'import': import,
    'detail': ?detail,
  },
};

void main() {
  tearDown(() => recordedTyping.removeWhere((name, _) => name.startsWith('made.')));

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
      says('made.wrong', problems: [(0, 'value', valueWrong), (null, 'day', dayWrong)]);
      await openTyping(tester);
      await tester.toType('Lab results');
      typing.next['read'] = List.filled(9, 'made.wrong', growable: true);
      await tester.result('Hemoglobin A1c', '6,56,5');
      await tester.readBack();
      says('made.no', status: 409, detail: markedSaid, problems: [(0, 'value', valueWrong), (null, 'day', dayWrong)]);
      typing.next['save'] = ['made.no'];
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
      says('made.wrong', problems: [(0, 'value', valueWrong)]);
      await openTyping(tester);
      await tester.toType('Lab results');
      typing.next['read'] = List.filled(9, 'made.wrong', growable: true);
      await tester.result('Hemoglobin A1c', '6,56,5');
      await tester.on('Save'); // not read before: this has it read
      expect(find.text(valueWrong).hitTestable(), findsOneWidget);
      expect(read.last, valueWrong);
      semantics.dispose();
    });

    testWidgets("a visit's day, and that of a medication", (tester) async {
      final semantics = tester.ensureSemantics(), read = focused(tester);
      smallPhone(tester, text: 2);
      says('made.wrong', problems: [(null, 'day', dayWrong)]);
      await openTyping(tester);
      await tester.toType('A visit');
      typing.next['read'] = List.filled(9, 'made.wrong', growable: true);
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
      says('made.asked', asks: true);
      says('made.refused', asks: true, status: 409, detail: 'Answer the questions first.');
      await openTyping(tester);
      await tester.toType('Lab results');
      await tester.chooseDay('Day', 18);
      typing.next['read'] = List.filled(9, 'made.asked', growable: true);
      await tester.result('Hemoglobin A1c', '6,5');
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
      typing.next['save'] = ['made.refused'];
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

    for (final (answer, value, line) in [
      (yes, 'yes', 'Hemoglobin A1c 6.5 %, above 4–5.6'),
      (no, 'no', 'Hemoglobin A1c 6.5, no reference range'),
    ]) {
      testWidgets('$answer: that goes back, is read back, and is saved', (tester) async {
        await asked(tester);
        says('made.$value', asks: true, picked: value, line: line);
        says('made.saved', status: 201, line: line, import: 3);
        typing.next['read'] = List.filled(9, 'made.$value', growable: true);
        await tester.on(answer);
        expect((typing.all('read').last.body['answers'] as Map).values, [value]);
        expect(
          [there(line), picked(tester)],
          [
            true,
            [value],
          ],
        );
        await tester.readBack();
        typing.next['save'] = ['made.saved'];
        await tester.on('Save 1 result');
        expect((typing.all('save').single.body['answers'] as Map).values, [value]);
        expect([there('Saved'), there(line)], [true, true]);
      });
    }

    everyoneCanUse('the question', last: 'Cancel', show: asked);
  });

  testWidgets('the hint is the engine\'s, and says that it is the range', (tester) async {
    const hint = 'Range last time: 4–5.6 %, Lakeside Family Medicine Laboratory';
    recordedTyping['made.form'] = {
      ...recordedTyping['ben.form']!,
      'answer': {
        ...recordedTyping['ben.form']!['answer'] as Map,
        'yours': [
          {'name': 'Hemoglobin A1c', 'unit': '%', 'hint': hint},
        ],
      },
    };
    await openTyping(tester, book: 'made');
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
