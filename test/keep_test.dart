import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/lock/lock.dart' show Asked;

import 'adding_app.dart';
import 'fake_adding.dart';
import 'fake_asker.dart';
import 'small_phone.dart';

/// A picture or a PDF whose results nobody can read: it can be kept as a document.
void main() {
  setUpAll(realLetters);

  const said = "Sanguity can't read results out of this file. You can keep it as a document.";
  const keep = 'POST jobs/1/keep', review = 'GET jobs/1/review', page = 'Keep it as a document?';
  const pagesOfOne = 'Pages of one document';

  /// What the engine says of such files.
  (int, Object?) kept({int n = 1, int pictures = 1, String title = 'letter', String state = 'review'}) =>
      but('payments.none', {
        'state': state,
        'title': 'Files',
        'headline': null,
        'said': said,
        'keep': {'n': n, 'pictures': pictures, 'title': title},
      });
  (int, Object?) answer([List<String> titles = const ['Letter from the clinic'], String? said]) => (
    201,
    {
      'docs': [
        for (final (index, title) in titles.indexed) {'doc': 'd$index', 'title': title},
      ],
      'import': 7,
      'said': said,
    },
  );

  Future<void> toKeep(
    WidgetTester tester, {
    List<String> names = const ['letter.jpg'],
    int pictures = 1,
    String state = 'review',
  }) async {
    adding.says[review] = kept(n: names.length, pictures: pictures, state: state);
    await tester.pickFile(names);
    await tester.later();
  }

  Finder title() => find.widgetWithText(TextField, 'Title');
  Map<String, Object?> sent() => (adding.all(keep).last.body as Map).cast();

  testWidgets('a letter as a picture: the sentence, its title, the day of the paper, and it is a document', (
    tester,
  ) async {
    await openAdding(tester);
    await toKeep(tester);
    for (final it in [page, said, 'letter.jpg', 'The date on the paper', "Not set. Today's date will be used."]) {
      expect(find.text(it), findsOneWidget, reason: it);
    }
    expect(tester.widget<TextField>(title()).controller!.text, 'letter');
    expect([find.text(pagesOfOne).evaluate(), find.text('Choose another file').evaluate()], [isEmpty, isEmpty]);
    await tester.enterText(title(), 'Letter from the clinic');
    adding.says[keep] = answer();
    await tester.pushes('Save');
    expect(sent(), {'title': 'Letter from the clinic', 'day': null, 'one': true});
    // As a scan ends
    for (final it in ['Saved', 'Letter from the clinic', 'See it', 'Done']) {
      expect(find.text(it), findsOneWidget, reason: it);
    }
    expect(find.textContaining("In Ben's documents now."), findsOneWidget);
    await tester.pushes('Done');
    await tester.pumpAndSettle();
    expect([find.text('Saved').evaluate(), find.textContaining('letter.jpg').evaluate()], [isEmpty, isEmpty]);
  });

  for (final state in ['failed', 'nothing']) {
    testWidgets('it can be kept also where the engine calls it "$state"', (tester) async {
      await openAdding(tester);
      await toKeep(tester, state: state);
      expect([find.text(page).evaluate().length, find.text('Save').evaluate().length], [1, 1]);
    });
  }

  testWidgets('why it could not be read is said too', (tester) async {
    const why = '“lab.pdf” has a password.';
    await openAdding(tester);
    final (status, it) = kept();
    adding.says[review] = (
      status,
      {
        ...it! as Map,
        'notes': [
          {'open': false, 'read': false, 'said': why},
        ],
      },
    );
    await tester.pickFile(['lab.pdf']);
    await tester.later();
    expect([find.text(page).evaluate().length, find.text(why).evaluate().length], [1, 1]);
  });

  testWidgets('an engine that offers none: as before', (tester) async {
    await openAdding(tester);
    adding.says[review] = 'payments.none';
    await tester.pickFile();
    expect([find.text(page).evaluate(), find.text('Choose another file').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('three pictures: pages of one document, or one each, by their own names', (tester) async {
    await openAdding(tester);
    await toKeep(tester, names: ['a.jpg', 'b.jpg', 'c.jpg'], pictures: 3);
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, pagesOfOne)).value, isTrue);
    expect(title(), findsOneWidget);
    expect(find.text(page), findsOneWidget);
    await tester.tapOn(find.text(pagesOfOne));
    expect(find.text('Keep them as documents?'), findsOneWidget);
    expect([title().evaluate(), find.text("Each one is called by its file's name.").evaluate().length], [isEmpty, 1]);
    adding.says[keep] = answer(['a', 'b', 'c'], '3 documents are kept in Documents.');
    await tester.pushes('Save');
    expect(sent(), {'title': null, 'day': null, 'one': false});
    expect(
      [
        for (final it in ['a', 'b', 'c']) find.text(it).evaluate().length,
      ],
      [1, 1, 1],
    );
    expect(find.text('3 documents are kept in Documents.'), findsOneWidget);
    expect(find.text('See it'), findsNothing);
  });

  testWidgets('a picture and a PDF are two documents: no switch, and no title for both', (tester) async {
    await openAdding(tester);
    await toKeep(tester, names: ['a.jpg', 'b.pdf']);
    expect([find.text(pagesOfOne).evaluate(), title().evaluate()], [isEmpty, isEmpty]);
    expect(find.text("Each one is called by its file's name."), findsOneWidget);
  });

  testWidgets('left, it waits on a line; something typed is asked about first', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    await tester.enterText(title(), 'Letter');
    await tester.pumpAndSettle();
    await tester.back();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.later();
    await tester.pushes('Leave');
    await tester.pumpAndSettle();
    await tester.pushes('Keep as a document? letter.jpg');
    await tester.pumpAndSettle();
    expect(find.text(page), findsOneWidget);
    await tester.back(); // nothing is typed
    expect(find.text('Keep as a document? letter.jpg'), findsOneWidget);
  });

  testWidgets("not to be kept: asked first, and it's gone", (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    await tester.pushes("Don't keep it");
    await tester.later();
    adding.says['POST jobs/1/discard'] = (200, <String, Object?>{});
    await tester.pushes("Don't keep it");
    await tester.pumpAndSettle();
    expect(adding.all('POST jobs/1/discard'), hasLength(1));
    expect([find.text(page).evaluate(), find.textContaining('letter.jpg').evaluate()], [isEmpty, isEmpty]);
  });

  for (final (what, no) in [
    ('locked with a password', (400, {'detail': 'This PDF has a password.'})),
    ('there is no room', (507, {'detail': 'There is no room.'})),
  ]) {
    testWidgets('refused, as $what: said, and what was typed stays', (tester) async {
      await openAdding(tester);
      await toKeep(tester);
      await tester.enterText(title(), 'Letter');
      adding.says[keep] = no;
      await tester.pushes('Save');
      expect(find.text((no.$2 as Map)['detail'] as String), findsOneWidget);
      expect(tester.widget<TextField>(title()).controller!.text, 'Letter');
      adding.says[keep] = answer();
      await tester.pushes('Save');
      expect(find.text('Saved'), findsOneWidget);
    });
  }

  testWidgets('the answer got lost, and it was kept: the engine is asked, and it is not sent twice', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding.says[keep] = () {
      adding.says[review] = but('one.review.saved', {'headline': '1 document added'});
      return FakeAdding.lost;
    };
    await tester.pushes('Save');
    expect([find.text('1 document added').evaluate().length, adding.all(keep).length], [1, 1]);
    expect(find.text(brokeSaid), findsNothing);
  });

  testWidgets('the answer got lost, and it was not kept: said, and Save sends it once more', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding.says[keep] = FakeAdding.lost;
    await tester.pushes('Save');
    expect(find.text("That didn't work, and nothing was saved. Try again."), findsOneWidget);
    adding.says[keep] = answer();
    await tester.pushes('Save');
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('locked while it is being kept: what came of it shows only once it is open again', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding
      ..says[keep] = answer()
      ..holds[keep] = Completer();
    await tester.pushes('Save');
    expect(find.text('Saving…'), findsOneWidget);
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    world.now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await tester.moves();
    adding.says[review] = but('one.review.saved', {'headline': '1 document added'});
    adding.holds[keep]!.complete();
    await tester.moves();
    expect(find.text('1 document added'), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.moves();
    expect(find.text('1 document added'), findsOneWidget);
  });

  testWidgets('a stop that comes as it was just read leaves nothing behind', (tester) async {
    await openAdding(tester);
    await tester.pickFile(['letter.jpg']);
    adding.says['POST stop'] = (200, {'stopped': false});
    adding.says['POST jobs/1/discard'] = (200, <String, Object?>{});
    adding.says[review] = kept();
    await tester.pushes('Stop');
    await tester.pumpAndSettle();
    expect([find.text('Stopped').evaluate().length, adding.all('POST jobs/1/discard').length], [1, 1]);
  });

  everyoneCanUse(
    'the page for two photos',
    last: "Don't keep them",
    show: (tester) async {
      await openAdding(tester);
      await toKeep(tester, names: ['a.jpg', 'b.jpg'], pictures: 2);
    },
  );
  everyoneCanUse(
    'its end',
    last: 'Done',
    show: (tester) async {
      await openAdding(tester);
      await toKeep(tester);
      adding.says[keep] = answer(['A very long title of a letter from a clinic that has a very long name too']);
      await tester.pushes('Save');
    },
  );
}
