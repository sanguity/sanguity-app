import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/export.dart';
import 'package:sanguity_app/lock/lock.dart' show Asked;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/frame.dart';

import 'fake_adding.dart' show recorded;
import 'fake_asker.dart';
import 'fake_more.dart';
import 'more_app.dart';
import 'small_phone.dart';

void main() {
  const post = 'POST phone/export', gone = 'DELETE phone/export', all = "Export Ben's records";
  final name = answeredMore('ben.export')['name'] as String;
  final left = answeredMore('ben.export.unread')['said'] as String;
  final whoCanRead = (answeredMore('ben.profile')['export'] as Map)['said'] as String;

  Future<FakeMore> open(WidgetTester tester, {String book = 'ben'}) async {
    final more = await openMore(tester, book: book);
    await tester.on(MoreRow.export);
    return more;
  }

  /// What was asked about the export, the phone's sheet with it.
  List<String> steps(FakeMore more) => more.asked.where((it) => it.endsWith('phone/export')).toList();

  /// "Export Ben's records", without waiting for its end.
  Future<void> makes(WidgetTester tester) async {
    await tester.tapOn(find.text(all), settles: false);
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('who can read the file is said before; then it is made, saved, and deleted', (tester) async {
    final more = await open(tester);
    expect([there(whoCanRead), steps(more)], [true, isEmpty]);
    more.next.add('ben.export');
    await tester.on(all);
    expect(
      [world.savedFrom, world.saved],
      [
        ['/app/sanguity/tmp/export/$name'],
        [name],
      ],
    );
    expect(
      [steps(more), there(exportSavedSaid)],
      [
        [post, gone],
        true,
      ],
    );
  });

  testWidgets('how it is opened on another phone, and what of it without the app, is said on the page', (tester) async {
    await open(tester);
    for (final said in [
      'To open it on another phone',
      'Install Sanguity there, make a person, tap Add records and choose this file. Choose the zip file itself, not one of '
          'the files in it.',
      'Without Sanguity, any documents, photos and added files in it can be opened on a computer.',
    ]) {
      expect(there(said), isTrue, reason: said);
    }
  });

  for (final (what, answer) in [
    ("can't be asked", FakeMore.lost),
    ('is damaged', (409, {'detail': 'They are damaged.', 'damaged': true})),
  ]) {
    testWidgets('who can read the file is said also where the profile $what', (tester) async {
      final more = await openMore(tester);
      recordedMore['no'] = {'status': answer.$1, 'answer': answer.$2};
      more.shows['GET phone/profile'] = 'no';
      await tester.on(MoreRow.export);
      expect([there(exportAnyoneSaid), tester.takes(all)], [true, true]);
      expect(find.textContaining('Anyone with this file'), findsOneWidget);
    });
  }

  testWidgets('cancelled at the sheet: deleted, and nothing is called saved', (tester) async {
    final more = await open(tester);
    world.saves = false;
    more.next.add('ben.export');
    await tester.on(all);
    expect([steps(more).last, there(exportSavedSaid), there(all)], [gone, false, true]);
  });

  testWidgets('the phone cannot save it: said, and deleted', (tester) async {
    final more = await open(tester);
    world.saveFails = true;
    more.next.add('ben.export');
    await tester.on(all);
    expect([steps(more).last, there(saveSaid)], [gone, true]);
  });

  for (final no in ['ben.export.room', 'ben.export.failed']) {
    testWidgets('the engine cannot make it: its words, and no sheet ($no)', (tester) async {
      final more = await open(tester);
      more.next.add(no);
      await tester.on(all);
      expect([there(answeredMore(no)['detail'] as String), world.savedFrom, there(all)], [true, isEmpty, true]);
      expect(steps(more).last, gone);
    });
  }

  testWidgets("a file that isn't where an export is: never handed to the sheet", (tester) async {
    recordedMore['elsewhere'] = {
      'status': 200,
      'answer': {'path': '../data/sanguity.db', 'name': 'sanguity.db', 'said': null},
    };
    final more = await open(tester);
    more.next.add('elsewhere');
    await tester.on(all);
    expect(world.savedFrom, isEmpty);
  });

  testWidgets("what couldn't be read is said before the sheet, and stays", (tester) async {
    final more = await open(tester);
    more.next.add('ben.export.unread');
    await tester.on(all);
    expect([there(left), world.savedFrom], [true, isEmpty]);
    await tester.tap(find.text('Save the file'), warnIfMissed: false); // meant for what stood there before
    await tester.pumpAndSettle();
    expect(world.savedFrom, isEmpty);
    await tester.waits();
    await tester.on('Save the file');
    expect([world.saved.length, there(left), there(exportSavedSaid)], [1, true, true]);
    expect(steps(more), [post, gone]);
  });

  for (final lost in ['lost.one.export', 'lost.more.export', 'lost.more.both']) {
    testWidgets('added files left out are said before the sheet, all of it, and stay ($lost)', (tester) async {
      recordedMore[lost] = recorded[lost]!.cast();
      final said = answeredMore(lost)['said'] as String;
      expect(said, contains('still on this phone.'));
      final more = await open(tester);
      more.next.add(lost);
      await tester.on(all);
      expect([there(said), world.savedFrom], [true, isEmpty]);
      await tester.waits();
      await tester.on('Save the file');
      expect([world.saved.length, there(said), there(exportSavedSaid)], [1, true, true]);
    });
  }

  testWidgets("they don't want it then: deleted, and no sheet", (tester) async {
    final more = await open(tester);
    more.next.add('ben.export.unread');
    await tester.on(all);
    await tester.waits();
    await tester.on("Don't save it");
    expect([world.savedFrom, steps(more).last, there(exportStoppedSaid)], [isEmpty, gone, true]);
  });

  for (final answer in ['ben.export.stopped', 'ben.export']) {
    testWidgets('stopped while it is made: no sheet, whatever still comes ($answer)', (tester) async {
      final more = await open(tester);
      final waits = more.holds[post] = Completer();
      more.next.add(answer);
      await makes(tester);
      await tester.tap(find.text('Stop'));
      await tester.pump(const Duration(seconds: 1));
      expect(
        [steps(more), there('Stopping…')],
        [
          [post, gone],
          true,
        ],
      );
      waits.complete();
      await tester.pumpAndSettle();
      expect([world.savedFrom, there(exportStoppedSaid)], [isEmpty, true]);
      expect(steps(more).last, gone);
      if (answer == 'ben.export') expect(more.exportsGone, 2); // it was made after all
    });
  }

  testWidgets('locked while it is made: stopped, deleted, and no sheet opens behind the lock', (tester) async {
    final more = await open(tester);
    final waits = more.holds[post] = Completer();
    more.next.add('ben.export');
    await makes(tester);
    await tester.locks();
    expect(more.exportsGone, 1);
    waits.complete();
    await tester.pump(const Duration(seconds: 1));
    expect([more.exportsGone, world.savedFrom], [2, isEmpty]);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect([there(exportLockedSaid), world.savedFrom], [true, isEmpty]);
  });

  testWidgets('locked before what is left out was read: deleted', (tester) async {
    final more = await open(tester);
    more.next.add('ben.export.unread');
    await tester.on(all);
    await tester.locksAndOpens();
    expect([steps(more).last, there(exportLockedSaid), there('Save the file')], [gone, true, false]);
  });

  testWidgets('locked with the sheet up: deleted at once, and nothing is claimed', (tester) async {
    final more = await open(tester);
    final sheet = world.sheet = Completer();
    more.next.add('ben.export');
    await makes(tester);
    expect(world.savedFrom.length, 1);
    await tester.locks();
    expect(more.exportsGone, 1);
    sheet.complete(false);
    asker.answer = Asked.yes;
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(there(exportUnsureSaid), isTrue);
  });

  testWidgets('left for another app for a moment: the sheet waits, and nothing is deleted', (tester) async {
    final more = await open(tester);
    final waits = more.holds[post] = Completer();
    more.next.add('ben.export');
    await makes(tester);
    await appIs(AppLifecycleState.paused);
    waits.complete();
    await tester.pump(const Duration(seconds: 1));
    expect([more.exportsGone, world.savedFrom], [0, isEmpty]);
    await appIs(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect([world.saved.length, more.exportsGone], [1, 1]);
  });

  testWidgets('a save that takes long has a way out', (tester) async {
    final more = await open(tester);
    world.sheet = Completer();
    more.next.add('ben.export');
    await makes(tester);
    expect(there('Stop waiting'), isFalse);
    await tester.pump(const Duration(seconds: 20));
    await tester.tapOn(find.text('Stop waiting'));
    expect([there(all), more.exportsGone, there(exportUnwaitedSaid)], [true, 1, true]);
    await tester.on(all); // the phone has one sheet at a time
    expect([there(exportOtherSaid), more.sent.length], [true, 2]);
    world.sheet!.complete(false);
  });

  testWidgets('the page is left: deleted', (tester) async {
    final more = await open(tester);
    more.next.add('ben.export.unread');
    await tester.on(all);
    await tester.back();
    expect([more.exportsGone, world.savedFrom], [1, isEmpty]);
  });

  testWidgets('it could not be deleted: told again at the next chance', (tester) async {
    final more = await open(tester);
    more
      ..exportGoes = FakeMore.lost
      ..next.add('ben.export');
    await tester.on(all);
    expect(more.exportsGone, 1);
    more.exportGoes = (200, {'ok': true});
    await tester.back();
    expect(more.exportsGone, 2);
  });

  testWidgets('tapped twice it is made once', (tester) async {
    final more = await open(tester);
    more.next.add('ben.export');
    await tester.tap(find.text(all));
    await tester.tap(find.text(all), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(steps(more), [post, gone]);
  });

  testWidgets('what an earlier screen left goes as the app opens', (tester) async {
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/sanguity/tmp/export/some.zip')..createSync(recursive: true);
    await openMore(tester, folder: folder.path);
    expect(file.existsSync(), isFalse);
  });

  for (final (what, answer) in [
    ('at first', null),
    ('with some of it left out', 'ben.export.unread'),
    ('with added files left out too', 'lost.more.both'),
  ]) {
    everyoneCanUse(
      'Export, $what',
      last: answer == null ? all : "Don't save it",
      show: (tester) async {
        final more = await open(tester);
        if (answer == null) return;
        if (recorded[answer] case final it?) recordedMore[answer] = it.cast();
        more.next.add(answer);
        await tester.on(all);
        await tester.waits();
      },
    );
  }
}
