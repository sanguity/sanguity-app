import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// An iPhone's screen reader is told of a field's errorText only once the field is come to again. So why something wasn't taken is
/// a widget below the field, Wrong (lib/screens/page.dart), which is read out as it comes.
void main() {
  test('no field says what is wrong in a way that an iPhone keeps to itself', () {
    final quiet = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && RegExp(r'\berrorText:').hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(quiet, isEmpty);
  });
}
