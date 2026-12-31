import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/screens/choose.dart';
import 'package:sanguity_app/screens/over.dart';
import 'package:sanguity_app/screens/question.dart';

void main() {
  /// Android's "Remove animations", and an iPhone's "Reduce Motion".
  const less = [
    (TargetPlatform.android, FakeAccessibilityFeatures(disableAnimations: true)),
    (TargetPlatform.iOS, FakeAccessibilityFeatures(reduceMotion: true)),
  ];
  final day = DateTime(2026, 11, 18);
  final opens = <String, (Future<Object?> Function(BuildContext context), Finder)>{
    'a sheet': (
      (context) => openSheet<void>(context, builder: (_) => const SizedBox(height: 200, child: Text('In it'))),
      find.text('In it'),
    ),
    'a dialog': (
      (context) => openDialog<void>(context, builder: (_) => const Notice(about: Text('Read this'))),
      find.text('Read this'),
    ),
    'a question': ((context) => Question.ask(context, title: 'Leave?', does: 'Leave'), find.text('Leave?')),
    'the calendar': (
      (context) => chooseDay(context, day, first: DateTime(2026), last: DateTime(2027)),
      find.byType(DatePickerDialog),
    ),
    'the clock': ((context) => chooseTime(context, const TimeOfDay(hour: 8, minute: 0)), find.byType(TimePickerDialog)),
  };

  /// A page that has [opened] something, drawn once.
  Future<NavigatorState> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) opened,
    TargetPlatform platform,
    FakeAccessibilityFeatures its,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = its;
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.light.theme.copyWith(platform: platform),
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
      ),
    );
    unawaited(opened(page));
    await tester.pump();
    await tester.pump();
    return Navigator.of(page);
  }

  double seen(WidgetTester tester, Finder what) => [
    for (final it in tester.widgetList<FadeTransition>(find.ancestor(of: what, matching: find.byType(FadeTransition))))
      it.opacity.value,
  ].fold(1, (all, one) => all * one);

  for (final MapEntry(key: name, value: (opened, what)) in opens.entries) {
    for (final (platform, its) in less) {
      testWidgets('$name stands still where ${platform.name} asks for less motion, and goes at once', (tester) async {
        final pages = await open(tester, opened, platform, its);
        final at = tester.getRect(what);
        expect(seen(tester, what), 1);
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.getRect(what), at);
        pages.pop();
        await tester.pump();
        await tester.pump();
        expect(what, findsNothing);
      });
    }

    testWidgets('$name moves otherwise', (tester) async {
      await open(tester, opened, TargetPlatform.android, const FakeAccessibilityFeatures());
      final at = tester.getRect(what), then = seen(tester, what);
      await tester.pumpAndSettle();
      expect((tester.getRect(what), seen(tester, what)), isNot((at, then)));
    });
  }

  test("nothing in the app opens a sheet or a dialog in Flutter's own way", () {
    final own = RegExp(r'\bshow(ModalBottomSheet|Dialog|AdaptiveDialog|GeneralDialog|DatePicker|TimePicker|Menu)\b');
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('/over.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (own.hasMatch(line)) '${file.path}:${index + 1}',
    ];
    expect(found, isEmpty);
    expect(own.allMatches(File('lib/screens/over.dart').readAsStringSync()), isNotEmpty); // (it finds them)
  });
}
