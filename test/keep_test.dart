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

  final said = answered('keeps.letter')['said']! as String;
  const keep = 'POST jobs/1/keep', review = 'GET jobs/1/review', page = 'Keep it in Papers?';
  const pagesOfOne = 'Pages of one paper';

  Future<void> toKeep(WidgetTester tester, {String as = 'letter', String state = 'review'}) async {
    adding.says[review] = but('keeps.$as', {'state': state});
    await tester.pickFile([...((recorded['keeps.$as.sent']!['body'] as Map)['names'] as List).cast<String>()]);
    await tester.later();
  }

  Finder title() => find.widgetWithText(TextField, 'Title');
  Map<String, Object?> sent() => (adding.all(keep).last.body as Map).cast();

  testWidgets('a letter as a picture: the sentence, its title, the day of the paper, and it is a document', (
    tester,
  ) async {
    await openAdding(tester);
    await toKeep(tester);
    for (final it in [page, said, 'Letter from the clinic.jpg', 'The date on the paper', "Not set"]) {
      expect(find.text(it), findsOneWidget, reason: it);
    }
    expect(tester.widget<TextField>(title()).controller!.text, 'Letter from the clinic');
    expect([find.text(pagesOfOne).evaluate(), find.text('Choose another file').evaluate()], [isEmpty, isEmpty]);
    await tester.enterText(title(), 'Cardiology letter');
    adding.says[keep] = 'keeps.letter.kept';
    await tester.pushes('Save');
    await tester.undated();
    expect(sent(), {'title': 'Cardiology letter', 'day': null, 'one': true});
    // As a scan ends
    for (final it in ['Saved', '“Cardiology letter” is kept in Documents.', 'See it', 'Done']) {
      expect(find.text(it), findsOneWidget, reason: it);
    }
    expect(find.textContaining("In Ben's papers now."), findsOneWidget);
    await tester.pushes('Done');
    await tester.pumpAndSettle();
    expect([find.text('Saved').evaluate(), find.textContaining('clinic.jpg').evaluate()], [isEmpty, isEmpty]);
  });

  for (final state in ['failed', 'nothing']) {
    testWidgets('it can be kept also where the engine calls it "$state"', (tester) async {
      await openAdding(tester);
      await toKeep(tester, state: state);
      expect([find.text(page).evaluate().length, find.text('Save').evaluate().length], [1, 1]);
    });
  }

  testWidgets('why it could not be read is said too, and why it is not kept either', (tester) async {
    await openAdding(tester);
    await toKeep(tester, as: 'locked');
    final why = notesOf('keeps.locked').single;
    expect([find.text(page).evaluate().length, find.text(why).evaluate().length], [1, 1]);
    adding.says[keep] = 'keeps.locked.refused';
    await tester.pushes('Save');
    await tester.undated();
    expect(find.text(answered('keeps.locked.refused')['detail']! as String), findsOneWidget);
  });

  testWidgets('the copy that waited here is damaged: said, and what was typed stays', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding.says[keep] = 'keeps.gone.refused';
    await tester.pushes('Save');
    await tester.undated();
    expect(find.text(answered('keeps.gone.refused')['detail']! as String), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('here already: that is said, and by which name', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding.says[keep] = 'keeps.letter.here';
    await tester.pushes('Save');
    await tester.undated();
    expect(find.textContaining('is here already, as “Cardiology letter”. Nothing was saved.'), findsOneWidget);
  });

  testWidgets('beside a file that is none, nothing is kept: how to go on is said', (tester) async {
    await openAdding(tester);
    adding.says[review] = 'keeps.beside';
    await tester.pickFile(['notes.txt', 'letter.jpg']);
    expect([find.text(page).evaluate(), find.text('Choose another file').evaluate().length], [isEmpty, 1]);
    expect(find.textContaining('Add a photo or a PDF again by itself to keep it as a document.'), findsOneWidget);
  });

  for (final (name, files) in [
    ('cut', ['IMG_4025.jpg']),
    ('cut.beside', ['IMG_4026.jpg', 'IMG_4025.jpg']),
    ('wide', ['wide.jpg']),
  ]) {
    testWidgets('what cannot be kept is not offered: why, and how to go on ($name)', (tester) async {
      await openAdding(tester);
      adding.says[review] = 'keeps.$name';
      await tester.pickFile(files);
      await tester.later();
      expect([find.text(page).evaluate(), find.text('Save').evaluate()], [isEmpty, isEmpty]);
      for (final it in [
        "This couldn't be added",
        answered('keeps.$name')['said']! as String,
        'Choose another file',
        'Close',
      ]) {
        expect(find.text(it), findsOneWidget, reason: it);
      }
    });
  }

  testWidgets('a photo beside a lab report: the report is read, and the photo named, before adding and after', (
    tester,
  ) async {
    await openAdding(tester);
    adding.says[review] = 'report.review';
    adding.says['POST jobs/1/add'] = 'report.review.saved';
    await tester.pickFile(['quest.pdf', 'letter.jpg']);
    await tester.later();
    final photo = find.textContaining('“letter.jpg”. Add it again by itself to keep it as a document.');
    expect([find.text('28 new records').evaluate().length, photo.evaluate().length], [1, 1]);
    expect(find.text(page), findsNothing);
    await tester.pushes('Add 28 records');
    await tester.saysTheyreBens();
    await tester.pumpAndSettle();
    expect([find.text('28 records added').evaluate().length, photo.evaluate().length], [1, 1]);
  });

  testWidgets('an engine that offers none: as before', (tester) async {
    await openAdding(tester);
    adding.says[review] = 'payments.none';
    await tester.pickFile();
    expect([find.text(page).evaluate(), find.text('Choose another file').evaluate().length], [isEmpty, 1]);
  });

  testWidgets('two pictures: pages of one document, or one each, by their own names', (tester) async {
    await openAdding(tester);
    await toKeep(tester, as: 'pages');
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, pagesOfOne)).value, isTrue);
    expect(title(), findsOneWidget);
    expect(find.text(page), findsOneWidget);
    await tester.tapOn(find.text(pagesOfOne));
    expect(find.text('Keep them in Papers?'), findsOneWidget);
    expect([title().evaluate(), find.text("Each one is called by its file's name.").evaluate().length], [isEmpty, 1]);
    await tester.tapOn(find.text(pagesOfOne));
    await tester.enterText(title(), 'Discharge letter');
    adding.says[keep] = 'keeps.pages.kept';
    await tester.pushes('Save');
    await tester.undated();
    expect(sent(), recorded['keeps.pages.kept']!['body']);
    expect(
      [find.text('See it').evaluate().length, find.textContaining('“Discharge letter”').evaluate().length],
      [1, 1],
    );
  });

  testWidgets('pictures and a PDF are never one document: each is named at the end, and none to be seen first', (
    tester,
  ) async {
    await openAdding(tester);
    await toKeep(tester, as: 'each');
    expect(title(), findsNothing);
    expect(find.text("Each one is called by its file's name."), findsOneWidget);
    await tester.tapOn(find.text(pagesOfOne));
    adding.says[keep] = 'keeps.each.kept';
    await tester.pushes('Save');
    await tester.undated();
    expect(sent(), recorded['keeps.each.kept']!['body']);
    for (final it in ['3 documents are kept in Documents.', 'IMG_4023', 'IMG_4024', 'leaflet']) {
      expect(find.text(it), findsOneWidget, reason: it);
    }
    expect(find.text('See it'), findsNothing);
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
    await tester.pushes('Keep in Papers? Letter from the clinic.jpg');
    await tester.pumpAndSettle();
    expect(find.text(page), findsOneWidget);
    await tester.back(); // nothing is typed
    expect(find.text('Keep in Papers? Letter from the clinic.jpg'), findsOneWidget);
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
    expect([find.text(page).evaluate(), find.textContaining('clinic.jpg').evaluate()], [isEmpty, isEmpty]);
  });

  for (final (what, no) in [
    ('here already', (409, answered('keeps.letter.here'))),
    ('there is no room', (507, <String, Object?>{'detail': 'There is no room.'})),
  ]) {
    testWidgets('refused, as $what: said, and what was typed stays', (tester) async {
      await openAdding(tester);
      await toKeep(tester);
      await tester.enterText(title(), 'Letter');
      adding.says[keep] = no;
      await tester.pushes('Save');
      await tester.undated();
      expect(find.text(no.$2['detail'] as String), findsOneWidget);
      expect(tester.widget<TextField>(title()).controller!.text, 'Letter');
      adding.says[keep] = 'keeps.letter.kept';
      await tester.pushes('Save');
      expect(find.text('Saved'), findsOneWidget);
    });
  }

  testWidgets('the answer got lost, and it was kept: the engine is asked, and it is not sent twice', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding.says[keep] = () {
      adding.says[review] = 'keeps.letter.saved';
      return FakeAdding.lost;
    };
    await tester.pushes('Save');
    await tester.undated();
    expect([find.text('1 document kept').evaluate().length, adding.all(keep).length], [1, 1]);
    expect(find.text(brokeSaid), findsNothing);
  });

  testWidgets('the answer got lost, and it was not kept: said, and Save sends it once more', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding.says[keep] = FakeAdding.lost;
    await tester.pushes('Save');
    await tester.undated();
    expect(find.text("That didn't work, and nothing was saved. Try again."), findsOneWidget);
    adding.says[keep] = 'keeps.letter.kept';
    await tester.pushes('Save');
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('locked while it is being kept: what came of it shows only once it is open again', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding
      ..says[keep] = 'keeps.letter.kept'
      ..holds[keep] = Completer();
    await tester.pushes('Save');
    await tester.undated();
    expect(find.text('Saving…'), findsOneWidget);
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    world.now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await tester.moves();
    adding.says[review] = 'keeps.letter.saved';
    adding.holds[keep]!.complete();
    await tester.moves();
    expect(find.text('1 document kept'), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.moves();
    expect(find.text('1 document kept'), findsOneWidget);
    expect(find.textContaining('allergies'), findsNothing); // a picture has none
  });

  testWidgets('its page was left while it was kept, and it was undone since: its line goes', (tester) async {
    await openAdding(tester);
    await toKeep(tester);
    adding
      ..says[keep] = 'keeps.letter.kept'
      ..holds[keep] = Completer();
    await tester.pushes('Save');
    await tester.undated();
    await tester.back();
    adding.holds[keep]!.complete();
    await tester.moves();
    const line = 'Added: Letter from the clinic.jpg';
    expect(find.text(line), findsOneWidget);
    final its = ((answered('keeps.imports.undone')['imports']! as List).last as Map).cast<String, Object?>();
    adding.says['GET imports'] = (
      200,
      {
        'imports': [
          {...its, 'job': 1},
        ],
      },
    );
    await tester.awayFor(const Duration(seconds: 1));
    expect(find.text(line), findsNothing);
  });

  testWidgets('a stop that comes as it was just read leaves nothing behind', (tester) async {
    await openAdding(tester);
    await tester.pickFile(['letter.jpg']);
    adding.says['POST stop'] = (200, {'stopped': false});
    adding.says['POST jobs/1/discard'] = (200, <String, Object?>{});
    adding.says[review] = 'keeps.letter';
    await tester.pushes('Stop');
    await tester.pumpAndSettle();
    expect([find.text('Stopped').evaluate().length, adding.all('POST jobs/1/discard').length], [1, 1]);
  });

  everyoneCanUse(
    'the page for two photos',
    last: "Don't keep them",
    show: (tester) async {
      await openAdding(tester);
      await toKeep(tester, as: 'pages');
    },
  );
  everyoneCanUse(
    'its end',
    last: 'Done',
    show: (tester) async {
      await openAdding(tester);
      await toKeep(tester);
      adding.says[keep] = 'keeps.letter.kept';
      await tester.pushes('Save');
      await tester.undated();
    },
  );
}
