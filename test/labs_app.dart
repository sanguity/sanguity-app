import 'dart:ui' show FlutterView;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_asker.dart';
import 'fake_labs.dart';
import 'fake_world.dart';
import 'small_phone.dart';

// The whole app on its Labs, for the tests of what's there.

late World world;
late FakeAsker asker;
late Lock lock;
late Engine engine;
late FakeLabs labs;

/// The app opened, on Labs, with one person for each of these books of answers.
Future<void> openLabs(WidgetTester tester, List<String> books, {bool settles = true, void Function()? as}) async {
  await appIs(AppLifecycleState.resumed);
  final key = newKey();
  labs = FakeLabs({for (final (index, book) in books.indexed) index + 1: book});
  world = World()
    ..data = Kept(key, [
      ...const ['Ben', 'Ada', 'Cleo'].take(books.length),
    ])
    ..keys = KeyThere([key])
    ..labs = labs;
  asker = FakeAsker();
  lock = newLock(asker, world.sinceStart);
  as?.call();
  await tester.pumpWidget(
    SanguityApp(open: () => engine = world.engine(), phone: world, lock: lock, folder: '/app', cache: '/nowhere'),
  );
  await tester.pumpAndSettle();
  await tester.tap(tab('Labs'));
  settles ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 300));
}

Finder tab(String said) => find.descendant(of: find.byType(NavigationBar), matching: find.text(said));

/// By what a screen reader calls it.
Finder called(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}'));

extension Taps on WidgetTester {
  Future<void> tapOn(Finder what, {bool settles = true}) async {
    if (what.hitTestable().evaluate().isEmpty) {
      await ensureVisible(what);
      await pumpAndSettle();
    }
    await reads(what);
    await tap(what);
    settles ? await pumpAndSettle() : await pump(const Duration(milliseconds: 300));
  }

  /// Until it's there.
  Future<void> scrollTo(Finder what) async {
    while (what.evaluate().isEmpty) {
      await drag(theList, const Offset(0, -200));
      await pumpAndSettle();
    }
    await ensureVisible(what.first);
    await pumpAndSettle();
  }

  /// Scrolls the list until that's there, and taps it.
  Future<void> openLab(String name) async {
    await scrollTo(find.text(name));
    await tapOn(find.text(name).first);
  }

  /// Behind the lock, after an hour away, with the phone saying no.
  Future<void> locks() async {
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    world.now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await pump(const Duration(seconds: 1));
  }

  /// Another profile, whatever still loads.
  Future<void> choose(String from, String to) async {
    await tap(find.text(from));
    await pump();
    await pump(const Duration(seconds: 1));
    await tap(find.text(to).last);
    await pump();
    await pump(const Duration(seconds: 1));
  }

  Future<void> back() async {
    await binding.handlePopRoute();
    await pumpAndSettle();
  }

  /// Away behind another app, and back [after] so long.
  Future<void> awayFor(Duration after) async {
    await appIs(AppLifecycleState.paused);
    world.now += after;
    await pump();
    await appIs(AppLifecycleState.resumed);
    await pumpAndSettle();
  }

  /// All that's drawn on the page as it's scrolled to its end, screen by screen.
  Future<List<String>> allSaid({Future<void> Function()? each}) async {
    final said = <String>[];
    while (true) {
      for (final text in renderObjectList<RenderParagraph>(find.byType(RichText))) {
        final it = asSaid(text.text.toPlainText());
        if (!said.contains(it)) said.add(it);
      }
      await each?.call();
      final at = state<ScrollableState>(theList).position;
      if (at.extentAfter == 0) return said;
      at.jumpTo((at.pixels + at.viewportDimension * .6).clamp(0, at.maxScrollExtent));
      await pumpAndSettle();
    }
  }
}

/// Drawn words as they were before whole() kept a value on one line.
String asSaid(String drawn) => drawn.replaceAll('\u00a0', ' ').replaceAll('\u2060', '');

/// What scrolls up and down, on the page in front.
Finder get theList =>
    find.byWidgetPredicate((it) => it is Scrollable && it.axisDirection == AxisDirection.down).hitTestable().last;

/// That the words in front stand out enough from what's behind them, but for those the list's edge cuts: what's behind the
/// edge would be measured with them. The longest, which the next screenful may cut too, are measured all the same. [whole] is
/// told of each, and whether it was measured by now.
Future<void> expectContrast(WidgetTester tester, [Map<String, bool>? whole]) =>
    expectLater(tester, meetsGuideline(_ContrastButCut(tester, whole ?? {})));

class _ContrastButCut extends MinimumTextContrastGuideline {
  const _ContrastButCut(this.tester, this.whole);
  final WidgetTester tester;
  final Map<String, bool> whole;

  @override
  bool isNodeOffScreen(Rect paintBounds, FlutterView window) {
    final its = paintBounds.deflate(4), list = tester.getRect(theList); // it comes with 4 around it
    bool cuts(double edge) => its.top < edge && its.bottom > edge;
    final isCut = its.height < list.height * .4 && (cuts(list.top) || cuts(list.bottom));
    for (final words in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
      if ((words.localToGlobal(Offset.zero) - its.topLeft).distance > 1) continue;
      whole.update(words.text.toPlainText(), (was) => was || !isCut, ifAbsent: () => !isCut);
    }
    return isCut || super.isNodeOffScreen(paintBounds, window);
  }
}

/// One test for each of light and dark, and text at 100% and 200%, on a small phone: on each screenful down to the end
/// nothing overflows or is cut short, and Flutter's guidelines hold; what can be tapped is 48 by 48.
void labsForEveryone(String name, {required String has, required Future<void> Function(WidgetTester) show}) {
  for (final brightness in Brightness.values) {
    for (final text in [1.0, 2.0]) {
      testWidgets('$name, ${brightness.name}, text at ${text * 100}%: it fits, and everyone can use it', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        smallPhone(tester, brightness: brightness, text: text);
        await show(tester);
        final whole = <String, bool>{};
        final said = await tester.allSaid(
          each: () async {
            expect(tester.takeException(), isNull);
            for (final text in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
              expect(text.didExceedMaxLines, isFalse, reason: text.text.toPlainText());
              expect(text.size.width, lessThanOrEqualTo(360), reason: text.text.toPlainText());
            }
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectContrast(tester, whole);
          },
        );
        expect(said, contains(has));
        expect([
          for (final MapEntry(:key, :value) in whole.entries)
            if (!value) key,
        ], isEmpty); // each was measured once
        expect(await tooSmall(tester), isEmpty);
        semantics.dispose();
      });
    }
  }
}
