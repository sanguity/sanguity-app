import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/page.dart' show Note;

import 'fake_asker.dart';
import 'fake_records.dart';
import 'may_be_saved.dart';
import 'small_phone.dart';
import 'timeline_app.dart';

void main() {
  bool there(String text) => find.text(text).evaluate().isNotEmpty;
  final visit = idOf('clinic.list', 'Office visit'), draw = idOf('clinic.list', '4 lab results');
  final letter = idOf('clinic.list', 'After-visit letter');
  const onlyHere = "Only here. The file it came from isn't changed.";

  Finder onPage(Finder what) => find.descendant(of: find.byType(RecordPage), matching: what);
  Finder undo() => onPage(find.widgetWithText(TextButton, 'Undo'));
  Finder save() => find.widgetWithText(FilledButton, 'Save');

  /// The office visit's page, once it's renamed by the person.
  Future<FakeRecords> renamed(WidgetTester tester) async {
    final records = clinic()
      ..then('clinic.rename', {'records/$visit': 'clinic.renamed', 'timeline': 'clinic.list.renamed'});
    await openTimeline(tester, records);
    await tester.open('Office visit');
    await tester.correct('Rename');
    await tester.enterText(find.byType(TextField), 'Yearly check-up');
    await tester.tapOn(save());
    await tester.later();
    return records;
  }

  testWidgets('a paper kept with its day alone has no time on its page: nobody gave one', (tester) async {
    final scans = (jsonDecode(File('testdata/scans.json').readAsStringSync()) as Map).cast<String, Map>();
    recorded
      ..['paper.list'] = scans['timeline']!
      ..['paper'] = scans['record']!;
    addTearDown(() => ['paper.list', 'paper'].forEach(recorded.remove));
    final its = idOf('paper.list', 'Referral letter');
    await openTimeline(tester, FakeRecords({'timeline': 'paper.list', 'records/$its': 'paper'}));
    await tester.open('Referral letter');
    expect(onPage(find.textContaining('Mar 2, 2026')), findsOneWidget);
    expect(onPage(find.textContaining(RegExp('[AP]M'))), findsNothing);
  });

  group('what was set for a medication', () {
    final its = idOf('meds.list', 'Fictionamide 5 mg');
    String told(String name) => ((answered(name)['notes'] as List).single as Map)['said'] as String;
    FakeRecords meds() => FakeRecords({'timeline': 'meds.list', 'records/$its': 'meds.record'});

    testWidgets('and what a correction makes of it is said on the page, until the next one', (tester) async {
      final records = meds()
        ..then('meds.rename', {'records/$its': 'meds.renamed', 'timeline': 'meds.list.renamed'})
        ..then('meds.undo.rename', {'records/$its': 'meds.undone', 'timeline': 'meds.list'})
        ..then('clinic.date');
      await openTimeline(tester, records);
      await tester.open('Fictionamide 5 mg');
      final reminded = world.remindersAsked;
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Fictinol 5 mg');
      await tester.tapOn(save());
      expect(find.widgetWithText(Note, told('meds.rename')).hitTestable(), findsOneWidget);
      expect(world.remindersAsked, greaterThan(reminded));
      await tester.later();
      await tester.tapOn(undo());
      expect([there(told('meds.rename')), there(told('meds.undo.rename'))], [false, true]);
      await tester.back();
      expect(there(told('meds.undo.rename')), isFalse); // it was read there
    });

    testWidgets('and what hiding it makes of it is said over the tab, and so for its Undo there', (tester) async {
      final semantics = tester.ensureSemantics();
      await openTimeline(
        tester,
        meds()
          ..then('meds.hide', {'timeline': 'meds.list.hidden'})
          ..then('meds.undo.hide', {'timeline': 'meds.list'}),
      );
      await tester.open('Fictionamide 5 mg');
      await tester.correct('Hide');
      await tester.later();
      expect(find.textContaining(told('meds.hide')), findsOneWidget);
      expect(
        find.semantics.byLabel(RegExp('^Hidden: ${RegExp.escape(told('meds.hide'))}\n“Fictionamide 5 mg”\$')),
        findsOne,
      );
      await tester.tapOn(find.text('Undo'));
      expect(find.text(told('meds.undo.hide')), findsOneWidget);
      await tester.later();
      await tester.tapOn(find.text('OK'));
      expect(there(told('meds.undo.hide')), isFalse);
      semantics.dispose();
    });

    testWidgets('and where an undo comes after the page was left, that it is undone', (tester) async {
      final records = meds()
        ..shows['records/$its'] = 'meds.renamed'
        ..then('meds.undo.rename', {'records/$its': 'meds.undone'});
      await openTimeline(tester, records);
      await tester.open('Fictionamide 5 mg');
      final slow = records.holds[recorded['meds.undo.rename']!['asked'] as String] = Completer();
      await tester.tapOn(undo(), settles: false);
      await tester.back();
      slow.complete();
      await tester.pumpAndSettle();
      expect([there('Undone'), there(told('meds.undo.rename'))], [true, true]);
    });

    testWidgets('and where the page was left meanwhile, it is said over the tab', (tester) async {
      final records = meds()..then('meds.rename', {'timeline': 'meds.list.renamed', 'records/$its': 'meds.renamed'});
      await openTimeline(tester, records);
      await tester.open('Fictionamide 5 mg');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Fictinol 5 mg');
      final slow = records.holds['POST edits'] = Completer();
      await tester.tapOn(save(), settles: false);
      await tester.back();
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      await tester.back();
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.byType(RecordPage), findsNothing);
      expect(find.text(told('meds.rename')), findsOneWidget);
    });
  });

  group('a record', () {
    testWidgets("its lines as they come, with days and times the phone's way", (tester) async {
      await openTimeline(tester, clinic());
      await tester.open('Hospital stay · Northfield General');
      expect(there('Wed, Jan 28, 2026, 9:40 PM'), isTrue);
      expect([there('Admitted'), there('Discharged'), there('Sun, Feb 1, 2026, 2:10 PM')], everyElement(isTrue));
      expect(find.textContaining('2026-0'), findsNothing);
      await tester.back();
      await tester.open('After-visit letter');
      expect([there('Apr 22, 2026'), find.textContaining('<b> as typed').evaluate().length], [true, 1]);
    });

    testWidgets("times by a 24-hour clock where the phone has one", (tester) async {
      tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
      tester.binding.handleMetricsChanged(); // the test's own doesn't tell anyone
      addTearDown(() {
        tester.platformDispatcher.clearAlwaysUse24HourTestValue();
        tester.binding.handleMetricsChanged();
      });
      await openTimeline(tester, clinic());
      await tester.open('Hospital stay · Northfield General');
      expect(there('Wed, Jan 28, 2026, 21:40'), isTrue);
    });

    testWidgets("a lab draw's results by report: value, flag in words, range, and a bar only where there's a place", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openTimeline(tester, clinic());
      await tester.open('4 lab results');
      for (final said in ['CBC w/o diff', 'Vitamin D, 25-hydroxy', '11.4 g/dL', 'Low', 'Range 12–15.5', '20 ng/mL']) {
        await tester.scrollUntilVisible(find.text(said), 200, scrollable: find.byType(Scrollable).last);
        expect(there(said), isTrue, reason: said);
      }
      Finder bar(String name) => find.byKey(ValueKey('bar $name'));
      expect(bar('Vitamin D'), findsNothing);
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(bar('Platelets'), 200, scrollable: find.byType(Scrollable).last);
      await tester.scrollUntilVisible(find.text('Flagged'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.semantics.byLabel('Vitamin D\n20 ng/mL\nFlagged\nRange 30–100'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('its documents by title, each to be opened', (tester) async {
      recorded['doc'] = {
        'status': 200,
        'answer': {
          ...answered('clinic.record.$letter'),
          'docs': [
            {'id': 'Xk3-a_9', 'title': 'After-visit summary.pdf'},
          ],
        },
      };
      final semantics = tester.ensureSemantics();
      await openTimeline(tester, clinic()..shows['records/$letter'] = 'doc');
      await tester.open('After-visit letter');
      expect(there('Documents'), isTrue);
      expect(
        tester.getSemantics(find.text('After-visit summary.pdf')),
        isSemantics(hasTapAction: true, isButton: true),
      );
      semantics.dispose();
    });

    testWidgets('a very long one is drawn a part at a time, and scrolls to its end', (tester) async {
      await openTimeline(tester, longs());
      await tester.open('A very long letter');
      final drawn = tester.renderObjectList<RenderParagraph>(onPage(find.byType(RichText)));
      expect(drawn.fold(0, (sum, text) => sum + text.text.toPlainText().length), lessThan(8000));
      final page = tester.state<ScrollableState>(onPage(find.byType(Scrollable)).last).position;
      for (var i = 0; i < 400 && page.pixels != page.maxScrollExtent; i++) {
        page.jumpTo(page.maxScrollExtent);
        await tester.pump();
      }
      expect(find.textContaining("This record is longer than what's shown here."), findsOneWidget);
    });

    testWidgets('a result in words as long as that comes a part at a time too, its flag first', (tester) async {
      recorded['words'] = {
        'status': 200,
        'answer': {
          ...answered('clinic.record.$draw'),
          'lines': [
            {
              'label': 'Report',
              'said': 'No growth after two days. ' * 3700,
              'flag': 'flagged',
              'flag_said': 'Flagged',
              'range_said': null,
              'place': null,
            },
            {'label': 'Source', 'said': 'the end'},
          ],
        },
      };
      await openTimeline(tester, clinic()..shows['records/$draw'] = 'words');
      await tester.open('4 lab results');
      final drawn = tester.renderObjectList<RenderParagraph>(onPage(find.byType(RichText)));
      expect(drawn.fold(0, (sum, text) => sum + text.text.toPlainText().length), lessThan(8000));
      expect(there('Flagged'), isTrue);
      final page = tester.state<ScrollableState>(onPage(find.byType(Scrollable)).last).position;
      for (var i = 0; i < 400 && page.pixels != page.maxScrollExtent; i++) {
        page.jumpTo(page.maxScrollExtent);
        await tester.pump();
      }
      expect(there('the end'), isTrue);
    });

    testWidgets("gone meanwhile: the engine's words, and nothing of it", (tester) async {
      await openTimeline(tester, clinic()..shows['records/$visit'] = 'clinic.record.hidden');
      await tester.open('Office visit');
      expect(there("That record isn't here any more."), isTrue);
      expect(find.byTooltip('Correct this record'), findsNothing);
      expect(there('Try again'), isFalse);
    });

    testWidgets('it fails: the words, and a way to try again', (tester) async {
      final records = clinic()..shows['records/$visit'] = FakeRecords.lost;
      await openTimeline(tester, records);
      await tester.open('Office visit');
      expect(there(brokeSaid), isTrue);
      records.shows['records/$visit'] = 'clinic.record.$visit';
      await tester.tapOn(find.text('Try again'));
      expect(there('Riverbend Clinic'), isTrue);
    });
  });

  group('a rename', () {
    testWidgets('says what it does, then the page and the list have the new title, and an Undo that takes it back', (
      tester,
    ) async {
      final records = clinic()
        ..then('clinic.rename', {'records/$visit': 'clinic.renamed', 'timeline': 'clinic.list.renamed'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      expect(there(onlyHere), isTrue);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect([field.controller!.text, field.enableIMEPersonalizedLearning], ['Office visit', false]);
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save());
      expect(
        records.changes,
        FakeRecords.just('POST edits', {'event': visit, 'action': 'rename', 'title': 'Yearly check-up'}),
      );
      expect([find.byType(TextField).evaluate(), onPage(find.text('Yearly check-up')).evaluate().length], [isEmpty, 1]);
      expect(there('Renamed “Office visit” to “Yearly check-up”'), isTrue);

      await tester.later();
      records.then('clinic.undo.rename', {'records/$visit': 'clinic.record.$visit', 'timeline': 'clinic.list'});
      await tester.tapOn(undo());
      expect(records.changes.last, ('DELETE edits/${answered('clinic.rename')['id']}', null));
      expect([there('Yearly check-up'), undo().evaluate()], [false, isEmpty]);
      await tester.back();
      expect([there('Office visit'), there('Yearly check-up')], [true, false]);
    });

    testWidgets('until the engine has answered nothing looks saved, and nothing is sent twice', (tester) async {
      final records = clinic()
        ..then('clinic.rename', {'records/$visit': 'clinic.renamed'})
        ..holds['POST edits'] = Completer();
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save(), settles: false);
      expect(there('Saving…'), isTrue);
      await tester.tap(save(), warnIfMissed: false);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.moves();
      expect(records.changes, hasLength(1));
      expect(find.textContaining('Renamed'), findsNothing);
      records.holds['POST edits']!.complete();
      await tester.pumpAndSettle();
      expect([records.changes.length, find.textContaining('Renamed').evaluate().length], [1, 1]);
    });

    testWidgets('a second one takes the first ones place: one Undo, and it is the last one', (tester) async {
      final records = await renamed(tester);
      records.then('clinic.rename.again', {'records/$visit': 'clinic.renamed.again'});
      await tester.correct('Rename');
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Yearly check-up');
      await tester.enterText(find.byType(TextField), 'Check-up with Dr. Pérez');
      await tester.tapOn(save());
      await tester.later();
      expect([there('Renamed “Office visit” to “Yearly check-up”'), undo().evaluate().length], [false, 1]);
      records.then('clinic.undo.rename', {'records/$visit': 'clinic.record.$visit'});
      await tester.tapOn(undo());
      expect(records.changes.last.$1, 'DELETE edits/${answered('clinic.rename.again')['id']}');
    });

    testWidgets('a second tap right after an Undo takes nothing else back', (tester) async {
      final records = await renamed(tester);
      records.then('clinic.undo.rename', {'records/$visit': 'clinic.moved'}); // another one is in its place
      await tester.ensureVisible(undo());
      final at = tester.getCenter(undo());
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(undo(), findsOneWidget);
      await tester.tap(undo(), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(records.changes.where((ask) => ask.$1.startsWith('DELETE')), hasLength(1));
      await tester.later();
      records.then('clinic.undo.rename', {'records/$visit': 'clinic.record.$visit'});
      await tester.tapOn(undo());
      expect(records.changes.last.$1, 'DELETE edits/${answered('clinic.date')['id']}');
    });

    testWidgets("refused: the engine's words where it was typed, and what was typed stays", (tester) async {
      final records = clinic()..next.add('clinic.rename.empty');
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), ' ');
      await tester.tapOn(save());
      expect([there('Type a title.'), find.byType(TextField).evaluate().length], [true, 1]);
      expect(onPage(find.text('Office visit')), findsOneWidget);
    });

    testWidgets('a title that was cut: the field is empty, with the title above it', (tester) async {
      final cut = '${'Long title ' * 27}…';
      recorded['cut'] = {
        'status': 200,
        'answer': {...answered('clinic.record.$visit'), 'title': cut},
      };
      await openTimeline(tester, clinic()..shows['records/$visit'] = 'cut');
      await tester.open('Office visit');
      await tester.correct('Rename');
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(cut)), findsOneWidget);
    });

    testWidgets('leaving with something typed asks first; with nothing it does not', (tester) async {
      await openTimeline(tester, clinic());
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.back();
      expect(find.byType(TextField), findsNothing);
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly');
      await tester.back();
      expect(there('Leave without saving?'), isTrue);
      await tester.tapOn(find.text('Cancel').last);
      expect(there('Yearly'), isTrue);
      await tester.tapOn(find.text('Cancel'));
      await tester.tapOn(find.text('Leave'));
      expect([find.byType(TextField).evaluate(), onPage(find.text('Office visit')).evaluate().length], [isEmpty, 1]);
    });

    testWidgets("an answer that got lost, and it was saved: the page shows it, and it's not sent again", (
      tester,
    ) async {
      final records = clinic()..then(FakeRecords.lost, {'records/$visit': 'clinic.renamed'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save());
      expect([find.byType(TextField).evaluate(), records.changes.length], [isEmpty, 1]);
      expect(there('Renamed “Office visit” to “Yearly check-up”'), isTrue);
    });

    testWidgets("an answer that got lost, and it wasn't saved: said so, and it can be sent again", (tester) async {
      final records = clinic()
        ..next.add(FakeRecords.lost)
        ..then('clinic.rename', {'records/$visit': 'clinic.renamed'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save());
      expect([there(brokeSaid), find.byType(TextField).evaluate().length], [true, 1]);
      await tester.later();
      await tester.tapOn(save());
      expect([records.changes.length, find.byType(TextField).evaluate()], [2, isEmpty]);
    });

    testWidgets('one on its way: leaving says that it may be saved', (tester) async {
      final records = clinic()..then('clinic.rename', {'records/$visit': 'clinic.renamed'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      final slow = records.holds['edits'] = Completer();
      await tester.tapOn(save(), settles: false);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 400));
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
      slow.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('lost, and the record cannot be read either: the next Save looks first, and sends nothing twice', (
      tester,
    ) async {
      final records = clinic()..then(FakeRecords.lost, {'records/$visit': FakeRecords.lost});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save());
      await tester.later();
      await tester.tapOn(save());
      expect([records.changes.length, there(brokeSaid)], [1, true]);
      await tester.back();
      expect([there(mayBeTyped), there('Leave without saving?')], [true, false]);
      await tester.tapOn(find.text('Cancel').last);
      records.shows['records/$visit'] = 'clinic.renamed';
      await tester.later();
      await tester.tapOn(save());
      expect([records.changes.length, find.byType(TextField).evaluate()], [1, isEmpty]);
      expect(there('Renamed “Office visit” to “Yearly check-up”'), isTrue);
    });

    testWidgets("a phone that's full: it isn't saved, and that's certain though nothing can be read", (tester) async {
      const full = "There isn't enough space on this phone. Free some space and try again.";
      recorded['full'] = {
        'status': 507,
        'answer': {'detail': full},
      };
      addTearDown(() => recorded.remove('full'));
      final records = clinic()
        ..then('full', {'records/$visit': 'full'})
        ..then('clinic.rename', {'records/$visit': 'clinic.renamed'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save());
      expect(there(full), isTrue);
      await tester.later();
      await tester.tapOn(save());
      expect(records.changes, hasLength(2)); // sent again, not looked for first
      expect(there('Renamed “Office visit” to “Yearly check-up”'), isTrue);
    });

    testWidgets('left while it is on its way: it is done all the same, and the list shows it', (tester) async {
      final records = clinic()
        ..then('clinic.rename', {'records/$visit': 'clinic.renamed', 'timeline': 'clinic.list.renamed'})
        ..holds['POST edits'] = Completer();
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save(), settles: false);
      await tester.back();
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      await tester.back();
      records.holds['POST edits']!.complete();
      await tester.pumpAndSettle();
      expect(there('Yearly check-up'), isTrue);
    });

    testWidgets("left while it's on its way, and it's refused: the list says so", (tester) async {
      final records = clinic()
        ..next.add('clinic.rename.gone')
        ..holds['POST edits'] = Completer();
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save(), settles: false);
      await tester.back();
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      await tester.back();
      records.holds['POST edits']!.complete();
      await tester.pumpAndSettle();
      expect(find.text("There's no such event in this profile's records.").hitTestable(), findsOneWidget);
      expect(there('Not saved'), isTrue);
    });

    testWidgets("left while it's on its way, and nobody knows what came of it: that's what the list asks", (
      tester,
    ) async {
      final records = clinic()
        ..then(FakeRecords.lost, {'records/$visit': FakeRecords.lost})
        ..holds['POST edits'] = Completer();
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save(), settles: false);
      await tester.back();
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      await tester.back();
      records.holds['POST edits']!.complete();
      await tester.pumpAndSettle();
      expect([there('Is it saved?'), there('Not saved'), there(brokeSaid)], [true, false, true]);
    });
  });

  group('the day', () {
    Future<void> pick(WidgetTester tester, String day) async {
      await tester.tapOn(find.text('Day'));
      await tester.tap(find.text(day));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    testWidgets('one with a time: the day alone is sent as a day, and Undo takes it back', (tester) async {
      final records = clinic()
        ..then('clinic.date', {'records/$visit': 'clinic.moved', 'timeline': 'clinic.list.moved'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Change the day or time');
      expect([there(onlyHere), there('Mar 2, 2026'), there('9:00 AM')], everyElement(isTrue));
      await pick(tester, '5');
      expect(there('Mar 5, 2026'), isTrue);
      await tester.tapOn(save());
      expect(records.changes, FakeRecords.just('POST edits', {'event': visit, 'action': 'date', 't': '2026-03-05'}));
      expect(there('From Mon, Mar 2, 2026, 9:00 AM to Fri, Jun 5, 2026, 9:00 AM'), isTrue);
      await tester.later();
      records.then('clinic.undo.rename', {'records/$visit': 'clinic.record.$visit'});
      await tester.tapOn(undo());
      expect(records.changes.last.$1, 'DELETE edits/${answered('clinic.date')['id']}');
    });

    testWidgets('with another time it is sent with both', (tester) async {
      final records = clinic()..then('clinic.date.time', {'records/$visit': 'clinic.moved.time'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Change the day or time');
      await tester.tapOn(find.text('Time'));
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '7');
      await tester.enterText(find.byType(TextField).last, '45');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tapOn(save());
      expect((records.changes.single.$2 as Map)['t'], '2026-03-02T07:45');
    });

    testWidgets('one of a day alone has no time to change', (tester) async {
      final records = clinic()..then('clinic.date.day', {'records/$letter': 'clinic.letter.moved'});
      await openTimeline(tester, records);
      await tester.open('After-visit letter');
      await tester.correct('Change the day');
      expect(there('Time'), isFalse);
      await pick(tester, '20');
      await tester.tapOn(save());
      expect((records.changes.single.$2 as Map)['t'], '2026-04-20');
      expect(there('From Apr 22, 2026 to Apr 20, 2026'), isTrue);
    });

    testWidgets('leaving with another day chosen asks first', (tester) async {
      await openTimeline(tester, clinic());
      await tester.open('After-visit letter');
      await tester.correct('Change the day');
      await pick(tester, '20');
      await tester.back();
      expect(there('Leave without saving?'), isTrue);
    });
  });

  group('hidden', () {
    Future<FakeRecords> hidden(WidgetTester tester) async {
      final records = clinic()
        ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Hide');
      await tester.later();
      return records;
    }

    testWidgets('the page closes, the list is read again, and Undo brings it back', (tester) async {
      final records = await hidden(tester);
      expect(records.changes, FakeRecords.just('POST edits', {'event': visit, 'action': 'hide'}));
      expect([find.byType(RecordPage).evaluate(), there('Office visit')], [isEmpty, false]);
      expect([there('Hidden'), there('“Office visit”')], [true, true]);
      expect(find.semantics.byLabel('Hidden: “Office visit”'), findsOne);
      records.then('clinic.undo.hide', {'records/$visit': 'clinic.record.$visit', 'timeline': 'clinic.list'});
      await tester.tapOn(find.text('Undo'));
      expect(records.changes.last.$1, 'DELETE edits/${answered('clinic.hide')['id']}');
      expect([there('Office visit'), there('Undo')], [true, false]);
    });

    testWidgets('while the page closes it stays as it was: nothing says that the record is gone', (tester) async {
      final records = clinic()
        ..then('clinic.hide', {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.tapOn(find.byTooltip('Correct this record'));
      await tester.tap(find.text('Hide'));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(there("That record isn't here any more."), isFalse, reason: 'frame $i');
      }
      await tester.pumpAndSettle();
      expect([find.byType(RecordPage).evaluate(), there('“Office visit”')], [isEmpty, true]);
    });

    testWidgets('its Undo stands over another page, and goes once the tab is left', (tester) async {
      await hidden(tester);
      await tester.open('After-visit letter');
      await tester.back();
      expect(there('Undo'), isTrue);
      await tester.tap(find.text('Labs').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Timeline'));
      await tester.pumpAndSettle();
      expect([there('Undo'), there('After-visit letter')], [false, true]);
    });

    testWidgets("not hidden: the words, on its page, and it's still in the list", (tester) async {
      final records = clinic()..next.add('clinic.rename.gone');
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Hide');
      expect(onPage(find.text("There's no such event in this profile's records.")), findsOneWidget);
      await tester.back();
      expect([there('Office visit'), there('Undo')], [true, false]);
    });

    testWidgets("an answer that got lost: it's looked for, not sent again", (tester) async {
      final records = clinic()
        ..then(FakeRecords.lost, {'records/$visit': 'clinic.record.hidden', 'timeline': 'clinic.list.hidden'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Hide');
      expect([records.changes.length, find.byType(RecordPage).evaluate()], [1, isEmpty]);
      expect(there('Office visit'), isFalse);
      const way = '“Office visit”. To bring it back, open More, then Changes you made.';
      expect([there(way), there('Undo')], [true, false]); // its number was in that answer
      expect(there("That record isn't here any more."), isFalse);
      await tester.later();
      await tester.tapOn(find.text('OK'));
      expect(there(way), isFalse);
    });

    testWidgets("an Undo whose answer got lost: it stays while it's still hidden", (tester) async {
      final records = await hidden(tester)
        ..next.add(FakeRecords.lost);
      await tester.tapOn(find.text('Undo'));
      expect([there(brokeSaid), there('Undo'), there('Still hidden')], everyElement(isTrue));
      records.next.add(FakeRecords.lost);
      records.shows['records/$visit'] = FakeRecords.lost;
      await tester.later();
      await tester.tapOn(find.text('Undo'));
      expect([there('Is it hidden?'), there('Still hidden')], [true, false]);
      records.shows['records/$visit'] = 'clinic.record.hidden';
      await tester.later();
      records.then(FakeRecords.lost, {'records/$visit': 'clinic.record.$visit', 'timeline': 'clinic.list'});
      await tester.tapOn(find.text('Undo'));
      expect([there('Office visit'), there('Undo')], [true, false]);
      expect(records.changes, hasLength(4));
    });

    testWidgets("an Undo that's refused as the record is back already: nothing says it's hidden", (tester) async {
      final records = await hidden(tester)
        ..then('clinic.undo.replaced', {'records/$visit': 'clinic.record.$visit', 'timeline': 'clinic.list'});
      await tester.tapOn(find.text('Undo'));
      expect([there('Office visit'), there('Undo'), there('OK')], [true, false, false]);
      expect(records.changes, hasLength(2));
    });

    testWidgets("a second tap on OK doesn't reach the Undo that takes its place", (tester) async {
      smallPhone(tester, text: 2);
      final records = await hidden(tester)
        ..then(FakeRecords.lost, {'records/$letter': 'clinic.record.hidden'});
      await tester.open('After-visit letter');
      await tester.correct('Hide');
      await tester.later();
      // On its side there's room for one row alone, so the other's Undo comes to where OK was
      tester.view.physicalSize = const Size(640, 360);
      await tester.pumpAndSettle();
      final at = tester.getCenter(find.text('OK'));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      expect([there('OK'), tester.getRect(find.text('Undo')).contains(at)], [false, true]);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect([records.changes.length, there('Undo')], [2, true]);
    });

    testWidgets('it goes with a switch of profile', (tester) async {
      final records = clinic()
        ..shows['2 timeline'] = 'ada.list'
        ..then('clinic.hide', {'timeline': 'clinic.list.hidden'});
      await openTimeline(tester, records, names: ['Ben', 'Ada']);
      await tester.open('Office visit');
      await tester.correct('Hide');
      await tester.later();
      await tester.tapOn(find.text('Ben'));
      await tester.tapOn(find.text('Ada'));
      expect([there("Ada's own visit"), there('“Office visit”')], [true, false]);
    });
  });

  group('possibly the same', () {
    final ref = ((answered('clinic.record.$draw')['possible'] as List).single as Map)['ref'];

    for (final (button, same, name) in [('Same', true, 'same'), ('Not the same', false, 'not.same')]) {
      testWidgets('$button, and its Undo', (tester) async {
        final records = clinic()..then('clinic.$name', {'records/$draw': 'clinic.$name.after'});
        await openTimeline(tester, records);
        await tester.open('4 lab results');
        expect(find.textContaining('Possibly the same result as'), findsOneWidget);
        await tester.tapOn(find.widgetWithText(OutlinedButton, button));
        expect(records.changes, FakeRecords.just('POST same', {'ref': ref, 'same': same}));
        expect(find.widgetWithText(OutlinedButton, 'Same'), findsNothing);
        await tester.later();
        records.then('clinic.$name.undo', {'records/$draw': 'clinic.record.$draw'});
        await tester.tapOn(undo());
        expect(records.changes.last.$1, 'DELETE same/${answered('clinic.$name')['id']}');
        expect([undo().evaluate(), find.widgetWithText(OutlinedButton, 'Same').evaluate().length], [isEmpty, 1]);
      });
    }

    testWidgets("changed meanwhile: the engine's words, and the page as it is now", (tester) async {
      final records = clinic()..then('clinic.same.again', {'records/$draw': 'clinic.same.after'});
      await openTimeline(tester, records);
      await tester.open('4 lab results');
      await tester.tapOn(find.widgetWithText(OutlinedButton, 'Same'));
      expect(find.textContaining("aren't flagged as possibly the same any more"), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Same'), findsNothing);
      expect(undo(), findsOneWidget);
    });
  });

  testWidgets('more than one made at once: the Undo says how many it takes back', (tester) async {
    final id = idOf('batch.list', 'Check-up');
    final records = FakeRecords({'timeline': 'batch.list', 'records/$id': 'batch.record'})
      ..then('batch.undo', {'records/$id': 'batch.undone'});
    await openTimeline(tester, records);
    await tester.open('Check-up');
    await tester.tapOn(find.text('Undo all 3'));
    expect(records.changes.single.$1, recorded['batch.undo']!['asked']);
    expect(onPage(find.text('Office visit')), findsOneWidget);
  });

  testWidgets('an Undo of one that is gone: the words, and the page as it is now', (tester) async {
    final records = await renamed(tester);
    records.then('clinic.undo.replaced', {'records/$visit': 'clinic.record.$visit'});
    await tester.tapOn(undo());
    expect([onPage(find.text('No such edit.')).evaluate().length, undo().evaluate()], [1, isEmpty]);
  });

  testWidgets('only what the engine says can be put right', (tester) async {
    for (final can in [
      <String>[],
      ['rename'],
      ['hide', 'fold'],
    ]) {
      recorded['can'] = {
        'status': 200,
        'answer': {...answered('clinic.record.$visit'), 'can': can},
      };
      await openTimeline(tester, clinic()..shows['records/$visit'] = 'can');
      await tester.open('Office visit');
      final more = find.byTooltip('Correct this record');
      expect(more.evaluate().length, can.isEmpty ? 0 : 1);
      if (can.isNotEmpty) {
        await tester.tapOn(more);
        final said = [
          for (final it in ['Rename', 'Change the day or time', 'Hide'])
            if (there(it)) it,
        ];
        expect(said, [can.first == 'rename' ? 'Rename' : 'Hide']);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('locked', () {
    Future<void> locks(WidgetTester tester) async {
      asker.up = Completer();
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(lock.state, isNot(LockState.open));
    }

    testWidgets('nothing of a record or its form is drawn or read out, and what is typed is there after', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openTimeline(tester, clinic());
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await locks(tester);
      for (final said in ['Office visit', 'Yearly check-up', 'Dr. Ana Pérez']) {
        expect(find.textContaining(said), findsNothing, reason: said);
        expect(find.semantics.byLabel(RegExp(said)), findsNothing, reason: said);
      }
      asker.up!.complete(Asked.yes);
      await tester.pumpAndSettle();
      expect(there('Yearly check-up'), isTrue);
      semantics.dispose();
    });

    testWidgets('a correction whose answer comes meanwhile is done, and is there after', (tester) async {
      final records = clinic()
        ..then('clinic.rename', {'records/$visit': 'clinic.renamed'})
        ..holds['POST edits'] = Completer();
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Rename');
      await tester.enterText(find.byType(TextField), 'Yearly check-up');
      await tester.tapOn(save(), settles: false);
      await locks(tester);
      records.holds['POST edits']!.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Yearly'), findsNothing);
      asker.up!.complete(Asked.yes);
      await tester.pumpAndSettle();
      expect([records.changes.length, there('Renamed “Office visit” to “Yearly check-up”')], [1, true]);
      expect(find.byType(TextField), findsNothing);
    });
  });

  group('everyone can use', () {
    /// All the way down: what's further is made only as it comes.
    void allTheWay(
      String name,
      FakeRecords Function() records,
      String title, {
      Future<void> Function(WidgetTester)? then,
    }) {
      for (final brightness in Brightness.values) {
        for (final text in [1.0, 2.0]) {
          testWidgets('$name, ${brightness.name}, text at ${text * 100}%', (tester) async {
            smallPhone(tester, brightness: brightness, text: text);
            final semantics = tester.ensureSemantics();
            await openTimeline(tester, records());
            await tester.scrollUntilVisible(row(title), 200, scrollable: find.byType(Scrollable).last);
            await tester.open(title);
            await then?.call(tester);
            final page = tester.state<ScrollableState>(find.byType(Scrollable).last).position;
            while (true) {
              expect(tester.takeException(), isNull);
              for (final said in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
                expect(said.didExceedMaxLines, isFalse, reason: said.text.toPlainText());
              }
              await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
              await expectLater(tester, meetsGuideline(textContrastGuideline));
              if (page.pixels >= page.maxScrollExtent) break;
              page.jumpTo((page.pixels + 400).clamp(0, page.maxScrollExtent));
              await tester.pumpAndSettle();
            }
            page.jumpTo(0);
            await tester.pumpAndSettle();
            expect(await tooSmall(tester), isEmpty);
            semantics.dispose();
          });
        }
      }
    }

    allTheWay('a lab draw', clinic, '4 lab results');
    allTheWay('a conversation', bens, 'Message about your refill');
    final long = answered('long.record.0.0')['title'] as String;
    allTheWay('a visit with long names, renamed', longs, long);
    allTheWay('results with long names', longs, '2 lab results');
    everyoneCanUse(
      'what can be corrected',
      last: 'Hide',
      show: (tester) async {
        await openTimeline(tester, clinic());
        await tester.open('4 lab results');
        await tester.tapOn(find.byTooltip('Correct this record'));
      },
    );
    everyoneCanUse(
      'the title',
      last: 'Cancel',
      show: (tester) async {
        await openTimeline(tester, clinic()..next.add('clinic.rename.empty'));
        await tester.open('Office visit');
        await tester.correct('Rename');
        await tester.enterText(find.byType(TextField), '');
        await tester.tapOn(save());
        await tester.later();
      },
    );
    everyoneCanUse(
      'the day',
      last: 'Cancel',
      show: (tester) async {
        await openTimeline(tester, clinic());
        await tester.open('Office visit');
        await tester.correct('Change the day or time');
      },
    );
    testWidgets("with large letters the day is typed, as large as asked for; the clock's are no larger than fit", (
      tester,
    ) async {
      smallPhone(tester, text: 2);
      final records = clinic()..then('clinic.date', {'records/$visit': 'clinic.moved'});
      await openTimeline(tester, records);
      await tester.open('Office visit');
      await tester.correct('Change the day or time');
      double scale(Finder of) => MediaQuery.textScalerOf(tester.element(of)).scale(10);
      await tester.tapOn(find.text('Time'));
      expect(scale(find.text('AM')), 13);
      await tester.tapOn(find.text('Cancel').last);
      await tester.tapOn(find.text('Day'));
      expect([find.byType(CalendarDatePicker).evaluate(), scale(find.byType(TextField))], [isEmpty, 20]);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '03/05/2026');
      expect(find.text('OK').hitTestable(), findsOneWidget);
      await tester.tap(find.text('OK'));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(there('Mar 5, 2026'), isTrue);
      await tester.tapOn(save());
      expect((records.changes.single.$2 as Map)['t'], '2026-03-05');
    });

    for (final keyboard in [0.0, 260.0, 300.0]) {
      everyoneCanUse(
        'the search over a hidden one with a long title, keyboard of $keyboard',
        last: 'Undo',
        show: (tester) async {
          recorded['titled'] = {
            'status': 200,
            'answer': {
              ...answered('clinic.record.$visit'),
              'title': 'Comprehensive annual wellness visit with Dr. Ana Pérez at Riverbend Clinic',
            },
          };
          final records = clinic()
            ..shows['records/$visit'] = 'titled'
            ..then('clinic.hide', {'timeline': 'clinic.list.hidden'});
          await openTimeline(tester, records);
          await tester.open('Office visit');
          await tester.correct('Hide');
          await tester.later();
          await tester.tapOn(find.byTooltip('Search'));
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await tester.pumpAndSettle();
          await tester.search('iron');
          expect(find.byType(TextField).hitTestable(), findsOneWidget);
          expect(tester.getSize(find.byType(CustomScrollView).last).height, greaterThan(48));
        },
      );
    }

    everyoneCanUse(
      'hidden',
      last: 'Undo',
      show: (tester) async {
        await openTimeline(tester, clinic()..then('clinic.hide', {'timeline': 'clinic.list.hidden'}));
        await tester.open('Office visit');
        await tester.correct('Hide');
        await tester.later();
      },
    );
  });
}
