import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/imports.dart';

import 'fake_adding.dart';

/// Which files need no answer and no look: the only ones that are added by themselves.
void main() {
  Map<String, Object?> plain([Map<String, Object?> other = const {}]) => {...answered('one.review'), ...other};
  Map<String, Object?> group(String name, {bool ahead = false}) => {
    'name': name,
    'n': 1,
    'rows': [
      {'what': 'Flu vaccine', 'value': null, 'day': '2028-01-01', 'ahead': ahead},
    ],
    'more': 0,
  };
  Map<String, Object?> note({bool open = false, bool read = false, bool unread = false}) => {
    'open': open,
    'said': 'Something is said.',
    'read': read,
    if (unread) 'unread': true,
  };
  final ask = (answered('name.review')['asks']! as List).single as Map;

  test('one with nothing to look at', () {
    expect(Review(plain()).goesStraightIn, isTrue);
    expect(Review(answered('long.review')).goesStraightIn, isTrue);
  });

  test("what the engine says that isn't to be looked at stops nothing", () {
    for (final other in <Map<String, Object?>>[
      {
        'notes': [note()], // whose they are, where that's this person
      },
      {'already': "2 are here already and won't be added again"},
      {
        'notes': [note(read: true)], // the reader's: it's said once it's added
      },
      {'later': "Also in the file, and kept, but this version can't show it: 1 weight."},
      {
        'groups': [group('Vaccines'), group('Allergies')],
      },
    ]) {
      expect(Review(plain(other)).goesStraightIn, isTrue, reason: '${other.keys}');
    }
  });

  test('what was left out, or is to be looked at, stops nothing in an export of a health record or a phone, and all others', () {
    const exports = {
      'MyChart export',
      'Health summary',
      'Health records file',
      'Apple Health export',
      'CareSpace export',
      'Sanguity export',
    };
    expect(exportTitles, exports);
    for (final other in <Map<String, Object?>>[
      {'left': "3 things can't be added. See below."},
      {
        'notes': [note(open: true, read: true)],
      },
    ]) {
      for (final title in [
        ...exports,
        'Lab results spreadsheet',
        'Lab report',
        'Scanned lab report',
        'Insurance claims spreadsheet',
        'Payments spreadsheet',
        'Your files',
        'A kind of file nobody here knows',
        'mychart export', // only as the engine writes it
        'MyChart export ',
        '',
      ]) {
        final goes = Review(plain({'title': title, ...other})).goesStraightIn;
        expect(goes, exports.contains(title), reason: '$title, ${other.keys}');
      }
    }
    // The app's own stops those too
    for (final title in exports) {
      for (final its in [note(open: true), note(open: true, read: true, unread: true)]) {
        expect(
          Review(
            plain({
              'title': title,
              'notes': [its],
            }),
          ).goesStraightIn,
          isFalse,
        );
      }
    }
  });

  for (final (what, other) in <(String, Map<String, Object?>)>[
    ("it can't be added", {'can_add': false}),
    (
      'a question that has to be answered',
      {
        'asks': [
          {...ask, 'must': true},
        ],
      },
    ),
    (
      'a question that can wait',
      {
        'asks': [
          {...ask, 'must': false},
        ],
      },
    ),
    (
      'a question the engine has an answer to already',
      {
        'asks': [
          {...ask, 'picked': ((ask['options'] as List).first as Map)['value']},
        ],
      },
    ),
    (
      "a question this version doesn't know",
      {
        'asks': [
          {...ask, 'kind': 'slider'},
        ],
      },
    ),
    (
      "a note of the app's own to look at",
      {
        'notes': [note(open: true)],
      },
    ),
    (
      "a note that a file wasn't read, open or not",
      {
        'notes': [note(unread: true)],
      },
    ),
    (
      "the reader's note that a file wasn't read",
      {
        'notes': [note(open: true, read: true, unread: true)],
      },
    ),
    (
      'something dated after today',
      {
        'groups': [group('Lab results'), group('Vaccines', ahead: true)],
      },
    ),
    (
      'something about the person, which is no record',
      {
        'groups': [group('About Ben')],
      },
    ),
    (
      "a kind of record this version doesn't know",
      {
        'groups': [group('Something new')],
      },
    ),
    ('the engine says something of it', {'said': 'Something about this file.'}),
    (
      "it's to be read again with the answers",
      {
        'asks': [ask],
        'groups': <Object>[],
        'from': null,
        'to': null,
      },
    ),
  ]) {
    test('it stops: $what', () => expect(Review(plain(other)).goesStraightIn, isFalse));
  }

  test("only one that waits to be added: not while it's read or saved, and not once it's over", () {
    for (final state in ReviewState.values) {
      expect(Review(plain({'state': state.name})).goesStraightIn, state == ReviewState.review, reason: state.name);
    }
  });

  test("of all the engine's recorded answers, only those that nobody has to answer or look at go straight in", () {
    expect(
      {
        for (final MapEntry(:key, value: its) in recorded.entries)
          if (its['answer'] case {'mark': String _} && final Map<Object?, Object?> it)
            if (Review(it.cast()).goesStraightIn) key,
      },
      {'mychart.review', 'mychart.more', 'health.review', 'one.review', 'long.review'},
    );
  });
}
