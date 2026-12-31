import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/screens/documents/document_page.dart';
import 'package:sanguity_app/page_picture.dart';

import 'documents_app.dart';
import 'fake_asker.dart';
import 'fake_documents.dart';
import 'fake_world.dart';
import 'small_phone.dart';

void main() {
  const letter = 'Letter from Dr. Ana Pérez', record = 'Hospital record, all of it';
  final letterId = documentOf('clinic', letter);

  Future<void> openPages(WidgetTester tester, String book, String title, {void Function()? as}) async {
    smallPhone(tester);
    await openDocuments(tester, [book], as: as);
    await tester.openOne(title);
  }

  /// To where the page [n] is in sight.
  Future<void> to(WidgetTester tester, String page) async {
    for (var i = 0; i < 40 && find.text(page).hitTestable().evaluate().isEmpty; i++) {
      await tester.down(200);
    }
    expect(find.text(page), findsOneWidget);
  }

  group('what is decoded', () {
    test('the width asked for: the screen in real pixels, in steps, twice as sharp and no more', () {
      expect(
        [pixelsFor(328, 1, 1), pixelsFor(328, 3, 1), pixelsFor(328, 3, 2), pixelsFor(328, 3, 4)],
        [400, 1000, 2000, 2000],
      );
      expect([pixelsFor(560, 4, 2), pixelsFor(560, 9, 2)], [4096, 4096]);
    });

    test('a size that is shown', () {
      expect(pageSize(pngOf(400, 566, const []), asked: 400), (width: 400, height: 566));
      expect(pageSize(pngOf(4096, 4096, const []), asked: 4096), (width: 4096, height: 4096));
    });

    for (final (what, png, asked) in [
      ('wider than asked', pngOf(401, 9, const []), 400),
      ('wider than any', pngOf(4097, 9, const []), 9999),
      ('higher than any', pngOf(400, 4097, const []), 400),
      ('of no width', pngOf(0, 9, const []), 400),
      ('a JPEG', Uint8List.fromList([0xFF, 0xD8, 0xFF, ...List.filled(99, 0)]), 400),
      ('a web page', Uint8List.fromList('<html>${' ' * 99}'.codeUnits), 400),
      ('nothing', Uint8List(0), 400),
      ('only a head', Uint8List.sublistView(pngOf(400, 9, const []), 0, 33), 400),
      ('more bytes than any', Uint8List(12 * 1024 * 1024 + 1)..setAll(0, pngOf(400, 9, const [])), 400),
    ]) {
      test('not $what', () => expect(pageSize(png, asked: asked), isNull));
    }
  });

  testWidgets('one under the other, each with its number, and named for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await openPages(tester, 'clinic', 'Consent form');
    await to(tester, 'Page 1 of 3');
    await tester.drawn();
    expect(find.semantics.byLabel('Page 1 of 3, Consent form'), findsOneWidget);
    await to(tester, 'Page 3 of 3');
    await tester.drawn();
    expect(find.semantics.byLabel('Page 3 of 3, Consent form'), findsOneWidget);
    expect({for (final page in documents.pages) (page.n, page.width)}, {(1, 400), (2, 400), (3, 400)});
    semantics.dispose();
  });

  testWidgets('400 pages scrolled fast: one is made at a time, few are asked for, and few are held', (tester) async {
    await openPages(tester, 'ben', record);
    await to(tester, 'Page 1 of 400');
    final held = picturesHeld();
    var most = 0;
    for (var i = 0; i < 25; i++) {
      await tester.fling(thePage, const Offset(0, -500), 8000);
      for (var frame = 0; frame < 20; frame++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await tester.pump(const Duration(milliseconds: 32));
        most = held.length > most ? held.length : most;
      }
    }
    await tester.pumpAndSettle();
    await tester.drawn();
    final last = documents.pages.last.n;
    expect(last, greaterThan(60));
    expect(documents.most, 1);
    expect(documents.pages.length, lessThan(last));
    expect(most, inInclusiveRange(1, 12)); // two for each that's drawn: the page's own and the screen's
    expect(pictures, findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.drawn();
    expect(held, isEmpty);
  });

  testWidgets("one that can't be shown doesn't stop the others, and has nothing to try", (tester) async {
    await openPages(
      tester,
      'clinic',
      'Consent form',
      as: () {
        documents.page = (_, n, width) => n == 1 ? refusedAs('clinic.page.refused') : (200, pagePng(width));
      },
    );
    await to(tester, 'Page 1 of 3');
    expect([there("This page can't be shown."), there('Try again')], [true, false]);
    await to(tester, 'Page 2 of 3');
    await tester.drawn();
    expect(pictures, findsWidgets);
  });

  testWidgets('one that is busy says so, and then works', (tester) async {
    var busy = true;
    await openPages(
      tester,
      'clinic',
      'Consent form',
      as: () {
        documents.page = (_, n, width) => busy && n == 1 ? refusedAs('clinic.page.reading') : (200, pagePng(width));
      },
    );
    await to(tester, 'Page 1 of 3');
    expect(there("A file is being read. Try again when it's done."), isTrue);
    busy = false;
    await tester.tapThe(find.text('Try again').first);
    await tester.drawn();
    expect([there('Try again'), pictures.evaluate().isNotEmpty], [false, true]);
  });

  for (final status in [500, 507]) {
    testWidgets('one that went wrong, $status, can be tried again', (tester) async {
      await openPages(
        tester,
        'ben',
        'Chest X-ray report',
        as: () => documents.page = (_, _, _) => (status, {'detail': 'It went wrong.'}),
      );
      await to(tester, 'Page 1 of 1');
      expect(there('It went wrong.'), isTrue);
      documents.page = null;
      await tester.tapThe(find.text('Try again'));
      await tester.drawn();
      expect([there('It went wrong.'), pictures.evaluate().length], [false, 1]);
    });
  }

  for (final (what, png) in [
    ('too wide', pagePng(600)),
    ('too high', pagePng(400, 5000)),
    ('no PNG', Uint8List.fromList(List.filled(500, 65))),
    ('a PNG of nothing', pngOf(400, 566, List.filled(200, 7))),
  ]) {
    testWidgets("$what: this can't be shown", (tester) async {
      await openPages(tester, 'ben', 'Chest X-ray report', as: () => documents.page = (_, _, _) => (200, png));
      await to(tester, 'Page 1 of 1');
      await tester.drawn();
      expect([there(notShownSaid), pictures.evaluate()], [true, isEmpty]);
      documents.page = null;
      await tester.tapThe(find.text('Try again'));
      await tester.drawn();
      expect([there(notShownSaid), pictures.evaluate().length], [false, 1]);
    });
  }

  group('the lock', () {
    testWidgets('the pictures go before anything is drawn again, the engine drops its own, and they come back', (
      tester,
    ) async {
      final held = picturesHeld();
      await openPages(tester, 'clinic', 'Consent form');
      await to(tester, 'Page 1 of 3');
      await tester.drawn();
      expect(held, isNotEmpty);
      final forgets = world.forgets;
      await appIs(AppLifecycleState.paused);
      expect(held, isEmpty);
      await tester.pump();
      expect(world.forgets, forgets + 1);
      await tester.locks();
      expect(find.byWidgetPredicate((it) => it is RawImage && it.image != null, skipOffstage: false), findsNothing);
      expect(held, isEmpty);
      await tester.unlocks();
      await tester.drawn();
      expect(held, isNotEmpty);
    });

    testWidgets('a picture that comes late, behind it, is dropped', (tester) async {
      final id = documentOf('ben', 'Chest X-ray report');
      final held = picturesHeld();
      final late = Completer<void>();
      await openPages(
        tester,
        'ben',
        'Chest X-ray report',
        as: () {
          documents.holds['GET documents/$id/pages/1?width=400'] = late;
        },
      );
      await to(tester, 'Page 1 of 1');
      expect(documents.pages, hasLength(1));
      await tester.locks();
      late.complete();
      await tester.drawn();
      expect(held, isEmpty);
      await tester.unlocks();
      await tester.drawn();
      expect([documents.pages.length, pictures.evaluate().length], [2, 1]);
    });
  });

  testWidgets('under another page none is held, and back on top they are there', (tester) async {
    final held = picturesHeld();
    await openPages(tester, 'ben', 'After-visit letter');
    await to(tester, 'Page 1 of 2');
    await tester.drawn();
    expect(held, isNotEmpty);
    await tester.drag(thePage, const Offset(0, 3000));
    await tester.drawn();
    await tester.tapThe(find.text('Its record on the Timeline'));
    await tester.pumpAndSettle();
    expect(held, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await to(tester, 'Page 1 of 2');
    await tester.drawn();
    expect(held, isNotEmpty);
  });

  testWidgets('the person is gone: so is the page, its pictures, and one that comes late', (tester) async {
    smallPhone(tester);
    final held = picturesHeld();
    final late = Completer<void>(), id = documentOf('ben', 'After-visit letter');
    await openDocuments(tester, [
      'ben',
      'ada',
    ], as: () => documents.holds['GET documents/$id/pages/2?width=400'] = late);
    await tester.openOne('After-visit letter');
    await to(tester, 'Page 1 of 2');
    await tester.down(300);
    expect([held.isNotEmpty, documents.making], [true, 1]);
    world
      ..data = Kept(world.data!.key, ['Ada'], ids: [2])
      ..openKey = null
      ..tellAgain();
    await tester.pumpAndSettle();
    late.complete();
    await tester.drawn();
    expect([held, there('After-visit letter')], [isEmpty, false]);
  });

  group('how many there are', () {
    final count = 'GET documents/$letterId/pages';

    testWidgets('is asked once, after the first page, with a quiet wait', (tester) async {
      final held = Completer<void>();
      await openPages(tester, 'clinic', letter, as: () => documents.holds[count] = held);
      await to(tester, 'Counting the pages…');
      expect(there('Page 1'), isTrue);
      final asked = documents.asked.where((ask) => ask.startsWith('GET documents/$letterId/pages')).toList();
      expect(asked, ['$count/1?width=400', count]);
      held.complete();
      await tester.drawn();
      expect([there('Page 1 of 3'), there('Counting the pages…')], [true, false]);
      await to(tester, 'Page 3 of 3');
      expect(documents.times(count), 1);
    });

    testWidgets("can't be told just now: the first page stays, and it's tried again", (tester) async {
      await openPages(tester, 'clinic', letter, as: () => documents.now(count, 'clinic.count.busy'));
      await to(tester, "A file is being read. Try again when it's done.");
      expect(there('Page 1'), isTrue);
      documents.now(count, 'clinic.count');
      await tester.tapThe(find.text('Try again'));
      await tester.drawn();
      expect(there('Page 1 of 3'), isTrue);
    });

    for (final locks in [false, true]) {
      testWidgets('once known it stays, though the engine forgot it${locks ? ' at the lock' : ''}', (tester) async {
        final id = documentOf('ben', record);
        await openPages(tester, 'ben', record);
        await to(tester, 'Page 3 of 400');
        double at() => tester
            .state<ScrollableState>(find.descendant(of: thePage, matching: find.byType(Scrollable)).first)
            .position
            .pixels;
        final before = at();
        recordedDocuments['forgotten'] = {
          'status': 200,
          'answer': {...answeredDocument('ben.$record'), 'pages': null},
        };
        documents.now('GET documents/$id', 'forgotten');
        if (locks) {
          await tester.locks();
          await tester.unlocks();
        } else {
          await appIs(AppLifecycleState.paused);
          await appIs(AppLifecycleState.resumed);
        }
        await tester.pumpAndSettle();
        await tester.drawn();
        expect(documents.times('GET documents/$id'), greaterThan(1));
        expect([there('Page 3 of 400'), at(), there('Counting the pages…')], [true, before, false]);
        expect(documents.times('GET documents/$id/pages'), 0);
      });
    }

    testWidgets("couldn't be told as something went wrong: the pages stay, and it's tried again", (tester) async {
      recordedDocuments['wrong'] = {
        'status': 500,
        'answer': {'detail': 'It went wrong.'},
      };
      await openPages(tester, 'clinic', letter, as: () => documents.now(count, 'wrong'));
      await to(tester, 'It went wrong.');
      expect([there('Page 1'), pictures.evaluate().length], [true, 1]);
      documents.now(count, 'clinic.count');
      await tester.tapThe(find.text('Try again'));
      await tester.drawn();
      expect(there('Page 1 of 3'), isTrue);
    });

    testWidgets("one that opens only with a password: the engine's words, and no pages", (tester) async {
      await openPages(
        tester,
        'clinic',
        letter,
        as: () {
          documents.now(count, 'clinic.count.password');
          documents.page = (_, _, _) => refusedAs('clinic.count.password');
        },
      );
      await tester.drawn();
      await to(tester, "This can't be shown. You can still save it to open it elsewhere.");
      expect([there('Page 1'), there('Try again')], [false, false]);
    });

    testWidgets("isn't known: one after the other, until there's none", (tester) async {
      await openPages(
        tester,
        'clinic',
        letter,
        as: () {
          documents.now(count, 'clinic.count.none');
          documents.page = (_, n, width) => n > 2 ? refusedAs('clinic.no.page') : (200, pagePng(width));
        },
      );
      await to(tester, 'Page 2');
      await tester.down(600);
      await tester.down(600);
      await tester.drawn();
      expect(
        [documents.pages.map((page) => page.n).toSet(), there('Page 3')],
        [
          {1, 2, 3},
          false,
        ],
      );
    });
  });

  testWidgets('the document is gone meanwhile, and nobody knows how many pages it had: that is said', (tester) async {
    await openPages(
      tester,
      'clinic',
      letter,
      as: () => documents
        ..now('GET documents/$letterId/pages', 'clinic.count.none')
        ..page = (_, _, _) => refusedAs('clinic.gone'),
    );
    await to(tester, 'Page 1');
    await tester.drawn();
    expect(there("That document isn't here any more."), isTrue);
  });

  testWidgets("gone before its pages were counted: that's said, with nothing to try again", (tester) async {
    await openPages(
      tester,
      'clinic',
      letter,
      as: () => documents
        ..now('GET documents/$letterId/pages', 'clinic.gone')
        ..page = (_, _, _) => refusedAs('clinic.gone'),
    );
    await to(tester, 'Page 1');
    await tester.drawn();
    await tester.down(600);
    // The page's own words, and those under it
    expect(find.text("That document isn't here any more.", skipOffstage: false), findsNWidgets(2));
    expect(find.text('Counting the pages…', skipOffstage: false), findsNothing);
    expect(
      find.descendant(of: find.byType(DocumentPage), matching: find.text('Try again', skipOffstage: false)),
      findsNothing,
    );
  });

  group('larger', () {
    double wide(WidgetTester tester) => tester.getSize(pictures.first).width;

    testWidgets('with the button: twice as wide, asked for twice as sharp, and back', (tester) async {
      await openPages(tester, 'ben', 'Chest X-ray report');
      await to(tester, 'Page 1 of 1');
      await tester.down(120);
      await tester.drawn();
      expect([wide(tester), find.byTooltip('Make page 1 smaller').evaluate()], [328, isEmpty]);
      await tester.tapThe(find.byTooltip('Make page 1 larger'));
      expect(wide(tester), 656);
      await tester.drawn();
      expect(documents.pages.last.width, 800);
      await tester.tapThe(find.byTooltip('Make page 1 larger'));
      await tester.tapThe(find.byTooltip('Make page 1 larger'));
      expect(wide(tester), 1312);
      expect(documents.pages.last.width, 800); // sharp up to twice
      expect(
        tester
            .widget<IconButton>(find.byWidgetPredicate((it) => it is IconButton && it.tooltip == 'Make page 1 larger'))
            .onPressed,
        isNull,
      );
      for (var i = 0; i < 3; i++) {
        await tester.tapThe(find.byTooltip('Make page 1 smaller'));
      }
      expect(wide(tester), 328);
    });

    testWidgets('its number and its buttons stay in sight all the way down, and go with it', (tester) async {
      await openPages(tester, 'clinic', 'Consent form');
      await to(tester, 'Page 1 of 3');
      await tester.drawn();
      final smaller = find.byTooltip('Make page 1 smaller'),
          top = tester.getTopLeft(thePage).dy + 4; // its circle is 40 in a target of 48
      for (var i = 0; i < 3; i++) {
        await tester.tapThe(find.byTooltip('Make page 1 larger'));
      }
      for (var i = 0; i < 6; i++) {
        await tester.down(200);
        expect(smaller.hitTestable(), findsOneWidget, reason: 'after ${(i + 1) * 200}');
        expect(tester.getTopLeft(smaller).dy, closeTo(top, 1));
        expect(tester.getTopLeft(find.text('Page 1 of 3')).dy, inInclusiveRange(top, top + 48));
      }
      // What was in the middle of the screen stays there
      final middle = tester.getRect(thePage).center;
      double part() {
        final its = tester.getRect(pictures.first);
        return (middle.dy - its.top) / its.height;
      }

      final before = part();
      await tester.tap(smaller);
      await tester.drawn();
      expect([wide(tester), part()], [984, closeTo(before, .01)]);
      expect(smaller.hitTestable(), findsOneWidget);
      for (var i = 0; i < 12 && smaller.hitTestable().evaluate().isNotEmpty; i++) {
        await tester.down(200);
      }
      await tester.down(60);
      expect(smaller.hitTestable(), findsNothing);
      expect(tester.getTopLeft(find.byTooltip('Make page 2 larger')).dy, closeTo(top, 1));
    });

    testWidgets('with a double tap, where it was tapped, and back', (tester) async {
      await openPages(tester, 'ben', 'Chest X-ray report');
      await to(tester, 'Page 1 of 1');
      await tester.down(120);
      await tester.drawn();
      Future<void> twice(Offset at) async {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at);
        await tester.drawn();
      }

      Offset place(Offset at) {
        final its = tester.getRect(pictures.first);
        return Offset((at.dx - its.left) / its.width, (at.dy - its.top) / its.height);
      }

      final its = tester.getRect(pictures.first), at = Offset(its.left + 250, its.top + 60), before = place(at);
      await twice(at);
      expect(wide(tester), 656);
      expect((place(at) - before).distance, lessThan(.01));
      await twice(at);
      expect(wide(tester), 328);
    });

    testWidgets('with two fingers, and what is between them stays there', (tester) async {
      await openPages(tester, 'ben', 'Chest X-ray report');
      await to(tester, 'Page 1 of 1');
      await tester.down(120);
      await tester.drawn();
      final its = tester.getRect(pictures.first), middle = Offset(its.center.dx, its.top + 90);
      final before = (middle.dy - its.top) / its.height;
      final one = await tester.startGesture(middle - const Offset(0, 30), pointer: 7);
      final two = await tester.startGesture(middle + const Offset(0, 30), pointer: 8);
      for (var i = 0; i < 9; i++) {
        await one.moveBy(const Offset(0, -5));
        await two.moveBy(const Offset(0, 5));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final asked = documents.pages.length;
      expect(wide(tester), closeTo(328 * 2.5, 60));
      final now = tester.getRect(pictures.first);
      expect((middle.dy - now.top) / now.height, closeTo(before, .02));
      expect((middle.dx - now.left) / now.width, closeTo(.5, .02));
      await one.up();
      await two.up();
      await tester.drawn();
      expect([documents.pages.length, documents.pages.last.width], [asked + 1, 800]);
    });

    testWidgets('with two fingers of which one stays: it is no scrolling', (tester) async {
      await openPages(tester, 'ben', 'Chest X-ray report');
      await to(tester, 'Page 1 of 1');
      await tester.down(120);
      await tester.drawn();
      final its = tester.getRect(pictures.first), at = Offset(its.center.dx, its.top + 40);
      final stays = await tester.startGesture(at, pointer: 7);
      final moves = await tester.startGesture(at + const Offset(0, 60), pointer: 8);
      for (var i = 0; i < 12; i++) {
        await moves.moveBy(const Offset(0, 5));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(wide(tester), closeTo(328 * 2, 60));
      await stays.up();
      await moves.up();
      await tester.drawn();
    });

    testWidgets('one finger scrolls the page, and a larger one sideways', (tester) async {
      await openPages(tester, 'ben', 'Chest X-ray report');
      await to(tester, 'Page 1 of 1');
      await tester.down(120);
      await tester.drawn();
      await tester.tapThe(find.byTooltip('Make page 1 larger'));
      final before = tester.getTopLeft(pictures.first);
      await tester.dragFrom(tester.getRect(thePage).center, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect([tester.getTopLeft(pictures.first).dx < before.dx - 90, wide(tester)], [true, 656]);
      await tester.dragFrom(tester.getRect(thePage).center, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pictures.first).dy, lessThan(before.dy - 40));
    });
  });

  everyoneCanUse(
    'pages',
    last: 'Page 1 of 1',
    show: (tester) async {
      await openDocuments(tester, ['ben']);
      await tester.openOne('Chest X-ray report');
      for (var i = 0; i < 40 && !there('Page 1 of 1'); i++) {
        await tester.down(200);
      }
    },
  );
  everyoneCanUse(
    'a page that is busy',
    last: 'Page 1 of 1',
    show: (tester) async {
      await openDocuments(tester, ['ben'], as: () => documents.page = (_, _, _) => refusedAs('clinic.page.reading'));
      await tester.openOne('Chest X-ray report');
      for (var i = 0; i < 40 && !there('Page 1 of 1'); i++) {
        await tester.down(200);
      }
    },
  );
}
