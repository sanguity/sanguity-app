import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/motion.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/shape.dart';

import 'look_test.dart' show contrast;

const ben = Profile(1, 'Ben');

void main() {
  /// Each way a phone has to say it: Android's "Remove animations", an iPhone's "Reduce Motion".
  const ways = {
    "Android's": FakeAccessibilityFeatures(disableAnimations: true),
    "an iPhone's": FakeAccessibilityFeatures(reduceMotion: true),
  };

  void set(WidgetTester tester, FakeAccessibilityFeatures its) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = its;
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  final navigator = GlobalKey<NavigatorState>();

  Future<void> show(WidgetTester tester, Widget it, {TargetPlatform platform = TargetPlatform.android}) =>
      tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [OpenPages()],
          theme: Look.light.theme.copyWith(platform: platform),
          home: Scaffold(body: it),
        ),
      );

  void open() => RecordPage.open(
    navigator.currentContext!,
    profile: ben,
    title: 'Over',
    body: (_) => const Text('Its words'),
  ).ignore();

  testWidgets('a time stays what it is, and is none once nothing may move', (tester) async {
    late BuildContext context;
    Widget it() => Builder(
      builder: (its) {
        context = its;
        return Text('${Motion.isOff(its)}');
      },
    );
    await show(tester, it());
    expect(
      [
        for (final time in [Motion.quick, Motion.page, Motion.chart]) Motion.of(context, time),
      ],
      [Motion.quick, Motion.page, Motion.chart],
    );
    for (final its in ways.values) {
      set(tester, its);
      await tester.pumpAndSettle(); // it's heard while the page is open
      expect(find.text('true'), findsOneWidget);
      expect(
        [
          for (final time in [Motion.quick, Motion.page, Motion.chart]) Motion.of(context, time),
        ],
        [for (var i = 0; i < 3; i++) Duration.zero],
      );
    }
  });

  testWidgets('a tick is a light tap, and what is done another', (tester) async {
    final felt = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await Motion.tick();
    await Motion.done();
    expect(felt, ['HapticFeedbackType.lightImpact', 'HapticFeedbackType.successNotification']);
  });

  testWidgets('a phone that refuses the tap changes nothing', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'HapticFeedback.vibrate' ? throw PlatformException(code: 'no') : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await Motion.tick();
    await Motion.done();
  });

  group('a page over the tabs', () {
    double left(WidgetTester tester) => tester.getTopLeft(find.byType(RecordPage)).dx;
    double under(WidgetTester tester) => tester.getTopLeft(find.text('Under', skipOffstage: false)).dx;

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('slides in from the side and out again, and the one under it moves with it: ${platform.name}', (
        tester,
      ) async {
        await show(
          tester,
          const Align(alignment: Alignment.topLeft, child: Text('Under')),
          platform: platform,
        );
        open();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        final first = left(tester);
        expect([first, under(tester)], [inExclusiveRange(1, 800), lessThan(0)]);
        await tester.pump(const Duration(milliseconds: 40));
        expect(left(tester), lessThan(first));
        await tester.pumpAndSettle();
        expect(left(tester), 0);

        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(left(tester), greaterThan(0));
        await tester.pumpAndSettle();
        expect([under(tester), find.byType(RecordPage).evaluate()], [0, isEmpty]);
      });

      for (final MapEntry(key: whose, value: its) in ways.entries) {
        testWidgets("is there at once and gone at once, by $whose switch: ${platform.name}", (tester) async {
          set(tester, its);
          await show(
            tester,
            const Align(alignment: Alignment.topLeft, child: Text('Under')),
            platform: platform,
          );
          open();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          expect([left(tester), find.text('Its words').hitTestable().evaluate().length], [0, 1]);
          expect(find.text('Under').hitTestable(), findsNothing);
          navigator.currentState!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          expect([find.byType(RecordPage).evaluate(), under(tester)], [isEmpty, 0]);
        });
      }
    }

    for (final MapEntry(key: whose, value: its) in ways.entries) {
      testWidgets("one of Flutter's own kind is gone at once too, by $whose switch", (tester) async {
        for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
          set(tester, its);
          await show(tester, const Text('Under'), platform: platform);
          navigator.currentState!
              .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Over'))))
              .ignore();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          expect(tester.getTopLeft(find.text('Over')), Offset.zero);
          navigator.currentState!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          expect([find.text('Over').evaluate(), find.text('Under').hitTestable().evaluate().length], [isEmpty, 1]);
          await tester.pumpAndSettle();
        }
      });
    }

    testWidgets('the one under it takes a tap as soon as it can be seen', (tester) async {
      var taps = 0;
      await show(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: TextButton(onPressed: () => taps++, child: const Text('Under')),
        ),
      );
      open();
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(RecordPage), findsOneWidget); // still on its way out
      await tester.tap(find.text('Under'));
      expect(taps, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('on Android it comes from the far side, and the one under it goes a good fifth aside', (tester) async {
      await show(tester, const Align(alignment: Alignment.topLeft, child: Text('Under')));
      open();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect([left(tester), under(tester)], [closeTo(800, 40), closeTo(0, 10)]); // of a screen 800 wide
      await tester.pump(const Duration(milliseconds: 415)); // (it's off the stage at the end)
      expect([left(tester), under(tester)], [closeTo(0, 2), closeTo(-.22 * 800, 2)]);
      await tester.pumpAndSettle();
    });

    testWidgets('turned back halfway, it goes on from where it is', (tester) async {
      await show(tester, const Text('Under'));
      open();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final there = left(tester);
      navigator.currentState!.pop();
      await tester.pump();
      expect(left(tester), closeTo(there, 1));
      await tester.pumpAndSettle();
      expect(find.byType(RecordPage), findsNothing);
    });

    testWidgets("an iPhone's swipe takes it away, with motion reduced too", (tester) async {
      for (final its in [const FakeAccessibilityFeatures(), ways["an iPhone's"]!]) {
        set(tester, its);
        await show(tester, const Text('Under'), platform: TargetPlatform.iOS);
        open();
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(const Offset(5, 300));
        await finger.moveBy(const Offset(300, 0));
        await tester.pump();
        expect(left(tester), greaterThan(200)); // it's under the finger
        await finger.moveBy(const Offset(300, 0));
        await finger.up();
        await tester.pumpAndSettle();
        expect(find.byType(RecordPage), findsNothing);
      }
    });

    Future<void> back(WidgetTester tester, String what, [double? progress]) async {
      final its = progress == null
          ? null
          : {
              'touchOffset': [5.0, 300.0],
              'progress': progress,
              'swipeEdge': 0,
            };
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(MethodCall(what, its)),
        (_) {},
      );
      await tester.pump();
    }

    for (final (ends, there) in [('cancelBackGesture', 1), ('commitBackGesture', 0)]) {
      testWidgets("Android shows what's under it while the finger is there: $ends", (tester) async {
        await show(tester, const Text('Under'));
        open();
        await tester.pumpAndSettle();
        expect(find.text('Under').hitTestable(), findsNothing);
        await back(tester, 'startBackGesture', 0);
        await back(tester, 'updateBackGestureProgress', .5);
        final size = tester.getRect(find.byType(RecordPage)).width;
        expect(size, lessThan(800)); // smaller than the screen, as Android has it
        expect(find.text('Under'), findsOneWidget);
        await back(tester, ends);
        await tester.pumpAndSettle();
        expect(find.byType(RecordPage), findsNWidgets(there));
        if (there == 1) expect(tester.getRect(find.byType(RecordPage)), const Rect.fromLTWH(0, 0, 800, 600));
      });
    }
  });

  group('the shape of a page that is still loading', () {
    for (final look in [Look.light, Look.dark]) {
      for (final hasCard in [true, false]) {
        testWidgets('is seen all the time, ${look.brightness.name}${hasCard ? ', in a card' : ''}', (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: look.theme,
              home: Scaffold(body: GreyShape(hasCard: hasCard)),
            ),
          );
          final shape = find.byType(GreyShape);
          final fade = find.descendant(of: shape, matching: find.byType(FadeTransition));
          final bar = tester.widget<Container>(find.descendant(of: shape, matching: find.byType(Container)).first);
          final grey = (bar.decoration! as BoxDecoration).color!;
          var least = 1.0;
          for (var i = 0; i < 100; i++) {
            least = math.min(least, tester.widget<FadeTransition>(fade).opacity.value);
            await tester.pump(const Duration(milliseconds: 20));
          }
          expect(least, inInclusiveRange(.75, .8)); // the breath's lowest
          // (a card fades with its bars, to the page behind it)
          Color faded(Color colour) => Color.alphaBlend(colour.withValues(alpha: least), look.page);
          final ground = hasCard ? faded(look.surface) : look.page;
          expect(contrast(faded(grey), ground), greaterThanOrEqualTo(1.3));
        });
      }
    }

    for (final hasCard in [true, false]) {
      testWidgets('says so once, and moves${hasCard ? ', in a card' : ''}', (tester) async {
        final semantics = tester.ensureSemantics();
        await show(tester, GreyShape(lines: 4, hasCard: hasCard));
        expect(find.bySemanticsLabel('Loading'), findsOneWidget);
        expect(find.semantics.byPredicate((node) => node.label.isNotEmpty), findsOneWidget);
        double seen() => tester
            .widget<FadeTransition>(find.descendant(of: find.byType(GreyShape), matching: find.byType(FadeTransition)))
            .opacity
            .value;
        final first = seen();
        await tester.pump(const Duration(milliseconds: 400));
        expect(seen(), isNot(first));
        semantics.dispose();
      });
    }

    for (final MapEntry(key: whose, value: its) in ways.entries) {
      testWidgets('stands still by $whose switch, also where that comes later', (tester) async {
        await show(tester, const GreyShape());
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.hasRunningAnimations, isTrue);
        set(tester, its);
        await tester.pumpAndSettle(); // else this would never end
        expect(tester.hasRunningAnimations, isFalse);
        expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      });
    }
  });
}
