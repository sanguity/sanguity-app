import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/lock/lock.dart' show Asked, LockState;
import 'package:sanguity_app/screens/frame.dart' show MoreRow;
import 'package:sanguity_app/screens/meds/med_page.dart' show aboutSaid;
import 'package:sanguity_app/screens/meds/told.dart';
import 'package:sanguity_app/typing.dart' show unsureLateSaid;

import 'fake_asker.dart' show appIs;
import 'fake_meds.dart';
import 'fake_more.dart';
import 'may_be_saved.dart';
import 'small_phone.dart';
import 'typing_app.dart';
import 'ways.dart';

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
    await tester.goes('Medicines');
    if (then == 'stopped' && !there(name)) await tester.on('Ended');
    await tester.on(name);
    await tester.unfold(aboutSaid);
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
    await tester.goes('Medicines');
    await tester.on(answered('meds.page.1')['name'] as String);
    await tester.unfold(aboutSaid);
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

  testWidgets('its answer lost with nothing typed: leaving asks nothing, and its page shows what is there now', (
    tester,
  ) async {
    await form(tester);
    meds.next.add(() {
      has('stopped');
      return FakeMeds.lost;
    });
    await tester.on(save);
    expect(find.textContaining('it may be saved already'), findsOneWidget);
    await tester.tapOn(find.byTooltip('Back'));
    expect([there(mayBeTyped), there(notTyped), there(save)], [false, false, false]);
    expect(there(again['button'] as String), isTrue);
  });

  testWidgets('refused as it was changed since, after a lost answer: only that is said, and not to tap again', (
    tester,
  ) async {
    final since = answered('taking.since')['detail'] as String;
    await form(tester);
    await tester.type(why, 'Upset');
    meds.next.addAll([FakeMeds.lost, 'taking.since']);
    await tester.on(save);
    await tester.on(save);
    expect([there(since), find.textContaining('to find out').evaluate()], [true, isEmpty]);
    await tester.tapOn(find.byTooltip('Back'));
    expect(there(notTyped), isTrue); // the very same would have been taken as saved
  });

  testWidgets('and so where the form is another by then; but the first may be saved still, as leaving says', (
    tester,
  ) async {
    final since = answered('taking.since')['detail'] as String;
    await form(tester);
    await tester.type(why, 'Upset');
    meds.next.addAll([FakeMeds.lost, 'taking.since']);
    await tester.on(save);
    await tester.type(why, 'Upset stomach');
    await tester.on(save);
    expect([there(since), find.textContaining('to find out').evaluate()], [true, isEmpty]);
    await tester.tapOn(find.byTooltip('Back'));
    expect(there(mayBeTyped), isTrue);
  });

  testWidgets('and so over the tabs, once the form was left', (tester) async {
    final since = answered('taking.since')['detail'] as String;
    await form(tester);
    await tester.type(why, 'Upset');
    meds.next.addAll([FakeMeds.lost, 'taking.since']);
    await tester.on(save);
    final slow = meds.holdsChanges = Completer();
    await tester.tapOn(find.text(save), settles: false);
    await tester.leaveWhileSaving();
    slow.complete();
    await tester.pumpAndSettle();
    await tester.tapOn(find.byTooltip('Back'));
    expect(there(since), isTrue);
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

  group('undone in Changes, what was said of it goes:', () {
    final row = (answeredMore('stopped.changes')['rows'] as List).first as Map;

    /// The version that its page has once it's marked so: Changes undoes it by that.
    String versionOf(String page) => taking(page)['was'] as String;

    /// The one change that Changes has, by what undoes it.
    void lists(Map<String, Object?> undo) {
      recordedMore['its.changes'] = {
        ...recordedMore['stopped.changes']!,
        'answer': {
          ...answeredMore('stopped.changes'),
          'rows': [
            {...row, 'undo': undo},
          ],
        },
      };
      addTearDown(() => recordedMore.remove('its.changes'));
      world.more
        ..playsUndo = true
        ..shows['GET phone/changes'] = 'its.changes';
    }

    Map<String, Object?> its(String version) => {'kind': 'taking', 'id': '2.$version'};

    /// To the Undo in Changes, and back to Medications. [leaves]: Changes is left before its answer.
    Future<void> undo(WidgetTester tester, {String? leaves}) async {
      await tester.goes('Ways');
      await tester.on(MoreRow.changes);
      await tester.on('Undo');
      await tester.pump(const Duration(seconds: 1));
      if (leaves != null) {
        final slow = world.more.holds['DELETE phone/medications/taking/$leaves'] = Completer();
        await tester.tap(find.text('Undo').last);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byTooltip('Back').last);
        await tester.pumpAndSettle();
        slow.complete();
        await tester.pumpAndSettle();
      } else {
        await tester.on('Undo');
        await tester.tapOn(find.byTooltip('Back'));
      }
      expect(world.more.sent, hasLength(1));
      await tester.goes('Medicines');
    }

    /// Marked so, and then to the Undo of it, which is answered with [answer]; or, with a [version], of another's.
    Future<void> undoes(
      WidgetTester tester,
      Object answer, {
      bool isStop = true,
      bool leaves = false,
      String? version,
      void Function()? then,
    }) async {
      await open(tester, then: isStop ? '' : 'stopped');
      final way = isStop ? stop : again, end = isStop ? 'stopped' : 'again';
      await tester.on(way['button'] as String);
      meds.next.add(() {
        has(end);
        return isStop ? 'taking.stopped' : 'taking.again';
      });
      await tester.on(way['save'] as String);
      await tester.tapOn(find.byTooltip('Back'));
      expect(find.byType(ToldNotes), findsOneWidget);
      then?.call();
      final undone = version ?? versionOf('page.$end');
      lists(its(undone));
      world.more.next.add(answer);
      await undo(tester, leaves: leaves ? '2.$undone' : null);
    }

    for (final (what, isStop) in [('stopped', true), ('started again', false)]) {
      testWidgets(what, (tester) async {
        await undoes(tester, 'stopped.undone', isStop: isStop);
        expect(find.byType(ToldNotes), findsNothing);
      });
    }

    testWidgets('also where the page was left before the answer came', (tester) async {
      await undoes(tester, 'stopped.undone', isStop: false, leaves: true);
      expect(find.byType(ToldNotes), findsNothing);
    });

    testWidgets("also where nobody knows if it's undone; not where that's refused", (tester) async {
      for (final (Object answer, goes) in [
        (FakeMore.lost, true),
        ((409, {'detail': row['said']}), false),
      ]) {
        await undoes(tester, answer);
        expect(find.byType(ToldNotes), goes ? findsNothing : findsOneWidget, reason: '$answer');
      }
    });

    testWidgets('not that of another medication, undone or perhaps', (tester) async {
      for (final Object answer in ['stopped.undone', FakeMore.lost]) {
        await undoes(tester, answer, version: 'ebcc650aad73b18a7c94');
        expect(find.byType(ToldNotes), findsOneWidget, reason: '$answer');
      }
    });

    for (final isFirst in [true, false]) {
      testWidgets("one of two whose page tells it's that one, told ${isFirst ? 'first' : 'last'}: the other's stays, "
          "though its page can't be read", (tester) async {
        const key = '78c50fa41383eee7', its = 'Lisinopril 10 mg', said = 'Marked “Lisinopril 10 mg” as stopped.';
        recorded['other.page'] = {
          ...recorded['taking.page']!,
          'asked': 'GET medications/$key',
          'answer': {...answered('taking.page'), 'key': key, 'name': its},
        };
        recorded['other.stopped'] = {
          ...recorded['taking.stopped']!,
          'answer': {...stopped, 'page': key, 'done_said': said},
        };
        addTearDown(() => recorded.removeWhere((name, _) => name.startsWith('other.')));
        await open(tester);
        meds.has(page: 'other.page', lines: 'taking.lines');
        await tester.tapOn(find.byTooltip('Back'));
        for (final marksOther in [!isFirst, isFirst]) {
          await tester.on(marksOther ? its : name);
          await tester.unfold(aboutSaid);
          await tester.on(stop['button'] as String);
          meds.next.add(marksOther ? 'other.stopped' : 'taking.stopped');
          await tester.on(save);
          await tester.tapOn(find.byTooltip('Back'));
        }
        final both = [find.textContaining(stopped['done_said'] as String), find.textContaining(said)];
        expect([for (final note in both) note.evaluate().length], [1, 1]);
        meds
          ..has(page: 'taking.page.stopped', lines: 'taking.lines.stopped')
          ..shows['GET medications/$key'] = FakeMeds.lost;
        lists({'kind': 'taking', 'id': '2.${versionOf('page.stopped')}'});
        world.more.next.add('stopped.undone');
        await undo(tester);
        expect([for (final note in both) note.evaluate().length], [0, 1]);
      });
    }

    testWidgets("where its page can't be read nobody can tell whose it was: it goes", (tester) async {
      await undoes(
        tester,
        'stopped.undone',
        version: 'ebcc650aad73b18a7c94',
        then: () => meds.shows['GET medications/c18f8cceb7aa87da'] = FakeMeds.lost,
      );
      expect(find.byType(ToldNotes), findsNothing);
    });

    testWidgets("not with another change's undo", (tester) async {
      await form(tester);
      meds.next.add('taking.stopped');
      await tester.on(save);
      await tester.tapOn(find.byTooltip('Back'));
      lists({'kind': 'edit', 'id': 1});
      world.more.next.add('stopped.undone');
      await undo(tester);
      expect(find.byType(ToldNotes), findsOneWidget);
    });

    testWidgets('also over the tabs, where its form was left before it was answered; not with the undo of another', (
      tester,
    ) async {
      for (final isIts in [true, false]) {
        await form(tester);
        await tester.type(why, 'Upset');
        meds.next.add(() {
          has('stopped');
          return 'taking.stopped';
        });
        final slow = meds.holdsChanges = Completer();
        await tester.tapOn(find.text(save), settles: false);
        await tester.leaveWhileSaving();
        slow.complete();
        await tester.pumpAndSettle();
        await tester.tapOn(find.byTooltip('Back'));
        expect(there(doneSaid), isTrue);
        lists(its(isIts ? versionOf('page.stopped') : 'ebcc650aad73b18a7c94'));
        world.more.next.add('stopped.undone');
        await undo(tester);
        expect(there(doneSaid), !isIts);
      }
    });
  });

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

  group('left open over midnight', () {
    const itsNow = "It's Dec 12 now, so the day here was changed to that. Check it before you save.";
    const next = '2026-12-12', page = 'GET medications/c18f8cceb7aa87da';

    /// As the engine has it a day later; [more]: what else is another.
    void isNextDay([Map<String, Object?> more = const {}]) {
      recorded['taking.next'] = {
        'status': 200,
        'answer': {
          ...answered('taking.page'),
          'taking': {
            ...stop,
            'day': {...stop['day'] as Map, 'value': next, 'last': '2027-12-13'},
            ...more,
          },
        },
      };
      addTearDown(() => recorded.remove('taking.next'));
      meds.shows[page] = 'taking.next';
    }

    /// The phone's clock comes to it, or the app to the front.
    Future<void> looks(WidgetTester tester) async {
      await appIs(AppLifecycleState.inactive);
      await appIs(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    Future<void> chooses(WidgetTester tester, String day) async {
      await tester.on((stop['day'] as Map)['label'] as String);
      await tester.tapOn(find.byTooltip('Switch to input'));
      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), day);
      await tester.on('OK');
    }

    testWidgets('the day is the new one, and it says so; what was typed stays, and that is what is sent', (
      tester,
    ) async {
      await form(tester);
      await tester.type(why, 'Upset');
      isNextDay();
      await looks(tester);
      expect([there(itsNow), find.text('Dec 12, 2026').evaluate().length], [true, 1]);
      await tester.pump(const Duration(seconds: 1));
      meds.next.add('taking.stopped');
      await tester.on(save);
      expect(bodies().single, {'can': 'stop', 'day': next, 'why': 'Upset', 'was': stop['was']});
    });

    testWidgets('the tap that finds it out sends nothing, nor does a second one right after it', (tester) async {
      await form(tester);
      isNextDay();
      await tester.on(save);
      await tester.tap(find.text(save), warnIfMissed: false);
      await tester.pump();
      expect([there(itsNow), meds.changes], [true, isEmpty]);
      expect(find.text(itsNow).hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      meds.next.add('taking.stopped');
      await tester.on(save);
      expect(bodies().single['day'], next);
    });

    testWidgets('a reading from before the new day that comes after one of it: nothing is sent', (tester) async {
      await form(tester);
      meds
        ..readingsOf = page
        ..readings = []
        ..next.add('taking.stopped');
      await tester.tapOn(find.text(save), settles: false);
      isNextDay();
      await appIs(AppLifecycleState.inactive);
      await appIs(AppLifecycleState.resumed);
      await tester.pump();
      final [before, ...after] = meds.readings!;
      expect(after, isNotEmpty);
      for (final reading in [...after, before]) {
        reading.complete();
        await tester.pump();
      }
      meds.readings = null;
      await tester.pumpAndSettle();
      expect([meds.changes, there(itsNow)], [isEmpty, true]);
    });

    testWidgets('a day that was chosen stays, also where it is the one that was there', (tester) async {
      await form(tester);
      await chooses(tester, '12/11/2026');
      isNextDay();
      await looks(tester);
      expect(there(itsNow), isFalse);
      // and it can be as late as the new day has it
      await tester.on((stop['day'] as Map)['label'] as String);
      expect(tester.widget<DatePickerDialog>(find.byType(DatePickerDialog)).lastDate, DateTime(2027, 12, 13));
      await tester.on('Cancel');
      meds.next.add('taking.stopped');
      await tester.on(save);
      expect(bodies().single['day'], '2026-12-11');
    });

    testWidgets('a day chosen once it was said takes that away', (tester) async {
      await form(tester);
      isNextDay();
      await looks(tester);
      await chooses(tester, '12/10/2026');
      expect(there(itsNow), isFalse);
      meds.next.add('taking.stopped');
      await tester.on(save);
      expect(bodies().single['day'], '2026-12-10');
    });

    testWidgets('with the phone locked meanwhile it is said once it is open again', (tester) async {
      await form(tester);
      asker.answer = Asked.no;
      await appIs(AppLifecycleState.paused);
      world.now += const Duration(hours: 8);
      isNextDay();
      await appIs(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(lock.state, LockState.locked);
      expect(find.text(itsNow).hitTestable(), findsNothing);
      asker.answer = Asked.yes;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect([find.text(itsNow).hitTestable().evaluate().length, meds.changes], [1, isEmpty]);
    });

    testWidgets("changed meanwhile as well: it's still the version that was on the screen that is sent, for the engine "
        'to refuse', (tester) async {
      await form(tester);
      isNextDay({'was': 'another'});
      await looks(tester);
      expect(there(itsNow), isFalse);
      meds.next.add('taking.since');
      await tester.on(save);
      expect([bodies().single['was'], bodies().single['day']], [stop['was'], '2026-12-11']);
      expect(there(answered('taking.since')['detail'] as String), isTrue);
    });

    testWidgets('after a lost answer that was saved, the very same is sent again', (tester) async {
      await form(tester);
      meds.next.addAll([
        () {
          has('stopped');
          return FakeMeds.lost;
        },
        'taking.stopped',
      ]);
      await tester.on(save);
      await looks(tester);
      await tester.on(save);
      expect([bodies().length, bodies().first], [2, bodies().last]);
      expect({for (final ask in meds.changes) ask.once}, hasLength(1));
    });

    testWidgets('after a lost answer that was not saved, there is nothing to find out any more', (tester) async {
      await form(tester);
      meds.next.addAll([FakeMeds.lost, 'taking.stopped']);
      await tester.on(save);
      isNextDay();
      await looks(tester);
      expect([there(itsNow), find.textContaining('to find out').evaluate()], [true, isEmpty]);
      await tester.pump(const Duration(seconds: 1));
      await tester.on(save);
      expect(bodies().last['day'], next);
    });

    testWidgets("where the day can't be asked for nothing is sent, and it says so", (tester) async {
      await form(tester);
      meds.shows[page] = FakeMeds.lost;
      await tester.on(save);
      expect([meds.changes, find.textContaining('Tap “$save” to try again').evaluate().length], [isEmpty, 1]);
      meds
        ..shows[page] = 'taking.page'
        ..next.add('taking.stopped');
      await tester.on(save);
      expect(meds.changes, hasLength(1));
    });

    testWidgets("where it can't be asked for after a lost answer, nothing says that nothing was sent", (tester) async {
      await form(tester);
      meds.next.addAll([FakeMeds.lost, 'taking.stopped']);
      await tester.on(save);
      meds.shows[page] = FakeMeds.lost;
      await tester.on(save);
      expect(meds.changes, hasLength(1));
      expect(find.textContaining('nothing was sent'), findsNothing);
      expect(there("That didn't work, and it may be saved already. Tap “$save” again to find out."), isTrue);
      meds.shows[page] = 'taking.page';
      await tester.on(save);
      expect({for (final ask in meds.changes) ask.once}, hasLength(1));
      expect(there(doneSaid), isTrue);
    });

    testWidgets('and so over the tabs, where the form was left while it was asked for', (tester) async {
      await form(tester);
      meds.next.add(FakeMeds.lost);
      await tester.on(save);
      meds
        ..shows[page] = FakeMeds.lost
        ..readingsOf = page
        ..readings = [];
      await tester.tapOn(find.text(save), settles: false);
      final [reading] = meds.readings!;
      meds.readings = null;
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 400));
      reading.complete();
      await tester.pumpAndSettle();
      await tester.tapOn(find.byTooltip('Back'));
      expect([there(unsureLateSaid), find.textContaining('nothing was sent').evaluate()], [true, isEmpty]);
    });

    testWidgets('the form left while the day is asked for: with typed words nothing is sent; with none it is said', (
      tester,
    ) async {
      for (final typed in [true, false]) {
        await form(tester);
        if (typed) await tester.type(why, 'Upset');
        meds
          ..readingsOf = page
          ..readings = [];
        await tester.tapOn(find.text(save), settles: false);
        final reading = meds.readings!.single;
        meds.readings = null;
        isNextDay();
        // (as it was asked before the day was over, the test has it answered anew)
        recorded['taking.page.was'] = recorded['taking.page']!;
        recorded['taking.page'] = recorded['taking.next']!;
        if (typed) {
          await tester.leaveWhileSaving();
        } else {
          await tester.tap(find.byTooltip('Back'));
          await tester.pump(const Duration(milliseconds: 400));
        }
        reading.complete();
        await tester.pumpAndSettle();
        recorded['taking.page'] = recorded.remove('taking.page.was')!;
        expect(meds.changes, isEmpty);
        await tester.tapOn(find.byTooltip('Back'));
        expect(find.textContaining('The day changed'), typed ? findsNothing : findsOneWidget);
      }
    });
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
