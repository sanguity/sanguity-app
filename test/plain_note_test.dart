import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/document_copy.dart';
import 'package:sanguity_app/html_text.dart';
import 'package:sanguity_app/plain_note.dart';

import 'fake_asker.dart';

class _File extends Fake implements File {
  _File(this._length);
  final int _length;
  int reads = 0;

  @override
  Future<int> length() async => _length;

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    return Uint8List(_length);
  }
}

class _Copy extends Fake implements DocumentCopy {
  @override
  int get leaves => 0;

  @override
  Future<Uint8List> read({required int most}) async => Uint8List(1);
}

NoteText _whereItIs(Uint8List file) => NoteText('${Isolate.current.hashCode} ${Isolate.current.debugName}', const []);
NoteText _fails(Uint8List file) => throw StateError('a');

/// Tells [to] every few milliseconds that it still goes on.
NoteText Function(Uint8List) _endless(SendPort to) => (file) {
  while (true) {
    to.send(null);
    sleep(const Duration(milliseconds: 5));
  }
};

void main() {
  final file = Uint8List(1);

  test('a file above the limit is never read', () async {
    final large = _File(11), small = _File(10);
    await expectLater(bytesOf(large, most: 10), throwsFormatException);
    expect([(await bytesOf(small, most: 10)).length, small.reads, large.reads], [10, 1, 0]);
  });

  test("a note is made away from the screen's isolate", () async {
    final there = (await NoteMaking(file, by: _whereItIs).text)!.text;
    expect(there, isNot(_whereItIs(file).text));
    expect(await NoteMaking(file, by: _fails).text, isNull);
  });

  testWidgets('the page left while a note is being made: that ends', (tester) async {
    NoteMaking? making;
    await tester.runAsync(() async {
      final port = ReceivePort(), lock = newLock(FakeAsker());
      await lock.start(needed: false);
      final note = PlainNote(
        lock,
        _Copy(),
        makes: (file) => making = NoteMaking(file, by: _endless(port.sendPort), within: const Duration(minutes: 5)),
      );
      final asked = note.again();
      await port.first; // it goes on
      note.dispose();
      expect(await making!.text, isNull);
      await asked;
    });
  });

  for (final how in ['once its time is over', 'as it is stopped']) {
    test('$how, one that never ends is ended, with no text', () async {
      final port = ReceivePort();
      var signs = 0;
      port.listen((_) => signs++);
      final isStopped = how == 'as it is stopped';
      final making = NoteMaking(
        file,
        by: _endless(port.sendPort),
        within: isStopped ? const Duration(minutes: 5) : const Duration(seconds: 2),
      );
      while (signs < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 5)); // it goes on
      }
      if (isStopped) making.stop();
      expect(await making.text, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final then = signs;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(signs, then);
      port.close();
    });
  }
}
