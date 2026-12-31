import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/person_colours.dart';
import 'package:sanguity_app/screens/frame.dart';

import 'fake_meds.dart' show bensMeds;
import 'meds_app.dart';
import 'ways.dart';

void main() {
  late File file;
  setUp(() {
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    file = File('${folder.path}/colours.json');
  });
  List<int> all(PersonColours colours, List<int> people) => [for (final one in people) colours.of(one)];

  test('there is a colour for each place, in light and dark', () {
    for (final look in [Look.light, Look.dark]) {
      expect(look.people, hasLength(PersonColours.many));
      expect({...look.people}, hasLength(PersonColours.many));
      expect(look.people.first, look.brand);
    }
  });

  test('six people have six, whatever their numbers are; more share them evenly', () {
    final colours = PersonColours(file)..keep([1, 7, 13, 2, 8, 3]);
    expect({
      ...all(colours, [1, 7, 13, 2, 8, 3]),
    }, hasLength(6));
    colours.keep([1, 7, 13, 2, 8, 3, 9, 10]);
    expect({
      ...all(colours, [9, 10]),
    }, hasLength(2));
  });

  test("it stays theirs as others come and go, also at the next opening; and one that's free is taken again", () {
    final colours = PersonColours(file)..keep([1, 2, 3]);
    final before = all(colours, [2, 3]);
    colours.keep([2, 3]);
    expect(all(colours, [2, 3]), before);
    final next = PersonColours(file)..keep([2, 3, 4]);
    expect(all(next, [2, 3]), before);
    expect({
      ...all(next, [2, 3, 4]),
    }, hasLength(3));
    expect(next.of(4), 0);
  });

  test('the file has numbers only; without one, or with a damaged one, they are given anew', () {
    PersonColours(file).keep([5, 6]);
    expect(file.readAsStringSync(), '{"5":0,"6":1}');
    for (final odd in ['', '[1]', '{"5":9}', '{"Rosa":1}', '{"5":"0"}']) {
      file.writeAsStringSync(odd);
      expect(all(PersonColours(file)..keep([5, 6]), [5, 6]), [0, 1], reason: odd);
    }
    expect((PersonColours(File('/nowhere/colours.json'))..keep([7, 1])).of(1), 1);
  });

  testWidgets('two people of one letter: each has their own in the list, and the bar has the one that shows', (
    tester,
  ) async {
    await openMeds(tester, bensMeds(), names: ['Mia', 'Max']);
    Color of(Finder within) =>
        (tester
                    .widget<Container>(
                      find.descendant(
                        of: find.descendant(of: within, matching: find.byType(Avatar)),
                        matching: find.byType(Container),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .color!;
    expect(of(find.byType(PersonButton)), Look.light.people[0]);
    await tester.goes('Ways');
    expect(
      [
        for (final name in ['Mia', 'Max']) of(find.widgetWithText(ListTile, name)),
      ],
      [Look.light.people[0], Look.light.people[1]],
    );
    await tester.tapOn(find.text('Max'));
    expect(of(find.byType(PersonButton)), Look.light.people[1]);
  });
}
