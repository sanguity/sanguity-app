import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/engine/engine.dart';

import 'fake_channel.dart';
import 'fake_labs.dart' as labs_book;
import 'fake_meds.dart' as meds_book;
import 'fake_more.dart';
import 'fake_typing.dart';
import 'labs_app.dart' as labs;
import 'labs_app.dart' show Taps;
import 'meds_app.dart' as meds hide Taps;
import 'more_app.dart' as more show openMore;
import 'typing_app.dart' as typing hide Taps;
import 'ways.dart';

// A text of the records can have characters in it that nobody sees and that turn the letters after them round. What's drawn is
// the text as it's written, and what goes back to the engine is the text as it came.

/// Turns round what follows it.
const turn = '\u202e';

void main() {
  /// The recorded answer is another one for this test.
  void answers(Map<Object?, Object?> it, void Function(Map<Object?, Object?> answer) how) {
    final was = it['answer'];
    addTearDown(() => it['answer'] = was);
    final now = jsonDecode(jsonEncode(was)) as Map<Object?, Object?>;
    how(now);
    it['answer'] = now;
  }

  Future<Object?> asked(Object? answer) async {
    final channel = FakeChannel(), engine = Engine(channel);
    addTearDown(engine.close);
    channel.say({'event': 'ready', 'engine': 'abc'});
    final it = engine.get('/api/x');
    await pumpEventQueue();
    channel.answer(channel.sent.last.$1['id'], 200, answer);
    return it;
  }

  test('each of those characters goes, and every letter stays, right-to-left ones too', () async {
    for (final one in [0x61c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068, 0x2069]) {
      final it = String.fromCharCode(one);
      expect(await asked({'said': '${it}1$it.5$it'}), {'said': '1.5'}, reason: one.toRadixString(16));
    }
    const kept = {
      'said': ['زوي', 'זואי', 'a\u200bb', 'é 🌻 µg'],
      'n': 1.5,
      'none': null,
    };
    expect(await asked(kept), kept);
    expect(await asked('$turn!'), '!');
    expect(await asked(['$turn!']), ['!']);
  });

  test('what the app sends back is as it came', () async {
    const it = '${turn}ab';
    for (final same in <Map<String, Object?>>[
      {'id': it, 'key': it, 'ref': it, 'was': it, 'mark': it, 'next': it, 'page': it, 'password': it},
      {
        'asks': [
          {
            'id': it,
            'picked': [it],
            'options': [
              {'value': it},
            ],
          },
        ],
      },
      {
        'own': {
          'was': {'name': it},
          'fields': {'name': it},
        },
      },
      {
        'lines': [
          {
            'was': it,
            'times': [
              {'at': it, 'unit': it},
            ],
            'usual': {'unit': it},
          },
        ],
      },
      {
        'fields': [
          {
            'value': it,
            'labs': [
              {'name': it},
            ],
          },
          {
            'value': [
              {'lab': it, 'unit': it},
            ],
          },
        ],
      },
      {
        'yours': [
          {'name': it, 'unit': it},
        ],
      },
    ]) {
      expect(await asked(same), same);
    }
    // The same names where they're drawn
    expect(
      await asked({
        'rows': [
          {
            'value': it,
            'value2': {'said': it},
          },
        ],
        'groups': [
          {
            'labs': [
              {
                'name': it,
                'value': {'said': it, 'unit': it},
              },
            ],
          },
        ],
        'next': {'said': it},
        'page': {'title': it},
      }),
      {
        'rows': [
          {
            'value': 'ab',
            'value2': {'said': 'ab'},
          },
        ],
        'groups': [
          {
            'labs': [
              {
                'name': 'ab',
                'value': {'said': 'ab', 'unit': 'ab'},
              },
            ],
          },
        ],
        'next': {'said': 'ab'},
        'page': {'title': 'ab'},
      },
    );
  });

  test("a refusal's words too", () async {
    final channel = FakeChannel(), engine = Engine(channel);
    addTearDown(engine.close);
    channel.say({'event': 'ready', 'engine': 'abc'});
    final it = engine.get('/api/x');
    await pumpEventQueue();
    channel.answer(channel.sent.last.$1['id'], 409, {'detail': 'No$turn 1.5'});
    await expectLater(it, throwsA(isA<EngineRefused>().having((no) => no.said, 'said', 'No 1.5')));
  });

  testWidgets('a result in words is drawn as it was in the file, in Labs and on its page', (tester) async {
    const name = 'Later words (fictional)';
    void turned(Map<Object?, Object?> its) => (its['value'] as Map)
      ..['said'] = '${turn}1.5'
      ..['unit'] = '';
    answers(labs_book.recorded['odd.$name']!, turned);
    answers(labs_book.recorded['odd.all']!, (it) {
      for (final group in it['groups'] as List) {
        ((group as Map)['labs'] as List).cast<Map>().where((lab) => lab['name'] == name).forEach(turned);
      }
    });
    await labs.openLabs(tester, ['odd']);
    await tester.scrollTo(find.text(name));
    expect([lettersOf(tester), lettersOf(tester)], [contains('1.5'), isNot(contains('5.1'))]);
    await tester.openLab(name);
    expect([lettersOf(tester), lettersOf(tester)], [contains('1.5'), isNot(contains('5.1'))]);
  });

  testWidgets("a medication's name and its dose are drawn as they were in the file", (tester) async {
    const name = 'Fictipril ${turn}gm 01', dose = 'Take ${turn}01 tablets every day';
    final now = (meds_book.answered('ben.list')['now'] as List).cast<Map>().first;
    answers(meds_book.recorded['ben.list']!, (it) {
      ((it['now'] as List).first as Map)
        ..['name'] = name
        ..['under'] = dose;
    });
    answers(meds_book.recorded['ben.albuterol']!, (it) {
      it
        ..['name'] = name
        ..['dose_said'] = dose;
    });
    expect(now['name'], 'Albuterol inhaler');
    await meds.openMeds(tester, meds_book.bensMeds());
    await tester.scrollUntilVisible(
      find.textContaining('Fictipril'),
      100,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    void expectAsWritten() {
      final drawn = lettersOf(tester);
      expect(drawn, contains('Fictipril gm 01'));
      expect(drawn, contains('Take 01 tablets every day'));
      expect(drawn.where((it) => it.contains('10 mg') && it.contains('Fic') || it.contains('Take 10')), isEmpty);
    }

    expectAsWritten();
    await tester.ensureVisible(find.textContaining('Fictipril').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Fictipril').first);
    await tester.pumpAndSettle();
    expectAsWritten();
  });

  group('a form shows it as written, and sends it as it came where it was left alone:', () {
    testWidgets("a medication of the person's own", (tester) async {
      const name = 'Fictio${turn}namide';
      answers(recordedTyping['meds.page.1']!, (it) => ((it['own'] as Map)['fields'] as Map)['name'] = name);
      answers(meds_book.recorded['meds.page.1']!, (it) => ((it['own'] as Map)['fields'] as Map)['name'] = name);
      await typing.openTyping(tester, book: 'meds');
      typing.meds
        ..shows['GET medications'] = 'meds.list.1'
        ..has(page: 'meds.page.1', lines: 'meds.schedule.1');
      await tester.goes('Medicines');
      await tester.tapOn(find.text('Fictionamide 10 mg').last);
      await tester.on('Change');
      expect(typing.textOf(tester, 'Name'), 'Fictionamide');
      await tester.on('Cancel'); // nothing differs, so nothing is asked
      expect(typing.there('Change this medication'), isFalse);
      for (final (typed, sent) in [('Fictionamide', name), ('Fictionamide XR', 'Fictionamide XR')]) {
        await tester.on('Change');
        await tester.type('Strength', '5 mg');
        await tester.type('Name', typed);
        typing.typing.next['change'] = ['meds.changed.again'];
        await tester.on('Save');
        final body = typing.typing.all('change').last.body;
        expect([body['name'], body['strength']], [sent, '5 mg']);
        await tester.on('Cancel');
        await tester.on('Leave');
      }
    });

    testWidgets("the unit in a schedule's line", (tester) async {
      const unit = 'tab${turn}let';
      answers(meds_book.recorded['ben.metformin.schedule']!, (it) {
        for (final time in ((it['lines'] as List).first as Map)['times'] as List) {
          (time as Map)['unit'] = unit;
        }
      });
      final its = meds_book.bensMeds()..next.add(meds_book.FakeMeds.lost);
      await meds.openMeds(tester, its);
      await tester.tapOn(find.text('Metformin 500 mg').last);
      await tester.tapOn(meds.called('Change Metformin 500 mg: '));
      expect(find.widgetWithText(TextField, 'tablet'), findsNWidgets(2));
      await tester.enterText(find.widgetWithText(TextField, '1').first, '2');
      await tester.enterText(find.widgetWithText(TextField, 'tablet').last, 'pill');
      await tester.pumpAndSettle();
      await tester.tapOn(find.text('Save'));
      final times = ((its.changes.single.body as Map)['times'] as List).cast<Map>();
      expect([for (final time in times) (time['amount'], time['unit'])], [('2', unit), ('1', 'pill')]);
    });

    testWidgets("the person's name, and a lab chosen for a range of their own", (tester) async {
      final book = recordedMore['ben.profile']!;
      answers(book, (it) {
        for (final field in (it['fields'] as List).cast<Map>()) {
          if (field['key'] == 'name') field['value'] = 'B${turn}en';
          if (field['key'] == 'ranges') {
            field['labs'] = [
              {'name': 'Glu${turn}cose', 'unit': 'mg$turn/dL'},
            ];
          }
        }
      });
      final engine = await more.openMore(tester);
      await tester.tapOn(find.widgetWithText(ListTile, "Ben's profile"));
      final name = find.byType(TextField).first;
      expect(tester.widget<TextField>(name).controller!.text, 'Ben');
      await tester.enterText(name, 'Ben ');
      await tester.enterText(name, 'Ben');
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsNothing);
      await tester.tapOn(find.text('Add a range'));
      await tester.tapOn(find.text('Choose one of the labs in these records'));
      await tester.tapOn(find.text('Glucose'));
      expect(find.widgetWithText(TextField, 'Glucose'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'mg/dL'), findsOneWidget);
      engine.next.add('ben.range.set');
      await tester.tapOn(find.text('Save'));
      final range = ((engine.sent.single.$2 as Map)['value'] as List).single as Map;
      expect([range['lab'], range['unit']], ['Glu${turn}cose', 'mg$turn/dL']);
    });

    testWidgets('a lab and its unit, chosen for a result', (tester) async {
      answers(recordedTyping['ben.form']!, (it) {
        ((it['yours'] as List).first as Map)
          ..['name'] = 'Hemo${turn}globin'
          ..['unit'] = 'g$turn/dL';
      });
      await typing.openTyping(tester);
      await tester.toType('Lab results');
      await tester.type('Test', 'hemog');
      await tester.pumpAndSettle();
      await tester.tapOn(find.text('Hemoglobin'));
      expect(typing.textOf(tester, 'Test'), 'Hemoglobin');
      await tester.tapOn(find.widgetWithText(ChoiceChip, 'g/dL').first);
      expect(typing.textOf(tester, 'Unit'), 'g/dL');
      typing.typing.next['read'] = ['ben.one'];
      await tester.type('Result', '11.4');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final row = (typing.typing.all('read').last.body['rows']! as List).single as Map;
      expect([row['test'], row['unit']], ['Hemo${turn}globin', 'g$turn/dL']);
    });
  });
}

/// All that's drawn, each text by its letters as they stand from left to right, line by line.
List<String> lettersOf(WidgetTester tester) => [
  for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) _drawn(text),
];

String _drawn(RenderParagraph text) {
  final said = text.text.toPlainText(), at = <(double, double, String)>[];
  for (var i = 0; i < said.length; i++) {
    final boxes = text.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
    if (boxes.isEmpty || boxes.first.right - boxes.first.left <= 0) continue; // takes no room, so nobody sees it
    at.add((boxes.first.top, boxes.first.left, said[i]));
  }
  at.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return at.map((it) => it.$3).join().replaceAll('\u00a0', ' ');
}
