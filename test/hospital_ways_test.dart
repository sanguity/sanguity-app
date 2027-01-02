import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/adding/add_sheet.dart';
import 'package:sanguity_app/screens/greeting.dart';
import 'package:sanguity_app/screens/over.dart';
import 'package:sanguity_app/screens/person_sheet.dart';

import 'fake_asker.dart';
import 'overview_app.dart' show alongside, bookOf, openOverview;
import 'small_phone.dart';

const _maya = Profile(1, 'Maya');

/// The ways to a hospital from the sheets and from Today. Without one of them all is as it was: the other tests have that.
void main() {
  Future<List<Object?>> sheet(WidgetTester tester, Widget Function(List<Object?> did) of, String taps) async {
    final did = <Object?>[];
    await tester.pumpWidget(alone(const Scaffold(body: Text('page'))));
    openSheet<Object>(tester.element(find.text('page')), builder: (_) => of(did)).then(did.add).ignore();
    await tester.pumpAndSettle();
    final rows = find.byType(ListTile);
    did.add([for (final row in tester.widgetList<ListTile>(rows)) (row.title! as Text).data]);
    await tester.ensureVisible(find.text(taps));
    await tester.tap(find.text(taps));
    await tester.pumpAndSettle();
    return did;
  }

  testWidgets('"+" has it first, and closes before it goes there', (tester) async {
    final did = await sheet(tester, (did) => AddSheet(_maya, findHospital: () => did.add('find')), 'Find my hospital');
    expect(did, [
      ['Find my hospital', 'A file', 'A paper', 'Type it in'],
      'find',
      null,
    ]);
  });

  testWidgets('behind the initial are the hospitals of who shows, but not where nothing is theirs', (tester) async {
    Widget its(List<Object?> did, {required bool hasTheirs}) => PersonSheet(
      const [_maya],
      _maya,
      lock: newLock(),
      adds: true,
      hasTheirs: hasTheirs,
      hospitals: () => did.add('hospitals'),
    );
    final did = await sheet(tester, (did) => its(did, hasTheirs: true), 'Hospitals');
    expect((did.first! as List).take(4), ['Maya', 'Add another person', 'Hospitals', 'Backups']);
    expect(did.skip(1), ['hospitals', null]);
    expect((await sheet(tester, (did) => its(did, hasTheirs: false), 'Backups')).first, isNot(contains('Hospitals')));
  });

  testWidgets('on Today without records it is the first way, and how new they are stands over all else', (
    tester,
  ) async {
    var finds = 0;
    await openOverview(tester, bookOf('none'));
    await alongside(tester, add: (_) {}, findHospital: () => finds++, under: const Text('how new'));
    double top(Finder it) => tester.getTopLeft(it).dy;
    expect(top(find.text('Find my hospital')), lessThan(top(find.text('A file'))));
    expect(top(find.text('how new')), lessThan(top(find.text('Bring in your records'))));
    await tester.tap(find.text('Find my hospital'));
    expect(finds, 1);
    expect(find.byType(Greeting), findsNothing); // (that's the frame's)
  });
}
