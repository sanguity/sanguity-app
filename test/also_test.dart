import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/screens/more/also.dart';
import 'package:sanguity_app/screens/page.dart';

import 'fake_more.dart';
import 'more_app.dart';
import 'small_phone.dart';

/// "Also saved", below More's list: what's kept that the app has no page for.
void main() {
  final all = answeredMore('ben.also');
  final kinds = [for (final one in all['kinds'] as List) (one as Map)['said'] as String];

  testWidgets('each kind and how many, and that a backup has them', (tester) async {
    await openMore(tester);
    expect([there('Also saved'), for (final one in kinds) there(one)], everyElement(isTrue));
    expect(there(all['said'] as String), isTrue);
  });

  testWidgets("nothing at all where there's nothing", (tester) async {
    await openMore(tester, book: 'none');
    expect([there('About Sanguity'), there('Also saved')], [true, false]);
  });

  testWidgets("what couldn't be read is said above it", (tester) async {
    await openMore(tester, as: () => world.more.shows['GET phone/also'] = 'ben.also.unread');
    final said = (recordedMore['ben.also.unread']!['answer'] as Map)['unread'] as String;
    expect([there(said), there('Also saved')], [true, true]);
    expect(tester.getTopLeft(find.text(said)).dy, lessThan(tester.getTopLeft(find.text('Also saved')).dy));
  });

  testWidgets('it follows the person, and a change', (tester) async {
    final more = await openMore(
      tester,
      names: ['Ben', 'Ada'],
      as: () => world.more.shows['2 GET phone/also'] = 'none.also',
    );
    await tester.tapOn(find.text('Ben').first);
    await tester.on('Ada');
    expect(there('Also saved'), isFalse);
    await tester.tapOn(find.text('Ada').first);
    await tester.on('Ben');
    expect(there('Also saved'), isTrue);
    more.shows['GET phone/also'] = 'none.also';
    await tester.openProfile();
    await tester.back();
    await tester.locksAndOpens();
    expect(there('Also saved'), isFalse);
  });

  group('with the names of the allergies and conditions', () {
    /// As the engine is to give them: made up here, on what it gives now. A list that's null is one it can't tell.
    void names({
      List<(String, String?)>? allergies = const [],
      List<(String, String?)>? conditions = const [],
      String? allergiesSaid,
      String? conditionsSaid,
      List<String>? kinds,
    }) {
      List<Object?>? are(List<(String, String?)>? ones) => ones == null
          ? null
          : [
              for (final (name, day) in ones) {'name': name, 'day': day == null ? null : '2019-05-04', 'day_said': day},
            ];
      recordedMore['names.also'] = {
        'status': 200,
        'answer': {
          ...all,
          if (kinds != null)
            'kinds': [
              for (final one in all['kinds'] as List)
                if (kinds.contains((one as Map)['kind'])) one,
            ],
          'allergies': are(allergies),
          'allergies_said': allergiesSaid,
          'conditions': are(conditions),
          'conditions_said': conditionsSaid,
        },
      };
      world.more.shows['GET phone/also'] = 'names.also';
    }

    final sign = find.byWidgetPredicate((it) => it is LucideIcon && it.icon == Lucide.triangleAlert);
    Finder onPage(Finder what) => find.descendant(of: find.byType(AlsoPage), matching: what);

    testWidgets('More has a row that says there is an allergy, with the sign; its page names it first', (tester) async {
      await openMore(
        tester,
        as: () => names(allergies: [('Penicillin', 'Noted May 4, 2019')], conditions: [('Fictional rhinitis', null)]),
      );
      expect([there('1 allergy'), sign.evaluate().length, there('1 claim')], [true, 1, false]);
      await tester.on('Also saved');
      final order = [
        for (final said in ['Allergies', 'Penicillin', noteOfAllergies, 'Conditions', 'Fictional rhinitis', '1 claim'])
          tester.getTopLeft(onPage(find.text(said))).dy,
      ];
      expect(order, [...order]..sort());
      expect(onPage(sign), findsOneWidget);
      expect([there('Noted May 4, 2019'), there('1 problem or allergy')], [true, false]); // it was counted by name
      expect(there(all['said'] as String), isTrue);
    });

    testWidgets('two are two; without one the row has no sign, and the page no such part', (tester) async {
      await openMore(tester, as: () => names(allergies: [('Penicillin', null), ('Peanuts', null)]));
      expect(there('2 allergies'), isTrue);
      await openMore(tester, as: () => names(conditions: [('Fictional rhinitis', null)]));
      expect([saidIn('allerg'), sign.evaluate()], [false, isEmpty]);
      await tester.on('Also saved');
      expect([there('Fictional rhinitis'), there('Allergies'), there(noteOfAllergies)], [true, false, false]);
    });

    const except = 'In the record\'s own words: “No known drug allergies except penicillin”.';
    const count = '1 problem or allergy';
    Finder within(String heading, Finder what) => find.descendant(
      of: find.ancestor(of: onPage(find.text(heading)), matching: find.byType(Group)),
      matching: what,
    );

    testWidgets('neither names one, and yet there is a count: More has it in sight, and so has the page', (
      tester,
    ) async {
      await openMore(tester, as: names);
      expect([there(count), sign.evaluate()], [true, isEmpty]);
      await tester.on('Also saved');
      expect([onPage(find.text(count)).evaluate().length, there('Allergies'), there('Conditions')], [1, false, false]);
    });

    testWidgets('a sentence about allergies without a name stands under them, with the sign and the note', (
      tester,
    ) async {
      await openMore(
        tester,
        as: () => names(allergiesSaid: except, kinds: ['problems']),
      );
      expect([there(except), sign.evaluate().length], [true, 1]);
      await tester.on('Also saved');
      expect(within('Allergies', find.text(except)), findsOneWidget);
      expect(within('Allergies', sign), findsOneWidget);
      expect(there(noteOfAllergies), isTrue);
      expect([there(count), there('Nothing else is saved.')], [false, false]);
      expect(there(all['said'] as String), isFalse); // it's said of the other kinds, and there's none
    });

    testWidgets('beside names a sentence stands too, on More and on the page', (tester) async {
      const past = 'Recorded as resolved or inactive: Latex.', ended = 'Recorded as not current: Old cough (resolved).';
      await openMore(
        tester,
        as: () => names(allergies: [('Peanuts', null)], allergiesSaid: past, conditionsSaid: ended),
      );
      expect([saidIn('1 allergy'), saidIn(past)], [true, true]);
      await tester.on('Also saved');
      expect(within('Allergies', find.text('Peanuts')), findsOneWidget);
      expect(within('Allergies', find.text(past)), findsOneWidget);
      expect(within('Conditions', find.text(ended)), findsOneWidget);
    });

    testWidgets("where one list can't be told, the other is shown, and the count stays", (tester) async {
      await openMore(tester, as: () => names(allergies: [('Penicillin', null)], conditions: null));
      expect([saidIn('1 allergy'), sign.evaluate().length], [true, 1]);
      await tester.on('Also saved');
      expect([onPage(find.text('Penicillin')).evaluate().length, onPage(find.text(count)).evaluate().length], [1, 1]);
      await openMore(tester, as: () => names(allergies: null, conditions: [('Fictional rhinitis', null)]));
      expect(saidIn(count), isTrue);
      await tester.on('Also saved');
      expect(
        [onPage(find.text('Fictional rhinitis')).evaluate().length, onPage(find.text(count)).evaluate().length],
        [1, 1],
      );
    });

    testWidgets('an empty sentence is none', (tester) async {
      await openMore(
        tester,
        as: () => names(allergiesSaid: ' ', conditionsSaid: ''),
      );
      expect([there(count), sign.evaluate()], [true, isEmpty]);
    });

    testWidgets("an allergy that's gone meanwhile isn't there after a change", (tester) async {
      await openMore(tester, as: () => names(allergies: [('Penicillin', null)]));
      await tester.on('Also saved');
      world.more.shows['GET phone/also'] = 'none.also';
      await tester.locksAndOpens();
      expect([there('Penicillin'), there('Nothing else is saved.')], [false, true]);
    });

    everyoneCanUse(
      'the page',
      last: all['said'] as String,
      show: (tester) async {
        await openMore(
          tester,
          as: () => names(
            allergies: [('Penicillin', 'Noted May 4, 2019'), ('Sulfamethoxazole with trimethoprim, by mouth', null)],
            conditions: [('Fictional rhinitis', 'Began Jan 2, 2020')],
          ),
        );
        await tester.on('Also saved');
      },
    );
  });

  testWidgets("records that can't be read are told of before the list", (tester) async {
    await openMore(tester, as: () => world.more.shows['GET phone/also'] = 'ben.damaged');
    expect(tester.getTopLeft(find.byType(Damaged)).dy, lessThan(tester.getTopLeft(find.text('Documents')).dy));
  });

  everyoneCanUse('Also saved', last: all['said'] as String, show: openMore);
}
