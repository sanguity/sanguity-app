import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/document_copy.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'documents_app.dart';
import 'fake_asker.dart';
import 'fake_documents.dart';
import 'fake_records.dart';
import 'fake_scans.dart';
import 'fake_world.dart';
import 'labs_app.dart' show labsForEveryone;
import 'timeline_app.dart' as timeline;
import 'timeline_app.dart' show Taps;

/// Its save sheet stays up until the test says what came of it.
class _Sheet extends World {
  Completer<bool>? up;
  final paths = <String>[];

  @override
  Future<bool> saveFile(String path, String name) async {
    paths.add(path);
    return await up?.future ?? await super.saveFile(path, name);
  }
}

void main() {
  final notes = documentOf('ben', 'Quorvane visit notes');
  final copied = 'POST documents/$notes/copy', done = 'POST documents/$notes/copy/done';
  final save = find.textContaining('Save a copy (');

  Future<_Sheet> openNotes(WidgetTester tester, {Completer<bool>? up}) async {
    final phone = _Sheet()..up = up;
    await openDocuments(tester, ['ben'], on: phone);
    await tester.openOne('Quorvane visit notes');
    return phone;
  }

  testWidgets('in words: its title, day, lines, text, and that anyone can read a copy', (tester) async {
    await openNotes(tester);
    for (final said in ['Quorvane visit notes', 'Kind', 'Report', 'Anyone with this file can read it.']) {
      expect(find.text(said), findsWidgets, reason: said);
    }
    await tester.scrollUntilVisible(
      find.textContaining('Iron tablets each morning'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(documents.pages, isEmpty);
  });

  testWidgets(
    'a scan whose words are being read: what its page says of them is asked for again once one more is read',
    (tester) async {
      (int, Object?) scan(String name) => (200, recordedScans[name]!['answer']);
      String saidIn(String name) => (recordedScans[name]!['answer'] as Map)['words_said'] as String;
      final get = 'GET documents/$notes';
      await openDocuments(
        tester,
        ['ben'],
        on: World()..scans.words = 'words.two',
        as: () => documents.more['1 $get'] = scan('unread'),
      );
      world.scans.telling = Completer(); // that it's being read comes after the document
      await tester.openOne('Quorvane visit notes');
      world.scans.telling!.complete();
      await tester.drawn();
      expect(there(saidIn('unread')), isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.drawn();
      expect(documents.times(get), 1); // each time it's opened is written down
      documents.more['1 $get'] = scan('unreadable');
      world.scans.words = 'words.read';
      await tester.pump(const Duration(seconds: 5));
      await tester.drawn();
      expect(there(saidIn('unreadable')), isTrue);
      expect(documents.times(get), 2);
    },
  );

  testWidgets('a record it belongs to opens, and from there the document', (tester) async {
    final phone = _Sheet();
    await openDocuments(tester, ['ben'], on: phone);
    await tester.openOne('Quorvane visit notes');
    expect(there('Belongs to'), isFalse); // one record of the same title and day: that isn't said again
    await tester.tapThe(find.text('Its record on the Timeline'));
    expect(documents.asked.last, 'GET records/240');
    expect(there('Papers'), isTrue);
    await tester.tapThe(find.text('Quorvane visit notes').last);
    expect(documents.times('GET documents/$notes'), 2);
  });

  testWidgets("from the Timeline: a record's document opens", (tester) async {
    final letter = idOf('clinic.list', 'After-visit letter');
    recorded['doc'] = {
      'status': 200,
      'answer': {
        ...answered('clinic.record.$letter'),
        'docs': [
          {'id': notes, 'title': 'After-visit summary'},
        ],
      },
    };
    final records = clinic()..shows['records/$letter'] = 'doc';
    await timeline.openTimeline(tester, records);
    timeline.world.documents = documents = FakeDocuments(['ben']);
    await tester.open('After-visit letter');
    await tester.tapOn(find.text('After-visit summary'));
    expect(documents.asked, ['GET documents/$notes']);
    expect(there('Anyone with this file can read it.'), isTrue);
  });

  testWidgets("one that can't be shown: why, and it can still be saved", (tester) async {
    await openDocuments(tester, ['clinic']);
    await tester.openOne('After-visit page');
    expect(there("This can't be shown. You can still save it to open it elsewhere."), isTrue);
    expect(save, findsOneWidget);
  });

  testWidgets('a damaged one: why, and no button that could only fail', (tester) async {
    final damagedSaid = answeredDocument('clinic.damaged')['said'] as String;
    final id = documentOf('clinic', 'Document');
    await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents/$id', 'clinic.damaged'));
    await tester.openOne('Document');
    expect([there(damagedSaid), save.evaluate(), there('Anyone with this file can read it.')], [true, isEmpty, false]);
  });

  testWidgets('whether it can be saved is the engine\'s to say, whatever else it says', (tester) async {
    final id = documentOf('clinic', 'After-visit page');
    recordedDocuments['unsaved'] = {
      'status': 200,
      'answer': {...answeredDocument('clinic.After-visit page'), 'saves': false},
    };
    await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents/$id', 'unsaved'));
    await tester.openOne('After-visit page');
    expect([save.evaluate(), there('Anyone with this file can read it.')], [isEmpty, false]);
  });

  testWidgets("one that isn't there any more says so, with nothing to try", (tester) async {
    final id = documentOf('clinic', 'Document');
    await openDocuments(tester, ['clinic'], as: () => documents.now('GET documents/$id', 'clinic.gone'));
    await tester.openOne('Document');
    expect([there("That document isn't here any more."), there('Try again')], [true, false]);
  });

  group('a copy', () {
    testWidgets('saved: the sheet got the engine\'s file, which then goes', (tester) async {
      final phone = await openNotes(tester);
      await tester.tapThe(save);
      expect(phone.paths, ['/app/sanguity/tmp/document/2026-12-09 Quorvane visit notes.txt']);
      expect(phone.saved, ['2026-12-09 Quorvane visit notes.txt']);
      expect([there(copySavedSaid), documents.times(done)], [true, 1]);
    });

    testWidgets('cancelled: nothing is said, and it goes', (tester) async {
      final phone = await openNotes(tester)
        ..saves = false;
      await tester.tapThe(save);
      expect([phone.paths.length, documents.times(done), there(copySavedSaid)], [1, 1, false]);
      expect(
        tester.widget<OutlinedButton>(find.ancestor(of: save, matching: find.byType(OutlinedButton))).enabled,
        isTrue,
      );
    });

    testWidgets("the phone couldn't: its words, and it goes", (tester) async {
      final phone = await openNotes(tester);
      phone.saveFails = true;
      await tester.tapThe(save);
      expect([there(saveSaid), documents.times(done)], [true, 1]);
    });

    testWidgets("the engine couldn't: its words, and no sheet", (tester) async {
      final phone = await openNotes(tester);
      documents.now(copied, 'clinic.copy.damaged');
      await tester.tapThe(save);
      expect(
        [
          there(recordedDocuments['clinic.copy.damaged']!['answer']['detail'] as String),
          phone.paths,
          documents.times(done),
        ],
        [true, isEmpty, 1],
      );
    });

    for (final name in ['../profile.json', '', 'a/b']) {
      testWidgets('a name that is a path, "$name": no sheet', (tester) async {
        final phone = await openNotes(tester);
        recordedDocuments['odd'] = {
          'status': 200,
          'answer': {'name': name},
        };
        documents.now(copied, 'odd');
        await tester.tapThe(save);
        expect([phone.paths, documents.times(done)], [isEmpty, 1]);
      });
    }

    testWidgets('a second tap makes no second one', (tester) async {
      final up = Completer<bool>(), phone = await openNotes(tester, up: up);
      await tester.tapThe(save);
      await tester.tapThe(save);
      expect([phone.paths.length, documents.times(copied), documents.times(done)], [1, 1, 0]);
      up.complete(true);
      await tester.drawn();
      expect(documents.times(done), 1);
    });

    testWidgets('locked while the sheet is up: it goes at once', (tester) async {
      final up = Completer<bool>(), phone = await openNotes(tester, up: up);
      await tester.tapThe(save);
      await tester.locks();
      expect(documents.times(done), 1);
      up.completeError(PhoneFailed(saveSaid));
      await tester.unlocks();
      expect([there(copyUnsureSaid), documents.times(done), phone.paths.length], [true, 1, 1]);
    });

    testWidgets('only covered by the sheet, as on Android: it stays until the sheet is done', (tester) async {
      final up = Completer<bool>();
      await openNotes(tester, up: up);
      await tester.tapThe(save);
      await appIs(AppLifecycleState.paused);
      await tester.pump();
      expect(documents.times(done), 0);
      up.complete(true);
      await appIs(AppLifecycleState.resumed);
      await tester.drawn();
      expect([documents.times(done), there(copySavedSaid)], [1, true]);
    });

    testWidgets('left before it was made: no sheet, it goes, and the person is told', (tester) async {
      final phone = await openNotes(tester);
      final held = documents.holds[copied] = Completer();
      await tester.tapThe(save);
      await appIs(AppLifecycleState.paused);
      held.complete();
      await tester.pump();
      expect([phone.paths, documents.times(done)], [isEmpty, 1]);
      await appIs(AppLifecycleState.resumed);
      await tester.drawn();
      expect(there(copyLeftSaid), isTrue);
    });

    testWidgets('the page closed while the sheet is up: it goes at once', (tester) async {
      final up = Completer<bool>();
      await openNotes(tester, up: up);
      await tester.tapThe(save);
      await tester.back();
      expect(documents.times(done), 1);
      up.complete(true);
      await tester.drawn();
    });

    for (final (moment, then) in <(String, Future<void> Function(WidgetTester))>[
      ('the lock', (tester) => tester.locks()),
      ('the page closing', (tester) => tester.back()),
    ]) {
      testWidgets("it couldn't be cleared: that is tried again at $moment", (tester) async {
        await openNotes(tester);
        documents.doneFails = 1;
        await tester.tapThe(save);
        expect([there(copySavedSaid), documents.times(done)], [true, 1]);
        await then(tester);
        await tester.drawn();
        expect(documents.times(done), 2);
        if (moment == 'the lock') await tester.unlocks();
        await tester.pumpWidget(const SizedBox());
        await tester.drawn();
        expect(documents.times(done), 2); // it's gone, so nothing more
      });
    }

    testWidgets('the page closed before it was made: no sheet, and it goes', (tester) async {
      final phone = await openNotes(tester);
      final held = documents.holds[copied] = Completer();
      await tester.tapThe(save);
      await tester.back();
      held.complete();
      await tester.drawn();
      expect([phone.paths, documents.times(done) > 0], [isEmpty, true]);
      expect(documents.asked.last, done);
    });
  });

  testWidgets('locked: nothing of it is there for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await openNotes(tester);
    await tester.locks();
    expect(find.semantics.byLabel(RegExp('Quorvane|Iron')), findsNothing);
    expect(lock.state, LockState.locked);
    semantics.dispose();
  });

  labsForEveryone(
    'a text',
    has: 'Anyone with this file can read it.',
    show: (tester) async {
      await openDocuments(tester, ['ben']);
      await tester.openOne('Quorvane visit notes');
    },
  );
  labsForEveryone(
    'a long name',
    has: 'Belongs to',
    show: (tester) async {
      await openDocuments(tester, ['long']);
      await tester.openOne((answeredDocument('long.list')['rows'] as List).cast<Map>().first['title'] as String);
    },
  );
}
