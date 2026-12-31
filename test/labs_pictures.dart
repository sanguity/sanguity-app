import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/labs/chart.dart';

import 'fake_labs.dart';
import 'labs_app.dart';

// What pictures.dart shows of Labs.

Future<void> lab(WidgetTester tester, String book, String name) async {
  await openLabs(tester, [book]);
  await tester.openLab(name);
}

Future<void> touch(WidgetTester tester) async {
  final chart = find.byKey(const ValueKey('chart'));
  await tester.ensureVisible(find.byType(LabChart));
  await tester.pumpAndSettle();
  await tester.tapAt(tester.getTopLeft(chart) + tester.getSize(chart).center(const Offset(60, -20)));
  await tester.pumpAndSettle();
}

final labsPictures = <String, Future<void> Function(WidgetTester)>{
  'labs': (tester) => openLabs(tester, ['ben']),
  'labs-more': (tester) async {
    await openLabs(tester, ['ben']);
    await tester.drag(theList, const Offset(0, -420));
    await tester.pumpAndSettle();
  },
  'labs-outside': (tester) async {
    await openLabs(tester, ['ben']);
    await tester.tapOn(find.text('Outside range 3'));
  },
  'labs-nothing-new': (tester) async {
    await openLabs(tester, ['fine']);
    await tester.tapOn(find.text('New 0'));
  },
  'labs-odd': (tester) => openLabs(tester, ['odd']),
  'labs-long': (tester) => openLabs(tester, ['long']),
  'labs-none': (tester) => openLabs(tester, ['none']),
  'labs-error': (tester) =>
      openLabs(tester, ['ben'], as: () => labs.fails['labs?show=all'] = (500, {'detail': 'It went wrong.'})),
  'lab': (tester) => lab(tester, 'ben', 'Hemoglobin'),
  'lab-touched': (tester) async {
    await lab(tester, 'ben', 'Hemoglobin');
    await touch(tester);
  },
  'lab-about': (tester) async {
    await lab(tester, 'ben', 'Hemoglobin');
    await tester.scrollTo(find.text('What is this test?'));
    await tester.tapOn(find.text('What is this test?'));
    await tester.scrollTo(find.text('Read more at MedlinePlus'));
    await tester.tapOn(find.text('Read more at MedlinePlus'));
  },
  'lab-results': (tester) async {
    await lab(tester, 'ben', 'Hemoglobin');
    await tester.scrollTo(find.text('What is this test?'));
  },
  'lab-fold': (tester) async {
    await lab(tester, 'ben', 'Hemoglobin');
    await tester.scrollTo(find.text('What is this test?'));
    await tester.tapOn(find.text('What is this test?'));
  },
  'lab-end': (tester) async {
    await lab(tester, 'ben', 'Hemoglobin');
    await tester.scrollTo(find.text('Your own ranges'));
  },
  // Two at one time that are both flagged; with a long name and large text the other one is right under the first
  for (final (name, its) in [
    ('lab-tie-flagged', 'Tie (fictional)'),
    ('lab-tie-tight', 'Bartholomewin antibodies, ' * 5),
  ])
    name: (tester) async {
      final page = jsonDecode(jsonEncode(answered('odd.Tie (fictional)'))) as Map;
      page['name'] = its;
      ((page['also'] as List).single as Map)
        ..['flag'] = 'high'
        ..['flag_said'] = 'High';
      await openLabs(tester, ['odd'], as: () => labs.fails['labs/'] = (200, page));
      await tester.openLab('Tie (fictional)');
    },
  for (final (name, book, its) in [
    ('beside', 'odd', 'Number, words (fictional)'),
    ('beside-flagged', 'odd', 'Flagged words, number (fictional)'),
    ('tie', 'odd', 'Tie (fictional)'),
    ('no-range', 'odd', 'No range (fictional)'),
    ('words', 'odd', 'Virus antibody (fictional)'),
    ('ahead', 'odd', 'Ahead (fictional)'),
    ('two-ranges', 'chart', 'Two ranges'),
    ('three-flags', 'chart', 'Three flags'),
    ('many', 'chart', 'Many'),
    ('one', 'chart', 'One'),
    ('one-day', 'chart', 'One day'),
    ('flat', 'chart', 'Flat'),
    ('long', 'long', rowsOf('long.all').first['name']! as String),
  ])
    'lab-$name': (tester) => lab(tester, book, its),
};
