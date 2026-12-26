import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/more.dart' show ChangeRow;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/page.dart' show Note;

import 'fake_more.dart';
import 'more_app.dart';
import 'small_phone.dart';

void main() {
  const get = 'GET phone/changes';
  final its = (answeredMore('ben.changes')['rows'] as List).cast<Map>();
  final same = its.first, renamed = its[1];

  Future<FakeMore> open(WidgetTester tester, {String book = 'ben', List<String> names = const ['Ben']}) async {
    final more = await openMore(tester, book: book, names: names)
      ..playsUndo = true;
    await tester.on(MoreRow.changes);
    return more;
  }

  Finder undoOf(Map row) => called('Undo: ${row['said']}');

  Future<void> says(WidgetTester tester, Map row, {bool yes = true}) async {
    final semantics = tester.ensureSemantics();
    await tester.tapOn(undoOf(row));
    semantics.dispose();
    await tester.waits();
    await tester.on(yes ? 'Undo' : 'Cancel');
  }

  testWidgets('the rows as they come, in their order', (tester) async {
    await open(tester);
    final tops = [for (final row in its) tester.getTopLeft(find.text(row['said'] as String)).dy];
    expect([...tops]..sort(), tops);
    expect(there(renamed['under'] as String), isTrue);
  });

  testWidgets('Undo asks with what it does; no sends nothing', (tester) async {
    final more = await open(tester);
    final semantics = tester.ensureSemantics();
    await tester.tapOn(undoOf(renamed));
    semantics.dispose();
    expect(there(renamed['again'] as String), isTrue);
    await tester.on('Cancel');
    expect(more.sent, isEmpty);
  });

  testWidgets("the question takes no tap that was meant for the row", (tester) async {
    final more = await open(tester);
    final semantics = tester.ensureSemantics();
    await tester.tapOn(undoOf(renamed));
    semantics.dispose();
    await tester.tap(find.text('Undo').last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect([there('Undo this?'), more.sent], [true, isEmpty]);
  });

  for (final (row, path) in [(same, 'same/${same['undo']['id']}'), (renamed, 'edits/${renamed['undo']['id']}')]) {
    testWidgets("yes sends the row's own request, and the list is asked for anew: $path", (tester) async {
      final more = await open(tester);
      more.next.add('ben.undone');
      more.shows[get] = 'ben.changes.undone';
      await says(tester, row);
      expect([for (final (what, _) in more.sent) what], ['DELETE $path']);
      expect(there(same['said'] as String), isFalse);
    });
  }

  testWidgets('a medication marked as stopped has its Undo there, sent as the engine names it', (tester) async {
    final row = (answeredMore('stopped.changes')['rows'] as List).first as Map;
    final more = await open(tester, book: 'stopped');
    expect(there(row['said'] as String), isTrue);
    more.next.add('stopped.undone');
    more.shows[get] = 'stopped.changes.undone';
    await says(tester, row);
    expect([for (final (what, _) in more.sent) what], [recordedMore['stopped.undone']!['asked']]);
    expect(there(row['said'] as String), isFalse);
  });

  testWidgets("one whose id isn't one has no button: nothing of it is in a request", (tester) async {
    final row = (answeredMore('stopped.changes')['rows'] as List).first as Map;
    for (final id in ['../1', '..', '1/2', '1?x', '', 12]) {
      expect(
        ChangeRow({
          ...row.cast<String, Object?>(),
          'undo': {'kind': 'taking', 'id': id},
        }).canUndo,
        isFalse,
        reason: '$id',
      );
    }
  });

  testWidgets('what an undo made of a schedule is said on the page, until the next one', (tester) async {
    const said = 'The schedule of “Fictionamide 5 mg” runs again: 1 tablet at 8:00 AM every day.';
    final more = await open(tester);
    more.next.add((
      200,
      {
        'ok': true,
        'n': 1,
        'notes': [
          {'open': true, 'said': said, 'read': false},
        ],
      },
    ));
    final reminded = world.remindersAsked;
    await says(tester, renamed);
    expect(find.widgetWithText(Note, said), findsOneWidget);
    expect(world.remindersAsked, greaterThan(reminded));
    more.next.add('ben.undone');
    await tester.waits();
    await says(tester, same);
    expect(there(said), isFalse);
  });

  group('what an undo came to', () {
    const said = 'The schedule of “Fictionamide 5 mg” has stopped.';
    const done = (
      200,
      {
        'ok': true,
        'n': 1,
        'notes': [
          {'open': true, 'said': said, 'read': false},
        ],
      },
    );

    /// The undo of the renamed one, whose page is left before the answer comes.
    /// [names]: as the second of them is on the screen.
    Future<void> leaves(WidgetTester tester, Object answer, {List<String> names = const ['Ben']}) async {
      final more = await open(tester, names: names);
      final what = 'DELETE edits/${renamed['undo']['id']}', slow = more.holds[what] = Completer();
      more.next.add(answer);
      final semantics = tester.ensureSemantics();
      await tester.tapOn(undoOf(renamed));
      semantics.dispose();
      await tester.waits();
      await tester.tap(find.text('Undo').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      expect(there('Changed'), isFalse);
      if (names case [final his, final hers]) {
        await tester.tapOn(find.text(his).first);
        await tester.on(hers);
      }
      slow.complete();
      await tester.pumpAndSettle();
    }

    testWidgets('is said over the tabs where the page was left', (tester) async {
      await leaves(tester, done);
      expect([find.text(said).hitTestable(), find.text('Undone')], everyElement(findsOneWidget));
    });

    for (final (answer, word) in [
      (done, 'Undone: $said'),
      ((409, {'detail': 'It was changed since.'}), 'Not undone: It was changed since.'),
      (FakeMore.lost, 'Is it undone? $brokeSaid'),
    ]) {
      testWidgets("waits for that person where another one's records are there by then: $word", (tester) async {
        await leaves(tester, answer, names: ['Ben', 'Ada']);
        expect(there(word), isFalse);
        await tester.tapOn(find.text('Ada').first);
        await tester.on('Ben');
        expect(find.text(word), findsOneWidget);
        await tester.on('OK');
        await tester.tapOn(find.text('Ben').first);
        await tester.on('Ada');
        await tester.tapOn(find.text('Ada').first);
        await tester.on('Ben');
        expect(there(word), isFalse);
      });
    }

    testWidgets('also that it was refused, or that nobody knows', (tester) async {
      await leaves(tester, (409, {'detail': 'It was changed since.'}));
      expect([there('Not undone'), there('It was changed since.')], [true, true]);
      await leaves(tester, FakeMore.lost);
      expect([there('Is it undone?'), there(brokeSaid)], [true, true]);
    });

    testWidgets('is in sight from far down the list', (tester) async {
      smallPhone(tester);
      final more = await open(tester, book: 'many');
      final row = (answeredMore('many.changes')['rows'] as List).cast<Map>()[25];
      await tester.scrollUntilVisible(find.text(row['said'] as String), 300, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      expect(find.text(MoreRow.changes).hitTestable(), findsNothing);
      more.next.add(done);
      await says(tester, row);
      expect(find.widgetWithText(Note, said).hitTestable(), findsOneWidget);
    });
  });

  testWidgets("another's or an older version's kind of undo: the row, and no button", (tester) async {
    recordedMore['new'] = {
      'status': 200,
      'answer': {
        ...answeredMore('ben.changes'),
        'rows': [
          {
            ...renamed,
            'undo': {'kind': 'other', 'id': 3},
          },
        ],
      },
    };
    final more = await openMore(tester);
    more.shows[get] = 'new';
    await tester.on(MoreRow.changes);
    expect([there(renamed['said'] as String), there('Undo')], [true, false]);
  });

  testWidgets('undone already: said, and it goes from the list', (tester) async {
    final more = await open(tester);
    more.next.add('ben.undone.again');
    more.shows[get] = 'ben.changes.undone';
    await says(tester, same);
    expect([there(answeredMore('ben.undone.again')['detail'] as String), there(same['said'] as String)], [true, false]);
  });

  for (final isGone in [false, true]) {
    testWidgets('refused as the records are damaged: the two ways on, its row ${isGone ? 'gone' : 'there'}', (
      tester,
    ) async {
      final more = await open(tester);
      more.next.add((isGone ? 404 : 409, {'detail': 'They are damaged.', 'damaged': true}));
      if (isGone) more.shows[get] = 'ben.changes.undone';
      await says(tester, same);
      expect([there(same['said'] as String), there('They are damaged.')], [!isGone, true]);
      for (final way in ['Save what can be read', 'Bring back a backup']) {
        expect(there(way), isTrue, reason: way);
      }
    });
  }

  testWidgets('right after the rows moved no tap is for the one that came under it', (tester) async {
    final more = await open(tester);
    more.next.add('ben.undone');
    more.shows[get] = 'ben.changes.undone';
    await says(tester, same);
    final semantics = tester.ensureSemantics();
    await tester.tapOn(undoOf(renamed));
    expect(there('Undo this?'), isFalse);
    await tester.waits();
    await tester.tapOn(undoOf(renamed));
    semantics.dispose();
    expect(there('Undo this?'), isTrue);
  });

  testWidgets('many: the next page as it is scrolled, once', (tester) async {
    final more = await openMore(tester, book: 'many');
    more.shows['$get?after'] = 'many.changes.2';
    await tester.on(MoreRow.changes);
    final last = (answeredMore('many.changes.2')['rows'] as List).last as Map;
    await tester.scrollUntilVisible(find.text(last['said'] as String), 400, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(more.asked.where((it) => it == '$get?after').length, 1);
  });

  testWidgets('none: what the engine says', (tester) async {
    await open(tester, book: 'none');
    expect(there(answeredMore('none.changes')['said'] as String), isTrue);
  });

  testWidgets("some can't be read: said over the rest", (tester) async {
    final more = await openMore(tester);
    more.shows[get] = 'ben.changes.unread';
    await tester.on(MoreRow.changes);
    expect(
      [there(answeredMore('ben.changes.unread')['unread'] as String), there(renamed['said'] as String)],
      [true, true],
    );
  });

  testWidgets('an answer behind the lock is dropped, and asked for again', (tester) async {
    final more = await openMore(tester);
    final waits = more.holds[get] = Completer();
    await tester.tapOn(find.text(MoreRow.changes), settles: false);
    await tester.locks();
    waits.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(same['said'] as String, skipOffstage: false), findsNothing);
  });

  for (final book in ['ben', 'long']) {
    everyoneCanUse(
      'Changes you made ($book)',
      last: ((answeredMore('$book.changes')['rows'] as List).last as Map)['said'] as String,
      show: (tester) async {
        await open(tester, book: book);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000)); // its last row is made as it comes
      },
    );
  }
}
