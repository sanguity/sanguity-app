import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart' show Asked;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/labs/value.dart';
import 'package:sanguity_app/typed_number.dart';
import 'package:sanguity_app/typing.dart';

import 'adding_app.dart' show reminderPhone;
import 'fake_typing.dart';
import 'fake_world.dart' show Kept;
import 'may_be_saved.dart';
import 'small_phone.dart';
import 'typing_app.dart';

const low = 'Hemoglobin 11.4 g/dL, below 11.7–15.5';
final form = recordedTyping['ben.form']!['answer'] as Map;

void main() {
  File note() => File('${folder.path}/typing.json');
  Map<String, Object?> last(String kind) => typing.all(kind).last.body;

  testWidgets('with large letters a long name and a long result are all in sight', (tester) async {
    smallPhone(tester, text: 2);
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.result(
      'Quorvelin antibody, quantitative, by immunoassay',
      'Negative at a dilution of 1 to 20',
      unit: 'mL/min/1.73 m²',
    );
    for (final label in ['Test', 'Result', 'Unit']) {
      final all = tester.allRenderObjects.whereType<RenderEditable>().where(
        (it) => it.text!.toPlainText() == textOf(tester, label),
      );
      expect(all.single.maxScrollExtent, 0, reason: label);
      expect(all.single.size.height, greaterThan(all.single.preferredLineHeight * 1.5), reason: label);
    }
  });

  testWidgets('one paper with three results is read back, saved with the mark of what was read, and undone', (
    tester,
  ) async {
    await openTyping(tester);
    await tester.toType('Lab results');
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
    expect(there(low), isFalse);
    await tester.readBack();

    for (final line in recordedTyping['ben.three']!['answer']['said'] as List) {
      expect(find.text(line as String), findsOneWidget);
    }
    // Right above the button, in that order
    final button = find.text('Save 3 results');
    expect(
      tester.getTopLeft(button).dy,
      greaterThan(tester.getBottomLeft(find.textContaining('Quorvelin antibody “')).dy),
    );
    await tester.on('Save 3 results');
    expect(last('save'), recordedTyping['ben.three.saved']!['body']);
    expect(there('Saved'), isTrue);
    expect(there(low), isTrue);
    expect(note().existsSync(), isFalse);

    await tester.on('Undo');
    expect(
      typing.all('undo').single.what,
      'POST ${recordedTyping['ben.three.undone']!['asked'].toString().split(' ').last}',
    );
    expect(there('Undone'), isTrue);
    await tester.on('Change it and save it again');
    expect(textOf(tester, 'Test', 2), 'Zinc');
    await tester.readBack();
    expect(there(low), isTrue);
    await tester.on('Save 3 results');
    expect(there('Saved'), isTrue);
    // The engine answers the same key with what it did then, and does nothing
    final keys = [for (final ask in typing.all('save')) ask.once];
    expect(keys, hasLength(2));
    expect(keys.toSet(), hasLength(2));
  });

  testWidgets('a lab is found by a few letters, theirs first, and what was last said is a hint only', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.type('Test', 'in');
    await tester.pumpAndSettle();
    final offered = tester.widgetList<ListTile>(
      find.descendant(of: find.byType(Column), matching: find.byType(ListTile)),
    );
    final names = [
      for (final it in offered)
        if (it.title case Text(:final data?)) data,
    ];
    final theirs = [for (final lab in form['yours'] as List) lab['name']];
    final found = names.where((name) => name != 'Day' && name != 'Time (optional)').toList();
    expect(found, hasLength(5));
    expect(found.first, 'INR'.contains('in') ? 'INR' : anyOf(theirs));
    expect(found.every((name) => name.toLowerCase().contains('in')), isTrue);
    await tester.type('Test', 'hemog');
    await tester.pumpAndSettle();
    await tester.on('Hemoglobin');
    expect(textOf(tester, 'Test'), 'Hemoglobin');
    expect(there('Range last time: 11.7–15.5 g/dL'), isTrue);
    for (final label in ['Result', 'Unit', 'Low end', 'High end']) {
      expect(textOf(tester, label), isEmpty, reason: label);
    }
    expect(tester.widget<TextField>(field('Result')).focusNode!.hasFocus, isTrue);
  });

  testWidgets("units are chips and none is picked; a tap writes one, another takes it away", (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.type('Test', 'Hemoglobin');
    await tester.pumpAndSettle();
    List<ChoiceChip> chips() => [...tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))];
    expect(chips().where((chip) => chip.selected), isEmpty);
    expect((chips().first.label as Text).data, 'g/dL'); // as their last one
    await tester.on('g/dL');
    expect(textOf(tester, 'Unit'), 'g/dL');
    expect(chips().where((chip) => chip.selected), hasLength(1));
    await tester.on('g/dL');
    expect(textOf(tester, 'Unit'), isEmpty);
    await tester.on('More units');
    expect({for (final chip in chips()) (chip.label as Text).data}, {...form['units'] as List});
  });

  testWidgets('the keyboard stays closed as a date was chosen, until a field is tapped', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.type('Laboratory (optional)', 'Quest');
    final keys = tester.testTextInput;
    expect(keys.isVisible, isTrue);
    keys.hide();
    await tester.on('Day');
    await tester.on('OK');
    expect(keys.isVisible, isFalse);
    await tester.tapOn(field('Laboratory (optional)'));
    expect(keys.isVisible, isTrue);
  });

  testWidgets('numbers have the keyboard with both decimal signs, and a result can be letters', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    for (final label in ['Result', 'Low end', 'High end']) {
      expect(tester.widget<TextField>(field(label)).keyboardType, numberKeyboard, reason: label);
    }
    await tester.on('ABC');
    expect(tester.widget<TextField>(field('Result')).keyboardType, TextInputType.text);
    await tester.on('123');
    expect(tester.widget<TextField>(field('Result')).keyboardType, numberKeyboard);
    for (final it in tester.widgetList<TextField>(find.byType(TextField))) {
      expect([it.autocorrect, it.enableSuggestions, it.enableIMEPersonalizedLearning], [false, false, false]);
    }
  });

  testWidgets("the phone's calendar opens on today, and has no day to come", (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    expect(there('Choose a date'), isTrue);
    await tester.on('Day');
    final asks = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect([asks.initialDate, asks.lastDate], [DateTime(2026, 11, 20), DateTime(2026, 11, 20)]);
  });

  testWidgets("a slip is told at its field once that's left, and read out; the value goes as it was typed", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.chooseDay('Day', 18);
    await tester.result('Hemoglobin', '', unit: 'g/dL', low: '11.7', high: '15.5');
    await tester.type('Result', '1,250');
    await tester.readBack();
    const said = 'It can be read two ways. Type 1250, or 1.25.';
    expect((last('read')['rows'] as List).single['value'], '1,250');
    expect(wrongAt(tester, 'Result'), isNull); // still being typed
    await tester.tap(field('Low end'));
    await tester.pumpAndSettle();
    expect(wrongAt(tester, 'Result'), said);
    expect(readOut(tester), contains(said));

    await tester.on('Save');
    expect(there("Look at what's marked first. Nothing was saved."), isTrue);
    expect(there('Saved'), isFalse);
    await tester.type('Result', '11,4');
    await tester.readBack();
    expect((last('read')['rows'] as List).single['value'], '11,4');
    expect(wrongAt(tester, 'Result'), isNull);
    expect(there(low), isTrue); // the engine reads the comma
    semantics.dispose();
  });

  testWidgets('one ten times the last is said with the last one, and with nothing typed the engine says so', (
    tester,
  ) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin(value: '114');
    await tester.readBack();
    expect(there('Hemoglobin 114 g/dL, above 11.7–15.5. Last time it was 12.4 g/dL.'), isTrue);
  });

  testWidgets("only what was read is saved: a tap before that reads it, says so, and new words wait a moment", (
    tester,
  ) async {
    const reading = 'Reading what you typed…';
    const check = 'Nothing is saved yet. Check what will be saved, then tap Save again.';
    final semantics = tester.ensureSemantics();
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.ensureVisible(find.text('Save'));
    final slow = typing.holds['read'] = Completer();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(readOut(tester), contains(reading));
    slow.complete();
    typing.holds.clear();
    await tester.pump();
    await tester.pump();
    expect(there(low), isTrue);
    expect(there(reading), isFalse);
    expect(readOut(tester), contains(check));
    expect(typing.all('save'), isEmpty);
    expect(tester.takes('Save 1 result'), isFalse); // that tap may still be the first one's second
    await tester.readBack();
    expect(tester.takes('Save 1 result'), isTrue);
    await tester.type('Laboratory (optional)', 'Quest');
    expect(there(check), isFalse);
    semantics.dispose();
  });

  for (final (name, of) in [('ben.here', 'what is here already'), ('ben.unit', 'a question')]) {
    testWidgets("a tap that only read it says that nothing is saved also where $of comes first", (tester) async {
      final semantics = tester.ensureSemantics();
      await openTyping(tester);
      typing.next['read'] = [name];
      await tester.toType('Lab results');
      await tester.hemoglobin();
      await tester.on('Save');
      expect(readOut(tester), contains('Nothing is saved yet.'));
      expect(typing.all('save'), isEmpty);
      semantics.dispose();
    });
  }

  testWidgets("one that couldn't be read back says that, and not that it's being read; Save reads it again", (
    tester,
  ) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    typing.next['read'] = [FakeTyping.lost];
    await tester.readBack();
    expect(there(notReadBackSaid), isTrue);
    expect(find.textContaining('Reading what you typed'), findsNothing);
    await tester.on('Save');
    await tester.readBack();
    expect(there(notReadBackSaid), isFalse);
    expect(there(low), isTrue);
    expect(typing.all('save'), isEmpty);
  });

  testWidgets('where records came in between, the new words are shown and nothing is saved', (tester) async {
    await openTyping(tester, book: 'turned');
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    typing.next['save'] = ['turned.one.changed'];
    await tester.on('Save 1 result');
    expect(there('Saved'), isFalse);
    expect(there('$low. That day has another already: 12.1 g/dL.'), isTrue);
    expect(find.textContaining('Nothing was saved.'), findsOneWidget);
    await tester.readBack();
    await tester.on('Save 1 result');
    expect(last('save')['mark'], recordedTyping['turned.one.changed']!['answer']['mark']);
    expect(there('Saved'), isTrue);
  });

  testWidgets('a unit that has to be asked about: nothing is saved before, and the answer goes back as it came', (
    tester,
  ) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.chooseDay('Day', 18);
    await tester.result('Zinc', '12', unit: 'furlongs');
    await tester.readBack();
    await tester.on('Save 1 result');
    expect(there('Answer the questions first.'), isTrue);
    await tester.on("It's the same unit as µg/dL, written another way");
    expect(last('read'), recordedTyping['ben.unit.1']!['body']);
    expect(there('Answered'), isTrue);
    expect(there('Answer the questions first.'), isFalse);
    await tester.readBack();
    await tester.on('Take the answer back');
    expect(last('read')['answers'], isEmpty);
    expect(there('Answer this first'), isTrue);
  });

  testWidgets("what's here already is said, and is saved again only if they say so", (tester) async {
    await openTyping(tester);
    typing.next['read'] = [for (var i = 0; i < 9; i++) 'ben.here'];
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    expect(find.textContaining('is already here.'), findsOneWidget);
    // Nothing would be saved, so nothing says "Save"
    expect([there('Save'), tester.takes('Done')], [false, true]);
    typing.next['read'] = [];
    await tester.on('Yes, keep both');
    expect(last('read'), recordedTyping['ben.here.again']!['body']);
    await tester.readBack();
    await tester.on('Save 1 result');
    expect(last('save'), recordedTyping['ben.here.again.saved']!['body']);
    expect(there('Saved'), isTrue);
  });

  testWidgets("Done, where all of it is here already, closes the page and saves nothing", (tester) async {
    await openTyping(tester);
    typing.next['read'] = [for (var i = 0; i < 9; i++) 'ben.here'];
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    await tester.on('Done');
    expect([there('What will be saved'), find.byType(AlertDialog).evaluate()], [false, isEmpty]);
    expect(typing.all('save'), isEmpty);
    expect(note().existsSync(), isFalse);
  });

  testWidgets('a result outside its range has its sign and word where it is read back, from an engine that tells', (
    tester,
  ) async {
    recordedTyping['ben.flagged'] = {
      'status': 200,
      'answer': {
        ...recordedTyping['ben.here.again']!['answer'] as Map,
        'flags': [
          null,
          {'flag': 'low', 'flag_said': 'Low'},
        ],
      },
    };
    addTearDown(() => recordedTyping.remove('ben.flagged'));
    await openTyping(tester);
    typing.next['read'] = [for (var i = 0; i < 9; i++) 'ben.flagged'];
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    expect(tester.widget<FlagWord>(find.byType(FlagWord)).said, 'Low');
  });

  testWidgets('an answer that got lost: the same is sent again with its key, and is one import', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    typing.next['save'] = [FakeTyping.lost];
    final asked = meds.times('GET overview');
    await tester.on('Save 1 result');
    expect(meds.times('GET overview'), greaterThan(asked)); // the tabs show it if it was saved
    expect(there(unsureSaid), isTrue);
    expect(jsonDecode(note().readAsStringSync()), {'profile': 1, 'saving': true});
    await tester.on('Save 1 result');
    expect({for (final ask in typing.all('save')) ask.once}, hasLength(1));
    expect(there('Saved'), isTrue);
  });

  testWidgets("one that may be saved, by the engine's own words: those are said, and not that Save finds it out", (
    tester,
  ) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    typing.next['save'] = [maybeSaid];
    final asked = meds.times('GET overview');
    await tester.on('Save 1 result');
    expect([there(maybeSaid), there(unsureSaid)], [true, false]);
    expect(meds.times('GET overview'), greaterThan(asked));
    expect(jsonDecode(note().readAsStringSync()), {'profile': 1, 'saving': true});
  });

  group('results that may be saved', () {
    Future<void> saves(WidgetTester tester) async {
      await openTyping(tester);
      await tester.toType('Lab results');
      await tester.hemoglobin();
      await tester.readBack();
      typing.next['save'] = [maybeSaid];
      await tester.on('Save 1 result');
      expect(there(maybeSaid), isTrue);
    }

    Future<void> leaves(WidgetTester tester) async {
      await tester.tapOn(find.byTooltip('Back'));
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
    }

    testWidgets('stay that behind the lock', (tester) async {
      await saves(tester);
      await tester.awayFor(const Duration(hours: 1));
      await tester.readBack();
      expect(there(maybeSaid), isTrue);
      await leaves(tester);
    });

    testWidgets('and once a field is another; the next Save asks first', (tester) async {
      await saves(tester);
      await tester.type('Result', '11.6');
      expect(there(maybeSaid), isTrue);
      await tester.readBack();
      expect(there(maybeSaid), isTrue);
      expect(jsonDecode(note().readAsStringSync()), {'profile': 1, 'saving': true});
      await tester.on('Save');
      expect(there('Save them again?'), isTrue);
      await tester.on('Cancel');
      expect(typing.all('save'), hasLength(1));
      await leaves(tester);
    });

    testWidgets("and a tap on Save that only reads the change says that it isn't sent", (tester) async {
      await saves(tester);
      typing.next['read'] = ['ben.one'];
      await tester.type('Result', '11.6');
      await tester.on('Save');
      expect([there(maybeSaid), there("This change isn't sent yet. Tap Save again.")], [true, true]);
      expect(find.textContaining('Nothing is saved yet'), findsNothing);
      expect(typing.all('save'), hasLength(1));
      await tester.type('Result', '11.4');
      await tester.on('Save');
      expect([there(maybeSaid), find.textContaining("isn't sent yet").evaluate()], [true, isEmpty]);
      expect(find.textContaining('Nothing is saved yet'), findsNothing); // nobody knows
    });

    testWidgets("and where they can't be read back, which doesn't say that they aren't saved", (tester) async {
      await saves(tester);
      typing.next['read'] = [FakeTyping.lost];
      await tester.type('Result', '11.6');
      await tester.readBack();
      expect([there(maybeSaid), there(notReadBackNowSaid), there(notReadBackSaid)], [true, true, false]);
      await leaves(tester);
    });

    testWidgets('until the engine says that all of them are here: nothing is asked then', (tester) async {
      await saves(tester);
      typing.next['read'] = ['ben.here'];
      await tester.awayFor(const Duration(hours: 1));
      await tester.readBack();
      expect([find.textContaining('is already here.').evaluate().length, there(maybeSaid)], [1, false]);
      await tester.tapOn(find.byTooltip('Back'));
      expect([there('Leave'), there('Lab results')], [false, false]);
      expect(note().existsSync(), isFalse);
    });

    testWidgets('and as they are on their way', (tester) async {
      await openTyping(tester);
      await tester.toType('Lab results');
      await tester.hemoglobin();
      await tester.readBack();
      final slow = typing.holds['save'] = Completer();
      await tester.tapOn(find.text('Save 1 result'), settles: false);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 300));
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
      slow.complete();
      await tester.pumpAndSettle();
    });
  });

  testWidgets("a phone that's full: the engine's words, and not that it may be saved", (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    typing.next['save'] = [FakeTyping.full];
    await tester.on('Save 1 result');
    expect([there(FakeTyping.fullSaid), there(unsureSaid)], [true, false]);
    expect(jsonDecode(note().readAsStringSync()), {'profile': 1, 'saving': false});
    await tester.on('Save 1 result');
    expect(there('Saved'), isTrue);
  });

  testWidgets('an older answer that comes late is not shown', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin(value: '114');
    final slow = typing.holds['read'] = Completer();
    await tester.pump(readsAfter);
    typing.holds.clear();
    await tester.type('Result', '11.4');
    await tester.readBack();
    expect(there(low), isTrue);
    slow.complete();
    await tester.pumpAndSettle();
    expect(there(low), isTrue);
  });

  testWidgets('the form is there after the lock, where nothing of it is drawn', (tester) async {
    final semantics = tester.ensureSemantics();
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    asker.up = Completer();
    await tester.awayFor(const Duration(hours: 1));
    expect(find.text('Hemoglobin'), findsNothing);
    expect(find.text(low), findsNothing);
    final reads = typing.all('read').length;
    asker.up!.complete(Asked.yes);
    await tester.pumpAndSettle();
    expect(textOf(tester, 'Result'), '11.4');
    expect(there(low), isTrue);
    expect(typing.all('read').length, greaterThan(reads)); // "2 days ago" may be 3 by now
    semantics.dispose();
  });

  testWidgets('what was saved behind the lock is there as saved once it is open', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    final slow = typing.holds['save'] = Completer();
    await tester.tapOn(find.text('Save 1 result'), settles: false);
    asker.up = Completer();
    await tester.awayFor(const Duration(hours: 1));
    typing.holds.clear();
    slow.complete();
    await tester.pumpAndSettle();
    expect(there('Saved'), isFalse);
    asker.up!.complete(Asked.yes);
    await tester.pumpAndSettle();
    expect(there('Saved'), isTrue);
    expect(typing.all('save'), hasLength(1));
    expect(note().existsSync(), isFalse);
  });

  testWidgets("a form the engine didn't answer is asked for again", (tester) async {
    await openTyping(tester);
    typing.next['form'] = [FakeTyping.lost];
    await tester.toType('Lab results');
    expect(there('Day'), isFalse);
    await tester.on('Try again');
    expect(there('Day'), isTrue);
  });

  testWidgets("once the app ended it's gone, and that's said once; the note never has what was typed", (tester) async {
    await openTyping(tester, names: ['Ben', 'Ada']);
    await tester.toType('Lab results');
    await tester.type('Test', 'Hemoglobin');
    expect(jsonDecode(note().readAsStringSync()), {'profile': 1, 'saving': false});
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sanguity closed while you were typing something in for Ben.'), findsOneWidget);
    await tester.on('OK');
    expect(note().existsSync(), isFalse);
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sanguity closed'), findsNothing);
  });

  testWidgets('a reminder tapped over that notice leaves it unread: it comes again, until OK', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.type('Test', 'Hemoglobin');
    await openAgain(tester);
    await tester.pumpAndSettle();
    final said = find.textContaining('Sanguity closed while you were typing something in.');
    expect(said, findsOneWidget);
    reminderPhone
      ..tap = (profile: 1, at: null)
      ..tapped();
    await tester.pumpAndSettle();
    expect(tester.widget<Frame>(find.byType(Frame)).place.tab, FrameTab.meds);
    expect([said.evaluate().length, note().existsSync()], [1, true]);
    await tester.on('OK');
    expect([said.evaluate(), note().existsSync()], [isEmpty, isFalse]);
  });

  testWidgets('one that was left without saving is no news later, and is asked about first', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.type('Test', 'Hemoglobin');
    await tester.on('Cancel');
    expect(there('Leave without saving?'), isTrue);
    await tester.on('Leave');
    expect(there('Type in results'), isFalse);
    expect(note().existsSync(), isFalse);
  });

  testWidgets("what's saved after its page was left is said on the tabs", (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    final slow = typing.holds['save'] = Completer();
    await tester.tapOn(find.text('Save 1 result'), settles: false);
    await tester.leaveWhileSaving();
    slow.complete();
    await tester.pumpAndSettle();
    expect(there('What you typed is saved.'), isTrue);
  });

  testWidgets("left while it's saved: the note is there until that's answered, and an answer that got lost is said", (
    tester,
  ) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.readBack();
    typing.next['save'] = [FakeTyping.lost];
    final slow = typing.holds['save'] = Completer();
    await tester.tapOn(find.text('Save 1 result'), settles: false);
    await tester.leaveWhileSaving();
    expect(jsonDecode(note().readAsStringSync()), {'profile': 1, 'saving': true});
    slow.complete();
    await tester.pumpAndSettle();
    expect(note().existsSync(), isFalse);
    expect(there(unsureLateSaid), isTrue);
  });

  for (final isOnItsWay in [true, false]) {
    testWidgets(
      'its page is taken away ${isOnItsWay ? "while it's saved: it may be there" : 'before Save: it is lost'}',
      (tester) async {
        await openTyping(tester, names: ['Ben', 'Ada']);
        await tester.toType('Lab results');
        await tester.hemoglobin();
        await tester.readBack();
        final slow = typing.holds['save'] = Completer();
        if (isOnItsWay) {
          await tester.tapOn(find.text('Save 1 result'), settles: false);
        }
        world
          ..data = Kept(world.data!.key, ['Ada'], ids: [2])
          ..openKey = null
          ..tellAgain();
        await tester.pumpAndSettle();
        expect(there('What you typed may not have been saved'), isOnItsWay);
        expect(there("What you typed wasn't saved"), !isOnItsWay);
        slow.complete();
        await tester.pumpAndSettle();
      },
    );
  }

  for (final (then, said) in [
    (FakeTyping.lost, undoneUnsureSaid),
    (maybeSaid, 'Is it undone? $maybeSaid'),
    (FakeTyping.full, FakeTyping.fullSaid),
    ('ben.nothing.refused', recordedTyping['ben.nothing.refused']!['answer']['detail'] as String),
  ]) {
    testWidgets("an undo that didn't work after its page was left is said on the tabs: $then", (tester) async {
      await openTyping(tester);
      await tester.toType('Lab results');
      await tester.hemoglobin();
      await tester.readBack();
      await tester.on('Save 1 result');
      typing.next['undo'] = [then];
      final slow = typing.holds['undo'] = Completer();
      await tester.tapOn(find.text('Undo'), settles: false);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 500));
      slow.complete();
      await tester.pumpAndSettle();
      expect(there(said), isTrue);
    });
  }

  testWidgets('Remove asks where something is typed in the result, and an empty one goes at once', (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.on('Add another result');
    await tester.tapOn(find.text('Remove').last);
    expect(find.byType(AlertDialog), findsNothing);
    expect(there('Result 2'), isFalse);
    await tester.on('Add another result');
    await tester.result('Zinc', '80', n: 2);
    await tester.tapOn(find.text('Remove').last);
    expect(there('Remove result 2?'), isTrue);
    await tester.on('Cancel');
    expect(textOf(tester, 'Test', 2), 'Zinc');
    await tester.tapOn(find.text('Remove').last);
    await tester.on('Remove');
    expect(there('Result 2'), isFalse);
    expect(textOf(tester, 'Test'), 'Hemoglobin');
  });

  testWidgets("Remove takes the right result away, with what's wrong with it", (tester) async {
    await openTyping(tester);
    await tester.toType('Lab results');
    await tester.hemoglobin();
    await tester.on('Add another result');
    await tester.result('Zinc', '8O', unit: 'µg/dL', low: '60', high: '120', n: 2);
    await tester.on('Add another result');
    await tester.result('Quorvelin antibody', 'Negative', n: 3);
    await tester.readBack();
    await tester.on('Save 2 results');
    expect(wrongAt(tester, 'Result', 2), "This can't be read as a number. Write it like 11.4.");
    await tester.tapOn(find.text('Remove').first);
    await tester.on('Remove');
    expect(textOf(tester, 'Test'), 'Zinc');
    expect(wrongAt(tester, 'Result'), "This can't be read as a number. Write it like 11.4.");
    expect(wrongAt(tester, 'Result', 2), isNull);
  });

  for (final (book, names) in [
    ('ben', ['Ben']),
    ('long', ['Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger']),
  ]) {
    everyoneCanUse(
      'the form for results of $book',
      last: 'Cancel',
      cut: names.first,
      show: (tester) async {
        await openTyping(tester, book: book, names: names);
        await tester.toType('Lab results');
        await tester.on('Add another result');
        await tester.type(
          'Test',
          ((recordedTyping['$book.form']!['answer'] as Map)['yours'] as List).first['name'] as String,
        );
        await tester.readBack();
      },
    );
  }
}
