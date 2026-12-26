import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// What's typed in the app is about somebody's health: no keyboard puts it right, keeps it, or learns from it.

void main() {
  test("each field to type in tells the keyboard, and the phone's autofill, to leave it alone", () {
    var fields = 0;
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final code = file.readAsStringSync();
      // Another kind of field would go by here unseen
      expect(
        RegExp(r'\b(TextFormField|CupertinoTextField|EditableText|SearchBar|SearchAnchor|Autocomplete)\b')
            .stringMatch(code),
        isNull,
        reason: file.path,
      );
      for (final field in RegExp(r'\bTextField\(').allMatches(code)) {
        fields++;
        final its = _upToItsEnd(code, field.end);
        final where = '${file.path}:${'\n'.allMatches(code.substring(0, field.start)).length + 1}';
        for (final rule in [
          'autocorrect: false,',
          'enableSuggestions: false,',
          'enableIMEPersonalizedLearning: false,',
          'autofillHints: ', // null, or a password's own; left out, the phone's autofill is told of it
        ]) {
          expect(its, contains(rule), reason: where);
        }
      }
    }
    expect(fields, greaterThan(10));
  });
}

/// What's between a bracket that ends at [from] and the one that closes it.
String _upToItsEnd(String code, int from) {
  var open = 1, at = from;
  while (open > 0) {
    open += switch (code[at++]) {
      '(' => 1,
      ')' => -1,
      _ => 0,
    };
  }
  return code.substring(from, at);
}
