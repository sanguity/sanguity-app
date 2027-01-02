import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/screens/adding/add_page.dart';
import 'package:sanguity_app/hospital/from_hospital.dart';
import 'package:sanguity_app/screens/page.dart' show Note;

import 'adding_app.dart';
import 'fake_adding.dart';
import 'hospital_app.dart';
import 'small_phone.dart';

/// What was added from a hospital: 18 records, and what it didn't give.
Future<void> cameFrom(
  WidgetTester tester, {
  List<String> refused = const [],
  int skipped = 0,
  int papersLeft = 0,
  int namesLeft = 0,
  Object review = 'mychart.review',
}) async {
  await openAdding(tester, says: FakeAdding({'POST jobs/1/add': 'mychart.review.saved'}));
  await tester.pickFile(['records.json', 'paper-1.html']);
  tester.widget<AddPage>(find.byType(AddPage)).one.from = (
    hospital: willowbrook.name,
    fetched: (files: [], refused: refused, skipped: skipped, papersLeft: papersLeft, namesLeft: namesLeft),
  );
  adding.says['GET jobs/1/review'] = review;
  await tester.nextLook();
  await tester.pumpAndSettle();
  await tester.later();
}

void main() {
  bool there(String said) => find.textContaining(said).evaluate().isNotEmpty;

  Iterable<String> notes(WidgetTester tester) => tester.widgetList<Note>(find.byType(Note)).map((it) => it.text);

  /// In the order they're there.
  Future<void> details(WidgetTester tester) => tester.pushes('Details').then((_) => tester.pumpAndSettle());

  testWidgets('it names the hospital and no file, and has Undo', (tester) async {
    await cameFrom(tester);
    for (final said in ['18 records added', 'Willowbrook Health', "In Ben's records now.", 'Undo']) {
      expect(there(said), isTrue, reason: said);
    }
    expect([there('records.json'), notes(tester)], [false, isEmpty]);
    await details(tester);
    expect([there("didn't give"), there('Health records file')], [false, false]);
  });

  testWidgets('allergies or medicines that were not given are said on the page itself', (tester) async {
    for (final (refused, said) in [
      (
        ['vitals', 'allergies'],
        "Willowbrook Health didn't give its list of allergies, or not all of it. That none show here doesn't mean that there are none.",
      ),
      (
        ['medicines', 'notes'],
        "Willowbrook Health didn't give its list of medicines, or not all of it. That none show here doesn't mean that there are none.",
      ),
      (
        ['allergies', 'medicines'],
        "Willowbrook Health didn't give its lists of allergies and medicines, or not all of them. That none show here doesn't mean that there are none.",
      ),
    ]) {
      await cameFrom(tester, refused: refused);
      expect(notes(tester), [said]);
    }
    await cameFrom(tester, refused: ['names of medicines', 'vitals']);
    expect(notes(tester), isEmpty);
  });

  testWidgets('under Details there is a line for each thing that is missing, and for nothing else', (tester) async {
    await cameFrom(tester, refused: ['vitals', 'names of doctors'], skipped: 3, papersLeft: 1, namesLeft: 2);
    await details(tester);
    for (final said in [
      "Willowbrook Health didn't give these, or not all of them: vitals, names of doctors.",
      "3 records were left out, as they aren't marked as this patient's.",
      "1 paper couldn't be fetched.",
      "2 doctors, places or medicines have only the name that's in the record.",
    ]) {
      expect(there(said), isTrue, reason: said);
    }
    expect(missingIn('W', (files: [], refused: [], skipped: 0, papersLeft: 0, namesLeft: 0)), isEmpty);
    expect(missingIn('W', (files: [], refused: [], skipped: 1, papersLeft: 2, namesLeft: 1)), [
      "1 record was left out, as it isn't marked as this patient's.",
      "2 papers couldn't be fetched.",
      "1 doctor, place or medicine has only the name that's in the record.",
    ]);
  });

  testWidgets('a fetch with nothing new says what was not given too, and offers no other file', (tester) async {
    await cameFrom(
      tester,
      refused: ['allergies'],
      review: but('mychart.review', {
        'state': 'nothing',
        'can_add': false,
        'groups': <Object>[],
        'headline': 'Nothing new',
        'notes': <Object>[],
        'left': null,
      }),
    );
    expect([there('Nothing new'), there('Choose another file'), notes(tester).length], [true, false, 1]);
  });

  testWidgets('taken out again: it names the hospital, and offers no file', (tester) async {
    await cameFrom(tester);
    adding.says
      ..['GET imports'] = 'mychart.imports'
      ..['POST imports/1/undo?at=1798307049'] = 'mychart.undo';
    await tester.pushes('Undo');
    await tester.pumpAndSettle();
    await tester.later();
    expect(there("What came from Willowbrook Health isn't in Ben's records any more."), isTrue);
    expect([there('Choose another file'), there('Done')], [false, true]);
  });

  everyoneCanUse(
    'what came from a hospital',
    last: 'Details',
    show: (tester) => cameFrom(tester, refused: ['allergies', 'medicines', 'notes'], skipped: 3),
  );
}
