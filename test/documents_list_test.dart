import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import 'documents_app.dart';
import 'fake_asker.dart';
import 'fake_documents.dart';
import 'fake_world.dart';
import 'labs_app.dart' show labsForEveryone;

void main() {
  Finder chip(String said) => find.widgetWithText(ChoiceChip, said);
  final list = find.text('Consent form');

  testWidgets('newest first, each with the line under it and its day; the kinds with their counts', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1200, 3600); // all of it
    addTearDown(tester.view.reset);
    await openDocuments(tester, ['clinic']);
    for (final said in ['All', 'Letter 1', 'Report 1', 'Referral 1', 'Other 3']) {
      expect(chip(said), findsOneWidget, reason: said);
    }
    final titles = [for (final row in answeredDocument('clinic.list')['rows'] as List) (row as Map)['title'] as String];
    final ys = [for (final title in titles) tester.getTopLeft(find.text(title)).dy];
    expect(ys, [...ys]..sort());
    expect(find.semantics.byLabel('Consent form\nOther, 3 pages\nWednesday, April 1, 2026'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('one kind, with a word looked for, and all of it again', (tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    addTearDown(tester.view.reset);
    await openDocuments(tester, ['clinic']);
    await tester.look(' form ');
    expect([there('Consent form'), there('A form to fill in'), there('MRI of the knee')], [true, true, false]);
    expect([chip('Letter 0'), chip('Other 2')], everyElement(findsOneWidget));
    await tester.tapThe(chip('Letter 0'));
    expect(documents.asked.last, 'GET documents?q=form&kind=letter');
    expect(there("Nothing matches “form” with these filters. The words in 1 document haven't been read yet."), isTrue);
    await tester.tapThe(find.text('Show all'));
    expect([there('MRI of the knee'), there('form')], [true, false]);
    await tester.tapThe(chip('Referral 1'));
    expect([there('MRI of the knee'), list.evaluate()], [true, isEmpty]);
  });

  testWidgets('while it looks for other words, nothing found for the ones before, and no count of theirs', (
    tester,
  ) async {
    await openDocuments(tester, ['clinic']);
    final held = documents.holds['GET documents?q=form'] = Completer();
    await tester.enterText(find.byType(TextField), 'form');
    await tester.pump();
    expect([list.evaluate(), chip('Other').evaluate().length, chip('Other 3').evaluate()], [isEmpty, 1, isEmpty]);
    expect(documents.times('GET documents?q=form'), 0);
    await tester.pump(const Duration(milliseconds: 301));
    expect(documents.times('GET documents?q=form'), 1);
    held.complete();
    await tester.pumpAndSettle();
    expect([list.evaluate().length, chip('Other 2').evaluate().length], [1, 1]);
    await tester.tapThe(find.byTooltip('Clear search'));
    expect([there('MRI of the knee'), chip('Other 3').evaluate().length], [true, 1]);
  });

  testWidgets('more come as one scrolls, each page once', (tester) async {
    await openDocuments(tester, ['many']);
    expect(documents.asked.where((ask) => ask.startsWith('GET documents')), hasLength(1));
    for (var i = 0; i < 200 && !there('Note 249'); i++) {
      await tester.drag(thePage, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    final asked = documents.asked.where((ask) => ask.startsWith('GET documents'));
    expect([asked.length, asked.toSet().length], [3, 3]);
    final last = (answeredDocument('many.list.3')['rows'] as List).last as Map;
    for (var i = 0; i < 20 && !there(last['title'] as String); i++) {
      await tester.drag(thePage, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(there(last['title'] as String), isTrue);
  });

  testWidgets('none: what the engine says of it, whole, and nothing to search', (tester) async {
    await openDocuments(tester, ['none']);
    expect(there('No documents yet. Letters, scans and reports that come with your records show here.'), isTrue);
    expect([find.byType(TextField), find.byType(ChoiceChip), find.text('Show all')], everyElement(findsNothing));
    await tester.tap(find.text('Add records'));
    await tester.pumpAndSettle();
    expect(there("Add to Ben's records"), isTrue);
    await tester.tap(find.text('Type it in'));
    await tester.pumpAndSettle();
    expect(there('A medication'), isTrue);
  });

  testWidgets('a list that went wrong is tried again', (tester) async {
    await openDocuments(tester, ['ben'], as: () => documents.shows.remove('1 GET documents'));
    documents.now('GET documents', 'ben.list');
    await tester.tapThe(find.text('Try again'));
    expect(there('After-visit letter'), isTrue);
  });

  testWidgets('an icon this version has no picture of: the app says it went wrong, not a guess', (tester) async {
    recordedDocuments['icon'] = {
      'status': 200,
      'answer': {
        ...answeredDocument('ada.list'),
        'rows': [
          {...(answeredDocument('ada.list')['rows'] as List).single as Map, 'icon': 'no-such-icon'},
        ],
      },
    };
    await openDocuments(tester, ['ada'], as: () => documents.now('GET documents', 'icon'));
    expect(find.textContaining('Something went wrong inside the app'), findsOneWidget);
  });

  testWidgets('what was searched for goes with the lock; a short way away it stays', (tester) async {
    await openDocuments(tester, ['clinic']);
    await tester.look('form');
    await appIs(AppLifecycleState.paused);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect([there('form'), there('MRI of the knee')], [true, false]);
    await tester.locks();
    expect(find.text('form', skipOffstage: false), findsNothing);
    final before = documents.asked.length;
    await tester.unlocks();
    expect([there('form'), there('MRI of the knee')], [false, true]);
    expect(documents.asked.skip(before), isNot(contains('GET documents?q=form')));
  });

  testWidgets('locked before the search was sent: it never is', (tester) async {
    await openDocuments(tester, ['clinic']);
    await tester.enterText(find.byType(TextField), 'form');
    await tester.locks();
    await tester.unlocks();
    expect(documents.times('GET documents?q=form'), 0);
  });

  testWidgets("another person's: only theirs", (tester) async {
    await openDocuments(tester, ['clinic', 'ada']);
    await tester.look('form');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ben').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ada').last);
    await tester.pumpAndSettle();
    await tester.tapThe(find.text('Documents'));
    expect([there("Ada's own letter"), there('Consent form'), there('form')], [true, false, false]);
  });

  testWidgets('how many documents are still being read, until none is', (tester) async {
    await openDocuments(tester, ['clinic'], on: World()..scans.words = 'words.two');
    const said = 'Reading the words in 2 documents';
    expect(there(said), isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect([there(said), world.scans.asked], [true, 2]);
    world.scans.words = 'words.read';
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(there(said), isFalse);
    await tester.pump(const Duration(minutes: 1));
    expect(world.scans.asked, 3); // it isn't asked for ever
  });

  testWidgets('while it is locked nobody asks how many are still being read', (tester) async {
    await openDocuments(tester, ['clinic'], on: World()..scans.words = 'words.two');
    await tester.locks();
    await tester.pump(const Duration(seconds: 6));
    final before = world.scans.asked;
    await tester.pump(const Duration(minutes: 1));
    expect(world.scans.asked, before);
    await tester.unlocks();
    expect(world.scans.asked, before + 1);
  });

  labsForEveryone('Documents', has: 'A form to fill in', show: (tester) => openDocuments(tester, ['clinic']));
  labsForEveryone(
    'long names',
    has: (answeredDocument('long.list')['rows'] as List).cast<Map>().last['title'] as String,
    show: (tester) => openDocuments(tester, ['long']),
  );
  labsForEveryone(
    'nothing found',
    has: 'Show all',
    show: (tester) async {
      await openDocuments(tester, ['clinic']);
      await tester.look('gravel');
    },
  );
}
