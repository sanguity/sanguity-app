import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/phone/phone.dart';

import 'adding_app.dart';
import 'documents_app.dart' show DocumentTaps;
import 'fake_documents.dart';
import 'fake_scans.dart';
import 'scan_app.dart';
import 'ways.dart';

const _long =
    'Letter of the orthopaedic outpatient clinic about the operation on the left knee and what comes after it';

/// The camera, with a letter on a table in front of it.
Future<void> _camera(WidgetTester tester, [int pages = 0]) async {
  await openAdding(tester);
  cameras.sees = Center(child: FractionallySizedBox(widthFactor: .8, child: Image.memory(photoOf(1))));
  await tester.scans();
  await tester.takes(pages);
  await tester.drawn();
}

Future<void> _pages(WidgetTester tester, int pages, {String title = '', List<String> comes = const []}) async {
  await openAdding(tester, names: const ['Ben', 'Ada'], as: () => world.scans.comes.addAll(comes));
  await tester.hasPages(pages);
  if (title.isNotEmpty) await tester.enterText(find.byType(TextField), title);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.drawn();
}

final scanPictures = <String, Future<void> Function(WidgetTester)>{
  'scan-sheet': (tester) async {
    await openAdding(tester);
    await tester.tap(plus);
    await tester.pumpAndSettle();
  },
  'scan-camera': _camera,
  'scan-camera-pages': (tester) => _camera(tester, 2),
  'scan-camera-light': (tester) async {
    await _camera(tester);
    await tester.tap(find.byTooltip('Turn the light on'));
    await tester.drawn();
  },
  'scan-refused': (tester) async {
    await openAdding(tester, as: () => cameras.fails = CameraOff());
    await tester.scans();
  },
  'scan-pages': (tester) => _pages(tester, 3, title: 'Referral letter'),
  'scan-pages-long': (tester) => _pages(tester, 1, title: _long),
  'scan-pages-lower': (tester) async {
    await _pages(tester, 2);
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -420));
    await tester.drawn();
  },
  'scan-pages-end': (tester) async {
    await _pages(tester, 2);
    await tester.toTheEnd();
    await tester.drawn();
  },
  'scan-pages-refused': (tester) async {
    await _pages(tester, 1);
    cameras.fails = CameraOff();
    await tester.addsPage();
    await tester.drawn();
  },
  'scan-full': (tester) async {
    await _pages(tester, 1, comes: ['full']);
    await tester.tap(find.text('Save'));
    await tester.undated();
    await tester.drawn();
  },
  'scan-asks-day': (tester) async {
    await _pages(tester, 1);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  },
  'scan-throw-away': (tester) async {
    await _pages(tester, 2);
    await tester.back();
  },
  'scan-saved': (tester) async {
    await _pages(tester, 1);
    await tester.tap(find.text('Save'));
    await tester.undated();
    await tester.drawn();
  },
  'scan-saved-long': (tester) async {
    await openAdding(tester, as: () => world.scans.comes.add('lost!'));
    await tester.hasPages(1);
    await tester.enterText(find.byType(TextField), _long);
    await tester.tap(find.text('Save'));
    await tester.undated();
    await tester.pumpAndSettle();
  },
  'scan-gone': (tester) async {
    await _pages(tester, 1);
    await openAgain(tester);
    await tester.pumpAndSettle();
  },
  'scan-document': (tester) async {
    final id = recordedScans['saved']!['answer']['doc'] as String;
    await openAdding(
      tester,
      as: () =>
          world.documents = FakeDocuments(const [])
            ..more['1 GET documents/$id'] = (200, recordedScans['unreadable']!['answer']),
    );
    await tester.hasPages(1);
    await tester.tap(find.text('Save'));
    await tester.undated();
    await tester.pumpAndSettle();
    await tester.tap(find.text('See it'));
    await tester.drawn();
  },
};
