import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart' show Asked, LockState;
import 'package:sanguity_app/typing.dart' show unsureLateSaid;

import 'fake_asker.dart' show appIs;
import 'fake_meds.dart';
import 'may_be_saved.dart';
import 'small_phone.dart';
import 'typing_app.dart';

// "Stopped taking" of a medication that a file brought, and "Started again".

void main() {
  const name = 'Metformin 500 mg';
  Map<String, Object?> taking(String page) => (answered('taking.$page')['taking'] as Map).cast();
  final stop = taking('page'), again = taking('page.stopped');
  final path = (recorded['taking.stopped']!['asked'] as String).replaceFirst('phone/', '');
  final stopped = answered('taking.stopped'), restarted = answered('taking.again');
  final notes = [for (final note in stopped['notes'] as List) (note as Map)['said'] as String];
  final doneSaid = [stopped['done_said'] as String, ...notes].join('\n');
  final why = (stop['why'] as Map)['label'] as String, save = stop['save'] as String;

  /// The medication as it is by then: "" is before anything, "stopped", "again".
  void has(String then) {
    final end = then.isEmpty ? '' : '.$then';
    meds
      ..shows['GET medications'] = 'taking.list$end'
      ..has(page: 'taking.page$end', lines: 'taking.lines$end');
  }

  Future<void> open(WidgetTester tester, {String then = '', List<String> names = const ['Ben']}) async {
    await openTyping(tester, names: names);
    has(then);
    await tester.on('Meds');
    if (then == 'stopped' && !there(name)) await tester.on('Ended');
    await tester.on(name);
  }

  Future<void> form(WidgetTester tester, {List<String> names = const ['Ben']}) async {
    await open(tester, names: names);
    await tester.on(stop['button'] as String);
  }

  List<Map<Object?, Object?>> bodies() => [for (final ask in meds.changes) ask.body as Map];

  testWidgets("one of a file has “Stopped taking”: the form is the engine's, with today and why, if one likes", (
    tester,
  ) async {
    await form(tester);
    for (final said in [stop['button'], stop['under'], (stop['day'] as Map)['label'], why, save]) {
      expect(find.text(said as String), findsWidgets, reason: said);
    }
    expect(find.textContaining('Dec 11'), findsOneWidget);
    meds.next.add(() {
      has('stopped');
      return 'taking.stopped';
    });
    await tester.on(save);
    expect(meds.changes.single.what, path);
    expect(meds.changes.single.once, isNotNull);
    expect(bodies().single, {'can': 'stop', 'day': '2026-12-11', 'why': '', 'was': stop['was']});
    // Back on its page, which says what was done, and what became of its schedule
    expect([there(save), there(doneSaid)], [false, true]);
    expect(there(again['button'] as String), isTrue);
  });

  testWidgets('the day and the reason go with it, and its reminders are asked for anew', (tester) async {
    await form(tester);
    await tester.on((stop['day'] as Map)['label'] as String);
    await tester.tapOn(find.byTooltip('Switch to input'));
    await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), '12/10/2026');
    await tester.on('OK');
    await tester.type(why, 'Upset stomach');
    meds.next.add('taking.stopped');
    final reminded = world.remindersAsked;
    await tester.on(save);
    expect(bodies().single, recorded['taking.stopped']!['body']);
    expect(world.remindersAsked, greaterThan(reminded));
  });

  testWidgets('one stopped has “Started again”, which asks for the day alone, not before it stopped', (tester) async {
    await open(tester, then: 'stopped');
    expect(there(stop['button'] as String), isFalse);
    await tester.on(again['button'] as String);
    expect([there(again['under'] as String), there(why)], [true, false]);
    await tester.on((again['day'] as Map)['label'] as String);
    final calendar = tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
    final first = DateTime.parse((again['day'] as Map)['first'] as String);
    expect(calendar.firstDate, first);
    await tester.on('OK');
    meds.next.add(() {
      has('again');
      return 'taking.again';
    });
    await tester.on(again['save'] as String);
    expect(bodies().single, recorded['taking.again']!['body']);
    expect(find.textContaining(restarted['done_said'] as String), findsOneWidget);
    expect(there(stop['button'] as String), isTrue);
  });

  testWidgets("a pharmacy's alone that's over has neither, and one of their own has its form", (tester) async {
    await openTyping(tester, book: 'meds');
    meds
      ..shows['GET medications'] = 'meds.list.1'
      ..has(page: 'meds.page.1', lines: 'meds.schedule.1');
    await tester.on('Meds');
    await tester.on(answered('meds.page.1')['name'] as String);
    expect([there('Change'), there('Stopped taking'), there('Started again')], [true, false, false]);
  });

  testWidgets("what the engine won't take is said at its field and read out, until the field is another", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await form(tester);
    meds.next.addAll(['taking.early', 'taking.why', 'taking.since']);
    final early = answered('taking.early')['detail'] as String, long = answered('taking.why')['detail'] as String;
    await tester.on(save);
    expect(find.text(early).hitTestable(), findsOneWidget);
    expect(readOut(tester), contains(early));
    expect(tester.getTopLeft(find.text(early)).dy, lessThan(tester.getTopLeft(find.text(why)).dy));
    await tester.on(save);
    expect([there(early), wrongAt(tester, why)], [false, long]);
    await tester.type(why, 'Shorter');
    expect(wrongAt(tester, why), isNull);
    final before = meds.asked.length;
    await tester.on(save);
    final since = answered('taking.since')['detail'] as String;
    expect(find.text(since).hitTestable(), findsOneWidget);
    expect(textOf(tester, why), 'Shorter');
    expect(meds.asked.skip(before).map((ask) => ask.what), contains('GET medications')); // what's behind it
    semantics.dispose();
  });

  testWidgets('its answer lost, it may be saved: sent again with the same key, and leaving says so', (tester) async {
    await form(tester);
    await tester.type(why, 'Upset stomach');
    meds.next.addAll([FakeMeds.lost, 'taking.stopped']);
    await tester.on(save);
    final unsure = "That didn't work, and it may be saved already. Tap “$save” again to find out.";
    expect(there(unsure), isTrue);
    await tester.tapOn(find.byTooltip('Back'));
    expect(there(mayBeTyped), isTrue);
    await tester.on('Cancel');
    await tester.on(save);
    expect({for (final ask in meds.changes) ask.once}, hasLength(1));
    expect(there(doneSaid), isTrue);
  });

  testWidgets('leaving with typed words asks, and there is a note of them until it is left; with none it goes', (
    tester,
  ) async {
    await form(tester);
    await tester.on('Cancel');
    expect(there(save), isFalse);
    await tester.on(stop['button'] as String);
    await tester.type(why, 'Upset');
    final note = File('${folder.path}/typing.json');
    expect(jsonDecode(note.readAsStringSync()), {'profile': 1, 'saving': false});
    await tester.tapOn(find.byTooltip('Back'));
    expect(there(notTyped), isTrue);
    await tester.on('Leave');
    expect([there(save), note.existsSync(), meds.changes], [false, false, isEmpty]);
  });

  for (final (then, said) in [('taking.stopped', doneSaid), (FakeMeds.lost, unsureLateSaid)]) {
    testWidgets('its answer comes once the form was left: said over the tabs, $then', (tester) async {
      await form(tester);
      await tester.type(why, 'Upset');
      meds.next.add(then);
      final slow = meds.holdsChanges = Completer();
      await tester.tapOn(find.text(save), settles: false);
      await tester.leaveWhileSaving();
      slow.complete();
      await tester.pumpAndSettle();
      await tester.tapOn(find.byTooltip('Back'));
      expect(there(said), isTrue);
    });
  }

  testWidgets('two taps send it once', (tester) async {
    await form(tester);
    meds.next.add('taking.stopped');
    final slow = meds.holdsChanges = Completer();
    await tester.tapOn(find.text(save), settles: false);
    await tester.tap(find.text(save), warnIfMissed: false);
    await tester.pump();
    slow.complete();
    await tester.pumpAndSettle();
    expect(meds.changes, hasLength(1));
  });

  testWidgets('locked, nothing of the form is in sight, and what was typed is there once it is open again', (
    tester,
  ) async {
    await form(tester);
    await tester.type(why, 'Upset');
    asker.answer = Asked.no;
    await appIs(AppLifecycleState.paused);
    world.now += const Duration(hours: 1);
    await appIs(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(lock.state, LockState.locked);
    expect([find.text(name).hitTestable(), find.text(save).hitTestable()], [findsNothing, findsNothing]);
    expect(find.text('Upset').hitTestable(), findsNothing);
    asker.answer = Asked.yes;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Upset').hitTestable(), findsOneWidget);
  });

  testWidgets('its button says to a screen reader what it is about', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel('${stop['button']} this medication'), findsOneWidget);
    semantics.dispose();
  });

  everyoneCanUse(
    'the form of one that stopped, refused',
    last: save,
    show: (tester) async {
      await form(tester);
      meds.next.add('taking.early');
      await tester.on(save);
    },
  );
}
