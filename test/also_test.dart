import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/screens/frame.dart' show RecordsPage;
import 'package:sanguity_app/screens/more/also.dart';
import 'package:sanguity_app/screens/page.dart';

import 'fake_more.dart';
import 'more_app.dart';
import 'small_phone.dart';

/// The allergies, the conditions and what else is kept that the app has no list for: on Records, and on its page.
void main() {
  final all = answeredMore('ben.also');
  Future<void> open(
    WidgetTester tester, {
    String book = 'ben',
    List<String> names = const ['Ben'],
    void Function()? as,
  }) async {
    await openMore(tester, book: book, names: names, as: as, goes: false);
    await tester.goes('Records');
  }

  final row = RecordsPage.alsoSaved.said;
  final kinds = [for (final one in all['kinds'] as List) (one as Map)['said'] as String];

  testWidgets('each kind and how many, and that a backup has them', (tester) async {
    await open(tester);
    await tester.on(row);
    expect([there('Riverbend Anemia'), for (final one in kinds) there(one)], everyElement(isTrue));
    expect(there(all['said'] as String), isTrue);
  });

  testWidgets("nothing at all where there's nothing", (tester) async {
    await open(tester, book: 'none');
    expect([there('Search records'), there('Also saved'), there(row)], [true, false, false]);
  });

  testWidgets("what couldn't be read is said above it", (tester) async {
    await open(tester, as: () => world.more.shows['GET phone/also'] = 'ben.also.unread');
    final said = (recordedMore['ben.also.unread']!['answer'] as Map)['unread'] as String;
    expect([there(said), there(row)], [true, true]);
    expect(tester.getTopLeft(find.text(said)).dy, lessThan(tester.getTopLeft(find.text(row)).dy));
  });

  testWidgets('it follows the person, and a change', (tester) async {
    await open(tester, names: ['Ben', 'Ada'], as: () => world.more.shows['2 GET phone/also'] = 'none.also');
    await tester.choose('Ada');
    expect(there(row), isFalse);
    await tester.choose('Ben');
    expect(there(row), isTrue);
    world.more.shows['GET phone/also'] = 'none.also';
    await tester.locksAndOpens();
    expect(there(row), isFalse);
  });

  group('with the names of the allergies and conditions', () {
    final sign = find.byWidgetPredicate((it) => it is LucideIcon && it.icon == Lucide.triangleAlert);
    Finder onPage(Finder what) => find.descendant(of: find.byType(AlsoPage), matching: what);
    Finder within(String heading, Finder what, {bool all = false}) => all
        ? onPage(what)
        : find.descendant(
            of: find.ancestor(of: onPage(find.text(heading)), matching: find.byType(Group)),
            matching: what,
          );

    testWidgets('Records has a row that says there is an allergy, with the sign; its page names it first', (
      tester,
    ) async {
      await open(
        tester,
        as: () =>
            alsoSays(allergies: [('Penicillin', 'Noted May 4, 2019')], conditions: [('Fictional rhinitis', null)]),
      );
      expect([there('1 allergy'), sign.evaluate().length, there('1 claim')], [true, 1, false]);
      await tester.on(row);
      final order = [
        for (final said in ['Allergies', 'Penicillin', noteOfAllergies, 'Conditions', 'Fictional rhinitis', '1 claim'])
          tester.getTopLeft(onPage(find.text(said))).dy,
      ];
      expect(order, [...order]..sort());
      expect(onPage(sign), findsOneWidget);
      expect([there('Noted May 4, 2019')], [true]);
      expect(there(all['said'] as String), isTrue);
    });

    testWidgets('with an allergy its reaction, how bad it is and since when, as far as the records say', (
      tester,
    ) async {
      await open(tester, as: () => world.more.shows['GET phone/also'] = 'named.also');
      await tester.on(row);
      final order = [
        for (final said in ['Latex', 'Penicillin G', 'Hives', 'Moderate', 'Noted 2010', noteOfAllergies])
          tester.getTopLeft(within('Allergies', find.text(said), all: said == noteOfAllergies)).dy,
      ];
      expect(order, [...order]..sort());
    });

    testWidgets('two are two; without one the row has no sign, and the page says that there are none to show', (
      tester,
    ) async {
      await open(tester, as: () => alsoSays(allergies: [('Penicillin', null), ('Peanuts', null)]));
      expect(there('2 allergies'), isTrue);
      await open(tester, as: () => alsoSays(conditions: [('Fictional rhinitis', null)]));
      expect([saidIn('allerg'), sign.evaluate()], [false, isEmpty]);
      await tester.on(row);
      expect(within('Allergies', find.text(noAllergiesSaid)), findsOneWidget);
      expect([there('Fictional rhinitis'), there(noteOfAllergies), onPage(sign).evaluate()], [true, false, isEmpty]);
    });

    testWidgets("where the engine can't tell of allergies, it isn't said that there are none to show", (tester) async {
      await open(
        tester,
        as: () => alsoSays(allergies: null, conditions: [('Fictional rhinitis', null)], counts: ['2 allergies']),
      );
      await tester.on(row);
      expect([onPage(find.text('2 allergies')).evaluate().length, saidIn(noAllergiesSaid)], [1, false]);
    });

    const except = 'In the record\'s own words: “No known drug allergies except penicillin”.';

    testWidgets('neither has a name or a sentence: Records shows the kinds, and there is no row', (tester) async {
      await open(tester, as: alsoSays);
      expect([there('Also saved'), there('1 claim'), there(all['said'] as String)], everyElement(isTrue));
      expect([sign.evaluate(), find.widgetWithText(ListTile, row).evaluate()], everyElement(isEmpty));
    });

    testWidgets("nothing can be told of either: how many there are is said, as the engine says it", (tester) async {
      await open(tester, as: () => alsoSays(allergies: null, conditions: null, counts: ['2 allergies']));
      expect([there('2 allergies'), there('1 claim')], [true, true]);
    });

    testWidgets('that none are known is the sentence itself, without the sign or a note of them', (tester) async {
      const none = 'No known allergies (as recorded by Clinic A).';
      await open(tester, as: () => alsoSays(allergiesSaid: none, noneKnown: true));
      expect([there(none), sign.evaluate()], [true, isEmpty]);
      await tester.on(row);
      expect(within('Allergies', find.text(none)), findsOneWidget);
      expect([onPage(sign).evaluate(), there(noteOfAllergies)], [isEmpty, false]);
    });

    testWidgets('a name has the sign, whatever is said of none known', (tester) async {
      await open(
        tester,
        as: () => alsoSays(allergies: [('Peanuts', null)], allergiesSaid: 'No known allergies.', noneKnown: true),
      );
      expect(sign, findsOneWidget);
      await tester.on(row);
      expect(within('Allergies', sign), findsOneWidget);
    });

    testWidgets('kinds are shown as they come, also one the app never heard of', (tester) async {
      const back = '2 allergies and conditions taken back or without a name';
      await open(
        tester,
        as: () => alsoSays(allergies: [('Peanuts', null)], counts: [back]),
      );
      await tester.on(row);
      expect(onPage(find.text(back)), findsOneWidget);
    });

    testWidgets('a sentence about allergies without a name stands under them, with the sign and the note', (
      tester,
    ) async {
      await open(tester, as: () => alsoSays(allergiesSaid: except, others: false));
      expect([there(except), sign.evaluate().length], [true, 1]);
      await tester.on(row);
      expect(within('Allergies', find.text(except)), findsOneWidget);
      expect(within('Allergies', sign), findsOneWidget);
      expect(there(noteOfAllergies), isTrue);
      expect(there('Nothing else is saved.'), isFalse);
      expect(there(all['said'] as String), isFalse); // it's said of the other kinds, and there's none
    });

    testWidgets('beside names a sentence stands too, on Records and on the page', (tester) async {
      const past = 'Recorded as resolved or inactive: Latex.', ended = 'Recorded as not current: Old cough (resolved).';
      await open(
        tester,
        as: () => alsoSays(allergies: [('Peanuts', null)], allergiesSaid: past, conditionsSaid: ended),
      );
      expect([saidIn('1 allergy'), saidIn(past)], [true, true]);
      await tester.on(row);
      expect(within('Allergies', find.text('Peanuts')), findsOneWidget);
      expect(within('Allergies', find.text(past)), findsOneWidget);
      expect(within('Conditions', find.text(ended)), findsOneWidget);
    });

    testWidgets("where one list can't be told, the other is shown", (tester) async {
      await open(tester, as: () => alsoSays(allergies: null, conditions: [('Fictional rhinitis', null)]));
      await tester.on(row);
      expect([there('Fictional rhinitis'), there('Allergies')], [true, false]);
      await open(tester, as: () => alsoSays(allergies: [('Penicillin', null)], conditions: null));
      expect([saidIn('1 allergy'), sign.evaluate().length], [true, 1]);
      await tester.on(row);
      expect([there('Penicillin'), there('Conditions')], [true, false]);
    });

    testWidgets('an empty sentence is none', (tester) async {
      await open(
        tester,
        as: () => alsoSays(allergiesSaid: ' ', conditionsSaid: ''),
      );
      expect([find.widgetWithText(ListTile, row).evaluate(), sign.evaluate()], [isEmpty, isEmpty]);
    });

    testWidgets("an allergy that's gone meanwhile isn't there after a change", (tester) async {
      await open(tester, as: () => alsoSays(allergies: [('Penicillin', null)]));
      await tester.on(row);
      world.more.shows['GET phone/also'] = 'none.also';
      await tester.locksAndOpens();
      expect([there('Penicillin'), there('Nothing else is saved.')], [false, true]);
    });

    everyoneCanUse(
      'the page',
      last: all['said'] as String,
      show: (tester) async {
        await open(
          tester,
          as: () => alsoSays(
            allergies: [('Penicillin', 'Noted May 4, 2019'), ('Sulfamethoxazole with trimethoprim, by mouth', null)],
            reactions: {'Penicillin': ('Hives, Swelling, Shortness of breath', 'Severe · Criticality: High')},
            conditions: [('Fictional rhinitis', 'Began Jan 2, 2020')],
          ),
        );
        await tester.on(row);
      },
    );
  });

  testWidgets("records that can't be read are told of before the list", (tester) async {
    await open(tester, as: () => world.more.shows['GET phone/also'] = 'ben.damaged');
    expect(tester.getTopLeft(find.byType(Damaged)).dy, lessThan(tester.getTopLeft(find.text('Search records')).dy));
  });

  everyoneCanUse(
    'Also saved',
    last: all['said'] as String,
    show: (tester) => open(tester, as: alsoSays),
  );
}
