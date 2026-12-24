import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/restore_screen.dart';

import 'fake_asker.dart';
import 'fake_world.dart' show needsSaid, wrongSaid;
import 'small_phone.dart';

const copying = "Waiting for the file… If it doesn't come, close Sanguity and open it again.";
const bringing = 'Bringing back your records…', its = 'This backup has a password';
const openIt = 'Open the backup', again = 'Try again', another = 'Choose another file', theFile = 'Choose the file';

void main() {
  late List<String?> used;
  late Completer<bool> answer;
  late Future<bool> Function() pick;
  late int picks, drops;
  late FakeAsker asker;
  late Lock lock;
  late Duration now;

  setUp(() {
    used = [];
    pick = () async => true;
    picks = drops = 0;
  });

  /// Over another page, as the app shows it. The engine's [first] answer is made here, to go by the test's clock.
  Future<void> show(WidgetTester tester, {Completer<bool>? first, bool replaces = false}) async {
    answer = first ?? Completer();
    now = const Duration(hours: 1);
    lock = newLock(asker = FakeAsker(), () async => now);
    await appIs(AppLifecycleState.resumed);
    await lock.start(needed: false);
    await tester.pumpWidget(alone(const Scaffold(body: Text('Under it'))));
    unawaited(
      Navigator.of(tester.element(find.text('Under it'))).push(
        MaterialPageRoute<void>(
          builder: (_) => RestoreScreen(
            pickFile: () {
              picks++;
              return pick();
            },
            useBackup: (password) {
              used.add(password);
              return answer.future;
            },
            lock: lock,
            drop: () => drops++,
            replaces: replaces,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool has(String text) => find.text(text).evaluate().isNotEmpty;
  bool isGone() => find.byType(RestoreScreen).evaluate().isEmpty && has('Under it');

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
    await tester.pump();
  }

  /// The engine's answer to this try; the next one waits for another.
  Future<void> answers(WidgetTester tester, [Object? error, bool brought = true]) async {
    final last = answer;
    answer = Completer();
    error == null ? last.complete(brought) : last.completeError(error);
    await tester.pumpAndSettle();
  }

  EngineRefused needs(String said) => EngineRefused(400, said, 'password');

  Future<void> type(WidgetTester tester, String password) async {
    await tester.enterText(find.byType(TextField), password);
    await tap(tester, openIt);
  }

  List<Object?> autofillEnds(WidgetTester tester) => [
    for (final call in tester.testTextInput.log)
      if (call.method == 'TextInput.finishAutofillContext') call.arguments,
  ];

  testWidgets('the file sheet at once, then the restore at once; when it is done the screen goes', (tester) async {
    final sheet = Completer<bool>();
    pick = () => sheet.future;
    await show(tester);
    expect([picks, used, has(copying)], [1, isEmpty, true]);
    sheet.complete(true);
    await tester.pump();
    await tester.pump();
    expect(
      [used, has(copying)],
      [
        [null],
        false,
      ],
    );
    expect(tester.getSemantics(find.text(bringing)), isSemantics(isLiveRegion: true));
    expect([find.byType(TextField).evaluate(), find.bySubtype<ButtonStyleButton>().evaluate()], [isEmpty, isEmpty]);
    await tester.binding.handlePopRoute(); // Back does nothing meanwhile
    await tester.pumpAndSettle();
    expect(has(bringing), isTrue);
    await answers(tester);
    expect([isGone(), picks, used.length], [true, 1, 1]);
  });

  group("the app's copy of the file", () {
    /// An hour away, and the phone says no.
    Future<void> locks(WidgetTester tester) async {
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      now += const Duration(hours: 1);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(lock.state, LockState.locked);
    }

    testWidgets('one that could not be brought back yet goes at the lock, and is picked again', (tester) async {
      await show(tester);
      await answers(tester, EngineRefused(507, 'No room.'));
      expect([has(again), drops], [true, 0]);
      await locks(tester);
      expect([has(again), has(theFile), drops], [false, true, 1]);
      await tap(tester, theFile);
      expect(picks, 2);
    });

    testWidgets('one with a password stays there: they may be fetching it', (tester) async {
      await show(tester);
      await answers(tester, needs(needsSaid));
      await locks(tester);
      expect([has(its), drops], [true, 0]);
    });

    testWidgets('goes with the page, however that goes', (tester) async {
      await show(tester);
      await answers(tester, needs(needsSaid));
      expect(drops, 0); // it's still needed
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect([isGone(), drops], [true, 1]);
      await show(tester);
      await tester.pumpWidget(const SizedBox()); // as where Android makes the screen anew
      expect(drops, 2);
    });
  });

  testWidgets("in the place of what's here: whatever goes wrong, it's said that all is as it was", (tester) async {
    const said = "What's on this phone is as it was.";
    await show(tester, replaces: true);
    await answers(tester, EngineRefused(400, 'Not a backup.', 'file'));
    expect([has('Not a backup.'), has(said)], [true, true]);
    await tap(tester, another);
    await tester.pumpAndSettle();
    await answers(tester, needs(needsSaid));
    expect(has(said), isFalse); // nothing went wrong yet
    await type(tester, 'spoons');
    await answers(tester, needs(wrongSaid));
    expect([has(wrongSaid), has(said)], [true, true]);
  });

  testWidgets('cancelled: back where they were, with nothing started', (tester) async {
    pick = () async => false;
    await show(tester);
    expect([isGone(), used], [true, isEmpty]);
  });

  testWidgets('a file that cannot be read: said, and another can be picked at once', (tester) async {
    pick = () async => throw PhoneFailed(pickSaid);
    await show(tester);
    expect([has(pickSaid), used], [true, isEmpty]);
    pick = () async => true;
    await tap(tester, another);
    await tester.pump();
    expect([has(pickSaid), has(bringing), used.length], [false, true, 1]);
  });

  testWidgets('a password: asked for without calling anything wrong, then as typed; a wrong one is said and stays', (
    tester,
  ) async {
    await show(tester);
    await answers(tester, needs(needsSaid));
    expect([has(its), has(needsSaid), has('Password'), has(openIt)], [true, false, true, true]);
    await type(tester, 'Three blue spoons ');
    expect(used, [null, 'Three blue spoons ']);
    await answers(tester, needs(wrongSaid));
    expect(tester.getSemantics(find.text(wrongSaid)), isSemantics(isLiveRegion: true));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Three blue spoons ');
    expect(autofillEnds(tester).where((keep) => keep == true), isEmpty); // nothing for a password manager to keep
    await type(tester, 'three blue spoons');
    expect(has(wrongSaid), isFalse); // not beside a try that's still going on
    await answers(tester);
    expect([isGone(), picks, used.last], [true, 1, 'three blue spoons']);
    expect(autofillEnds(tester).first, isTrue);
  });

  testWidgets('it ended without the backup being opened: the screen goes, and the password manager keeps nothing', (
    tester,
  ) async {
    await show(tester);
    await answers(tester, needs(needsSaid));
    await type(tester, 'never tried');
    tester.testTextInput.log.clear();
    await answers(tester, null, false);
    expect(
      [isGone(), autofillEnds(tester).toSet()],
      [
        true,
        {false},
      ],
    );
  });

  testWidgets('nothing typed: the engine says that it has one', (tester) async {
    await show(tester);
    await answers(tester, needs(needsSaid));
    await tap(tester, openIt);
    await answers(tester, needs(needsSaid));
    expect(has(needsSaid), isTrue);
  });

  testWidgets('while a password is tried: it says so, everything is off, and a second tap starts nothing', (
    tester,
  ) async {
    await show(tester);
    await answers(tester, needs(needsSaid));
    await tester.enterText(find.byType(TextField), 'three blue spoons');
    await tester.ensureVisible(find.text(openIt));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done); // the keyboard's own button does it too
    await tester.tap(find.text(openIt));
    await tester.pump();
    await tester.tap(find.text(openIt));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect([used.length, has(its), has(bringing)], [2, true, true]);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).enabled, isFalse);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
  });

  testWidgets('Back from the password: where they were, and nothing for a password manager to keep', (tester) async {
    await show(tester);
    await answers(tester, needs(needsSaid));
    await tester.enterText(find.byType(TextField), 'three');
    tester.testTextInput.log.clear();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(
      [isGone(), used, autofillEnds(tester)],
      [
        true,
        [null],
        [false],
      ],
    );
  });

  for (final (what, error, button, picksAnew) in [
    ('too little room', EngineRefused(507, 'Said.'), again, false),
    ('file', EngineRefused(400, 'Said.', 'file'), another, true),
    ('newer', EngineRefused(400, 'Said.', 'newer'), another, true),
    ('something broke', EngineRefused(500, 'Said.'), theFile, true),
    ('its keys were not kept', PhoneFailed('Said.'), theFile, true),
  ]) {
    for (final password in [null, 'three blue spoons']) {
      testWidgets('refused ($what)${password == null ? '' : ' once a password was typed'}: said, and '
          '${picksAnew ? 'a file is chosen again' : 'the same one is tried again'}', (tester) async {
        await show(tester);
        if (password != null) {
          await answers(tester, needs(needsSaid));
          await type(tester, password);
        }
        final tries = used.length;
        await answers(tester, error);
        expect(tester.getSemantics(find.text('Said.')), isSemantics(isLiveRegion: true));
        expect([find.byType(FilledButton).evaluate().length, has(button)], [1, true]);
        await tester.tap(find.text(button));
        await tester.tap(find.text(button)); // twice is once
        await tester.pump();
        await tester.pump();
        expect([has('Said.'), has(bringing)], [false, true]);
        expect([picks, used.length], [picksAnew ? 2 : 1, tries + 1]);
        expect(used.last, picksAnew ? null : password); // another file may have none, or another
        await answers(tester, needs(needsSaid));
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, password ?? '');
      });
    }
  }

  testWidgets('another file, and the sheet is cancelled: what was said is still there, and so is the way on', (
    tester,
  ) async {
    await show(tester);
    await answers(tester, EngineRefused(400, 'Said.', 'file'));
    final sheet = Completer<bool>();
    pick = () => sheet.future;
    await tap(tester, another);
    expect([has(bringing), has('Said.')], [false, false]);
    expect(tester.getSemantics(find.text(copying)), isSemantics(isLiveRegion: true)); // a slow place takes its time
    sheet.complete(false);
    await tester.pumpAndSettle();
    expect([has('Said.'), has(another), has(copying), used.length], [true, true, false, 1]);
  });

  testWidgets('busy: it waits and asks again by itself, and only says so after a minute', (tester) async {
    await show(tester);
    for (var i = 1; i <= 3; i++) {
      final busy = answer;
      answer = Completer();
      busy.completeError(EngineRefused(409, 'Said.', 'busy'));
      await tester.pump();
      expect([has('Said.'), used.length], [false, i]);
      expect(tester.getSemantics(find.text(bringing)), isSemantics(isLiveRegion: true));
      await tester.pump(const Duration(seconds: 1));
      expect(used, hasLength(i + 1));
    }
    await answers(tester);
    expect(isGone(), isTrue);

    final busy = Completer<bool>()..future.ignore(); // nobody has asked yet
    busy.completeError(EngineRefused(409, 'Said.', 'busy')); // each time
    await show(tester, first: busy);
    await tester.pump(const Duration(seconds: 57));
    expect(has('Said.'), isFalse);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect([has('Said.'), has(again), picks], [true, true, 2]);
    answer = Completer();
    await tap(tester, again);
    expect([picks, has(bringing)], [2, true]); // the same file
  });

  everyoneCanUse(
    'a file that is being copied',
    last: copying,
    show: (tester) async {
      pick = () => Completer<bool>().future;
      await show(tester);
    },
  );
  everyoneCanUse(
    'a file that is not a backup',
    last: another,
    show: (tester) async {
      await show(tester);
      await answers(tester, EngineRefused(400, brokeSaid, 'file'));
    },
  );
  everyoneCanUse(
    'the password of a backup, wrong',
    last: openIt,
    show: (tester) async {
      await show(tester);
      await answers(tester, needs(needsSaid));
      await type(tester, 'three blue spoons');
      await answers(tester, needs(wrongSaid));
    },
  );
}
