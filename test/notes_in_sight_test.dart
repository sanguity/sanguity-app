import 'dart:async';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'adding_app.dart' as app;
import 'fake_adding.dart' as adding;
import 'fake_records.dart';
import 'small_phone.dart';
import 'timeline_app.dart';
import 'ways.dart';

/// [said], the first there is of what's told, is in sight to its last line.
void expectWhole(WidgetTester tester, String said) {
  final text = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.textContaining(said), matching: find.byType(RichText)),
  );
  final of = text.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: said.length));
  final room = tester.getRect(
    find.ancestor(of: find.textContaining(said), matching: find.byType(SingleChildScrollView)).first,
  );
  expect(text.localToGlobal(Offset(0, of.last.bottom)).dy, lessThanOrEqualTo(room.bottom));
}

/// With the letters a phone has, as it's about what has room.
void main() {
  setUpAll(realLetters);
  final visit = idOf('clinic.list', 'Office visit');

  // The page is gone, so that word and the way back are all there is of it
  const upright = Size(360, 640), onItsSide = Size(640, 360);
  for (final (size, text, letters, keyboard) in [
    (upright, 2.0, 74, 0.0),
    (upright, 1.0, 224, 0.0),
    (upright, 2.0, 12, 300.0),
    (onItsSide, 1.0, 12, 0.0),
    (onItsSide, 2.0, 12, 0.0),
    (onItsSide, 2.0, 224, 200.0),
    (const Size(360, 300), 2.0, 74, 0.0), // beside another app
    (const Size(360, 300), 2.0, 74, 160.0),
  ]) {
    final on = '${size.width.round()}×${size.height.round()}, text at ${text * 100}%, a title of $letters letters';
    testWidgets('"Hidden" and Undo are in sight: $on, keyboard of $keyboard', (tester) async {
      recorded['titled'] = {
        'status': 200,
        'answer': {...answered('clinic.record.$visit'), 'title': ('Office visit ' * 20).substring(0, letters)},
      };
      final records = clinic()
        ..shows['records/$visit'] = 'titled'
        ..then('clinic.hide', {'timeline': 'clinic.list.hidden'});
      smallPhone(tester, text: text);
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Hide');
      await tester.later();
      if (keyboard > 0) await tester.tapOn(find.byTooltip('Search'));
      tester.view
        ..physicalSize = size
        ..viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final word in ['Hidden', 'Undo']) {
        final its = tester.renderObject(find.text(word)), at = tester.getRect(find.text(word)).deflate(1);
        for (final corner in [at.topLeft, at.bottomRight]) {
          expect(tester.hitTestOnBinding(corner).path.any((hit) => hit.target == its), isTrue, reason: word);
        }
      }
      final title = find.textContaining('“Office visit'); // whole lines of it or none
      if (title.evaluate().isNotEmpty) {
        final room = tester.getSize(find.ancestor(of: title, matching: find.byType(SingleChildScrollView)).first);
        expect(room.height, greaterThanOrEqualTo(15 * 1.4 * text));
      }
      if (keyboard > 0) {
        await Scrollable.ensureVisible(tester.element(find.byType(TextField)), alignment: .5);
        await tester.pumpAndSettle();
        expect(find.byType(TextField).hitTestable(), findsOneWidget);
      }
      records.then('clinic.undo.hide', {'timeline': 'clinic.list'});
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect([records.changes.length, find.text('Hidden').evaluate()], [2, isEmpty]);
    });
  }

  testWidgets('what hiding a medication did to its schedule is whole in sight, with large letters too', (tester) async {
    final its = idOf('meds.list', 'Fictionamide 5 mg');
    final records = FakeRecords({'timeline': 'meds.list', 'records/$its': 'meds.record'})
      ..then('meds.hide', {'timeline': 'meds.list.hidden'});
    smallPhone(tester, text: 2);
    await openTimeline(tester, records);
    await tester.open('Fictionamide 5 mg');
    await tester.correct('Hide');
    await tester.later();
    expectWhole(tester, ((answered('meds.hide')['notes'] as List).single as Map)['said'] as String);
  });

  testWidgets('and what undoing an import did to one, once its page is left', (tester) async {
    final undo = adding.recorded['stays.undo']!['asked'] as String;
    final says = adding.FakeAdding({
      'GET imports': 'stays.imports',
      adding.recorded['stays.review']!['asked'] as String: 'stays.review',
      undo: 'stays.undo',
    });
    smallPhone(tester, text: 2);
    await app.openAdding(tester, says: says);
    await tester.goes('Ways');
    await tester.tapOn(find.text('What you added'));
    await tester.tapOn(find.text('Sanguity-export.zip'));
    await tester.tapOn(find.text('Undo'));
    await tester.pump(const Duration(seconds: 1));
    final late = says.holds[undo] = Completer();
    await tester.tapOn(find.text('Undo').last);
    await tester.back();
    late.complete();
    await tester.pumpAndSettle();
    final said = adding.answered('stays.undo')['note'] as String;
    expectWhole(tester, said.substring(0, said.indexOf('. ') + 1));
    // The rest, that its reminders have stopped, and the way to close it are there to scroll to
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    expectWhole(tester, said);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining(said), findsNothing);
  });
}
