import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/screens/question.dart';

import 'small_phone.dart';

/// A page with a button that asks, and what came of it.
Future<List<bool>> asks(WidgetTester tester, {bool loses = false, bool isLate = false}) async {
  final said = <bool>[];
  await tester.pumpWidget(
    alone(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => said.add(
            await Question.ask(
              context,
              title: 'Remove this from the schedule?',
              about: ['8:00 AM', 'Every day'],
              does: 'Take it out',
              loses: loses,
              isLate: isLate,
            ),
          ),
          child: const Text('Ask'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ask'));
  await tester.pumpAndSettle();
  return said;
}

/// What's between the brackets of a call that starts at [from] in [text].
String _call(String text, int from) {
  var open = 1, at = from;
  while (open > 0) {
    open += switch (text[at++]) {
      '(' => 1,
      ')' => -1,
      _ => 0,
    };
  }
  return text.substring(from, at - 1);
}

/// The questions where nothing is lost. A new one fails the test below until it says "loses: true", which makes it late, or is
/// put here.
const _losesNothing = {
  'about_screen.dart: Open the page',
  'backup_screen.dart: Save it anyway', // nothing of the records changes, late all the same
  'changes_page.dart: Undo', // what was changed is put back, and the change can be made again
  'lab_page.dart: Open',
  'form.dart: Save again', // another one is saved, late all the same
  'doses_around.dart: Yes', // a dose, which one tap takes back; late all the same
  'whose.dart: Add',
  'whose.dart: Add another',
  'paper_fields.dart: Choose the date',
  '''add_page.dart: "Add to \$who''', // the files name somebody else; late all the same, and it can be taken back
};

void main() {
  setUpAll(realLetters);

  /// A dialog that isn't made in question.dart, where the order and the names of its buttons could be others.
  final made = RegExp(r'\b(AlertDialog|SimpleDialog|CupertinoAlertDialog|Dialog)\b[.(]');

  test('every question and notice is made in one place', () {
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('/question.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (made.hasMatch(line)) '${file.path}:${index + 1}: ${line.trim()}',
    ];
    expect(found, isEmpty);
    expect(
      made.allMatches(File('lib/screens/question.dart').readAsStringSync()),
      hasLength(2),
    ); // (it finds them there)
    expect(made.hasMatch('  builder: (context) => AlertDialog('), isTrue);
  });

  final cancel = find.text('Cancel'), does = find.text('Take it out');

  testWidgets('a value in it stays on one line', (tester) async {
    await tester.pumpWidget(
      alone(const Question(title: 'Remove Lisinopril 10 mg?', does: 'Remove', yes: null, no: null)),
    );
    expect(find.text('Remove Lisinopril 10\u00a0mg?', findRichText: true), findsOneWidget);
  });

  testWidgets('the safe one is on the left, and with large letters on top', (tester) async {
    smallPhone(tester);
    await asks(tester);
    expect(tester.getCenter(cancel).dx, lessThan(tester.getRect(does).left));
    expect(tester.getCenter(cancel).dy, tester.getCenter(does).dy);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(tester.getRect(cancel).bottom, lessThan(tester.getRect(does).top));
  });

  testWidgets('only what does it does it: Cancel, Back and a tap beside it are a no', (tester) async {
    for (final (way, isYes) in [('Cancel', false), ('Back', false), ('beside', false), ('it', true)]) {
      final said = await asks(tester);
      switch (way) {
        case 'Cancel':
          await tester.tap(cancel);
        case 'Back':
          await tester.binding.handlePopRoute();
        case 'beside':
          await tester.tapAt(const Offset(5, 5));
        case _:
          await tester.tap(does);
      }
      await tester.pumpAndSettle();
      expect(said, [isYes], reason: way);
    }
  });

  testWidgets('it is red where something is lost, and Cancel never is', (tester) async {
    Color colour(Finder words) => DefaultTextStyle.of(tester.element(words)).style.color!;
    await asks(tester, loses: true);
    expect([colour(cancel), colour(does)], [Look.light.ink, Look.light.crit]);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    await asks(tester);
    expect([colour(cancel), colour(does)], [Look.light.ink, Look.light.ink]);
  });

  testWidgets('one that is late takes no tap for a moment, and Cancel does', (tester) async {
    final said = await asks(tester, isLate: true);
    await tester.tap(does, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(said, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(does);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });

  testWidgets('one that loses something is late wherever it is asked from: a double tap loses nothing', (tester) async {
    final said = await asks(tester, loses: true);
    await tester.tap(does, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(said, isEmpty);
    await tester.pump(justNow);
    await tester.pumpAndSettle();
    await tester.tap(does);
    await tester.pumpAndSettle();
    expect(said, [true]);
  });

  test('every question of the app is late where something is lost, and those where nothing is are known', () {
    final others = <String>{};
    var late = 0;
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.endsWith('/question.dart')) continue;
      final text = file.readAsStringSync();
      for (final at in RegExp(r'\bQuestion(\.ask)?\(').allMatches(text)) {
        final asked = _call(text, at.end);
        final does = RegExp(r"\bdoes: '?([^',]*)").firstMatch(asked)!.group(1);
        if (asked.contains('loses: true')) {
          late++;
        } else {
          others.add('${file.uri.pathSegments.last}: $does');
        }
      }
    }
    expect(late, greaterThan(5)); // (it finds them)
    expect(others, _losesNothing);
  });

  testWidgets('a notice is closed first, and its way on comes last', (tester) async {
    smallPhone(tester);
    final done = <String>[];
    Future<void> tells(String taps) async {
      await tester.pumpWidget(
        alone(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => Notice(
                  about: const Text('It was read.'),
                  closed: () => done.add('closed'),
                  does: 'Pick it again',
                  then: () => done.add('again'),
                ),
              ),
              child: const Text('Tell'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Tell'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('OK')).dx, lessThan(tester.getCenter(find.text('Pick it again')).dx));
      await tester.tap(find.text(taps));
      await tester.pumpAndSettle();
      expect(find.text('It was read.'), findsNothing);
    }

    await tells('OK');
    await tells('Pick it again');
    expect(done, ['closed', 'again']);
  });
}
