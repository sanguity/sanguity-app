import 'package:flutter_test/flutter_test.dart';

import 'fake_more.dart';
import 'more_app.dart';
import 'small_phone.dart';

/// "Also saved", below More's list: what's kept that the app has no page for.
void main() {
  final all = recordedMore['ben.also']!['answer'] as Map;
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

  everyoneCanUse('Also saved', last: all['said'] as String, show: openMore);
}
