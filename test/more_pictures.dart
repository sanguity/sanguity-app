import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/screens/frame.dart';

import 'more_app.dart';
import 'fake_adding.dart' show recorded;
import 'fake_backups.dart' show lacksOf;
import 'fake_more.dart';

// What pictures.dart shows of More's pages, of the damaged page, and of a backup in the place of what's here.

const _long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';

Future<void> _more(
  WidgetTester tester,
  List<String> taps, {
  String book = 'ben',
  List<String> names = const ['Ben'],
}) async {
  await openMore(tester, book: book, names: names);
  for (final said in taps) {
    await tester.on(said);
  }
}

Future<void> _damaged(WidgetTester tester, {List<String> names = const ['Ben']}) async {
  await openMore(tester, names: names, goes: false, as: () => world.more.shows['GET phone/also'] = 'ben.damaged');
  await tester.goes('Records');
}

/// What the records have of allergies and conditions, by the name of the engine's answer.
Future<void> _names(WidgetTester tester, [String answer = 'named.also']) async {
  await openMore(tester, goes: false, as: () => world.more.shows['GET phone/also'] = answer);
  await tester.goes('Records');
}

Future<void> _down(WidgetTester tester, double by) async {
  await tester.drag(find.byType(Scrollable).last, Offset(0, -by));
  await tester.pumpAndSettle();
}

Future<void> _export(WidgetTester tester, String answer, {bool saves = true}) async {
  final more = await openMore(tester);
  if (recorded[answer] case final it?) recordedMore[answer] = it.cast();
  world.saves = saves;
  more.next.add(answer);
  await tester.on(MoreRow.export);
  await tester.on("Export Ben's records");
}

final _lacks = lacksOf('both');

final morePictures = <String, Future<void> Function(WidgetTester)>{
  'more-backup-lacks': (tester) async {
    await openMore(tester);
    world.lacks = _lacks;
    await tester.on('Backups');
    await tester.on('Make a backup');
  },
  'more-backup-lacked': (tester) async {
    await openMore(
      tester,
      as: () => world
        ..savedDay = '2026-12-20'
        ..savedLacks = _lacks,
    );
    await tester.on('Backups');
  },
  'more-also': (tester) async {
    await openMore(tester, goes: false, as: () => world.more.shows['GET phone/also'] = 'ben.also.unread');
    await tester.goes('Records');
    await _down(tester, 2000);
  },
  'more-allergy': (tester) => _names(tester),
  'more-also-page': (tester) async {
    await _names(tester);
    await tester.on(RecordsPage.alsoSaved.said);
  },
  'more-allergy-said': (tester) => _names(tester, 'noallergies.also'),
  'more-also-page-said': (tester) async {
    await _names(tester, 'noallergies.also');
    await tester.on(RecordsPage.alsoSaved.said);
  },
  'more-allergy-none': (tester) async {
    await openMore(
      tester,
      goes: false,
      as: () => alsoSays(allergiesSaid: 'No known allergies (as recorded by Clinic A).', noneKnown: true),
    );
    await tester.goes('Records');
    await _down(tester, 2000);
  },
  'more-also-page-none': (tester) async {
    await openMore(
      tester,
      goes: false,
      as: () => alsoSays(allergiesSaid: 'No known allergies (as recorded by Clinic A).', noneKnown: true),
    );
    await tester.goes('Records');
    await tester.on(RecordsPage.alsoSaved.said);
  },
  'more-long': (tester) => openMore(tester, book: 'long', names: [_long, 'Ben']),
  'more-damaged': _damaged,
  'more-people': (tester) async {
    await openMore(tester);
  },
  'more-people-long': (tester) async {
    await openMore(tester, book: 'long', names: [_long, 'Ben', 'Ada']);
  },
  'more-add-person': (tester) async {
    await openMore(tester);
    await tester.on(addPersonSaid);
  },
  'more-profile': (tester) async {
    await openMore(tester);
    await tester.openProfile();
  },
  'more-profile-down': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await _down(tester, 2000);
  },
  'more-profile-long': (tester) async {
    await openMore(tester, book: 'long', names: [_long]);
    await tester.openProfile(_long);
  },
  'more-profile-long-down': (tester) async {
    await openMore(tester, book: 'long', names: [_long]);
    await tester.openProfile(_long);
    await _down(tester, 700);
  },
  'more-profile-name': (tester) async {
    final more = await openMore(tester);
    await tester.openProfile();
    await tester.enterText(find.byType(TextField).first, '  ');
    await tester.pumpAndSettle();
    more.next.add('ben.name.refused');
    await tester.on('Save');
  },
  'more-profile-choice': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.on('Lab tests');
  },
  'more-range': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.on('Add a range');
  },
  'more-range-refused': (tester) async {
    final more = await openMore(tester);
    await tester.openProfile();
    await tester.on('Add a range');
    await tester.on('Choose one of the labs in these records');
    await tester.on('Magnesium');
    more.next.add('ben.range.refused');
    await tester.on('Save');
  },
  'more-range-comma': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.on('Add a range');
    await tester.enterText(find.widgetWithText(TextField, 'Low'), '1,500');
    await tester.pumpAndSettle();
    await tester.on('Save');
  },
  'more-remove': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.on('Remove Ben');
  },
  'more-remove-typed': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.on('Remove Ben');
    await tester.enterText(find.byType(TextField).last, 'Ben');
    await tester.pumpAndSettle();
    await _down(tester, 2000);
  },
  'more-removed': (tester) async {
    await openMore(tester);
    await tester.openProfile();
    await tester.on('Remove Ben');
    await tester.enterText(find.byType(TextField).last, 'Ben');
    await tester.pumpAndSettle();
    await tester.on('Remove');
  },
  'more-remove-long': (tester) async {
    await openMore(tester, book: 'long', names: [_long]);
    await tester.openProfile(_long);
    await tester.on('Remove $_long');
  },
  'more-changes': (tester) => _more(tester, [MoreRow.changes]),
  'more-changes-long': (tester) => _more(tester, [MoreRow.changes], book: 'long', names: [_long]),
  'more-changes-none': (tester) => _more(tester, [MoreRow.changes], book: 'none'),
  'more-changes-undo': (tester) => _more(tester, [MoreRow.changes, 'Undo']),
  'more-export': (tester) => _more(tester, [MoreRow.export]),
  'more-export-unasked': (tester) async {
    final more = await openMore(tester);
    recordedMore['no'] = {
      'status': 409,
      'answer': {'detail': 'These records are damaged.', 'damaged': true},
    };
    more.shows['GET phone/profile'] = 'no';
    await tester.on(MoreRow.export);
  },
  'more-export-making': (tester) async {
    final more = await openMore(tester);
    await tester.on(MoreRow.export);
    more.holds['POST phone/export'] = Completer();
    await tester.tapOn(find.text("Export Ben's records"), settles: false);
    await tester.pump(const Duration(seconds: 2));
  },
  'more-export-left': (tester) => _export(tester, 'ben.export.unread'),
  'more-export-files': (tester) => _export(tester, 'lost.one.export'),
  'more-export-both': (tester) => _export(tester, 'lost.more.both'),
  'more-export-both-lower': (tester) async {
    await _export(tester, 'lost.more.both');
    await _down(tester, 2000);
  },
  'more-export-saved': (tester) => _export(tester, 'ben.export'),
  'more-export-room': (tester) => _export(tester, 'ben.export.room'),
  'more-replace': (tester) async {
    await _damaged(tester);
    await tester.on('Bring back a backup');
    await tester.waits();
  },
  'more-replace-people': (tester) async {
    await _damaged(tester, names: ['Ben', _long]);
    await tester.on('Bring back a backup');
    await tester.waits();
    await _down(tester, 2000);
  },
  'more-replace-foreign': (tester) async {
    await _damaged(tester);
    world.foreign = true;
    await tester.on('Bring back a backup');
    await tester.waits();
    await tester.on("Replace what's on this phone");
  },
  'more-replace-sure': (tester) async {
    await _damaged(tester);
    await tester.on('Bring back a backup');
    await tester.waits();
    await tester.on("Replace what's on this phone");
    await tester.waits();
  },
  'more-wont-open': (tester) => openMore(tester, as: () => world.opensFail.add('damaged!')),
};
