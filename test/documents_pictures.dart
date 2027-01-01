import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'documents_app.dart';
import 'fake_documents.dart';

// What pictures.dart shows of Documents.

Future<void> _one(WidgetTester tester, String book, String title, {double down = 0, void Function()? as}) async {
  await openDocuments(tester, [book], as: as);
  await tester.openOne(title);
  if (down > 0) await tester.down(down);
  await tester.drawn();
}

/// To where the first page is at the top.
Future<void> _toPages(WidgetTester tester) async {
  final page = find.textContaining(RegExp(r'^Page 1( |$)'));
  for (var i = 0; i < 30 && page.evaluate().isEmpty; i++) {
    await tester.down(250);
  }
  await Scrollable.ensureVisible(tester.element(page));
  await tester.drawn();
}

/// A made-up note that came as html.
const _note = '''
<html><head><style>p{margin:0}</style></head><body>
<div style="font-family: Arial"><h2>Visit note</h2>
<div><b>Reason:</b> tired for three weeks</div><div>BP 128/76, weight 70 kg, oxygen &ge;97&nbsp;%</div>
<h3>Results</h3>
<table><tr><th>Test</th><th>Before</th><th>Now</th><th>Range</th></tr>
<tr><td>Ferritin</td><td></td><td>9 &micro;g/L</td><td>15&ndash;150</td></tr>
<tr><td>White cells</td><td>6.1 &times; 10<sup>3</sup>/&micro;L</td><td>5.8 &times; 10<sup>3</sup>/&micro;L</td><td>4.0&ndash;10.5</td></tr></table>
<h3>Plan</h3>
<ol><li>Iron tablets <s>twice a day</s> once a day, with vitamin C<li>Vitamin B<sub>12</sub> again in May<li>Come back if it gets worse</ol>
<img src="x.png" alt="Signature"><div hidden>Template 7</div></div></body></html>''';

Future<void> _html(WidgetTester tester, {double down = 0}) async {
  const title = 'After-visit page';
  final folder = Directory.systemTemp.createTempSync('note');
  addTearDown(() => folder.deleteSync(recursive: true));
  await openDocuments(
    tester,
    ['clinic'],
    folder: folder.path,
    as: () => documents
      ..folder = folder.path
      ..files[documentOf('clinic', title)] = utf8.encode(_note),
  );
  await tester.openOne(title);
  await tester.drawn(40);
  if (down > 0) await tester.down(down);
}

final documentsPictures = <String, Future<void> Function(WidgetTester)>{
  'documents': (tester) => openDocuments(tester, ['ben']),
  'documents-found': (tester) async {
    await openDocuments(tester, ['clinic']);
    await tester.look('form');
  },
  'documents-nothing': (tester) async {
    await openDocuments(tester, ['clinic']);
    await tester.look('gravel');
  },
  'documents-none': (tester) => openDocuments(tester, ['none']),
  'documents-long': (tester) => openDocuments(tester, ['long']),
  'documents-one': (tester) => _one(tester, 'ben', 'After-visit letter'),
  'documents-opening': (tester) async {
    final title = 'After-visit letter', what = 'GET documents/${documentOf('ben', title)}';
    await openDocuments(tester, ['ben'], as: () => documents.holds[what] = Completer());
    while (find.text(title).evaluate().isEmpty) {
      await tester.drag(thePage, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  },
  'documents-text': (tester) => _one(tester, 'ben', 'Quorvane visit notes', down: 300),
  'documents-no': (tester) => _one(tester, 'clinic', 'After-visit page'),
  'documents-note': _html,
  'documents-note-down': (tester) => _html(tester, down: 520),
  'documents-note-far': (tester) => _html(tester, down: 1400),
  'documents-saved': (tester) async {
    await _one(tester, 'ben', 'Quorvane visit notes');
    final save = find.textContaining('Save a copy (');
    for (var i = 0; i < 9 && save.evaluate().isEmpty; i++) {
      await tester.down(200);
    }
    await tester.tapThe(save);
  },
  'documents-long-one': (tester) =>
      _one(tester, 'long', (answeredDocument('long.list')['rows'] as List).cast<Map>().first['title'] as String),
  'documents-pages': (tester) async {
    await _one(tester, 'ben', 'After-visit letter');
    await _toPages(tester);
  },
  'documents-larger': (tester) async {
    await _one(tester, 'ben', 'After-visit letter');
    await _toPages(tester);
    await tester.tapThe(find.byTooltip('Make page 1 larger'));
  },
  'documents-larger-below': (tester) async {
    await _one(tester, 'ben', 'After-visit letter');
    await _toPages(tester);
    await tester.tapThe(find.byTooltip('Make page 1 larger'));
    await tester.down(300);
  },
  'documents-busy': (tester) async {
    await _one(
      tester,
      'ben',
      'After-visit letter',
      as: () => documents.page = (_, n, width) => n == 1 ? refusedAs('clinic.page.reading') : (200, pagePng(width)),
    );
    await _toPages(tester);
  },
  'documents-counting': (tester) async {
    await _one(
      tester,
      'clinic',
      'Letter from Dr. Ana Pérez',
      as: () => documents.now(
        'GET documents/${documentOf('clinic', 'Letter from Dr. Ana Pérez')}/pages',
        'clinic.count.busy',
      ),
    );
    await _toPages(tester);
    await tester.down(300);
  },
};
