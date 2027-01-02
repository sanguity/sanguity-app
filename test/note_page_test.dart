import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/document_copy.dart';
import 'package:sanguity_app/engine/engine.dart' show brokeSaid;
import 'package:sanguity_app/html_text.dart';
import 'package:sanguity_app/plain_note.dart';
import 'package:sanguity_app/screens/shape.dart';

import 'documents_app.dart';
import 'fake_documents.dart';
import 'fake_world.dart';
import 'labs_app.dart' show labsForEveryone;
import 'timeline_app.dart' show Taps;

/// Its save sheet stays up until the test says what came of it, and looks at the file it's given.
class Sheet extends World {
  Completer<bool>? up;
  final given = <String>[];

  @override
  Future<bool> saveFile(String path, String name) async {
    given.add(File(path).readAsStringSync());
    return await up?.future ?? await super.saveFile(path, name);
  }
}

const title = 'After-visit page', cantSaid = "This can't be shown. You can still save it to open it elsewhere.";
const words = '<div>Falls: <b>none</b></div><table><tr><td>Iron<td><s>7</s> 8</table>';
final note = documentOf('clinic', title);
final copied = 'POST documents/$note/copy', done = 'POST documents/$note/copy/done';
final save = find.textContaining('Save a copy (');

/// The app on the page of a note that is [html], which may not be read yet.
Future<Sheet> openNote(WidgetTester tester, {String html = words, void Function()? as, bool isRead = true}) async {
  final folder = Directory.systemTemp.createTempSync('note'), phone = Sheet();
  addTearDown(() => folder.deleteSync(recursive: true));
  await openDocuments(
    tester,
    ['clinic'],
    on: phone,
    folder: folder.path,
    as: () {
      documents
        ..folder = folder.path
        ..files[note] = utf8.encode(html);
      as?.call();
    },
  );
  await tester.openOne(title);
  if (isRead) await tester.read();
  return phone;
}

extension on WidgetTester {
  /// Until the note is there, or why it isn't. It's read outside a test's own clock.
  Future<void> read() async {
    for (var i = 0; i < 600 && find.byType(GreyShape).evaluate().isNotEmpty; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await pump(const Duration(milliseconds: 10));
    }
    expect(find.byType(GreyShape), findsNothing);
  }
}

List<String> copies() => [...documents.asked.where((ask) => ask.contains('/copy'))];
bool get isCopied => documents.copied.existsSync();

void main() {
  testWidgets('a note that came as html: its words, what they are, and nothing of its copy left', (tester) async {
    await openNote(tester);
    expect([there(plainSaid), there(cantSaid), there(hiddenSaid)], [true, false, false]);
    await tester.down(400);
    expect(find.text('Falls: none\n\nIron | [crossed out: 7] 8'), findsOneWidget);
    expect(
      [copies(), isCopied],
      [
        [copied, done],
        false,
      ],
    );
    expect(save, findsOneWidget);
  });

  testWidgets('one as large as any that is read is drawn a part at a time', (tester) async {
    await openNote(tester, html: '<p>Falls: none</p>' * (noteMost ~/ 18));
    await tester.down(400);
    expect(find.textContaining('Falls: none').evaluate().length, inInclusiveRange(1, 10));
  });

  testWidgets('what has to be said of it is', (tester) async {
    await openNote(tester, html: 'a <p hidden>b</p><!-- c');
    expect([there(hiddenSaid), there(mistakesSaid)], [true, true]);
  });

  testWidgets('until it is read nothing says that it can not be shown', (tester) async {
    final held = Completer<void>();
    await openNote(tester, isRead: false, as: () => documents.holds[copied] = held);
    expect([there(cantSaid), there(plainSaid), find.byType(GreyShape).evaluate().length], [false, false, 1]);
    held.complete();
    await tester.read();
    expect(there(plainSaid), isTrue);
  });

  for (final (what, set) in <(String, void Function())>[
    ('above the limit', () => documents.files[note] = List.filled(noteMost + 1, 0x61)),
    ('without words', () => documents.files[note] = utf8.encode('<img src=x>')),
    ("whose copy can't be made", () => documents.more['1 $copied'] = (500, {'detail': brokeSaid})),
    ("whose copy isn't there", () => documents.more['1 $copied'] = (200, {'name': 'x.html'})),
  ]) {
    testWidgets("one $what: this can't be shown, and it can still be saved", (tester) async {
      await openNote(tester, as: set);
      expect([there(cantSaid), there(plainSaid), save.evaluate().length], [true, false, 1]);
      expect(
        [copies(), isCopied],
        [
          [copied, done],
          false,
        ],
      );
    });
  }

  testWidgets("another kind of file that can't be shown isn't copied", (tester) async {
    await openDocuments(tester, ['clinic']);
    await tester.openOne('A form to fill in');
    expect([there(cantSaid), copies()], [true, isEmpty]);
  });

  testWidgets('"Save a copy" while it is being read: one after the other, and each has its own copy', (tester) async {
    final held = Completer<void>();
    final phone = await openNote(tester, isRead: false, as: () => documents.holds[copied] = held);
    await tester.tapThe(save);
    expect(
      [copies(), phone.given],
      [
        [copied],
        isEmpty,
      ],
    );
    held.complete();
    await tester.read();
    await tester.drawn();
    expect(
      [copies(), phone.given],
      [
        [copied, done, copied, done],
        [words],
      ],
    );
    expect([there(copySavedSaid), there(plainSaid), isCopied], [true, true, false]);
  });

  testWidgets('locked while it is being copied: the copy goes, and it is read again once open', (tester) async {
    final held = Completer<void>();
    await openNote(tester, isRead: false, as: () => documents.holds[copied] = held);
    await tester.locks();
    expect(copies(), [copied, done]);
    held.complete();
    await tester.drawn();
    expect([isCopied, copies().last], [false, done]);
    await tester.unlocks();
    await tester.read();
    await tester.down(400);
    expect([there('Falls: none\n\nIron | [crossed out: 7] 8'), isCopied], [true, false]);
  });

  testWidgets('locked and open again before its copy came, which that lock took away: it is asked for again', (
    tester,
  ) async {
    final held = Completer<void>();
    await openNote(tester, isRead: false, as: () => documents.holds[copied] = held);
    await tester.locks();
    await tester.unlocks();
    documents.once['1 $copied'] = (200, {'name': 'x.html'}); // it isn't there
    held.complete();
    await tester.read();
    expect([there(plainSaid), there(cantSaid), isCopied], [true, false, false]);
    expect(copies().where((ask) => ask == copied).length, 2);
  });

  testWidgets('a copy that could not be deleted goes at the lock', (tester) async {
    await openNote(tester, as: () => documents.doneFails = 1);
    expect([there(plainSaid), isCopied], [true, true]);
    await tester.locks();
    await tester.drawn();
    expect(isCopied, isFalse);
  });

  testWidgets('or as the page is closed', (tester) async {
    await openNote(tester, as: () => documents.doneFails = 1);
    await tester.back();
    await tester.drawn();
    expect(isCopied, isFalse);
  });

  testWidgets('or at the next start', (tester) async {
    final folder = Directory.systemTemp.createTempSync('note');
    addTearDown(() => folder.deleteSync(recursive: true));
    final left = File('${folder.path}/sanguity/tmp/document/a.html')..createSync(recursive: true);
    await openDocuments(tester, ['clinic'], folder: folder.path);
    expect(left.parent.existsSync(), isFalse);
  });

  testWidgets('the page closed while it is being copied: the copy goes', (tester) async {
    final held = Completer<void>();
    await openNote(tester, isRead: false, as: () => documents.holds[copied] = held);
    await tester.back();
    held.complete();
    await tester.drawn();
    expect([isCopied, copies().last], [false, done]);
  });

  testWidgets('locked while its save sheet is up: the next copy does not wait for that sheet', (tester) async {
    final phone = await openNote(tester);
    final up = phone.up = Completer();
    await tester.tapThe(save);
    await tester.locks();
    expect(isCopied, isFalse);
    await tester.unlocks();
    await tester.back();
    await tester.openOne(title);
    await tester.read();
    expect([there(plainSaid), isCopied], [true, false]);
    up.complete(false);
    await tester.drawn();
  });

  testWidgets('locked: nothing of it is there for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await openNote(tester);
    expect(find.semantics.byLabel(RegExp('Falls')), findsWidgets);
    await tester.locks();
    expect(find.semantics.byLabel(RegExp('Falls|Iron')), findsNothing);
    semantics.dispose();
  });

  labsForEveryone('a note', has: plainSaid, show: openNote);
}
