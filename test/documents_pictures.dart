import 'dart:async';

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
