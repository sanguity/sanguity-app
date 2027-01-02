import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart' show Asked;
import 'package:sanguity_app/screens/page.dart' show pageBrokeSaid;

import 'fake_asker.dart';
import 'fake_more.dart';
import 'may_be_saved.dart';
import 'more_app.dart';
import 'small_phone.dart';

void main() {
  const put = 'PUT phone/profile', get = 'GET phone/profile';
  const sexSaid = 'Sex used for reference ranges', rangesSaid = 'Ranges for results without one';
  final field = find.byType(TextField);
  String typed(WidgetTester tester, [int at = 0]) => tester.widget<TextField>(field.at(at)).controller!.text;
  String detail(String name) => answeredMore(name)['detail'] as String;

  /// [name]'s answer with this field in the place of the one with its key, or at the end.
  void withField(String name, String like, Map<String, Object?> its) {
    final it = answeredMore(like);
    final all = [for (final one in it['fields'] as List) (one as Map).cast<String, Object?>()];
    final at = all.indexWhere((one) => one['key'] == its['key']);
    at < 0 ? all.add(its) : all[at] = {...all[at], ...its};
    recordedMore[name] = {
      'status': 200,
      'answer': {...it, 'fields': all},
    };
  }

  Future<FakeMore> open(WidgetTester tester, {String book = 'ben', void Function()? as}) async {
    final more = await openMore(tester, book: book, as: as);
    await tester.openProfile();
    return more;
  }

  testWidgets("the engine's fields, each with its words and what's under it", (tester) async {
    await open(tester);
    for (final said in ['Name', 'Birth date', sexSaid, 'Lab tests', 'Weight', 'Temperature', 'Height', rangesSaid]) {
      expect(there(said), isTrue, reason: said);
    }
    expect([typed(tester), there('Used only for results whose report gives none')], ['Ben', true]);
    // The four beside each other have the same words, so a heading close to the first says them once
    final over = find.text('Units, for every profile on this phone');
    expect([over.evaluate().length, there('For every profile on this phone')], [1, false]);
    expect(tester.getSemantics(over), isSemantics(isHeader: true));
    double gap(String above, String below) =>
        tester.getTopLeft(find.text(below)).dy - tester.getBottomLeft(find.text(above)).dy;
    expect(
      gap('Units, for every profile on this phone', 'Lab tests'),
      lessThan(gap(sexSaid, 'Units, for every profile on this phone')),
    );
  });

  testWidgets("a field's own words stay under it, also where one further on has the same", (tester) async {
    const every = 'For every profile on this phone';
    withField('apart', 'ben.profile', {'key': 'units.weight', 'under': 'Only here'});
    withField('apart', 'apart', {'key': 'units.height', 'under': null});
    withField('apart', 'apart', {'key': 'name', 'under': 'Shown at the top'});
    final more = await openMore(tester);
    more.shows[get] = 'apart';
    await tester.openProfile();
    expect([find.text(every).evaluate().length, there('Only here'), there('Shown at the top')], [2, true, true]);
    double top(Finder it) => tester.getTopLeft(it).dy;
    expect(top(find.text(every).first), greaterThan(top(find.text('Lab tests'))));
    expect(top(find.text('Shown at the top')), greaterThan(top(find.text('Name'))));
  });

  testWidgets("the same words under fields that aren't all units stand once, under the last", (tester) async {
    const every = 'For every profile on this phone';
    withField('mixed', 'ben.profile', {'key': 'sex', 'under': every});
    final more = await openMore(tester);
    more.shows[get] = 'mixed';
    await tester.openProfile();
    expect([find.text(every).evaluate().length, find.textContaining('Units,').evaluate()], [1, isEmpty]);
    double top(String said) => tester.getTopLeft(find.text(said)).dy;
    expect(top(every), allOf(greaterThan(top('Height')), lessThan(top(rangesSaid))));
  });

  testWidgets("a field of a kind or a key this version doesn't know isn't drawn, and the rest is", (tester) async {
    withField('odd', 'ben.profile', {'key': 'sex', 'kind': 'slider', 'value': 3});
    withField('odd', 'odd', {'key': 'theme', 'kind': 'choice', 'label': 'Theme'});
    final more = await openMore(tester);
    more.shows[get] = 'odd';
    await tester.openProfile();
    expect([there(sexSaid), there('Theme')], [false, false]);
    expect([there('Name'), there('Lab tests'), there(rangesSaid)], [true, true, true]);
  });

  testWidgets("a field that isn't as the app knows it: something went wrong, never a guess", (tester) async {
    withField('broken', 'ben.profile', {'key': 'sex', 'value': 3});
    final more = await openMore(tester);
    more.shows[get] = 'broken';
    await tester.openProfile();
    expect([there(pageBrokeSaid), there('Try again')], [true, true]);
  });

  testWidgets('a choice is sent as it is made, once, and what shows is the answer', (tester) async {
    final more = await open(tester);
    more.next.add('ben.units.set');
    final waits = more.holds[put] = Completer();
    more.shows[get] = 'ben.units.set';
    await tester.on('Lab tests');
    await tester.tapOn(find.text('mmol/L, g/L (SI)'), settles: false);
    expect(there('Saving…'), isTrue);
    await tester.tapOn(find.text('Saving…'), settles: false); // not again meanwhile
    expect(there('mg/dL, g/dL (conventional)'), isFalse);
    waits.complete();
    await tester.pumpAndSettle();
    expect(more.sentSaid, [r'PUT phone/profile {"key":"units.lab","value":"si"}']);
    expect([there('mmol/L, g/L (SI)'), there('Saving…')], [true, false]);
  });

  testWidgets('the one there is chosen again: nothing is sent', (tester) async {
    final more = await open(tester);
    await tester.on(sexSaid);
    await tester.tapOn(find.widgetWithText(ListTile, 'Not set').last);
    expect(more.sent, isEmpty);
  });

  testWidgets('another unit: Labs is asked for anew', (tester) async {
    await openMore(tester, goes: false);
    await tester.goes('Labs');
    await tester.goes('Ways');
    await tester.openProfile();
    world.more.next.add('ben.units.set');
    final asked = world.labs!.asked.length;
    await tester.on('Lab tests');
    await tester.on('mmol/L, g/L (SI)');
    expect(world.labs!.asked.length, greaterThan(asked));
  });

  testWidgets('the name is sent once it is confirmed, and stands in the bar', (tester) async {
    final more = await open(tester);
    expect(there('Save'), isFalse);
    await tester.enterText(field.first, 'Benedict');
    await tester.pumpAndSettle();
    expect(more.sent, isEmpty); // not as it's typed
    more.next.add('ben.name.set');
    more.shows[get] = 'ben.name.set';
    world.data!.names[0] = 'Benedict';
    await tester.on('Save');
    expect(more.sentSaid, ['PUT phone/profile {"key":"name","value":"Benedict"}']);
    expect([there('Save'), typed(tester)], [false, 'Benedict']);
    await tester.back();
    expect(find.semantics.byLabel(RegExp('^Benedict, ')), findsOne); // in the bar
    await tester.goes('Ways');
    expect([there('Benedict'), there("Benedict's profile")], [true, true]);
    expect(there('Leave without saving?'), isFalse);
  });

  testWidgets('a name that somebody else here has: said at the field', (tester) async {
    final taken = answeredMore('same.renamed')['detail']! as String;
    final more = await open(tester);
    more.next.add('same.renamed');
    await tester.enterText(field.first, 'Theo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect([there(taken), typed(tester)], [true, 'Theo']);
  });

  testWidgets('a name the engine refuses: why at the field, and what was typed stays', (tester) async {
    final more = await open(tester);
    more.next.add('ben.name.refused');
    await tester.enterText(field.first, ' ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect([there(detail('ben.name.refused')), typed(tester)], [true, ' ']);
    await tester.awayFor(const Duration(seconds: 5)); // it's asked for anew as they come back
    expect(typed(tester), ' ');
    await tester.back();
    expect(there('Leave without saving?'), isTrue);
  });

  testWidgets("a name that may be saved: the engine's words, and leaving does not say that it isn't", (tester) async {
    final more = await open(tester);
    more.next.add((500, {'detail': maybeSaid}));
    await tester.enterText(field.first, 'Benedict');
    await tester.pumpAndSettle();
    await tester.on('Save');
    expect(there(maybeSaid), isTrue);
    await tester.back();
    expect([there(mayBeTyped), there('Leave without saving?')], [true, false]);
  });

  testWidgets('one that may be saved, and the form read again has it: there is nothing left to save', (tester) async {
    final more = await open(tester);
    more.next.add((500, {'detail': maybeSaid}));
    more.shows[get] = 'ben.name.set';
    await tester.enterText(field.first, 'Benedict');
    await tester.pumpAndSettle();
    await tester.on('Save');
    expect([there(maybeSaid), there('Save'), typed(tester)], [false, false, 'Benedict']);
    await tester.back();
    expect([there(mayBeTyped), there(notTyped), there('Birth date')], [false, false, false]);
  });

  testWidgets('one that may be saved, and the next is refused: both are said', (tester) async {
    final more = await open(tester);
    more.next.addAll([
      (500, {'detail': maybeSaid}),
      'ben.name.refused',
    ]);
    await tester.enterText(field.first, 'Benedict');
    await tester.pumpAndSettle();
    await tester.on('Save');
    await tester.enterText(field.first, ' ');
    await tester.pumpAndSettle();
    await tester.on('Save');
    expect(there('$maybeSaid\n${detail('ben.name.refused')}'), isTrue);
    await tester.back();
    expect([there(mayBeTyped), there(notTyped)], [true, false]);
  });

  testWidgets('a name on its way: leaving says that it may be saved', (tester) async {
    final more = await open(tester);
    more.next.add('ben.name.set');
    final slow = more.holds[put] = Completer();
    await tester.enterText(field.first, 'Benedict');
    await tester.pumpAndSettle();
    await tester.tapOn(find.text('Save'), settles: false);
    await tester.tap(find.byTooltip('Back').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect([there(mayBeTyped), there(notTyped)], [true, false]);
    slow.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a birth date that is refused: why, at it; and it can be cleared', (tester) async {
    final more = await open(tester, as: () => world.more.shows[get] = 'ben.birth.set');
    more.next.add('ben.birth.refused');
    await tester.on('Birth date');
    await tester.on('OK');
    expect(more.sentSaid.single, 'PUT phone/profile {"key":"birthDate","value":"1980-04-30"}');
    expect([there(detail('ben.birth.refused')), there('Apr 30, 1980')], [true, true]);
    more.next.add('ben.profile');
    more.shows[get] = 'ben.profile';
    await tester.on('Clear');
    expect(more.sentSaid.last, 'PUT phone/profile {"key":"birthDate","value":""}');
    expect([there(detail('ben.birth.refused')), there('Clear')], [false, false]);
  });

  testWidgets('no day is chosen: nothing is sent', (tester) async {
    final more = await open(tester);
    await tester.on('Birth date');
    await tester.on('Cancel');
    expect(more.sent, isEmpty);
  });

  testWidgets('an answer that got lost: said, and all of it is asked for anew, until that shows what was chosen', (
    tester,
  ) async {
    final more = await open(tester);
    more.next.add(FakeMore.lost);
    await tester.on(sexSaid);
    await tester.on('Female');
    expect([there(brokeSaid), there('Female')], [true, false]);
    more.shows[get] = 'ben.sex.set'; // it was done all the same
    await appIs(AppLifecycleState.paused);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect([there(brokeSaid), there('Female')], [false, true]);
    expect(more.sent.length, 1);
  });

  testWidgets('a birth date that may be cleared, and the form read again has none: nothing more is said', (
    tester,
  ) async {
    final more = await open(tester, as: () => world.more.shows[get] = 'ben.birth.set');
    more.next.add((500, {'detail': maybeSaid}));
    more.shows[get] = 'ben.profile';
    await tester.on('Clear');
    expect([there(maybeSaid), there('Clear')], [false, false]);
    expect(more.sent.length, 1);
  });

  testWidgets("refused, or lost, once the page is left: it's said over the tabs", (tester) async {
    for (final (answer, word, said) in [
      ('ben.range.number', 'Not saved', detail('ben.range.number')),
      (FakeMore.lost, 'Is it saved?', brokeSaid),
    ]) {
      final more = await open(tester);
      final slow = more.holds[put] = Completer();
      more.next.add(answer);
      await tester.on(sexSaid);
      await tester.tap(find.text('Female').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.back();
      expect(there(sexSaid), isFalse);
      slow.complete();
      await tester.pumpAndSettle();
      expect([there(word), there(said)], [true, true]);
    }
  });

  group('own ranges', () {
    Future<void> type(WidgetTester tester, Map<String, String> what) async {
      for (final MapEntry(key: label, value: words) in what.entries) {
        await tester.ensureVisible(find.widgetWithText(TextField, label));
        await tester.enterText(find.widgetWithText(TextField, label), words);
        await tester.pumpAndSettle();
      }
    }

    const magnesium = {'lab': 'Magnesium', 'unit': 'mg/dL', 'sex': 'any', 'ageFrom': null, 'ageTo': null};

    testWidgets('one is added: numbers as numbers, nothing as none', (tester) async {
      final more = await open(tester);
      more.next.add('ben.range.set');
      more.shows[get] = 'ben.range.set';
      await tester.on('Add a range');
      await tester.on('Choose one of the labs in these records');
      await tester.on('Magnesium');
      expect([typed(tester, 0), typed(tester, 1)], ['Magnesium', 'mg/dL']);
      await type(tester, {'Low': '1.6', 'High': '2.4'});
      await tester.on('Save');
      expect(more.sent.single.$2, {
        'key': 'ranges',
        'value': [
          {...magnesium, 'low': 1.6, 'high': 2.4},
        ],
      });
      final row = ((answeredMore('ben.range.set')['fields'] as List).last as Map)['rows'] as List;
      expect([there('Add a range'), there(row.single as String)], [true, true]);
    });

    testWidgets("the engine refuses it: why, and all that was typed stays; what isn't a number goes as it is", (
      tester,
    ) async {
      final more = await open(tester);
      more.next.add('ben.range.number');
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Magnesium', 'Unit': 'mg/dL', 'Low': '1.6x', 'High': '2.4'});
      await tester.on('Save');
      expect(((more.sent.single.$2 as Map)['value'] as List).single, {...magnesium, 'low': '1.6x', 'high': 2.4});
      expect(there(detail('ben.range.number')), isTrue);
      expect([for (var n = 0; n < 6; n++) typed(tester, n)], ['Magnesium', 'mg/dL', '', '', '1.6x', '2.4']);
      await tester.back();
      expect(there('Leave without saving?'), isTrue);
    });

    testWidgets("one that may be saved: leaving it does not say that it isn't", (tester) async {
      final more = await open(tester);
      more.next.add((500, {'detail': maybeSaid}));
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Magnesium', 'Unit': 'mg/dL', 'Low': '1.6', 'High': '2.4'});
      await tester.on('Save');
      expect(there(maybeSaid), isTrue);
      await tester.back();
      expect([there(mayBeTyped), there('Leave without saving?')], [true, false]);
    });

    testWidgets('one that may be saved, and the next is refused: both are said', (tester) async {
      final more = await open(tester);
      more.next.addAll([
        (500, {'detail': maybeSaid}),
        'ben.range.number',
      ]);
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Magnesium', 'Unit': 'mg/dL', 'Low': '1.6', 'High': '2.4'});
      await tester.on('Save');
      await tester.on('Save');
      expect([there(maybeSaid), there(detail('ben.range.number'))], [true, true]);
      await tester.back();
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
    });

    testWidgets('one on its way, and one refused after one that may be saved, once the page is left', (tester) async {
      final more = await open(tester);
      more.next.addAll([
        (500, {'detail': maybeSaid}),
        'ben.range.number',
      ]);
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Magnesium', 'Unit': 'mg/dL', 'Low': '1.6', 'High': '2.4'});
      await tester.on('Save');
      final slow = more.holds[put] = Completer();
      await tester.tapOn(find.text('Save'), settles: false);
      await tester.tap(find.byTooltip('Back').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect([there(mayBeTyped), there(notTyped)], [true, false]);
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pump(const Duration(milliseconds: 400));
      slow.complete();
      await tester.pumpAndSettle();
      await tester.back();
      expect([there('Is it saved?'), there('Not saved')], [true, false]);
    });

    testWidgets('a comma for the decimals is read, on a keyboard that has it', (tester) async {
      final more = await open(tester);
      more.next.add('ben.range.set');
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Magnesium', 'Unit': 'mg/dL', 'Low': '1,6', 'High': ' 2,45 '});
      final keyboard = tester.widget<TextField>(find.widgetWithText(TextField, 'Low')).keyboardType;
      expect([keyboard.signed, keyboard.decimal], [true, true]); // an iPhone's with the point and the comma
      await tester.on('Save');
      expect(((more.sent.single.$2 as Map)['value'] as List).single, {...magnesium, 'low': 1.6, 'high': 2.45});
    });

    testWidgets("a comma that may be for thousands isn't guessed: why, at its field, and nothing is sent", (
      tester,
    ) async {
      final more = await open(tester);
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Platelets', 'Unit': '/uL', 'Low': '1,500', 'High': '4000'});
      await tester.on('Save');
      const said = '“1,500” can be read two ways. Type 1500, or 1.5.';
      expect([more.sent, there(said)], [isEmpty, true]);
      expect(find.descendant(of: find.widgetWithText(TextField, 'Low'), matching: find.text(said)), findsOneWidget);
      more.next.add('ben.range.set');
      await type(tester, {'Low': '1500'});
      expect(there(said), isFalse);
      await tester.on('Save');
      expect((((more.sent.single.$2 as Map)['value'] as List).single as Map)['low'], 1500);
    });

    testWidgets('a very small number that was not changed goes back as it was', (tester) async {
      final field = (answeredMore('ben.range.more')['fields'] as List).last as Map;
      withField('small', 'ben.range.more', {
        'key': 'ranges',
        'value': [
          for (final one in field['value'] as List) {...one as Map, 'low': 5e-7},
        ],
      });
      final more = await open(tester, as: () => world.more.shows[get] = 'small');
      await tester.on((field['rows'] as List).last as String);
      await type(tester, {'High': '2.5'});
      more.next.add('ben.range.more');
      await tester.on('Save');
      final last = ((more.sent.single.$2 as Map)['value'] as List).last as Map;
      expect([last['low'], last['high']], [5e-7, 2.5]);
    });

    testWidgets("what this version doesn't know of a range goes back as it came", (tester) async {
      final field = (answeredMore('ben.range.more')['fields'] as List).last as Map;
      withField('method', 'ben.range.more', {
        'key': 'ranges',
        'value': [
          for (final one in field['value'] as List) {...one as Map, 'method': 3},
        ],
        'columns': [
          ...field['columns'] as List,
          {'key': 'method', 'label': 'Method', 'options': null},
        ],
      });
      final more = await open(tester, as: () => world.more.shows[get] = 'method');
      await tester.on((field['rows'] as List).last as String);
      expect(there('Method'), isFalse);
      await type(tester, {'High': '2.5'});
      more.next.add('ben.range.more');
      await tester.on('Save');
      expect([for (final one in (more.sent.single.$2 as Map)['value'] as List) (one as Map)['method']], [3, 3]);
    });

    testWidgets('one is changed, and the others go with it as they are', (tester) async {
      final more = await open(tester, as: () => world.more.shows[get] = 'ben.range.more');
      final field = (answeredMore('ben.range.more')['fields'] as List).last as Map, all = field['value'] as List;
      await tester.on((field['rows'] as List).last as String);
      expect(typed(tester, 5), '2.4');
      await type(tester, {'High': '2.5'});
      more.next.add('ben.range.more');
      await tester.on('Save');
      expect((more.sent.single.$2 as Map)['value'], [
        all.first,
        {...all.last as Map, 'high': 2.5},
      ]);
    });

    testWidgets("refused once its page is left: it's said on the page behind it", (tester) async {
      final more = await open(tester);
      final slow = more.holds[put] = Completer();
      more.next.add('ben.range.number');
      await tester.on('Add a range');
      await type(tester, {'Lab': 'Magnesium', 'Unit': 'mg/dL', 'Low': '1.6x', 'High': '2.4'});
      await tester.ensureVisible(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.reads(find.text('Leave'));
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      slow.complete();
      await tester.pumpAndSettle();
      expect([there('Not saved'), there(detail('ben.range.number')), there('Add a range')], [true, true, true]);
    });

    testWidgets('one is removed, once they say so', (tester) async {
      final more = await open(tester, as: () => world.more.shows[get] = 'ben.range.more');
      final field = (answeredMore('ben.range.more')['fields'] as List).last as Map;
      await tester.on((field['rows'] as List).first as String);
      await tester.on('Remove this range');
      await tester.tap(find.text('Remove'), warnIfMissed: false); // the same tap once more
      await tester.pumpAndSettle();
      expect([there('Remove this range?'), more.sent], [true, isEmpty]);
      await tester.waits();
      more.next.add('ben.range.set');
      await tester.on('Remove');
      expect((more.sent.single.$2 as Map)['value'], [(field['value'] as List).last]);
      expect(there('Add a range'), isTrue);
    });
  });

  testWidgets("some of it can't be read: said over the rest", (tester) async {
    final unread = 'Some of this could not be read.';
    recordedMore['unread'] = {
      'status': 200,
      'answer': {...answeredMore('ben.profile'), 'unread': unread},
    };
    await open(tester, as: () => world.more.shows[get] = 'unread');
    expect([there(unread), there('Name')], [true, true]);
  });

  testWidgets("another's answer, late, is on nobody's page", (tester) async {
    final more = await openMore(
      tester,
      names: ['Ben', 'Ada'],
      as: () {
        world.more.shows['2 $get'] = 'long.profile';
      },
    );
    more.shows['2 $get'] = 'long.profile';
    final waits = more.holds[get] = Completer();
    await tester.tapOn(find.widgetWithText(ListTile, "Ben's profile"), settles: false);
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.choose('Ada'); // (still turning, so nothing settles)
    await tester.go('Ways');
    await tester.pump(const Duration(seconds: 1));
    await tester.tapOn(find.widgetWithText(ListTile, "Ada's profile"), settles: false);
    await tester.pump(const Duration(seconds: 1));
    waits.complete();
    await tester.pumpAndSettle();
    expect(typed(tester), (((answeredMore('long.profile')['fields'] as List).first) as Map)['value']);
  });

  testWidgets("one that comes behind the lock isn't shown, and is asked for once it's open", (tester) async {
    final more = await openMore(tester);
    final waits = more.holds[get] = Completer();
    await tester.tapOn(find.widgetWithText(ListTile, "Ben's profile"), settles: false);
    await tester.pump(const Duration(seconds: 1));
    final asked = more.asked.where((it) => it == get).length;
    await tester.locks();
    waits.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(more.asked.where((it) => it == get).length, greaterThan(asked));
  });

  for (final (what, book) in [('Ben', 'ben'), ('the longest name', 'long')]) {
    everyoneCanUse(
      'The profile, $what',
      last: book == 'ben' ? 'Remove Ben' : 'Remove $_long',
      cut: _long,
      show: (tester) async {
        await openMore(tester, book: book, names: [book == 'ben' ? 'Ben' : _long]);
        await tester.openProfile(book == 'ben' ? 'Ben' : _long);
      },
    );
  }

  everyoneCanUse(
    'A range, refused',
    last: 'Cancel',
    show: (tester) async {
      final more = await open(tester);
      more.next.add('ben.range.refused');
      await tester.on('Add a range');
      await tester.enterText(field.first, 'Magnesium');
      await tester.pumpAndSettle();
      await tester.on('Save');
      expect(there(detail('ben.range.refused')), isTrue);
    },
  );
}

const _long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';
