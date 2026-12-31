import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/meds/med_page.dart' show aboutSaid;

import 'fake_typing.dart';
import 'typing_app.dart';
import 'ways.dart';

// What pictures.dart shows of typing something in.

const _long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';

Future<void> _labs(WidgetTester tester, {String book = 'ben', List<String> names = const ['Ben']}) async {
  await openTyping(tester, book: book, names: names);
  await tester.toType('Lab results');
}

Future<void> _to(WidgetTester tester, Finder what, {double at = .1}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(what), alignment: at);
  await tester.pumpAndSettle();
}

Future<void> _down(WidgetTester tester) => _to(tester, find.text('Cancel'), at: 1);

/// The three results of one paper, as the engine was sent them.
Future<void> _three(WidgetTester tester) async {
  await _labs(tester);
  await tester.chooseDay('Day', 18);
  await tester.on('Time (optional)');
  await tester.tapOn(find.byTooltip('Switch to text input mode'));
  final fields = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
  await tester.enterText(fields.first, '8');
  await tester.enterText(fields.last, '30');
  await tester.tap(find.text('AM'));
  await tester.on('OK');
  await tester.type('Laboratory (optional)', 'Quest');
  await tester.result('Hemoglobin', '11.4', unit: 'g/dL', low: '11.7', high: '15.5');
  await tester.on('Add another result');
  await tester.result('Zinc', '80', unit: 'µg/dL', low: '60', high: '120', n: 2);
  await tester.on('Add another result');
  await tester.result('Quorvelin antibody', 'Negative', n: 3);
  await tester.readBack();
}

Future<void> _longNames(WidgetTester tester) async {
  final body = recordedTyping['long.one']!['body'] as Map, rows = (body['rows'] as List).cast<Map<String, dynamic>>();
  await _labs(tester, book: 'long', names: [_long, 'Ben']);
  await tester.chooseDay('Day', 18);
  await tester.type('Laboratory (optional)', body['lab'] as String);
  for (final (index, row) in rows.indexed) {
    if (index > 0) await tester.on('Add another result');
    await tester.result(
      row['test'] as String,
      row['value'] as String,
      unit: row['unit'] as String,
      low: row['low'] as String,
      high: row['high'] as String,
      n: index + 1,
    );
  }
  await tester.readBack();
}

Future<void> _visit(WidgetTester tester, {List<String> names = const ['Ben']}) async {
  final body = recordedTyping['ben.visit']!['body'] as Map;
  await openTyping(tester, names: names);
  await tester.toType('A visit');
  await tester.chooseDay('Day', 18);
  for (final (label, field) in [
    ('What it was for', 'title'),
    ('Who it was with', 'who'),
    ('Where', 'where'),
    ('Diagnosis', 'dx'),
    ('Note', 'note'),
  ]) {
    await tester.type(label, body[field] as String);
  }
  await tester.readBack();
}

Future<void> _med(WidgetTester tester, {List<String> names = const ['Ben']}) async {
  await openTyping(tester, book: 'meds', names: names);
  typing.saved = () => meds
    ..shows['GET medications'] = 'meds.list.1'
    ..has(page: 'meds.page.1', lines: 'meds.schedule.1');
  await tester.toType('A medication');
  await tester.type('Name', 'Fictionamide');
  await tester.type('Strength', '10 mg');
  await tester.type('Dose and instructions', '1 tablet in the morning');
  await tester.type('Prescribed by', 'Dr. Ada Quorvane');
}

/// The page of a medication of one's own, as it was after the step [n] of what was recorded.
Future<void> _own(WidgetTester tester, {int n = 1, List<String> names = const ['Ben']}) async {
  await openTyping(tester, book: 'meds', names: names);
  meds
    ..shows['GET medications'] = 'meds.list.$n'
    ..has(page: 'meds.page.$n', lines: 'meds.schedule.$n');
  await tester.goes('Medicines');
  await tester.on((recordedTyping['meds.page.$n']!['answer'] as Map)['name'] as String);
}

final typingPictures = <String, Future<void> Function(WidgetTester)>{
  'typing-opening': (tester) async {
    await openTyping(tester);
    typing.holds['form'] = Completer();
    await tester.tapOn(find.byTooltip('Add records'));
    await tester.tapOn(way('Type it in'));
    await tester.tap(find.text('Lab results'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  },
  'typing-add': (tester) async {
    await openTyping(tester, names: [_long]);
    await tester.tapOn(plus);
  },
  'typing-what': (tester) async {
    await openTyping(tester);
    await tester.tapOn(plus);
    await tester.on('Type it in');
  },
  'typing-labs': _labs,
  'typing-labs-found': (tester) async {
    await _labs(tester);
    await tester.type('Test', 'hem');
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.text('Result 1')));
    await tester.pumpAndSettle();
  },
  'typing-labs-hint': (tester) async {
    await _labs(tester);
    await tester.type('Test', 'hemog');
    await tester.pumpAndSettle();
    await tester.on('Hemoglobin');
    await _to(tester, find.text('Result 1'), at: 0);
  },
  'typing-labs-slip': (tester) async {
    await _labs(tester);
    await tester.hemoglobin(value: '1,250');
    await tester.readBack();
    await tester.on('Save');
  },
  'typing-labs-read': (tester) async {
    await _three(tester);
    await _down(tester);
  },
  'typing-labs-saved': (tester) async {
    await _three(tester);
    await tester.on('Save 3 results');
  },
  'typing-labs-undone': (tester) async {
    await _three(tester);
    await tester.on('Save 3 results');
    await tester.on('Undo');
  },
  'typing-labs-asks': (tester) async {
    await _labs(tester);
    await tester.chooseDay('Day', 18);
    await tester.result('Zinc', '12', unit: 'furlongs');
    await tester.readBack();
    await tester.on('Save 1 result');
    await _to(tester, find.text('What will be saved'), at: 0);
  },
  // A number without its unit; Save leads to the question
  'typing-labs-no-unit': (tester) async {
    await _labs(tester, book: 'unitless');
    await tester.chooseDay('Day', 18);
    await tester.result('a1c', '6,5');
    await tester.readBack();
    await tester.on('Save 1 result');
  },
  // The same of a test that was in two units
  'typing-labs-units': (tester) async {
    await _labs(tester, book: 'units');
    await tester.chooseDay('Day', 18);
    await tester.result('Neutrophils', '3.4');
    await tester.readBack();
    await _to(tester, find.text('What will be saved'), at: 0);
  },
  // Two results alike by a name that two tests have
  'typing-labs-alike': (tester) async {
    await _labs(tester, book: 'which');
    await tester.chooseDay('Day', 18);
    await tester.result('Creatinine', '1.1', unit: 'g/L');
    await tester.on('Add another result');
    await tester.result('Creatinine', '1.1', unit: 'g/L', n: 2);
    await tester.readBack();
    await _to(tester, find.text('What will be saved'), at: 0);
  },
  // One of two tests by a name was picked, and it's in another unit: Save leads up to that
  'typing-labs-other-unit': (tester) async {
    await _labs(tester, book: 'coded');
    await tester.chooseDay('Day', 18);
    await tester.result('Creatinine', '1.1', unit: 'g/L');
    await tester.readBack();
    await tester.on('Creatinine: 1.0 mg/dL, Feb 1, 2026');
    await tester.readBack();
    await tester.on('Save');
  },
  // No day was chosen: Save leads up to it
  'typing-labs-no-day': (tester) async {
    await _labs(tester, book: 'unitless');
    await tester.result('a1c', '6,5');
    await tester.readBack();
    await tester.on('Save');
  },
  'typing-labs-here': (tester) async {
    await _labs(tester);
    typing.next['read'] = [for (var i = 0; i < 9; i++) 'ben.here'];
    await tester.hemoglobin();
    await tester.readBack();
    await _to(tester, find.text('What will be saved'), at: 0);
  },
  'typing-labs-changed': (tester) async {
    await _labs(tester, book: 'turned');
    await tester.hemoglobin();
    await tester.readBack();
    typing.next['save'] = ['turned.one.changed'];
    await tester.on('Save 1 result');
  },
  'typing-long': (tester) async {
    await _longNames(tester);
    await _to(tester, find.text('Result 1'), at: 0);
  },
  'typing-long-read': (tester) async {
    await _longNames(tester);
    await _down(tester);
  },
  'typing-long-saved': (tester) async {
    await _longNames(tester);
    await tester.on('Save 2 results');
  },
  'typing-visit': (tester) async {
    await _visit(tester, names: [_long]);
    await _to(tester, find.text('Type in a visit'));
  },
  'typing-visit-read': (tester) async {
    await _visit(tester);
    await _down(tester);
  },
  'typing-med': (tester) async {
    await _med(tester, names: [_long]);
    await _to(tester, find.text('Add a medication'));
  },
  'typing-med-refused': (tester) async {
    await _med(tester);
    await tester.on('Save');
  },
  'typing-med-page': (tester) async {
    await _med(tester);
    await tester.chooseDay('Started', 2);
    await tester.on('Save');
  },
  'typing-own-page': (tester) => _own(tester, names: [_long]),
  'typing-own-asks': (tester) async {
    await _own(tester, n: 4);
    await tester.unfold(aboutSaid);
    await tester.tapOn(find.text('Remove').last);
  },
  'typing-own-stays': (tester) async {
    await _own(tester, n: 7);
    await tester.unfold(aboutSaid);
    await tester.tapOn(find.text('Remove').last);
  },
  'typing-own-change': (tester) async {
    await _own(tester, names: [_long]);
    await tester.on('Change');
  },
  // (next January by this computer's clock, as the app goes by the phone's)
  'typing-own-change-ends': (tester) async {
    await _own(tester);
    await tester.on('Change');
    await tester.on('Stopped');
    final types = find.byTooltip('Switch to input'), next = DateTime.now().year + 1;
    if (types.evaluate().isNotEmpty) await tester.tapOn(types);
    await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), '1/15/$next');
    await tester.tapOn(find.text('OK'));
    await _to(tester, find.text('Started'));
  },
  'typing-own-change-wrong': (tester) async {
    await _own(tester);
    await tester.on('Change');
    await tester.type('Strength', '5 mg');
    typing.next['change'] = ['meds.change.badstop'];
    await tester.on('Save');
  },
  'typing-own-removed': (tester) async {
    await _own(tester, n: 4);
    typing.saved = () => meds.shows['GET medications'] = 'meds.list.5';
    await tester.unfold(aboutSaid);
    await tester.tapOn(find.text('Remove').last);
    await tester.on('Remove');
  },
  'typing-med-unsure': (tester) async {
    await _med(tester);
    await tester.chooseDay('Started', 2);
    typing.next['med'] = [FakeTyping.lost];
    await tester.on('Save');
  },
  'typing-med-damaged': (tester) async {
    recordedTyping['damaged'] = {
      'status': 409,
      'answer': {
        'detail':
            "Some of Ben's records can't be read, so this medication may not be saved. Save what can be read, or bring back a "
            'backup.',
        'damaged': true,
      },
    };
    await _med(tester);
    await tester.chooseDay('Started', 2);
    typing.next['med'] = ['damaged'];
    await tester.on('Save');
  },
  'typing-labs-check': (tester) async {
    await _labs(tester);
    await tester.hemoglobin();
    await tester.on('Save');
  },
  'typing-labs-unread': (tester) async {
    await _labs(tester);
    await tester.hemoglobin();
    typing.next['read'] = [FakeTyping.lost];
    await tester.readBack();
    await _down(tester);
  },
  'typing-labs-remove': (tester) async {
    await _labs(tester);
    await tester.hemoglobin();
    await tester.on('Add another result');
    await tester.result('Zinc', '80', n: 2);
    await tester.tapOn(find.text('Remove').last);
  },
  'typing-meds-none': (tester) async {
    await openTyping(tester);
    await tester.goes('Medicines');
  },
  'typing-meds-one': (tester) async {
    await openTyping(tester);
    meds.shows['GET medications'] = 'meds.list.1';
    await tester.goes('Medicines');
  },
  'typing-gone': (tester) async {
    await openTyping(tester, names: [_long, 'Ben']);
    await tester.toType('Lab results');
    await tester.type('Test', 'Hemoglobin');
    await openAgain(tester);
    await tester.pumpAndSettle();
  },
};
