import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/frame.dart';

import 'adding_app.dart';
import 'small_phone.dart';

const whose = 'Whose records are these?';

void main() {
  /// Whose records files went to, and which.
  List<(String, String)> sent() => [
    for (final ask in adding.all('POST phone/add')) (ask.profile, ((ask.body as Map)['names'] as List).join(' ')),
  ];
  bool holds() => Directory('${folder.path}/sanguity/tmp').listSync().isNotEmpty;

  testWidgets('one profile: it asks once, with the name and the file', (tester) async {
    await openAdding(tester);
    world.send(['MyChart.zip']);
    await tester.pumpAndSettle();
    expect([find.text("Add to Ben's records?").evaluate().length, find.text('MyChart.zip').evaluate().length], [1, 1]);
    expect(sent(), isEmpty);
    await tester.pushes('Add');
    expect(sent().single, ('1', 'MyChart.zip'));
    expect(find.text('Reading MyChart.zip'), findsOneWidget);
    expect(holds(), isFalse);
  });

  testWidgets('two: none is chosen beforehand, and the tabs then show the one who was', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    world.send(['MyChart.zip', 'labs.csv']);
    await tester.pumpAndSettle();
    expect(find.text(whose), findsOneWidget);
    expect(find.text('labs.csv'), findsOneWidget);
    expect(tester.widgetList<ListTile>(find.byType(ListTile)).any((it) => it.selected), isFalse);
    await tester.pushes('Ada');
    expect(sent().single.$1, '2');
    await tester.back();
    expect(find.text('Reading MyChart.zip and 1 more'), findsOneWidget);
    expect(find.text('Ben'), findsNothing);
  });

  testWidgets('each lot is asked about, one after the other', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    world
      ..send(['one.pdf'])
      ..send(['two.pdf']);
    await tester.pumpAndSettle();
    expect([find.text('one.pdf').evaluate().length, find.text('two.pdf').evaluate()], [1, isEmpty]);
    adding.says['POST phone/add'] = 'failed.empty';
    await tester.pushes('Ada');
    await tester.pumpAndSettle();
    expect([find.text(whose).evaluate().length, find.text('two.pdf').evaluate().length], [1, 1]);
    await tester.pushes('Ben');
    expect([for (final (who, _) in sent()) who], ['2', '1']);
  });

  testWidgets("\"Don't add\": they're gone, and nothing was sent", (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    world.send(['MyChart.zip']);
    await tester.pumpAndSettle();
    await tester.pushes("Don't add");
    await tester.pumpAndSettle();
    expect([sent(), holds(), find.textContaining('MyChart.zip').evaluate()], [isEmpty, isFalse, isEmpty]);
  });

  testWidgets('put off, a line on the tabs leads to the question, and so does another file', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    world.send(['MyChart.zip']);
    await tester.pumpAndSettle();
    await tester.back();
    expect([find.text(whose).evaluate(), holds()], [isEmpty, isTrue]);
    await tester.pushes('Sent to Sanguity: MyChart.zip');
    await tester.pumpAndSettle();
    expect(find.text(whose), findsOneWidget);
    await tester.back();
    await tester.pickFile(['other.pdf']);
    await tester.pumpAndSettle();
    expect([find.text(whose).evaluate().length, sent()], [1, isEmpty]);
  });

  testWidgets('it is asked over a page too, whose own person stays', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    await tester.pickFile(['ben.pdf']);
    world.send(['ada.pdf']);
    await tester.moves();
    await tester.pushes('Ada');
    expect(find.text('Reading ada.pdf'), findsOneWidget);
    expect(sent().last, ('2', 'ada.pdf'));
    await tester.binding.handlePopRoute();
    await tester.moves();
    expect(find.text('Reading ben.pdf'), findsOneWidget);
  });

  testWidgets('sent while it is locked, nothing is asked or named before it opens', (tester) async {
    await openAdding(tester, as: () => asker.answer = null);
    world.send(['MyChart.zip']);
    await tester.pumpAndSettle();
    expect(find.textContaining('MyChart.zip', skipOffstage: false), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('MyChart.zip'), findsOneWidget);
  });

  testWidgets('locked while it asks, it still asks once it opens', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    world.send(['MyChart.zip']);
    await tester.pumpAndSettle();
    await tester.awayFor(const Duration(hours: 1));
    await tester.pushes('Ada');
    expect(sent().single.$1, '2');
  });

  group('someone new', () {
    testWidgets('can be the second one', (tester) async {
      await openAdding(tester);
      world.send(['MyChart.zip']);
      await tester.pumpAndSettle();
      await tester.pushes('For someone new');
      await tester.enterText(find.byType(TextField), 'Ada');
      await tester.pushes('Add');
      expect(
        [world.data!.names, sent().single.$1],
        [
          ['Ben', 'Ada'],
          '2',
        ],
      );
    });

    testWidgets('gets a name, and the files', (tester) async {
      await openAdding(tester, names: ['Ben', 'Ada']);
      world.send(['MyChart.zip']);
      await tester.pumpAndSettle();
      await tester.pushes('Someone new');
      await tester.enterText(find.byType(TextField), 'Zoë');
      await tester.pushes('Add');
      expect(world.data!.names, ['Ben', 'Ada', 'Zoë']);
      expect(sent().single.$1, '3');
      await tester.back();
      expect(find.text('Zoë'), findsWidgets);
    });

    testWidgets('a name that is not taken stays, with why', (tester) async {
      await openAdding(tester, names: ['Ben', 'Ada']);
      world.send(['MyChart.zip']);
      await tester.pumpAndSettle();
      await tester.pushes('Someone new');
      await tester.pushes('Add');
      expect(find.text('Profile names are 1 to 80 characters.'), findsOneWidget);
      expect(sent(), isEmpty);
      await tester.enterText(find.byType(TextField), 'Z');
      await tester.pushes('Cancel');
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.pushes('Leave');
      await tester.pumpAndSettle();
      expect(find.text(whose), findsOneWidget); // the files are still nobody's
    });
  });

  testWidgets('nothing to add in what was sent is said, and the next lot comes', (tester) async {
    await openAdding(tester);
    world.send(PhoneFailed(noFileSaid));
    await tester.pumpAndSettle();
    expect(find.text(noFileSaid), findsOneWidget);
    await tester.pushes('OK');
    world.send(['MyChart.zip']);
    await tester.pumpAndSettle();
    expect(find.text('MyChart.zip'), findsOneWidget);
  });

  testWidgets('picked for one, they stay hers whatever the tabs show meanwhile', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    await tester.tap(find.text('Ben').first);
    await tester.pumpAndSettle();
    await tester.pushes('Ada');
    await tester.pumpAndSettle();
    final up = world.adding = Completer<void>();
    await tester.pickFile();
    await tester.tap(find.text('Ada').first);
    await tester.pumpAndSettle();
    await tester.pushes('Ben');
    up.complete();
    await tester.moves();
    expect(sent().single.$1, '2');
    expect(find.textContaining('MyChart.zip'), findsNothing);
  });

  const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';
  for (final (name, names) in [
    ('one', [long]),
    ('two', ['Ben', long]),
    ('ten', [for (var i = 0; i < 10; i++) 'P$i']),
  ]) {
    everyoneCanUse(
      'the question, with $name',
      last: "Don't add",
      cut: long,
      show: (tester) async {
        await openAdding(tester, names: names);
        world.send(['${'A long name of a file ' * 6}.zip', for (var i = 0; i < 8; i++) '$i.pdf']);
        await tester.pumpAndSettle();
        expect(find.byType(Avatar), names.length == 1 ? findsOneWidget : findsNWidgets(names.length + 1));
      },
    );
  }
}
