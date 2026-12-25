import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/frame.dart';

import 'adding_app.dart';
import 'fake_adding.dart';
import 'small_phone.dart';

const interrupted = 'This was stopped before it finished, and nothing was saved. Add the files again.';

void main() {
  File note() => File('${folder.path}/reading.json');
  List<Object?> noted() => note().existsSync() ? jsonDecode(note().readAsStringSync()) as List : const [];
  Finder told() => find.byType(AlertDialog);

  testWidgets('the note is there while a file is read, with nothing to read in it, and gone after', (tester) async {
    await openAdding(tester);
    expect(noted(), isEmpty);
    await tester.pickFile();
    expect(noted(), [
      {'profile': 1, 'job': 1, 'at': isA<int>()},
    ]);
    adding.says['GET jobs/1/review'] = 'mychart.review';
    await tester.nextLook();
    expect(note().existsSync(), isFalse);
  });

  testWidgets("it goes too where the engine won't take the files", (tester) async {
    await openAdding(tester, says: FakeAdding({'POST phone/add': 'failed.empty'}));
    await tester.pickFile();
    expect(note().existsSync(), isFalse);
  });

  for (final (name, says, said) in [
    (
      'known to the engine',
      {'GET jobs/1': 'failed.interrupted.job', 'GET jobs/1/review': 'failed.interrupted'},
      interrupted,
    ),
    (
      "that the engine doesn't know",
      {'GET jobs/1': 'failed.gone', 'GET jobs/1/review': 'failed.gone'},
      'Sanguity stopped while it was reading a file. Nothing was saved.',
    ),
  ]) {
    testWidgets('a stop $name is told once, and the file can be picked again', (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says.addAll(says);
      await openAgain(tester);
      await tester.pumpAndSettle();
      expect([told().evaluate().length, find.text(said).evaluate().length], [1, 1]);
      await tester.pushes('OK');
      await tester.pumpAndSettle();
      expect([told().evaluate(), note().existsSync()], [isEmpty, isFalse]);
      await openAgain(tester);
      await tester.pumpAndSettle();
      expect(told(), findsNothing);
    });
  }

  testWidgets('a reminder tapped over it leaves it unread: it comes again, until OK', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    adding.says
      ..['GET jobs/1'] = 'failed.gone'
      ..['GET jobs/1/review'] = 'failed.gone';
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(told(), findsOneWidget);
    reminderPhone
      ..tap = (profile: 1, at: null)
      ..tapped();
    await tester.pumpAndSettle();
    expect(tester.widget<Frame>(find.byType(Frame)).place.tab, FrameTab.meds);
    expect([told().evaluate().length, note().existsSync()], [1, true]);
    await tester.pushes('OK');
    await tester.pumpAndSettle();
    expect([told().evaluate(), note().existsSync()], [isEmpty, isFalse]);
  });

  testWidgets('"Pick it again" opens the picker for the same person', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    await tester.tap(find.text('Ben').first);
    await tester.pumpAndSettle();
    await tester.pushes('Ada');
    await tester.pickFile();
    await tester.back();
    await tester.tap(find.text('Ada').first);
    await tester.pumpAndSettle();
    await tester.pushes('Ben');
    adding.says
      ..['GET jobs/1'] = 'failed.interrupted.job'
      ..['GET jobs/1/review'] = 'failed.interrupted';
    await openAgain(tester);
    await tester.pumpAndSettle();
    adding.says['GET jobs/1/review'] = 'mychart.reading';
    adding.asked.clear();
    await tester.pushes('Pick it again');
    expect(adding.all('POST phone/add').single.profile, '2');
    expect(find.text('Reading MyChart.zip'), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('one stopped before its number came is found by its time', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    note().writeAsStringSync(
      jsonEncode([
        {...noted().single as Map, 'job': null},
      ]),
    );
    final its = {...answered('failed.interrupted.job'), 'id': 1, 'created': (noted().single as Map)['at']};
    adding.says
      ..['GET jobs'] = (200, [its])
      ..['GET jobs/1'] = (200, its)
      ..['GET jobs/1/review'] = 'failed.interrupted';
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.text(interrupted), findsOneWidget);
  });

  testWidgets('one the engine goes on with, as only the screen was closed, is a line again', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    adding.says['GET jobs/1'] = 'mychart.jobs.reading';
    await openAgain(tester);
    expect(told(), findsNothing);
    expect(find.text('Reading MyChart.zip'), findsOneWidget);
  });

  testWidgets('one the engine still takes in, as only the screen was closed: it is no stop, and is found later', (
    tester,
  ) async {
    await openAdding(tester);
    adding.holds['POST phone/add'] = Completer();
    adding.says['GET jobs'] = (200, <Object>[]);
    await tester.pickFile();
    await openAgain(tester, restarts: false);
    await tester.nextLook();
    expect([told().evaluate(), noted().length], [isEmpty, 1]);
    final its = {...answered('mychart.jobs.reading'), 'id': 1, 'created': (noted().single as Map)['at']};
    adding.says
      ..['GET jobs'] = (200, [its])
      ..['GET jobs/1'] = (200, its);
    await tester.nextLook();
    expect([told().evaluate(), find.textContaining('Reading ').evaluate().length], [isEmpty, 1]);
  });

  testWidgets("a stop is told though the engine couldn't be asked at first", (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    adding.says['GET jobs/1'] = FakeAdding.lost;
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(told(), findsNothing);
    adding.says
      ..['GET jobs/1'] = 'failed.interrupted.job'
      ..['GET jobs/1/review'] = 'failed.interrupted';
    await tester.nextLook();
    await tester.pumpAndSettle();
    expect(find.text(interrupted), findsOneWidget);
  });

  testWidgets('it says whose file it was, where there are several people', (tester) async {
    await openAdding(tester, names: ['Ben', 'Ada']);
    await tester.sends(['MyChart.zip']);
    await tester.pushes('Ada');
    adding.says
      ..['GET jobs/1'] = 'failed.interrupted.job'
      ..['GET jobs/1/review'] = 'failed.interrupted';
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.text('MyChart.zip, for Ada'), findsOneWidget);
  });

  testWidgets('of what other records were at, before a backup took their place, nothing is said', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    adding.says
      ..['GET jobs/1'] = 'failed.interrupted.job'
      ..['GET jobs/1/review'] = 'failed.interrupted';
    world.keys = KeyNone();
    await openAgain(tester);
    await tester.pushes('I have a backup');
    await tester.pushes('Use the backup');
    await tester.pumpAndSettle();
    expect(find.text('There are no records here yet'), findsOneWidget);
    expect([told().evaluate(), noted()], [isEmpty, isEmpty]);
  });

  testWidgets('nothing of it is said while the app is locked', (tester) async {
    await openAdding(tester);
    await tester.pickFile();
    adding.says
      ..['GET jobs/1'] = 'failed.interrupted.job'
      ..['GET jobs/1/review'] = 'failed.interrupted';
    asker.answer = null;
    await openAgain(tester);
    await tester.pumpAndSettle();
    expect(find.text(interrupted, skipOffstage: false), findsNothing);
    expect(noted(), hasLength(1));
  });

  testWidgets('a note that is damaged is as none', (tester) async {
    await openAdding(tester);
    for (final said in ['', '{}', '[1, {"profile": "x"}]', '[{"profile": 9, "job": 1, "at": 1}]']) {
      note().writeAsStringSync(said);
      await openAgain(tester);
      await tester.pumpAndSettle();
      expect(told(), findsNothing, reason: said);
    }
  });

  everyoneCanUse(
    'what a stop is told as',
    last: 'Pick it again',
    show: (tester) async {
      await openAdding(tester);
      await tester.pickFile();
      adding.says
        ..['GET jobs/1'] = 'failed.interrupted.job'
        ..['GET jobs/1/review'] = 'failed.interrupted';
      await openAgain(tester);
    },
  );
}
