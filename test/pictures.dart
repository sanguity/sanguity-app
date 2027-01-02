/// Pictures of the app's screens, for people to look at; nothing is compared. In the folder given:
/// `PICTURES=/some/folder flutter test test/pictures.dart`, with ONLY=labs for some of them
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/main.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/reminders.dart';
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/meds/dose_rows.dart' show todaysDosesSaid;
import 'package:sanguity_app/screens/meds/med_page.dart' show aboutSaid, iStoppedSaid, takingAgainSaid;
import 'package:sanguity_app/screens/records_around.dart';
import 'package:sanguity_app/screens/timeline/timeline_screen.dart';

import 'adding_app.dart' as add;
import 'adding_app.dart' show AddTaps;
import 'adding_pictures.dart';
import 'fake_adding.dart' show FakeAdding, but;
import 'fake_adding.dart' as add_book show recorded;
import 'around_app.dart' show aroundPictures;
import 'documents_pictures.dart';
import 'fake_asker.dart';
import 'fake_meds.dart' hide answered, recorded;
import 'fake_meds.dart' as meds_book show answered, recorded;
import 'fake_records.dart';
import 'fake_reminder_phone.dart';
import 'fake_world.dart';
import 'frame_pictures.dart';
import 'hospital_pictures.dart';
import 'labs_pictures.dart';
import 'more_pictures.dart';
import 'overview_app.dart' show bookOf;
import 'overview_pictures.dart';
import 'scan_pictures.dart';
import 'small_phone.dart';
import 'timeline_app.dart' show Taps, openTimeline;
import 'typing_pictures.dart';
import 'ways.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';

/// A question with thirty to pick from.
final longList = but('payments.review', {
  'can_add': true,
  'asks': [
    {
      ...(add_book.recorded['payments.review']!['answer'] as Map)['asks'][1] as Map,
      'options': [
        for (final (i, said) in [
          for (final what in ['Dental', 'Eye care', 'Groceries', 'Medical', 'Pharmacy', 'Therapy'])
            for (final who in ['Ada', 'Ben', 'Mia', 'Sam', 'Tom']) '“$what, $who” (${what.length})',
        ].indexed)
          {'value': '$i', 'said': said, 'own': false},
      ],
      'picked': ['3', '17'],
    },
  ],
});

void main() {
  final folder = Platform.environment['PICTURES'];
  if (folder == null) throw StateError('Where to? PICTURES=<folder> flutter test test/pictures.dart');
  Directory(folder).createSync(recursive: true);
  WidgetsApp.debugAllowBannerOverride = false;
  setUpAll(() async {
    await realLetters();
    // The signs in Flutter's own calendar and clock
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  late World world;
  late FakeAsker asker;
  late FakeReminderPhone reminders;
  late Engine engine;

  const draft = 'c7ae1fccd262f76e9a994cb4077ba1e7b5ddde8e (draft)'; // as the engine says it, if it's no release

  /// The app, with these profiles; none is a new phone. By what [as] sets before it opens.
  Future<void> open(
    WidgetTester tester, {
    List<String> names = const [],
    void Function()? as,
    Allowed allowed = Allowed.yes,
  }) async {
    await appIs(AppLifecycleState.resumed);
    final key = newKey();
    world = World();
    asker = FakeAsker();
    reminders = FakeReminderPhone()..answer = allowed;
    if (names.isNotEmpty) {
      world
        ..data = Kept(key, [...names])
        ..keys = KeyThere([key]);
    }
    as?.call();
    await tester.pumpWidget(
      SanguityApp(
        open: () => engine = world.engine(),
        phone: world,
        lock: newLock(asker),
        folder: '/app',
        cache: '/nowhere',
        reminders: reminders,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.reads(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// The Medications tab, with these answers of the engine; with the day's doses there if it [unfolds].
  Future<void> meds(WidgetTester tester, FakeMeds has, {Allowed allowed = Allowed.yes, bool unfolds = false}) async {
    await open(
      tester,
      allowed: allowed,
      names: ['Ben'],
      as: () => world
        ..meds = has
        ..reminders = (
          200,
          answerOf(
            [due('a', '2099-01-01T08:00:00Z')],
            notices: [
              if (allowed != Allowed.yes)
                'Not every reminder for Ben could be worked out. Open Medications to check the schedule.',
            ],
          ),
        ),
    );
    await tester.go('Medicines');
    await tester.pumpAndSettle();
    if (unfolds) await tester.unfold(todaysDosesSaid);
  }

  /// The page of one, and what's tapped there.
  Future<void> med(WidgetTester tester, FakeMeds has, String name, [List<String> then = const []]) async {
    await meds(tester, has);
    for (final what in [name, ...then]) {
      await tap(tester, what);
    }
  }

  /// The engine's [n]th answer about a medication of the person's own.
  FakeMeds owns(int n) =>
      FakeMeds({'GET medications': 'meds.list.$n'})..has(page: 'meds.page.$n', lines: 'meds.schedule.$n');

  /// "Log a dose" on Dec 11, left open or with one logged; and then it's the next day.
  Future<void> overnight(WidgetTester tester, {required bool logs}) async {
    final has = FakeMeds({'GET medications': 'since.list'})
      ..has(page: 'since.page', lines: 'since.lines')
      ..next.add('since.form');
    await med(tester, has, 'Metformin 500 mg', ['Log a dose', if (logs) 'Save']);
    final then = logs ? 'newday.logged' : 'newday';
    has
      ..shows['GET medications'] = 'since.list.$then'
      ..has(page: 'since.page.$then', lines: 'since.lines');
    if (logs) await tester.tap(find.byTooltip('Back'));
    engine.onZone!();
    await tester.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.bySemanticsLabel(RegExp(label)));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp(label)));
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// A record's page, once these were tapped there.
  Future<void> record(WidgetTester tester, FakeRecords records, String title, [List<String> then = const []]) async {
    await openTimeline(tester, records);
    await tester.open(title);
    for (final what in then) {
      what == '...' ? await tester.tapOn(find.byTooltip('Correct this record')) : await tap(tester, what);
    }
    await tester.later();
  }

  /// A medication with a schedule, given the name of another one it's joined with then; and that taken back.
  Future<void> renamed(WidgetTester tester, {bool undone = false}) async {
    final its = idOf('meds.list', 'Fictionamide 5 mg');
    final records = FakeRecords({'timeline': 'meds.list', 'records/$its': 'meds.record'})
      ..then('meds.rename', {'records/$its': 'meds.renamed', 'timeline': 'meds.list.renamed'})
      ..then('meds.undo.rename', {'records/$its': 'meds.undone', 'timeline': 'meds.list'});
    await openTimeline(tester, records);
    await tester.open('Fictionamide 5 mg');
    await tester.correct('Rename');
    await tester.enterText(find.byType(TextField), 'Fictinol 5 mg');
    await tap(tester, 'Save');
    await tester.later();
    if (!undone) return;
    final undo = find.widgetWithText(TextButton, 'Undo');
    await tester.scrollUntilVisible(undo, 200, scrollable: find.byType(Scrollable).last);
    await tester.tapOn(undo);
  }

  /// The app with a file picked, and what the engine says of it.
  Future<void> adding(WidgetTester tester, [Object says = 'mychart.review']) async {
    await add.openAdding(tester);
    await tester.toReview(says);
  }

  Future<void> addedFiles(WidgetTester tester, Map<String, Object> says) async {
    await add.openAdding(tester, says: FakeAdding(says));
    await tester.goes('Ways');
    await tap(tester, 'What you added');
  }

  final unread = add_book.recorded['unread.review']!['asked'] as String;
  final office = idOf('clinic.list', 'Office visit');
  final screens = <String, Future<void> Function(WidgetTester)>{
    'meds': (tester) => meds(tester, bensMeds()),
    'meds-doses': (tester) => meds(tester, bensMeds(), unfolds: true),
    'meds-many': (tester) => meds(tester, FakeMeds({'GET medications': 'many.list'})),
    'meds-lower': (tester) async {
      await meds(tester, bensMeds());
      await tap(tester, 'Ended');
      await tester.ensureVisible(find.text('Cetirizine 10 mg'));
      await tester.pumpAndSettle();
    },
    'meds-saving': (tester) async {
      final has = bensMeds();
      await meds(tester, has, unfolds: true);
      has.holds = Completer();
      await tapLabel(tester, '^Mark taken: Metformin.*8:00');
    },
    'meds-refused': (tester) async {
      await meds(tester, bensMeds()..next.add('ben.evening.unseen'), unfolds: true);
      await tapLabel(tester, '^Mark taken: Metformin.*6:00');
      await tester.pumpAndSettle();
    },
    'meds-not-saved': (tester) async {
      await meds(tester, bensMeds()..next.add(FakeMeds.lost), unfolds: true);
      await tapLabel(tester, '^Mark taken: Metformin.*8:00');
      await tester.pumpAndSettle();
    },
    // The evening's dose ticked in the morning
    'meds-early': (tester) async {
      await meds(tester, bensMeds()..next.add('ben.evening.early'), unfolds: true);
      await tapLabel(tester, '^Mark taken: Metformin.*6:00');
      await tester.pumpAndSettle();
    },
    'meds-more': (tester) async {
      await meds(tester, bensMeds(), unfolds: true);
      await tapLabel(tester, '^More for Metformin.*8:00');
      await tester.pumpAndSettle();
    },
    'meds-rules': (tester) => meds(tester, FakeMeds({'GET medications': 'rules.list'})),
    'meds-one-open': (tester) async {
      final its = meds_book.answered('ben.list');
      meds_book.recorded['one.list'] = {
        ...meds_book.recorded['ben.list']!,
        'answer': {
          ...its,
          'today': [(its['today'] as List).last],
          'any_time': <Object>[],
        },
      };
      addTearDown(() => meds_book.recorded.remove('one.list'));
      await meds(tester, FakeMeds({'GET medications': 'one.list'}), unfolds: true);
    },
    // What a watch sent can't be read: said on the list, and on a medication's page
    'meds-unheard': (tester) => meds(tester, FakeMeds({'GET medications': 'idle.unheard.list'})),
    'meds-unheard-page': (tester) async {
      final has = FakeMeds({'GET medications': 'idle.unheard.list'});
      await meds(tester, has..has(page: 'idle.unheard', lines: 'idle.unsure.schedule'));
      await tester.tapOn(find.widgetWithText(ListTile, 'Fictinsulin 100 units/mL'));
    },
    'meds-paused': (tester) async {
      await meds(tester, FakeMeds({'GET medications': 'rules.list'}));
      await tester.ensureVisible(find.text('Pausatine 5 mg').last);
      await tester.pumpAndSettle();
    },
    'meds-flight': (tester) => meds(tester, FakeMeds({'GET medications': 'flight.list'}), unfolds: true),
    'meds-night-flight': (tester) => meds(tester, FakeMeds({'GET medications': 'berlin.list'}), unfolds: true),
    'med-fills': (tester) async {
      final has = FakeMeds({'GET medications': 'many.list'})..has(page: 'many.page', lines: 'many.lines');
      await med(tester, has, 'Currentolaa 5 mg');
      await tester.ensureVisible(find.text('Pharmacy fills'));
      await tester.pumpAndSettle();
    },
    'med-fills-open': (tester) async {
      final has = FakeMeds({'GET medications': 'many.list'})..has(page: 'many.page', lines: 'many.lines');
      await med(tester, has, 'Currentolaa 5 mg', ['Pharmacy fills']);
      await tester.ensureVisible(find.text('Pharmacy fills'));
      await tester.pumpAndSettle();
    },
    'med-stopping': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'taking.list'})..has(page: 'taking.page', lines: 'taking.lines'),
      'Metformin 500 mg',
      [iStoppedSaid],
    ),
    // Its answer lost, and then the day can't be checked
    'med-stopping-unsure': (tester) async {
      final has = FakeMeds({'GET medications': 'taking.list'})..has(page: 'taking.page', lines: 'taking.lines');
      has.next.add(FakeMeds.lost);
      await med(tester, has, 'Metformin 500 mg', [iStoppedSaid, 'Mark as stopped']);
      has.shows['GET medications/c18f8cceb7aa87da'] = FakeMeds.lost;
      await tap(tester, 'Mark as stopped');
    },
    'med-stopping-longest': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'plan.list'})..has(page: 'plan.page.added', lines: 'plan.lines.added'),
      'Metformin 500 mg',
      [iStoppedSaid],
    ),
    'med-stopped': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'taking.list'})..has(page: 'taking.page.stopped', lines: 'taking.lines.stopped'),
      'Metformin 500 mg',
    ),
    'med-again': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'taking.list'})..has(page: 'taking.page.stopped', lines: 'taking.lines.stopped'),
      'Metformin 500 mg',
      [takingAgainSaid],
    ),
    'med-ran-out': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'ranout.list'})..has(page: 'ranout.page', lines: 'ranout.lines'),
      'Fictionamide 10 mg tablet',
    ),
    'meds-flight-far': (tester) => meds(tester, FakeMeds({'GET medications': 'far.list'}), unfolds: true),
    'meds-long': (tester) => meds(tester, FakeMeds({'GET medications': 'long.list'})),
    'meds-none': (tester) => meds(tester, FakeMeds({'GET medications': 'none.list'})),
    'meds-broken': (tester) => meds(tester, FakeMeds({})),
    'meds-told': (tester) => overnight(tester, logs: true),
    'med': (tester) => med(tester, bensMeds(), 'Lisinopril 10 mg'),
    'med-folds': (tester) async {
      await med(tester, bensMeds(), 'Lisinopril 10 mg', ['Doses logged', aboutSaid]);
      await tester.ensureVisible(find.text('Doses logged'));
      await tester.pumpAndSettle();
    },
    'med-own': (tester) => med(tester, owns(6), 'Otheramide 10 mg'),
    'med-own-about': (tester) => med(tester, owns(6), 'Otheramide 10 mg', [aboutSaid]),
    'med-own-stays': (tester) => med(tester, owns(7), 'Otheramide 10 mg', [aboutSaid, 'Remove']),
    'med-unsure': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'idle.list'})..has(page: 'idle.unsure', lines: 'idle.unsure.schedule'),
      'Fictinsulin 100 units/mL',
    ),
    'med-later': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'rules.list'})..has(page: 'rules.page.5', lines: 'rules.lines.5'),
      'Laterol inhaler',
    ),
    'med-stops': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'stops.list'})..has(page: 'stops.page', lines: 'stops.lines'),
      'Metformin 500 mg',
    ),
    'med-note': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'rules.list'})..has(page: 'rules.page.6', lines: 'plan.lines'),
      'Magnesium 200 mg',
    ),
    'med-ended': (tester) async {
      await meds(tester, bensMeds());
      await tap(tester, 'Ended');
      await tap(tester, 'Amoxicillin 500 mg');
    },
    'med-schedule': (tester) async {
      await med(tester, bensMeds(), 'Lisinopril 10 mg');
      await tester.ensureVisible(find.text('Add another schedule'));
      await tester.pumpAndSettle();
    },
    'med-long': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'long.list'})..has(page: 'long.page', lines: 'long.lines'),
      meds_book.answered('long.page')['name'] as String,
    ),
    'med-told': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'told.list'})
        ..has(page: 'told.page', lines: 'told.lines.paused')
        ..next.add('told.resumed'),
      'Metformin 500 mg',
      ['Resume'],
    ),
    'med-paused': (tester) async {
      await med(
        tester,
        FakeMeds({'GET medications': 'told.list'})..has(page: 'told.page', lines: 'told.lines.paused'),
        'Metformin 500 mg',
      );
      await tester.ensureVisible(find.text('Schedule'));
      await tester.pumpAndSettle();
    },
    'med-blocked': (tester) async {
      await meds(tester, bensMeds(), allowed: Allowed.no);
      await tap(tester, 'Lisinopril 10 mg');
      await tester.ensureVisible(find.text('Schedule'));
      await tester.pumpAndSettle();
    },
    // With a reminder that's on, on an iPhone
    'med-iphone': (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await med(tester, bensMeds(), 'Lisinopril 10 mg');
        await tester.ensureVisible(find.text('Schedule'));
        await tester.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
    'schedule-new-time': (tester) =>
        med(tester, bensMeds(), 'Metformin 500 mg', ['Add another schedule', 'Choose a time', 'OK']),
    'schedule-new': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Add another schedule']),
    'schedule-new-lower': (tester) async {
      await med(tester, bensMeds(), 'Metformin 500 mg', ['Add another schedule']);
      await tester.ensureVisible(find.text('Days'));
      await tester.pumpAndSettle();
    },
    'schedule-another-time': (tester) =>
        med(tester, bensMeds(), 'Metformin 500 mg', ['Change', 'Add another time', 'OK']),
    'dose-form': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Log a dose']),
    'dose-flight': (tester) => med(
      tester,
      FakeMeds({'GET medications': 'far.list'})..has(page: 'far.page.next', lines: 'far.lines'),
      'Metformin 500 mg',
      ['Log a dose'],
    ),
    'dose-newday': (tester) => overnight(tester, logs: false),
    'schedule-form': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Change']),
    'schedule-time': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Change', 'Time 1']),
    'schedule-day': (tester) => med(tester, bensMeds(), 'Metformin 500 mg', ['Change', 'Until (optional)']),
    'schedule-refused': (tester) =>
        med(tester, bensMeds()..next.add('plan.no.amount'), 'Metformin 500 mg', ['Change', 'Save']),
    'schedule-comma': (tester) =>
        med(tester, bensMeds()..next.add('comma.second'), 'Metformin 500 mg', ['Change', 'Save']),
    'schedule-comma-usual': (tester) =>
        med(tester, bensMeds()..next.add('comma.usual'), 'Metformin 500 mg', ['Change', 'As needed', 'Save']),
    'schedule-no-start': (tester) async {
      final has = FakeMeds({'GET medications': 'plan.list'})..has(page: 'nostart.page', lines: 'nostart.lines');
      await med(tester, has, 'Metformin 500 mg', ['Change']);
      await tester.ensureVisible(find.text('No end date'));
      await tester.pumpAndSettle();
    },
    'timeline': (tester) => openTimeline(tester, bens()),
    'record-rename-notes': (tester) => renamed(tester),
    'record-undo-notes': (tester) => renamed(tester, undone: true),
    // Its schedule stopped with it: said first, as there may be room for little
    'record-hidden-schedule': (tester) async {
      final its = idOf('meds.list', 'Fictionamide 5 mg');
      final records = FakeRecords({'timeline': 'meds.list', 'records/$its': 'meds.record'})
        ..then('meds.hide', {'timeline': 'meds.list.hidden'});
      await record(tester, records, 'Fictionamide 5 mg', ['...', 'Hide']);
    },
    'timeline-kinds': (tester) async {
      await openTimeline(tester, clinic());
      await tester.tapOn(find.byType(ChoiceChip).at(3));
    },
    'timeline-end': (tester) async {
      await openTimeline(tester, FakeRecords({'timeline': 'later.list'}));
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
      await tester.pumpAndSettle();
    },
    'timeline-long': (tester) => openTimeline(tester, longs()),
    'timeline-none': (tester) => openTimeline(tester, FakeRecords({'timeline': 'none.list'})),
    'timeline-broken': (tester) => openTimeline(tester, FakeRecords({})),
    'search': (tester) async {
      await openTimeline(tester, bens());
      await tester.tapOn(find.byTooltip('Search'));
    },
    'search-found': (tester) async {
      await openTimeline(tester, clinic());
      await tester.search('iron');
    },
    'search-nothing': (tester) async {
      await openTimeline(tester, clinic());
      await tester.search('nothing has this');
    },
    'search-hidden': (tester) async {
      recorded['titled'] = {
        'status': 200,
        'answer': {
          ...answered('clinic.record.$office'),
          'title': 'Comprehensive annual wellness visit with Dr. Ana Pérez at Riverbend Clinic',
        },
      };
      final records = clinic()
        ..shows['records/$office'] = 'titled'
        ..then('clinic.hide', {'timeline': 'clinic.list.hidden'});
      await record(tester, records, 'Office visit', ['...', 'Hide']);
      await tester.search('iron');
      tester.view.viewInsets = const FakeViewPadding(bottom: 2 * 260); // the keyboard, which isn't drawn
      await tester.pumpAndSettle();
    },
    'lab-hidden': (tester) async {
      await openTimeline(
        tester,
        clinic()..then('clinic.hide', {'timeline': 'clinic.list.hidden', 'records/$office': 'clinic.record.hidden'}),
      );
      final open = RecordPage.open(
        tester.element(find.byType(TimelineScreen)),
        profile: const Profile(1, 'Ben'),
        title: 'A stand-in for a lab',
        body: (_) => Builder(
          builder: (context) => OutlinedButton(
            onPressed: () => RecordsAround.of(context).open(context, id: office, title: 'Office visit'),
            child: const Text('Its visit'),
          ),
        ),
      );
      unawaited(open);
      await tester.pumpAndSettle();
      await tap(tester, 'Its visit');
      await tester.correct('Hide');
      await tester.later();
    },
    'timeline-hidden-on-its-side': (tester) async {
      await record(tester, clinic()..then('clinic.hide', {'timeline': 'clinic.list.hidden'}), 'Office visit', [
        '...',
        'Hide',
      ]);
      tester.view.physicalSize = tester.view.physicalSize.flipped;
      await tester.pumpAndSettle();
    },
    'record': (tester) => record(tester, bens(), 'Office visit'),
    'record-labs': (tester) async {
      await record(tester, bens(), '5 lab results');
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -260));
      await tester.pumpAndSettle();
    },
    'record-messages': (tester) => record(tester, clinic(), 'Iron'),
    'record-long-name': (tester) => record(tester, longs(), '2 lab results'),
    'record-long': (tester) => record(tester, longs(), 'A very long letter'),
    'record-same': (tester) => record(tester, clinic(), '4 lab results'),
    'record-corrected': (tester) =>
        record(tester, clinic()..shows['records/$office'] = 'clinic.renamed', 'Office visit'),
    'record-menu': (tester) => record(tester, clinic(), 'Office visit', ['...']),
    'record-rename': (tester) => record(tester, clinic(), 'Office visit', ['...', 'Rename']),
    'record-rename-refused': (tester) async {
      await record(tester, clinic()..next.add('clinic.rename.empty'), 'Office visit', ['...', 'Rename']);
      await tester.enterText(find.byType(TextField), ' ');
      await tap(tester, 'Save');
      await tester.later();
    },
    'record-date': (tester) => record(tester, clinic(), 'Office visit', ['...', 'Change the day or time']),
    'record-date-day': (tester) => record(tester, clinic(), 'Office visit', ['...', 'Change the day or time', 'Day']),
    'record-date-time': (tester) => record(tester, clinic(), 'Office visit', ['...', 'Change the day or time', 'Time']),
    'timeline-hidden': (tester) => record(
      tester,
      clinic()..then('clinic.hide', {'timeline': 'clinic.list.hidden', 'records/$office': 'clinic.record.hidden'}),
      'Office visit',
      ['...', 'Hide'],
    ),
    'add': (tester) async {
      await add.openAdding(tester, names: ['Ben', 'Ada']);
      await tester.tap(plus);
      await tester.pumpAndSettle();
    },
    'add-whose-one': (tester) async {
      await add.openAdding(tester);
      add.world.send(['MyChart.zip']);
      await tester.pumpAndSettle();
    },
    'add-whose': (tester) async {
      await add.openAdding(tester, names: ['Ben', 'Ada']);
      add.world.send(['MyChart.zip', 'labs.csv']);
      await tester.pumpAndSettle();
    },
    'add-whose-many': (tester) async {
      await add.openAdding(tester, names: ['Ben', long, 'Ada', 'Zoë', 'Sam', 'Eli', 'Mia', 'Tom', 'Ana', 'Kim']);
      add.world.send(['MyChart.zip', for (var i = 1; i < 9; i++) 'lab-$i.pdf']);
      await tester.pumpAndSettle();
    },
    'add-someone-new': (tester) async {
      await add.openAdding(tester, names: ['Ben', 'Ada']);
      add.world.send(['MyChart.zip']);
      await tester.pumpAndSettle();
      await tester.pump(justNow); // it takes no tap before
      await tester.pumpAndSettle();
      await tap(tester, 'Someone new');
      await tap(tester, 'Add');
    },
    'add-copying': (tester) async {
      await add.openAdding(tester);
      add.world.copying.value = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    },
    'add-reading': (tester) async {
      await add.openAdding(tester);
      await tester.pickFile();
    },
    'add-reading-long': (tester) async {
      await add.openAdding(tester);
      await tester.pickFile();
      await tester.pump(const Duration(seconds: 61));
      await tester.moves();
    },
    'add-lines': (tester) async {
      await add.openAdding(tester);
      await tester.pickFile();
      await tester.back();
      add.adding.says['POST phone/add'] = (202, {'id': 2});
      add.adding.says['GET jobs/2/review'] = 'mychart.reading';
      await tester.pickFile(['An Apple Health export with a long name.zip']);
      await tester.back();
      add.adding.says['GET jobs/2/review'] = 'mychart.more';
      await tester.nextLook();
    },
    'add-review': adding,
    'add-review-lower': (tester) async {
      await adding(tester);
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
    },
    'add-review-export': (tester) => adding(tester, 'export.review'),
    'add-review-allergy': (tester) async {
      await adding(tester, 'export.review');
      await tester.ensureVisible(find.text('Allergies'));
      await tester.pumpAndSettle();
    },
    // Whose an export is, first, and then once it's somebody else's
    'add-review-whose': (tester) => adding(tester, 'born.review'),
    'add-review-whose-ask': (tester) async {
      await adding(tester, 'born.review');
      await tester.ensureVisible(find.text('Someone else'));
      await tester.pumpAndSettle();
    },
    'add-review-whose-other': (tester) async {
      await adding(tester, 'born.other');
      await tester.ensureVisible(find.text('Someone else'));
      await tester.pumpAndSettle();
    },
    'add-review-ahead': (tester) => adding(tester, 'partly.review'),
    'add-review-long': (tester) => adding(
      tester,
      but('long.review', {
        'notes': [
          {'open': true, 'read': true, 'said': '“Undated order” has no date, so it can\'t be added.'},
        ],
      }),
    ),
    'ask-columns': (tester) => adding(tester, 'columns.review'),
    'ask-columns-twice': (tester) async {
      await adding(tester, 'columns.twice');
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
    },
    'ask-columns-twice-top': (tester) => adding(tester, 'columns.twice'),
    'ask-columns-before': (tester) => adding(
      tester,
      but('columns.answered', {
        'asks': [
          for (final ask in (add_book.recorded['columns.answered']!['answer'] as Map)['asks'] as List)
            {...ask as Map, 'must': false, 'why': 'As you picked before.'},
        ],
      }),
    ),
    'ask-columns-again': (tester) => adding(tester, 'columns.next'),
    'ask-unit': (tester) => adding(tester, 'unit.review'),
    'ask-unit-answered': (tester) => adding(tester, 'unit.apart'),
    'ask-unit-refused': (tester) async {
      await adding(tester, 'unit.review');
      add.adding.says['POST jobs/1/review'] = 'unit.refused';
      await tap(tester, 'Keep them as their own chart, “Quixotin (mmol/L)”');
    },
    'ask-name': (tester) => adding(tester, 'name.review'),
    'ask-name-other': (tester) async {
      await adding(tester, 'name.own');
      add.adding.says['GET jobs/1/review'] = 'name.review';
      await appIs(AppLifecycleState.paused);
      await appIs(AppLifecycleState.resumed);
      await tester.moves();
      await tester.pump(justNow);
      await tester.pumpAndSettle();
    },
    'ask-payments': (tester) => adding(tester, 'payments.answered'),
    'ask-payments-lower': (tester) async {
      await adding(tester, 'payments.answered');
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -400));
      await tester.pumpAndSettle();
    },
    'ask-sign': (tester) async {
      await adding(tester, 'payments.sign');
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
    },
    'ask-forty': (tester) => adding(tester, 'many.review'),
    'ask-long-list': (tester) => adding(tester, longList),
    'ask-long-list-sheet': (tester) async {
      await adding(tester, longList);
      await tap(tester, 'Pick from 30');
    },
    'add-review-notes': (tester) => adding(
      tester,
      but('mychart.review', {
        'notes': [
          for (var n = 1; n <= 40; n++)
            {'open': n.isEven, 'read': n > 10, 'said': 'Letter $n had no date and was left out.'},
        ],
      }),
    ),
    'add-review-changed': (tester) async {
      await adding(tester, 'partly.review');
      add.adding.says['POST jobs/1/add'] = 'mychart.old';
      await tap(tester, 'Add 3 records');
      await tester.later();
    },
    'add-throw-away': (tester) async {
      await adding(tester);
      await tap(tester, "Don't add");
    },
    // As the engine is to say it where something was left out
    'add-nothing-new': (tester) => adding(
      tester,
      but('mychart.again', {
        'said': 'Everything that can be added is here already.',
        'left': "3 things can't be added. See below.",
      }),
    ),
    'add-failed': (tester) => adding(tester, 'failed.unknown'),
    'add-stopped': (tester) async {
      await add.openAdding(tester);
      await tester.pickFile();
      add.adding.says['GET jobs/1/review'] = 'stopped.review';
      await tester.pushes('Stop');
      await tester.pumpAndSettle();
    },
    'add-saved': (tester) async {
      await adding(tester);
      add.adding.says['POST jobs/1/add'] = 'mychart.review.saved';
      await tap(tester, 'Add 18 records');
    },
    'add-cut-short': (tester) async {
      await add.openAdding(tester);
      await tester.pickFile();
      add.adding.says['GET jobs/1'] = add.adding.says['GET jobs/1/review'] = 'failed.gone';
      await add.openAgain(tester);
      await tester.pumpAndSettle();
    },
    'added-files': (tester) => addedFiles(tester, {'GET imports': 'mychart.imports.undone'}),
    'added-files-none': (tester) => addedFiles(tester, const {}),
    'added-file': (tester) async {
      await addedFiles(tester, {'GET imports': 'mychart.imports', 'GET jobs/1/review': 'mychart.review.saved'});
      await tap(tester, 'MyChart.zip');
    },
    'added-undo': (tester) async {
      await addedFiles(tester, {
        'GET imports': 'stays.imports',
        add_book.recorded['stays.review']!['asked'] as String: 'stays.review',
      });
      await tap(tester, 'Sanguity-export.zip');
      await tap(tester, 'Undo');
    },
    'added-no-undo': (tester) async {
      await add.openAdding(tester, says: FakeAdding({'GET imports': 'unread.imports', unread: 'unread.review'}));
      await tester.goes('Ways');
      await tap(tester, 'What you added');
      await tester.tap(find.text('Sanguity-export.zip').first);
      await tester.pumpAndSettle();
    },
    // Its page was left before the answer came
    'added-undone-late': (tester) async {
      final undo = add_book.recorded['stays.undo']!['asked'] as String;
      await addedFiles(tester, {
        'GET imports': 'stays.imports',
        add_book.recorded['stays.review']!['asked'] as String: 'stays.review',
        undo: 'stays.undo',
      });
      await tap(tester, 'Sanguity-export.zip');
      await tap(tester, 'Undo');
      await tester.pump(const Duration(seconds: 1)); // the question takes a tap only then
      final late = add.adding.holds[undo] = Completer();
      await tap(tester, 'Undo');
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      late.complete();
      await tester.pumpAndSettle();
    },
    'added-undone': (tester) async {
      await addedFiles(tester, {
        'GET imports': 'mychart.imports',
        'GET jobs/1/review': 'mychart.review.saved',
        add_book.recorded['mychart.undo']!['asked'] as String: () {
          add.adding.says['GET imports'] = 'mychart.imports.undone';
          return 'mychart.undo';
        },
      });
      await tap(tester, 'MyChart.zip');
      await tap(tester, 'Undo');
      await tester.pump(const Duration(seconds: 1)); // the question takes a tap only then
      await tap(tester, 'Undo');
    },
    'damaged': (tester) => addedFiles(tester, {
      'GET imports': (409, {'detail': "These records are damaged and can't be shown.", 'damaged': true}),
    }),
    'welcome': open,
    for (final (what, typed, hasKeyboard, refused) in [
      ('name', '', false, false),
      ('name-typed', 'Zoë', true, false),
      ('name-refused', '', false, true),
      ('name-refused-keyboard', '', true, true),
    ])
      'welcome-$what': (tester) async {
        await open(tester);
        await tap(tester, 'Get started');
        // Where the phone's keyboard is, of which nothing is drawn: 40% of the page
        if (hasKeyboard) tester.view.viewInsets = FakeViewPadding(bottom: tester.view.physicalSize.height * .4);
        await tester.enterText(find.byType(TextField), typed);
        await tester.pumpAndSettle();
        if (refused) await tap(tester, 'Go on');
      },
    'welcome-backup': (tester) async {
      await open(tester);
      await tap(tester, 'I have a backup');
    },
    'welcome-backup-refused': (tester) async {
      await open(tester, as: () => world.foreign = true);
      await tap(tester, 'I have a backup');
      await tap(tester, 'Choose the file');
    },
    'lock': (tester) => open(tester, names: ['Ben'], as: () => asker.answer = null),
    'no-key': (tester) => open(tester, names: ['Ben'], as: () => world.keys = KeyNone()),
    'couldnt-open': (tester) => open(tester, names: ['Ben'], as: () => world.unreadable = true),
    'restore-password': (tester) async {
      await open(tester, as: () => world.filePassword = 'right');
      await tap(tester, 'I have a backup');
      await tap(tester, 'Choose the file');
      await tester.enterText(find.byType(TextField), 'wrong');
      await tap(tester, 'Open the backup');
    },
    ...overviewPictures,
    ...todayPictures,
    'overview-no-lock': (tester) => open(tester, names: ['Ada', long, 'Ben'], as: () => asker.hasLock = false),
    'overview-long-name': (tester) => open(tester, names: [long, 'Ben']),
    'profiles': (tester) async {
      await open(tester, names: ['Ada', 'Ben', long]);
      await tester.tap(find.byType(PersonButton));
      await tester.pumpAndSettle();
    },
    'reminders-no': (tester) => meds(tester, bensMeds(), allowed: Allowed.no),
    'reminders-not-asked': (tester) => meds(tester, bensMeds(), allowed: Allowed.notAsked),
    'reminders-overview': (tester) => open(
      tester,
      allowed: Allowed.notAsked,
      names: ['Ben'],
      as: () => world
        ..meds = bookOf('fine')
        ..reminders = (200, answerOf([due('a', '2099-01-01T08:00:00Z')])),
    ),
    'reminders-question': (tester) async {
      await meds(tester, bensMeds(), allowed: Allowed.notAsked);
      await tap(tester, 'Allow reminders');
    },
    ...framePictures,
    ...hospitalPictures,
    ...labsPictures,
    ...documentsPictures,
    ...morePictures,
    ...addingPictures,
    ...scanPictures,
    ...aroundPictures,
    ...typingPictures,
    'more': (tester) async {
      await open(tester, names: ['Ada', 'Ben']);
      await tester.goes('Ways');
    },
    'backups': (tester) async {
      await open(tester, names: ['Ada', 'Ben'], as: () => world.password = 'three blue spoons');
      await tester.goes('Ways');
      await tap(tester, 'Backups');
      await tap(tester, 'Make a backup');
    },
    'turn-off': (tester) async {
      await open(tester, names: ['Ben'], as: () => world.password = 'three blue spoons');
      await tester.goes('Ways');
      await tap(tester, 'Backups');
      await tap(tester, 'Add a password');
    },
    'new-password': (tester) async {
      await open(tester, names: ['Ben']);
      await tester.goes('Ways');
      await tap(tester, 'Backups');
      await tap(tester, 'Add a password');
    },
    'more-lock': (tester) async {
      await open(tester, names: ['Ada', 'Ben']);
      await tester.goes('Ways');
      await tap(tester, 'Lock');
    },
    'about': (tester) async {
      await open(tester, names: ['Ada', 'Ben'], as: () => world.madeFrom = draft);
      await tester.goes('Ways');
      await tap(tester, 'About Sanguity');
    },
    'report-a-problem': (tester) async {
      await open(tester, names: ['Ada', 'Ben'], as: () => world.madeFrom = draft);
      await tester.goes('Ways');
      await tap(tester, 'About Sanguity');
      await tap(tester, 'Report a problem');
    },
    'license': (tester) async {
      rootBundle.clear(); // what an earlier picture's test read never comes in this one
      await open(tester, names: ['Ada', 'Ben']);
      await tester.goes('Ways');
      await tap(tester, 'About Sanguity');
      await tap(tester, "Sanguity's license");
    },
    'licenses': (tester) async {
      rootBundle.clear(); // what an earlier picture's test read never comes in this one
      await open(tester, names: ['Ada', 'Ben']);
      await tester.goes('Ways');
      await tap(tester, 'About Sanguity');
      await tester.ensureVisible(find.text('Licenses of its parts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Licenses of its parts'));
      await tester.pump();
      final listed = find.descendant(of: find.byType(LicensePage), matching: find.byType(ListTile));
      for (var i = 0; i < 100 && listed.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    },
  };

  final only = Platform.environment['ONLY'] ?? ''; // those whose name begins so
  for (final MapEntry(key: name, value: show) in screens.entries.where((it) => it.key.startsWith(only))) {
    for (final (size, text) in [
      (const Size(390, 844), 1.0),
      (const Size(360, 640), 1.0),
      (const Size(360, 640), 2.0),
      if (labsPictures.containsKey(name) || name.startsWith('straight')) (const Size(412, 915), 1.0),
      if (framePictures.containsKey(name) ||
          todayPictures.containsKey(name) ||
          name.startsWith(RegExp('med|welcome|around'))) ...[
        (const Size(412, 915), 1.0),
        (const Size(412, 915), 2.0),
      ],
    ]) {
      for (final brightness in Brightness.values) {
        final file = '$name-${size.width.round()}${text == 1 ? '' : '-large'}-${brightness.name}.png';
        testWidgets(file, (tester) async {
          smallPhone(tester, brightness: brightness, text: text);
          tester.view
            ..devicePixelRatio = 2
            ..physicalSize = size * 2;
          debugDisableShadows = false; // a test draws them as hard edges otherwise
          await show(tester);
          final drawn = tester.binding.renderViews.first;
          final picture = (drawn.debugLayer! as OffsetLayer).toImageSync(Offset.zero & tester.view.physicalSize);
          await tester.runAsync(() async {
            final bytes = await picture.toByteData(format: ImageByteFormat.png);
            File('$folder/$file').writeAsBytesSync(bytes!.buffer.asUint8List());
          });
          picture.dispose();
          debugDisableShadows = true;
        });
      }
    }
  }
}
