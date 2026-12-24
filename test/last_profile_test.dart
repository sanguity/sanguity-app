import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/last_profile.dart';

void main() {
  late File file;
  setUp(() {
    final folder = Directory.systemTemp.createTempSync('sanguity-app-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    file = File('${folder.path}/profile.json');
  });

  test('none at first; the one chosen is there at the next opening, and the file has only its number', () {
    final last = LastProfile(file);
    var told = 0;
    last.addListener(() => told++);
    expect(last.id, isNull);
    last
      ..choose(7)
      ..choose(7);
    expect([last.id, told, LastProfile(file).id], [7, 1, 7]);
    expect(file.readAsStringSync(), '{"profile":7}');
    expect(file.parent.listSync(), hasLength(1));
  });

  test("where it can't be kept, it counts until the app ends", () {
    final last = LastProfile(File('/nowhere/profile.json'))..choose(7);
    expect([last.id, LastProfile(File('/nowhere/profile.json')).id], [7, null]);
  });

  test('forgotten: none, also at the next opening, and no file; again, nothing', () {
    final last = LastProfile(file)..choose(7);
    var told = 0;
    last.addListener(() => told++);
    last.forget();
    expect([last.id, told, file.existsSync(), LastProfile(file).id], [null, 1, false, null]);
    last.forget();
    LastProfile(File('/nowhere/profile.json')).forget();
  });

  for (final damaged in ['', '{"profile"', '{"profile": "Zoë"}', '[7]']) {
    test('a damaged file is none: $damaged', () {
      file.writeAsStringSync(damaged);
      expect(LastProfile(file).id, isNull);
    });
  }
}
