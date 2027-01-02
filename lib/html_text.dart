/// A doctor's note that came as html, as plain text. The file is a stranger's: nothing in it is fetched, opened or run, and
/// whatever it's made to be, this takes the time of its length. So nothing here calls itself, and nothing is looked for
/// twice over the same part.
///
/// A browser makes something of any html, and leaves out what it can't. Here the same mistakes are read as it reads them
/// where that loses no words; where it would, they stay as written and [mistakesSaid] is said. Where plain text can't be sure
/// to keep a value with its name, or a number whole, [layoutSaid] is, rather than that every style is worked out.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'html_signs.dart';

/// A note's words, and what has to be said of them.
class NoteText {
  const NoteText(this.text, this.said);
  final String text;
  final List<String> said;
}

/// The most bytes of a file that's read.
const noteMost = 2 * 1024 * 1024;

const hiddenSaid = "Some hidden text isn't shown.";
const layoutSaid =
    "Parts of this note's layout can't be shown for certain as plain text. Check numbers against the original: Save a copy.";
const lettersSaid = "Some letters or signs in this file couldn't be read, or may be wrong here. Look at the original.";
const mistakesSaid = 'This file has mistakes in it, so something may be missing or out of place. Look at the original.';

/// null: it's too large, or has no words that can be read.
NoteText? textOfNote(Uint8List file) {
  if (file.length > noteMost) return null;
  final (html, isSure) = _lettersOf(file);
  return _Reader(html, isSure: isSure).read();
}

/// As [textOfNote], of what's in the file.
NoteText? textOfHtml(String html) => _Reader(html, isSure: true).read();

// ---------------------------------------------------------------- bytes to letters

/// What Windows-1252 has from 0x80 to 0x9F; 0: nothing.
const _windows = [
  ...[0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0, 0x017D, 0],
  ...[0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E],
  0x0178,
];

/// What ISO-8859-15 has in the place of Windows-1252's.
const _latin9 = {
  ...{0xA4: 0x20AC, 0xA6: 0x0160, 0xA8: 0x0161, 0xB4: 0x017D},
  ...{0xB8: 0x017E, 0xBC: 0x0152, 0xBD: 0x0153, 0xBE: 0x0178},
};

final _charset = RegExp(
  r'''<(?:meta\s[^>]*?charset|\?xml\s[^>]*?encoding)\s*=\s*["']?\s*([\w:.-]+)''',
  caseSensitive: false,
);

/// The file's letters, and whether they're sure to be the right ones: by the mark it begins with; as UTF-8 if it's that, which
/// other files with more than plain letters aren't by chance, whatever it says; then by what it says it's in, else as
/// Windows-1252, which any file can be. Of an alphabet that isn't known here only the plain letters are read.
(String, bool) _lettersOf(Uint8List file) {
  if (file case [0xEF, 0xBB, 0xBF, ...]) return (utf8.decode(file, allowMalformed: true), true);
  if (file case [0xFF, 0xFE, ...] || [0x3C, 0, ...]) return (_wide(file, Endian.little), true);
  if (file case [0xFE, 0xFF, ...] || [0, 0x3C, ...]) return (_wide(file, Endian.big), true);
  final head = latin1.decode(Uint8List.sublistView(file, 0, math.min(file.length, 4096)));
  final says = _charset.firstMatch(head)?[1]?.toLowerCase();
  // (one that could be read until here isn't in UTF-16)
  final saysUtf8 = says == null || says.startsWith('utf-8') || says == 'utf8' || says.startsWith('utf-16');
  try {
    final read = utf8.decode(file);
    return (read, saysUtf8 || file.every((byte) => byte < 0x80));
  } on FormatException {
    // It isn't
  }
  switch (says) {
    case null || 'windows-1252' || 'cp1252' || 'x-cp1252' || 'iso-8859-1' || 'iso8859-1' || 'latin1' || 'us-ascii':
      return (_narrow(file), true);
    case 'iso-8859-15' || 'iso8859-15' || 'latin9':
      return (_narrow(file, but: _latin9), true);
    case _ when saysUtf8:
      final mended = utf8.decode(file, allowMalformed: true);
      final hasOthers = mended.codeUnits.any((unit) => unit >= 0x80 && unit != _unknown);
      return (hasOthers ? mended : _narrow(file), false);
    default:
      return (String.fromCharCodes([for (final byte in file) byte < 0x80 ? byte : _unknown]), false);
  }
}

String _narrow(Uint8List file, {Map<int, int> but = const {}}) => String.fromCharCodes(
  Uint16List.fromList([
    for (final byte in file)
      if (byte >= 0x80 && byte < 0xA0)
        _windows[byte - 0x80] == 0 ? _unknown : _windows[byte - 0x80]
      else
        but[byte] ?? byte,
  ]),
);

String _wide(Uint8List file, Endian order) {
  final its = ByteData.sublistView(file), units = Uint16List((file.length + 1) ~/ 2);
  for (var i = 0; i < file.length ~/ 2; i++) {
    units[i] = its.getUint16(2 * i, order);
  }
  if (file.length.isOdd) units[units.length - 1] = _unknown;
  return String.fromCharCodes(units, units.isNotEmpty && units[0] == 0xFEFF ? 1 : 0);
}

// ---------------------------------------------------------------- html

/// What stands for a letter or sign that can't be read.
const _unknown = 0xFFFD;

/// The first number that's too high for any.
const _beyond = 17 << 16;

/// Around what's crossed out until the words for it take their place. None can be the file's: there they're [_unknown].
const _crossed = '\x01', _crossedEnd = '\x02';

/// A line with nothing on it, whose place counts within a cell; and one that a browser draws without any height.
const _emptyLine = '\x03', _thinLine = '\x04', _emptySaid = '(empty)';

/// A line longer than this is shown as more than one.
const _lineMost = 1000;

/// How many cells may be put in for those that reach over others, before it's no table anybody made.
const _fillMost = 100000;

Set<String> _names(String all) => all.split(' ').toSet();

final _void = _names(
  'area base basefont bgsound br col embed frame hr image img input keygen link meta param source track wbr',
);

/// Each has lines of its own.
final _blocks = _names(
  'address article aside blockquote body caption center dd details dialog dir div dl dt fieldset figcaption figure footer form '
  'frameset h1 h2 h3 h4 h5 h6 header hgroup html legend li listing main menu nav ol optgroup option p plaintext pre search '
  'section select summary table tbody td tfoot th thead tr ul xmp',
);

/// And a blank one before and after.
final _apart = _names('p h1 h2 h3 h4 h5 h6 table blockquote pre listing xmp figure dl');

/// A browser goes on with these after the block they were begun in has ended.
final _formats = _names('a b big code em font i nobr s small strike strong tt u');

final _lists = _names('ul ol menu dir');

/// An end tag in one of these can't end what it is in; nor in a table and its cells.
final _holds = _names('caption object applet marquee template button');

/// Ended only by their own ends, or by those of what they're in.
final _specials = _blocks.union(_names('applet button marquee object template textarea'));

final _others = _names(
  'abbr acronym audio bdi bdo blink canvas cite colgroup data datalist del dfn head iframe ins kbd label layer map mark math '
  'menuitem meter multicol nextid noembed noframes noscript output picture portal progress q rb rp rt rtc ruby samp script '
  'slot spacer span style sub sup svg time title var video',
);
final _known = _void.union(_specials).union(_formats).union(_others);

/// Attributes that come without a value; in one of these a value may have a tag in it.
final _bare = _names(
  'hidden checked selected disabled nowrap noshade compact readonly open ismap multiple reversed required autofocus controls '
  'href name id class style title target',
);
final _mayHaveTags = RegExp(r'^(alt|title|value|content|srcdoc|summary|placeholder|on.*|data-.*|aria-.*)$');

/// Those that are looked at.
final _wanted = _names(
  'style hidden alt value max type checked selected multiple colspan rowspan start reversed rel open face',
);

final _named = RegExp(r'^[a-z][a-z0-9]*:[a-z]'); // `o:p`, of Word
final _plainName = RegExp(r'^[a-z][a-z-]*$');

/// What a style of the whole file can do to the meaning of the words. Which of them it's for isn't worked out.
final _changes = RegExp(
  r'line-through|(?<![-\w])(display|visibility|content|float|position|vertical-align|opacity|transform|unicode-bidi)\s*:'
  r'|(?<![-\w])list-style|font-size\s*:\s*0(?![.\d])|symbol|wingdings|webdings|@import|\\',
  caseSensitive: false,
);

/// Nothing in these is text for anybody.
final _calm = RegExp(r'<(!doctype|\?xml|!\[(if|endif))', caseSensitive: false);
final _nth = RegExp(r'\s*(st|nd|rd|th)\s*</sup', caseSensitive: false);

/// Letters that are written from the right.
final _fromRight = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC\uD802\uD803\uD83A\uD83B]');

/// How what's read is shown. One for each change of it.
class _How {
  const _How({
    this.isGone = false,
    this.isUnseen = false,
    this.isCrossed = false,
    this.keeps = _Keeps.none,
    this.script = 0,
    this.letters = _Letters.usual,
    this.list,
    this.depth = 0,
  });

  /// Not there at all, and there with nothing to see.
  final bool isGone, isUnseen;
  final bool isCrossed;
  final _Keeps keeps;

  /// Which piece above the line (over 0) or below it (under 0) this is in.
  final int script;
  final _Letters letters;
  final _List? list;
  final int depth;

  bool get isHidden => isGone || isUnseen;

  _How but({
    bool? isGone,
    bool? isUnseen,
    bool? isCrossed,
    _Keeps? keeps,
    int? script,
    _Letters? letters,
    _List? list,
  }) => _How(
    isGone: isGone ?? this.isGone,
    isUnseen: isUnseen ?? this.isUnseen,
    isCrossed: isCrossed ?? this.isCrossed,
    keeps: keeps ?? this.keeps,
    script: script ?? this.script,
    letters: letters ?? this.letters,
    list: list ?? this.list,
    depth: list == null ? depth : depth + 1,
  );
}

/// What's kept of spaces and line ends.
enum _Keeps { none, lines, all }

/// What a font makes of the letters.
enum _Letters { usual, symbol, dings }

/// How a list's items are marked.
enum _Marks { dots, numbers, small, large, smallRoman, largeRoman }

class _List {
  _List(this.next, this.marks);
  int next;
  final _Marks marks;

  String mark(int? n, _Marks? own) {
    final mine = n ?? next, marks = own ?? this.marks;
    next = mine + 1;
    if (marks == _Marks.dots) return '• ';
    final said = switch (marks) {
      _Marks.small when mine >= 1 && mine <= 26 => String.fromCharCode(0x60 + mine),
      _Marks.large when mine >= 1 && mine <= 26 => String.fromCharCode(0x40 + mine),
      _Marks.smallRoman when mine >= 1 && mine < 4000 => _roman(mine),
      _Marks.largeRoman when mine >= 1 && mine < 4000 => _roman(mine).toUpperCase(),
      _ => '$mine',
    };
    return '$said. ';
  }

  static String _roman(int n) {
    const all = {
      ...{1000: 'm', 900: 'cm', 500: 'd', 400: 'cd', 100: 'c', 90: 'xc', 50: 'l', 40: 'xl', 10: 'x', 9: 'ix'},
      ...{5: 'v', 4: 'iv', 1: 'i'},
    };
    final said = StringBuffer();
    for (final MapEntry(key: worth, value: letters) in all.entries) {
      said.write(letters * (n ~/ worth));
      n %= worth;
    }
    return '$said';
  }
}

enum _Breaks { no, space, line, blank }

/// A tag that was opened.
class _Open {
  _Open(this.name, this.before, this.breaks, {this.table, this.row, this.cell, this.isLimit = false, this.seen = 0});
  final String name;

  /// [_Reader._seen] as it began.
  final int seen;
  final _How before;
  final _Breaks breaks;
  final _Table? table;
  final _Row? row;
  final _Cell? cell;

  /// Whether an end tag in it can't end what it is in.
  final bool isLimit;
}

class _Table {
  _Table(this.at);

  /// Where it, and the part of it that's open, are among the open tags.
  final int at;
  int? part;
  _Row? row;

  /// Cells of earlier rows that reach into the next one, by column: for how many rows, and whether that's to be said there.
  Map<int, (int, bool)> reach = {};
}

class _Row {
  _Row(this.at, this.from, {required this.isFresh, required this.words});
  final int at;

  /// As they were before it ([_Reader]).
  final bool isFresh;
  final int words;

  /// Its first line.
  final int from;
  final cells = <_Cell>[];
  _Cell? cell;
  bool hasTable = false;
}

class _Cell {
  _Cell(this.at, this.from, this.words, this.across, this.down, this.formats);
  final int at;

  /// Its lines: the first is left free for what may have to be said over them.
  final int from;
  late final int to;

  /// How many lines with words there were before it.
  final int words;
  late final bool isEmpty;
  final int across, down;

  /// What goes on outside it ([_Reader._formats]).
  final (Map<String, List<bool>>, int, bool) formats;
}

/// It's nothing that can be shown.
class _TooMuch implements Exception {
  const _TooMuch();
}

class _Reader {
  _Reader(this._s, {required bool isSure}) : _isUnsure = !isSure;
  final String _s;
  final bool _isUnsure;
  bool _hadHidden = false, _isUnsureLaid = false, _hasMistakes = false, _hasSigns = false;

  NoteText? read() {
    try {
      _tags();
      while (_open.isNotEmpty) {
        _close();
      }
      _endLine();
    } on _TooMuch {
      return null;
    }
    // Only signs for what can't be read, or nearly: what's left may be no words at all
    if (_real == 0 || _bad * 2 > _real || _bad > 20 && _bad * 20 > _real) return null;
    final text = _whole(); // (first: it may be only now that something has to be said)
    return NoteText(text, [
      if (_hadHidden) hiddenSaid,
      if (_isUnsureLaid) layoutSaid,
      if (_isUnsure || _bad > 0 || _hasSigns) lettersSaid,
      if (_hasMistakes) mistakesSaid,
    ]);
  }

  // ---------------------------------------------------------------- lines

  final _out = <String?>[]; // null: a place that wasn't needed
  final _line = StringBuffer();
  int _last = 0; // the last letter of the line; 0: it's empty
  bool _space = false; // one or more, before the next letter
  int _hard = 0; // those that count each
  bool _isCrossedNow = false;
  int _script = 0; // that the last letter was in
  String? _mark; // a list's, before the next letter
  bool _blank = false; // before the next line
  int _empties = 0, _thins = 0; // empty lines before it, and those without any height
  int _seen = 0; // lines so far, with and without words
  bool _isFresh = true; // no line yet, here or in this cell
  int _words = 0; // lines
  int _real = 0, _bad = 0; // letters of the file's, and those that can't be read

  /// One letter or sign, or half of one, or [words] of ours.
  void _put(int one, [String? words]) {
    final how = _how;
    if (how.isHidden) {
      if (words == null) {
        _hadHidden = true;
        _gapIn(); // what stands on both sides of it isn't one word
      }
      return;
    }
    final isCrossed = how.isCrossed || _crossing > 0 || _isCrossedOutside;
    if (_isCrossedNow && !isCrossed) {
      _line.write(_crossedEnd);
      _isCrossedNow = false;
    }
    final spaces = math.max(_space ? 1 : 0, _hard);
    if (_hard > 1 && _last != 0) _isUnsureLaid = true; // they may make columns, in letters of one width
    if (spaces > 0) {
      _line.write(' ' * spaces);
      if (_last != 0) _last = 0x20;
    }
    _space = false;
    _hard = 0;
    if (_mark case final mark?) _line.write(mark);
    _mark = null;
    if (isCrossed && !_isCrossedNow) {
      _line.write(_crossed);
      _isCrossedNow = true;
    }
    if (how.script != _script) {
      if (how.script > 0) {
        _line.write('^');
      } else if (how.script < 0) {
        if (_isDigit(_last) || _last == 0x2E || _last == 0x2C) _line.write('_');
      } else if (_isDigit(one) && _last != 0x20) {
        _line.write(' '); // what comes after x² isn't part of the 2
      }
      _script = how.script;
    }
    if (words == null) {
      _line.writeCharCode(one);
      _last = one;
      one == _unknown ? _bad++ : _real++;
    } else {
      _line.write(words);
      _last = words.codeUnitAt(words.length - 1);
    }
  }

  /// Something of ours in the place of what isn't text, apart from what's around it.
  void _say(String words) {
    if (_how.isHidden) return;
    _gapIn();
    _put(0, words);
    _space = true;
  }

  void _gapIn() {
    if (_last != 0) _space = true;
  }

  void _endLine({bool evenEmpty = false}) {
    if (_how.isHidden) return;
    if (_last == 0) {
      if (evenEmpty || _hard > 0) {
        _blank = true;
        _empties++;
        _seen++;
      }
    } else {
      if (_isCrossedNow) _line.write(_crossedEnd);
      if (_blank && !_isFresh) _out.add('');
      if (_isInCell) _addEmpties();
      _empties = _thins = 0;
      _out.add(_line.toString());
      _line.clear();
      _blank = _isFresh = false;
      _words++;
      _seen++;
    }
    _last = _hard = _script = _turned = 0;
    _space = _isCrossedNow = false;
  }

  void _breakBy(_Breaks how) {
    if (_how.isHidden || how == _Breaks.no) return;
    if (how == _Breaks.space) return _gapIn();
    _endLine();
    if (how == _Breaks.blank) _blank = true;
  }

  void _addEmpties() {
    for (; _empties > 0; _empties--) {
      _out.add(_emptyLine);
    }
    for (; _thins > 0; _thins--) {
      if (!_isFresh) _out.add(_thinLine);
    }
  }

  /// Where the lines begin and end that stand in a column: an empty one's place counts there.
  final _columns = <int, int>{};

  /// All of it, with no line too long.
  String _whole() {
    final text = StringBuffer();
    var isBlank = true, columns = 0;
    for (final (index, one) in _out.indexed) {
      columns += _columns[index] ?? 0;
      var line = one;
      if (line == _emptyLine || line == _thinLine) {
        if (columns > 0) {
          if (line == _thinLine) _isUnsureLaid = true;
          line = _emptySaid;
        } else {
          line = line == _emptyLine ? '' : null;
        }
      }
      if (line == null || line.isEmpty && isBlank) continue;
      if (text.isNotEmpty) text.write('\n');
      isBlank = line.isEmpty;
      line.length > _lineMost ? _inLines(line, text) : text.write(line);
    }
    return text
        .toString()
        .replaceAll(_crossed, '[crossed out: ')
        .replaceAll(_crossedEnd, ']')
        .replaceFirst(RegExp(r'\n+$'), '');
  }

  void _inLines(String line, StringBuffer text) {
    var isCrossed = false;
    for (var from = 0; from < line.length;) {
      var to = line.length;
      if (to - from > _lineMost) {
        to = from + _lineMost;
        while (to > from + _lineMost ~/ 2 && line.codeUnitAt(to - 1) != 0x20) {
          to--;
        }
        if (line.codeUnitAt(to - 1) != 0x20) {
          to = from + _lineMost; // one long word: not in the middle of a letter, nor of a number that has an end
          while (to > from + _lineMost ~/ 2 && _isDigit(line.codeUnitAt(to - 1)) && _isDigit(line.codeUnitAt(to))) {
            to--;
          }
          if (line.codeUnitAt(to - 1) & 0xFC00 == 0xD800) to--;
        }
      }
      final part = line.substring(from, to), ends = part.lastIndexOf(_crossedEnd), begins = part.lastIndexOf(_crossed);
      if (from > 0) text.write('\n');
      if (isCrossed) text.write(_crossed);
      if (ends != begins) isCrossed = begins > ends;
      text.write(part.trimRight());
      if (isCrossed && to < line.length) text.write(_crossedEnd);
      from = to;
    }
  }

  // ---------------------------------------------------------------- words

  static bool _isDigit(int one) => one >= 0x30 && one <= 0x39;
  static bool _isLetter(int one) => (one | 0x20) >= 0x61 && (one | 0x20) <= 0x7A;
  static bool _isSpace(int one) => one == 0x20 || one == 0x0A || one == 0x09 || one == 0x0D || one == 0x0C;

  /// The file's words from here to there; [hasSigns]: with what "&" begins.
  void _text(int from, int to, {bool hasSigns = true}) => _textOf(_s, from, to, hasSigns: hasSigns);

  void _textOf(String s, int from, int to, {bool hasSigns = true}) {
    for (var i = from; i < to;) {
      final unit = s.codeUnitAt(i);
      if (unit == 0x26 && hasSigns) {
        final (one, end) = _sign(s, i, to);
        _letter(one);
        i = end;
      } else if (unit & 0xFC00 == 0xD800 && i + 1 < to && s.codeUnitAt(i + 1) & 0xFC00 == 0xDC00) {
        _letter(0x10000 + ((unit & 0x3FF) << 10) + (s.codeUnitAt(i + 1) & 0x3FF));
        i += 2;
      } else {
        if (unit == 0x0D && _how.keeps != _Keeps.none && i + 1 < to && s.codeUnitAt(i + 1) == 0x0A) {
          i++; // one line end
          continue;
        }
        _letter(unit);
        i++;
      }
    }
  }

  void _letter(int one) {
    switch (one) {
      case 0x0A || 0x0D when _how.keeps != _Keeps.none:
        _endLine(evenEmpty: true);
      case 0x20 when _how.keeps == _Keeps.all:
        _spaceOf(1);
      case 0x09 when _how.keeps == _Keeps.all:
        _spaceOf(4);
      case 0x20 || 0x0A || 0x09 || 0x0D || 0x0C || 0x0B:
        if (!_how.isHidden) _gapIn();
      case 0x2028 || 0x2029:
        _endLine(evenEmpty: true);
      case 0xA0 || 0x1680 || >= 0x2000 && <= 0x200A || 0x202F || 0x205F || 0x3000:
        _spaceOf(1);
      case 0xAD when _how.letters != _Letters.usual:
        _pictured(one); // no soft hyphen there
      // Nobody sees these, and they can turn the text around them so that 1.2 reads 2.1. Left out, as the engine does:
      // the letters then stand in the order they have in the file. Those written from the right still are
      case 0x202D || 0x202E:
        _hasSigns = true; // these two turn round whatever they're before, so it read otherwise
      case 0x061C || 0x200E || 0x200F || >= 0x202A && <= 0x202C || >= 0x2066 && <= 0x2069:
      // Nor these
      case 0xAD || 0x200B || >= 0x2060 && <= 0x2065 || >= 0x206A && <= 0x206F || 0xFEFF || >= 0xE0000 && <= 0xE0FFF:
        break;
      // What no sign stands for is said to be there, or 1 and 0 with one between them would read 10
      case < 0x20 || >= 0x7F && < 0xA0 || >= 0xD800 && <= 0xDFFF || >= 0xFFF9 && <= 0xFFFB || 0xFFFE || 0xFFFF || < 0:
        _put(_unknown);
      case _ when _how.letters != _Letters.usual || one >= 0xE000 && one <= 0xF8FF:
        _pictured(one);
      default:
        _put(one);
    }
  }

  /// What the font Symbol draws, by the letters it has in the place of others: those that stand for themselves, and those that
  /// notes have most.
  static final _symbols = {
    for (final one in '0123456789.,:;()+/=%<>[]'.codeUnits) one: one,
    for (final (index, one) in 'αβχδεφγηι_κλ_νοπθρστυ_ωξψζ'.codeUnits.indexed)
      if (one != 0x5F) 0x61 + index: one,
    ...{0x6D: 0xB5, 0xB3: 0x2265, 0xA3: 0x2264, 0xB1: 0xB1, 0xB4: 0xD7, 0xB0: 0xB0, 0x2D: 0x2212},
  };

  int _turned = 0; // how long the line was after the last letter that became another one

  /// A letter that's a small picture, by its font or as it's nobody's. Which one is known for few of them.
  void _pictured(int one) {
    if (one > 0xFF && (one < 0xE000 || one > 0xF8FF)) return _put(one); // it's what it looks like
    final its = one >= 0xF000 && one < 0xF100 ? one - 0xF000 : one; // as Word writes them
    final isBullet = one == 0x2022 || its == 0xB7 || _how.letters != _Letters.symbol && its == 0xA7;
    final known = isBullet ? 0x2022 : (_how.letters == _Letters.symbol ? _symbols[its] : null);
    if (known != null) {
      final isNext = _last != 0 && !_space && _hard == 0 && _turned == _line.length;
      _put(known);
      if (known == its || _how.isHidden) return;
      // Two in a row are more like a word, in a font that was never there
      if (isNext && _isLetter(its)) _hasSigns = true;
      if (_isLetter(its)) _turned = _line.length;
      return;
    }
    if (!_how.isHidden) _hasSigns = true;
    _put(0, '[sign]');
  }

  void _spaceOf(int many) {
    if (!_how.isHidden) _hard += many;
  }

  /// What the "&" at [i] stands for, and where that ends. One that isn't known is as it's written.
  static (int, int) _sign(String s, int i, int to) {
    const itself = 0x26;
    var at = i + 1;
    if (at < to && s.codeUnitAt(at) == 0x23) {
      at++;
      final isHex = at < to && s.codeUnitAt(at) | 0x20 == 0x78;
      if (isHex) at++;
      final from = at;
      var one = 0;
      for (; at < to; at++) {
        final unit = s.codeUnitAt(at), low = unit | 0x20;
        final digit = _isDigit(unit) ? unit - 0x30 : (isHex && low >= 0x61 && low <= 0x66 ? low - 0x57 : -1);
        if (digit < 0) break;
        one = math.min(one * (isHex ? 16 : 10) + digit, _beyond);
      }
      if (at == from) return (itself, i + 1);
      if (at < to && s.codeUnitAt(at) == 0x3B) at++;
      if (one >= 0x80 && one < 0xA0 && _windows[one - 0x80] != 0) one = _windows[one - 0x80]; // as browsers have it
      return (one == 0 || one >= _beyond ? -1 : one, at);
    }
    while (at < to && at <= i + 10 && (_isLetter(s.codeUnitAt(at)) || _isDigit(s.codeUnitAt(at)))) {
      at++;
    }
    if (at < to && s.codeUnitAt(at) == 0x3B) {
      final one = htmlSigns[s.substring(i + 1, at)];
      return one == null ? (itself, i + 1) : (one, at + 1);
    }
    // Without its ";", as old files have some. Not where a word goes on: "R&Ampère"
    var end = i + 1;
    while (end < at && _isLetter(s.codeUnitAt(end))) {
      end++;
    }
    for (final until in {at, end}) {
      if (until < to && _isLetter(s.codeUnitAt(until))) continue;
      final one = htmlSigns[s.substring(i + 1, until)];
      if (one != null && (one < 0x100 && one >= 0xA0 || one == 0x26 || one == 0x3C || one == 0x3E || one == 0x22)) {
        return (one, until);
      }
    }
    return (itself, i + 1);
  }

  /// What's in an attribute, with what each "&" in it stands for.
  static String _plain(String said) {
    if (!said.contains('&')) return said;
    final plain = StringBuffer();
    for (var i = 0; i < said.length;) {
      final (one, to) = said.codeUnitAt(i) == 0x26 ? _sign(said, i, said.length) : (said.codeUnitAt(i), i + 1);
      plain.writeCharCode(one < 0 ? _unknown : one);
      i = to;
    }
    return '$plain';
  }

  // ---------------------------------------------------------------- tags

  final _found = <String, int>{}; // where what was looked for is next; -1: nowhere from here on

  /// Where the next [what] is, or -1. Looked for again only once that one is passed.
  int _next(String what, int from) {
    final was = _found[what];
    return was != null && (was < 0 || was >= from) ? was : _found[what] = _s.indexOf(what, from);
  }

  void _tags() {
    final s = _s, end = s.length;
    for (var i = 0; i < end;) {
      var at = s.indexOf('<', i);
      if (at < 0) at = end;
      if (!_isBetweenCells || !_isBlank(i, at)) _text(i, at);
      if (at == end) return;
      i = _tag(at);
    }
  }

  /// Whether this is in a table and in none of its cells, where line ends are only the file's own.
  bool get _isBetweenCells {
    final table = _tables.lastOrNull;
    return table != null && table.row?.cell == null && _lastOf('caption') < table.at;
  }

  bool get _isInCell => _tables.isNotEmpty && !_isBetweenCells;

  bool _isBlank(int from, int to) {
    for (var i = from; i < to; i++) {
      if (!_isSpace(_s.codeUnitAt(i))) return false;
    }
    return true;
  }

  /// What the "<" at [i] begins is read; where it ends.
  int _tag(int i) {
    final s = _s, next = i + 1 < s.length ? s.codeUnitAt(i + 1) : 0;
    if (next == 0x21 || next == 0x3F) return _aside(i);
    final isEnd = next == 0x2F, from = isEnd ? i + 2 : i + 1;
    if (from >= s.length || !_isLetter(s.codeUnitAt(from))) {
      _put(0x3C);
      return i + 1;
    }
    var at = from;
    while (at < s.length && !_endsName(s.codeUnitAt(at))) {
      at++;
    }
    final name = at - from > 40 ? '' : s.substring(from, at).toLowerCase();
    final tag = _Tag(name);
    final (to, isWhole) = _attributes(at, tag);
    final isTag = _known.contains(name) || _drawing > 0 || _named.hasMatch(name);
    // "a<b and c>d"
    if (!isWhole || !isTag || name.length == 1 && !isEnd && tag.first != null && !_bare.contains(tag.first)) {
      if (!isWhole) _hasMistakes = true;
      _text(i, to);
      return to;
    }
    if (tag.hasWords) _hasMistakes = true;
    if (isEnd) {
      _ends(name);
      return to;
    }
    return _begins(tag, to);
  }

  static bool _endsName(int unit) => _isSpace(unit) || unit == 0x3E || unit == 0x2F || unit == 0x3C;

  /// What's in a tag after its name, read into it: where it ends, and whether it does. One doesn't where the next begins first.
  (int, bool) _attributes(int at, _Tag tag) {
    final s = _s, end = s.length;
    var bare = 0;
    while (true) {
      while (at < end && (_isSpace(s.codeUnitAt(at)) || s.codeUnitAt(at) == 0x2F)) {
        at++;
      }
      if (at == end || s.codeUnitAt(at) == 0x3C) return (at, false);
      if (s.codeUnitAt(at) == 0x3E) {
        tag.isAll = s.codeUnitAt(at - 1) == 0x2F;
        return (at + 1, true);
      }
      final from = at++; // a "=" here is part of the name
      while (at < end && !_endsName(s.codeUnitAt(at)) && s.codeUnitAt(at) != 0x3D) {
        at++;
      }
      final name = at - from > 40 ? '' : s.substring(from, at).toLowerCase();
      var value = at;
      while (value < end && _isSpace(s.codeUnitAt(value))) {
        value++;
      }
      if (value == end || s.codeUnitAt(value) != 0x3D) {
        tag.first ??= name;
        if (!_bare.contains(name) && (bare++ > 0 || !_plainName.hasMatch(name))) tag.hasWords = true;
        tag.has(name, '');
        continue;
      }
      value++;
      while (value < end && _isSpace(s.codeUnitAt(value))) {
        value++;
      }
      if (value == end) return (end, false);
      final quote = s.codeUnitAt(value);
      if (quote != 0x22 && quote != 0x27) {
        at = value;
        while (at < end && !_isSpace(s.codeUnitAt(at)) && s.codeUnitAt(at) != 0x3E && s.codeUnitAt(at) != 0x3C) {
          at++;
        }
        tag.has(name, s.substring(value, at));
        continue;
      }
      final to = _next(quote == 0x22 ? '"' : "'", value + 1);
      if (to < 0 || _isLost(name, value + 1, to)) {
        // Its end is missing. A browser takes all up to the next such mark, or to the file's end, for part of it
        _hasMistakes = true;
        at = value + 1;
        while (at < end && s.codeUnitAt(at) != 0x3E && s.codeUnitAt(at) != 0x3C) {
          at++;
        }
        return at < end && s.codeUnitAt(at) == 0x3E ? (at + 1, true) : (at, false);
      }
      tag.has(name, s.substring(value + 1, to));
      at = to + 1;
    }
  }

  /// Whether what's between two marks can't be a value: it has tags in it, and either the second mark is the first of another
  /// value or no such attribute has any.
  bool _isLost(String name, int from, int to) {
    var hasEnd = false, hasTag = false;
    for (var i = from; i < to && !(hasEnd && hasTag); i++) {
      final unit = _s.codeUnitAt(i);
      hasEnd |= unit == 0x3E;
      hasTag |= unit == 0x3C;
    }
    if (!hasEnd) return false;
    final after = to + 1 < _s.length ? _s.codeUnitAt(to + 1) : 0x3E;
    return !_isSpace(after) && after != 0x3E && after != 0x2F || hasTag && !_mayHaveTags.hasMatch(name);
  }

  /// A comment and the like, which begins at [i] with "<!" or "<?".
  int _aside(int i) {
    final s = _s;
    if (s.startsWith('<!--', i)) {
      if (s.startsWith('>', i + 4)) return i + 5;
      if (s.startsWith('->', i + 4)) return i + 6;
      final one = _next('-->', i + 4), other = _next('--!>', i + 4);
      if (one < 0 && other < 0) {
        _hasMistakes = true;
        return i + 4; // or all that follows would go in silence
      }
      return other < 0 || one >= 0 && one < other ? one + 3 : other + 4;
    }
    if (s.startsWith('<![CDATA[', i)) {
      final to = _next(']]>', i + 9);
      if (to < 0) {
        _hasMistakes = true;
        return i + 9;
      }
      _text(i + 9, to, hasSigns: false);
      return to + 3;
    }
    final kind = i + 2 < s.length ? s.codeUnitAt(i + 2) : 0;
    if (_isLetter(kind) || kind == 0x5B) {
      for (var at = i + 2; at < s.length; at++) {
        if (s.codeUnitAt(at) == 0x3E) {
          if (_calm.matchAsPrefix(s, i) == null) _isUnsureLaid = true;
          return at + 1;
        }
        if (s.codeUnitAt(at) == 0x3C) {
          _hasMistakes = true;
          _text(i, at);
          return at;
        }
      }
      _hasMistakes = true;
    }
    _put(0x3C);
    return i + 1;
  }

  // ---------------------------------------------------------------- what's open

  var _how = const _How();
  final _open = <_Open>[];
  final _at = <String, List<int>>{}; // where among them, by name
  final _limits = <int>[], _ownEnds = <int>[];
  int _scripts = 0, _drawing = 0;

  /// By name, whether each of the [_formats] that's open crosses out; how many of them do; and whether one outside this cell.
  Map<String, List<bool>> _formatted = {};
  int _crossing = 0;
  bool _isCrossedOutside = false;

  void _push(_Open it, _How how) {
    final at = _open.length;
    _open.add(it);
    (_at[it.name] ??= []).add(at);
    if (it.isLimit) _limits.add(at);
    if (_specials.contains(it.name)) _ownEnds.add(at);
    if (it.name == 'svg' || it.name == 'math') _drawing++;
    _how = how;
  }

  void _closeTo(int length) {
    while (_open.length > length) {
      _close();
    }
  }

  void _close() {
    final it = _open.removeLast(), at = _open.length;
    _at[it.name]!.removeLast();
    if (it.isLimit) _limits.removeLast();
    if (_specials.contains(it.name)) _ownEnds.removeLast();
    if (it.name == 'svg' || it.name == 'math') _drawing--;
    _breakBy(it.breaks);
    if ((it.name == 'div' || it.name == 'p') && it.seen == _seen && !_how.isHidden && _isInCell) {
      _thins++;
      _seen++;
    }
    if (it.name == 'li') _mark = null;
    if (it.name == 'select') _endSelect();
    if (it.cell case final cell?) _endCell(cell);
    if (it.row case final row?) _endRow(row);
    if (it.table != null) _tables.removeLast();
    final table = _tables.lastOrNull;
    if (table != null && table.part == at) {
      table.part = null;
      table.reach = {}; // a cell ends with its part of the table
    }
    _how = it.before;
  }

  int _lastOf(String name) => _at[name]?.lastOrNull ?? -1;
  int get _limit => _limits.lastOrNull ?? -1;

  /// Ends [name] if it's open here.
  void _closeOpen(String name, {int over = -1}) {
    final at = _lastOf(name);
    if (at > _limit && at > over) _closeTo(at);
  }

  void _ends(String name) {
    final table = _tables.lastOrNull;
    switch (name) {
      case 'br':
        return _endLine(evenEmpty: true);
      case 'html' || 'body' || 'head':
        return;
      case 'table':
        if (table != null) _closeTo(table.at);
        return;
      case 'tr':
        if (table?.row case final row?) _closeTo(row.at);
        return;
      case 'td' || 'th':
        if (table?.row?.cell case final cell?) _closeTo(cell.at);
        return;
      case 'tbody' || 'thead' || 'tfoot':
        if (table?.part case final part?) _closeTo(part);
        return;
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final at = [for (var n = 1; n < 7; n++) _lastOf('h$n')].reduce(math.max);
        if (at > _limit) return _closeTo(at);
        return _breakBy(_Breaks.line);
    }
    if (_formats.contains(name)) {
      if (_formatted[name] case final all? when all.isNotEmpty && all.removeLast()) _crossing--;
    }
    final at = _lastOf(name), isSpecial = _specials.contains(name);
    // (one that holds the ends within it has its own)
    if (isSpecial ? at >= 0 && at >= _limit : at > (_ownEnds.lastOrNull ?? -1)) return _closeTo(at);
    if (_blocks.contains(name)) _breakBy(name == 'p' ? _Breaks.blank : _Breaks.line);
  }

  /// Of a tag that ends at [to]: where to go on.
  int _begins(_Tag tag, int to) {
    final name = tag.name;
    switch (name) {
      case 'script' || 'style' || 'title' || 'textarea' || 'xmp':
        return _asWritten(tag, to);
      case 'html' || 'head':
        return to;
      case 'br':
        _endLine(evenEmpty: true);
        return to;
      case 'hr':
        _closeOpen('p');
        _breakBy(_Breaks.blank);
        return to;
      case 'link':
        if (tag['rel']?.toLowerCase().contains('stylesheet') ?? false) _isUnsureLaid = true;
        return to;
      case 'plaintext':
        _breakBy(_Breaks.line);
        _text(to, _s.length, hasSigns: false);
        return _s.length;
    }
    _closeBefore(name);
    final style = _Style.of(tag['style']), how = _howOf(tag, style, to);
    if (_void.contains(name)) {
      if (!how.isHidden) _shows(tag);
      return to;
    }
    if (tag.isAll && (_drawing > 0 || !_known.contains(name))) return to;

    final isList = _lists.contains(name);
    final breaks = switch (name) {
      _ when _apart.contains(name) || isList && _how.depth == 0 => _Breaks.blank,
      _ when _blocks.contains(name) => _Breaks.line,
      _ when _drawing > 0 || name == 'button' => _Breaks.space,
      _ => style.breaks,
    };
    if (!how.isGone) _breakBy(breaks);
    if (!how.isHidden && (style.isOdd || name == 'bdo')) _isUnsureLaid = true;
    if (isList || name == 'table' || name == 'tr') _ownMark();
    switch (name) {
      case 'table':
        _beginTable(breaks, how, isReal: true);
      case 'tr':
        _beginRow(how);
      case 'td' || 'th':
        _beginCell(tag, how);
      case 'tbody' || 'thead' || 'tfoot':
        _tables.lastOrNull?.part = _open.length;
        _push(_Open(name, _how, breaks), how);
      case _ when isList:
        final marks = tag['reversed'] != null ? _Marks.dots : _marksOf(tag, style);
        _push(
          _Open(name, _how, breaks),
          how.but(list: _List(_numberOf(tag['start']) ?? 1, marks ?? (name == 'ol' ? _Marks.numbers : _Marks.dots))),
        );
      default:
        _push(_Open(name, _how, breaks, isLimit: _holds.contains(name), seen: _seen), how);
    }
    if (_formats.contains(name)) {
      final crosses = style.crosses ?? (name == 's' || name == 'strike');
      (_formatted[name] ??= []).add(crosses);
      if (crosses) _crossing++;
    }
    switch (name) {
      case 'li' when !how.isHidden:
        final list = how.list ?? _List(1, _Marks.dots);
        _mark =
            '  ' * math.min(math.max(how.depth - 1, 0), 4) + list.mark(_numberOf(tag['value']), _marksOf(tag, style));
      case 'option':
        if (_firstOption < 0) _firstOption = _out.length;
        _hasSelected |= tag['selected'] != null;
        _say(tag['selected'] != null ? _isChecked : _isNotChecked);
      case 'select':
        _firstOption = -1;
        _hasSelected = tag['multiple'] != null; // (of these none need be)
      case 'meter' || 'progress':
        final most = tag['max'];
        if (tag['value'] case final value?) {
          _gapIn();
          _value(most == null ? value : '$value of $most');
          _gapIn();
        }
      case 'svg' || 'canvas':
        _say('[Picture]');
      case 'math':
        _say('[A formula, which may read otherwise in the original]');
      case 'iframe' || 'object' || 'applet' || 'audio' || 'video':
        _say(_elsewhere);
    }
    return to;
  }

  static const _isChecked = '[checked]', _isNotChecked = '[not checked]';
  static const _elsewhere = '[Something that only the original shows]';

  int _firstOption = -1; // its line
  bool _hasSelected = false;

  /// A browser shows the first one where none is selected.
  void _endSelect() {
    if (_hasSelected || _firstOption < 0) return;
    for (var i = _firstOption; i < math.min(_out.length, _firstOption + 4); i++) {
      if (!(_out[i]?.contains(_isNotChecked) ?? false)) continue;
      _out[i] = _out[i]!.replaceFirst(_isNotChecked, _isChecked);
      return;
    }
  }

  /// An item's number that stands before no words of its own, but before a list or a table.
  void _ownMark() {
    final mark = _mark;
    _mark = null;
    if (mark == null || mark.trim() == '•') return;
    _put(0, mark.trimRight());
    _endLine();
  }

  static _Marks? _marksOf(_Tag tag, _Style style) =>
      style.marks ??
      switch (tag['type']) {
        '1' => _Marks.numbers,
        'a' => _Marks.small,
        'A' => _Marks.large,
        'i' => _Marks.smallRoman,
        'I' => _Marks.largeRoman,
        _ => null,
      };

  /// What ends as [name] begins, without an end of its own.
  void _closeBefore(String name) {
    if (_blocks.contains(name)) _closeOpen('p');
    final table = _tables.lastOrNull;
    switch (name) {
      case 'table':
        if (_isBetweenCells) _closeTo(table!.at);
      case 'caption' || 'colgroup' || 'tbody' || 'thead' || 'tfoot':
        if (table != null) _closeTo(table.at + 1);
      case 'tr':
        _toRows();
      case 'td' || 'th':
        if (table?.row case final row?) {
          _closeTo(row.at + 1);
        } else {
          _toRows();
          _breakBy(_Breaks.line);
          _beginRow(_how);
        }
      case 'li':
        _closeOpen('li', over: _lists.map(_lastOf).reduce(math.max));
      case 'dd' || 'dt':
        _closeOpen('dd', over: _lastOf('dl'));
        _closeOpen('dt', over: _lastOf('dl'));
      case 'option' || 'optgroup':
        _closeOpen('option');
    }
  }

  _How _howOf(_Tag tag, _Style style, int to) {
    final name = tag.name, now = _how;
    final isGone =
        now.isGone ||
        style.display == 'none' ||
        style.display == null && tag['hidden'] != null ||
        name == 'template' ||
        name == 'dialog' && tag['open'] == null;
    final isUnseen = style.isUnseen ?? now.isUnseen;
    final isCrossed = now.isCrossed || !_formats.contains(name) && (style.crosses ?? name == 'del');
    final keeps = style.keeps ?? (name == 'pre' || name == 'listing' ? _Keeps.all : now.keeps);
    // "1st": the one that's never taken for a number
    final isNth = name == 'sup' && _isDigit(_last) && !_space && _hard == 0 && _nth.matchAsPrefix(_s, to) != null;
    final own = _blocks.contains(name) ? 0 : style.script; // (a whole part that's moved a little is no raised text)
    final script = own > 0 || name == 'rt' || name == 'sup' && !isNth
        ? ++_scripts
        : own < 0 || name == 'sub'
        ? -++_scripts
        : now.script;
    final letters = _Style.lettersOf(tag['face']) ?? style.letters ?? now.letters;
    return isGone == now.isGone &&
            isUnseen == now.isUnseen &&
            isCrossed == now.isCrossed &&
            keeps == now.keeps &&
            script == now.script &&
            letters == now.letters
        ? now
        : now.but(
            isGone: isGone,
            isUnseen: isUnseen,
            isCrossed: isCrossed,
            keeps: keeps,
            script: script,
            letters: letters,
          );
  }

  /// A tag with nothing in it.
  void _shows(_Tag tag) {
    switch (tag.name) {
      case 'img' || 'image':
        final alt = tag['alt'] ?? '';
        if (alt.trim().isEmpty) return _say('[Picture]');
        _gapIn();
        _put(0, '[Picture: ');
        _value(alt);
        _put(0, ']');
        _space = true;
      case 'input':
        switch (tag['type']?.trim().toLowerCase()) {
          case 'hidden' || 'password' || 'file' || 'image':
            break;
          case 'checkbox' || 'radio':
            _say(tag['checked'] != null ? _isChecked : _isNotChecked);
          default:
            _gapIn();
            _value(tag['value'] ?? '');
            _gapIn();
        }
      case 'embed' || 'frame':
        _say(_elsewhere);
    }
  }

  void _value(String its) {
    final before = _how;
    if (before.keeps != _Keeps.none) _how = before.but(keeps: _Keeps.none);
    _textOf(its, 0, its.length, hasSigns: false);
    _space = false;
    _how = before;
  }

  /// What a browser doesn't look for tags in, up to its own end.
  int _asWritten(_Tag tag, int to) {
    final name = tag.name;
    if (tag.isAll && _drawing > 0) return to;
    final end = _found[name] == -1
        ? null
        : RegExp('</$name(?=[\\s/>])', caseSensitive: false).allMatches(_s, to).firstOrNull;
    if (end == null) {
      _found[name] = -1;
      _hasMistakes = true;
      return to; // or all that follows would go in silence
    }
    if (name == 'style' && _changes.hasMatch(_s.substring(to, end.start))) _isUnsureLaid = true;
    if (name == 'textarea' || name == 'xmp') {
      final before = _how, style = _Style.of(tag['style']);
      _breakBy(_Breaks.line);
      _how = _howOf(tag, style, to).but(keeps: _Keeps.all);
      _text(to, end.start, hasSigns: name == 'textarea');
      _endLine();
      _how = before;
    }
    return _attributes(end.end, _Tag(name)).$1;
  }

  static int? _numberOf(String? said) {
    final number = int.tryParse(RegExp(r'^\s*([+-]?\d{1,9})').firstMatch(said ?? '')?[1] ?? '');
    return number;
  }

  // ---------------------------------------------------------------- tables

  final _tables = <_Table>[];
  int _fills = 0;

  static const _sameSaid = '(same as above)';

  /// Rows and cells without a table are in one that isn't [isReal]: it's over with what it's in.
  void _beginTable(_Breaks breaks, _How how, {required bool isReal}) {
    if (_tables.lastOrNull?.row case final row?) row.hasTable = true;
    final table = _Table(_open.length);
    _tables.add(table);
    _push(_Open('table', _how, breaks, table: table, isLimit: isReal), how);
  }

  /// To where a row can begin.
  void _toRows() {
    if (_tables.isEmpty) {
      _breakBy(_Breaks.line);
      return _beginTable(_Breaks.line, _how, isReal: false);
    }
    final table = _tables.last;
    _closeTo((table.part ?? table.at) + 1);
  }

  void _beginRow(_How how) {
    if (_blank && !_isFresh && !how.isHidden) {
      _out.add('');
      _blank = false;
    }
    if (!how.isHidden) _addEmpties();
    final row = _Row(_open.length, _out.length, isFresh: _isFresh, words: _words);
    _tables.last.row = row;
    _push(_Open('tr', _how, _Breaks.line, row: row), how);
  }

  void _beginCell(_Tag tag, _How how) {
    final table = _tables.last, down = _numberOf(tag['rowspan']) ?? 1;
    final cell = _Cell(
      _open.length,
      _out.length,
      _words,
      (_numberOf(tag['colspan']) ?? 1).clamp(1, 1000),
      down == 0 ? 1 << 30 : math.max(down, 1),
      (_formatted, _crossing, _isCrossedOutside),
    );
    _out.add(null);
    table.row!.cell = cell;
    _push(
      _Open(tag.name, _how, _Breaks.line, cell: cell, isLimit: _limits.isNotEmpty && _limits.last >= table.at),
      how,
    );
    _isCrossedOutside = _isCrossedOutside || _crossing > 0;
    _formatted = {};
    _crossing = _empties = _thins = 0;
    _blank = false;
    _isFresh = true;
    _mark = null;
  }

  void _endCell(_Cell cell) {
    final (formatted, crossing, isCrossedOutside) = cell.formats;
    _formatted = formatted;
    _crossing = crossing;
    _isCrossedOutside = isCrossedOutside;
    _empties = _thins = 0;
    _blank = false;
    _isFresh = true; // what stands between two cells begins anew too
    _mark = null;
    cell
      ..to = _out.length
      ..isEmpty = _words == cell.words;
    final row = _tables.last.row!..cell = null;
    if (!_how.isGone) row.cells.add(cell);
  }

  /// Its cells in one line, each in its column, or none could tell which name a value belongs to. One that holds a whole table
  /// can't be: its cells are below each other then, each with the number of its column.
  void _endRow(_Row row) {
    final table = _tables.last..row = null, reach = table.reach;
    _isFresh = row.isFresh && _words == row.words;
    _blank = false;
    if (_how.isGone) return;
    final next = <int, (int, bool)>{}, line = StringBuffer();
    final isAlone = row.cells.length == 1 && reach.isEmpty, hasTable = row.hasTable;
    var column = 0, blanks = 0, isFirst = true;
    void add(String said) {
      for (; blanks >= 0; blanks--) {
        if (!isFirst) line.write(' | ');
        isFirst = false;
      }
      line.write(said);
      blanks = 0;
    }

    void fill() {
      if (++_fills > _fillMost) throw const _TooMuch();
    }

    final over = <String>[]; // what's to be said above the next cell, where they're below each other
    void pass() {
      for (; reach[column] != null; column++) {
        final (rows, says) = reach[column]!;
        if (rows > 1) next[column] = (rows - 1, says);
        if (says && hasTable) over.add('[Column ${column + 1}] $_sameSaid');
        says ? add(_sameSaid) : blanks++;
        fill();
      }
    }

    final counts = <int>[]; // of the lines of each that has any
    for (final cell in row.cells) {
      pass();
      if (hasTable && !isAlone) {
        over.add(cell.isEmpty ? '[Column ${column + 1}: empty]' : '[Column ${column + 1}]');
        _out[cell.from] = over.join('\n');
        over.clear();
        if (!cell.isEmpty) counts.add(0);
        _columns
          ..update(cell.from, (n) => n + 1, ifAbsent: () => 1)
          ..update(cell.to, (n) => n - 1, ifAbsent: () => -1);
      } else if (!isAlone) {
        final (said, lines) = _inOneLine(cell);
        if (lines > 0) counts.add(lines);
        add(said);
      }
      for (var i = 0; i < cell.across; i++, column++) {
        if (i > 0) {
          blanks++;
          fill();
        }
        final other = reach[column]; // one cell over another
        if (other != null) _isUnsureLaid = true;
        if (cell.down > 1) {
          next[column] = (cell.down - 1, i == 0 && !cell.isEmpty);
        } else if (other != null && other.$1 > 1) {
          next[column] = (other.$1 - 1, other.$2);
        }
      }
    }
    final last = reach.keys.fold(-1, math.max);
    while (column <= last) {
      pass();
      if (column > last) break;
      blanks++;
      column++;
      fill();
    }
    table.reach = next;
    // Which line of one cell belongs to which of another. It's plain where one or more with a
    // single line come first: a name, and words on it
    final several = counts.skipWhile((n) => n == 1);
    if (hasTable ? counts.length > 1 : several.any((n) => n != several.first)) _isUnsureLaid = true;
    final isEmpty = row.cells.every((cell) => cell.isEmpty);
    if (isEmpty && row.cells.isNotEmpty) {
      _empties++; // its place counts where this table is in a cell
      _seen++;
    }
    if (isAlone) return;
    if (hasTable) {
      if (isEmpty) {
        for (final cell in row.cells) {
          _out[cell.from] = null;
        }
      } else if (over.isNotEmpty) {
        _out.add(over.join('\n'));
      }
      return;
    }
    final loose = <String>[];
    var at = row.from;
    void until(int end) {
      for (; at < end; at++) {
        if (_out[at] case final said?) loose.add(said);
      }
    }

    for (final cell in row.cells) {
      until(cell.from);
      at = cell.to;
    }
    until(_out.length);
    _out.length = row.from;
    _out.addAll(loose);
    if (!isEmpty) _out.add(line.toString());
  }

  static final _ended = RegExp('[.,;:!?]$_crossedEnd?\$');

  /// And how many lines it has.
  (String, int) _inOneLine(_Cell cell) {
    final said = StringBuffer();
    var before = '', lines = 0;
    for (var i = cell.from; i < cell.to; i++) {
      var line = _out[i]?.trim() ?? '';
      if (line.isEmpty) continue;
      if (line == _thinLine) _isUnsureLaid = true;
      if (line == _emptyLine || line == _thinLine) line = _emptySaid;
      if (lines++ > 0) said.write(_ended.hasMatch(before.substring(math.max(0, before.length - 2))) ? ' ' : '; ');
      said.write(before = line);
    }
    final all = said.toString();
    // By itself, or the cells after it would stand before it
    return (_fromRight.hasMatch(all) ? '\u2068$all\u2069' : all, lines);
  }
}

class _Tag {
  _Tag(this.name);
  final String name;
  final _its = <String, String>{};

  /// The first attribute without a value.
  String? first;

  /// Whether it says itself that nothing is in it, as `<path/>` does.
  bool isAll = false;

  /// Whether what should be its attributes are more like the words after one that never ended.
  bool hasWords = false;

  void has(String name, String value) {
    if (_wanted.contains(name)) _its.putIfAbsent(name, () => _Reader._plain(value));
  }

  String? operator [](String name) => _its[name];
}

/// What a tag's own style says of what's looked at here.
class _Style {
  const _Style._({
    this.display,
    this.isUnseen,
    this.crosses,
    this.keeps,
    this.script = 0,
    this.breaks = _Breaks.no,
    this.isOdd = false,
    this.letters,
    this.marks,
  });
  final String? display;
  final bool? isUnseen;

  /// null: it says nothing of it.
  final bool? crosses;
  final _Keeps? keeps;

  /// 1: above the line; -1: below it.
  final int script;
  final _Breaks breaks;

  /// Whether what it's for may be elsewhere than in its place here, or not to be seen.
  final bool isOdd;
  final _Letters? letters;
  final _Marks? marks;

  static String _withoutComments(String said) {
    if (!said.contains('/*')) return said;
    final kept = StringBuffer();
    for (var at = 0; at < said.length;) {
      final from = said.indexOf('/*', at), to = from < 0 ? -1 : said.indexOf('*/', from + 2);
      kept.write(said.substring(at, from < 0 ? said.length : from));
      if (to < 0) break; // (the rest of it, as a browser has it)
      at = to + 2;
    }
    return kept.toString();
  }

  static final _notZero = RegExp('[1-9]');

  /// A font in short: its size, the height of its lines, and its names.
  static final _shortFont = RegExp(
    r'^(?:[a-z0-9-]+\s+)*?([\d.]+(?:px|pt|em|rem|%)|(?:xx?-)?(?:small|large)|medium|smaller|larger)(?:\s*/\s*([\w.%]+))?'
    r'\s+(\S.*)$',
  );

  /// The fonts of signs, by their whole names: there are others with the usual letters whose names begin so.
  static final _signs = RegExp(r'^(?:(symbol(?: ?mt)?|standard symbols(?: l| ps)?)|wingdings(?: ?[123])?|webdings)$');
  static final _quotes = RegExp('["\']'), _spaces = RegExp(r'\s+');

  /// By the first font it names.
  static _Letters? lettersOf(String? fonts) {
    final first = fonts?.split(',').first.toLowerCase().replaceAll(_quotes, '').replaceAll(_spaces, ' ').trim();
    if (first == null || first == 'inherit') return null;
    final its = _signs.firstMatch(first);
    return its == null ? _Letters.usual : (its[1] == null ? _Letters.dings : _Letters.symbol);
  }

  /// Over 0 or under, by the sign of what it says; 0 for a word or nothing.
  static int _side(String? said) => said == null || !_notZero.hasMatch(said)
      ? 0
      : said.startsWith('-')
      ? -1
      : 1;

  static _Style of(String? said) {
    if (said == null || said.isEmpty) return const _Style._();
    final its = <String, (String, bool)>{};
    for (final one in _withoutComments(said.toLowerCase()).split(';')) {
      final colon = one.indexOf(':');
      if (colon < 0) continue;
      final name = one.substring(0, colon).trim(), value = one.substring(colon + 1).trim();
      final counts = value.endsWith('important');
      if (!counts && (its[name]?.$2 ?? false)) continue;
      its[name] = (counts ? value.substring(0, value.lastIndexOf('!').clamp(0, value.length)).trim() : value, counts);
    }
    String? of(String name) => its[name]?.$1;
    final display = of('display'), space = of('white-space'), position = of('position'), raised = of('vertical-align');
    final lines = [?of('text-decoration'), ?of('text-decoration-line')];
    final isMoved = (of('float') ?? 'none') != 'none' || position == 'absolute' || position == 'fixed';
    bool isNone(String name) => of(name) != null && RegExp(r'^[0.]+[a-z%]*$').hasMatch(of(name)!);
    return _Style._(
      display: display,
      isUnseen: switch (of('visibility')) {
        'hidden' || 'collapse' => true,
        'visible' => false,
        _ => null,
      },
      crosses: lines.isEmpty ? null : lines.any((value) => value.contains('line-through')),
      keeps: switch (space) {
        'pre' || 'pre-wrap' || 'break-spaces' => _Keeps.all,
        'pre-line' => _Keeps.lines,
        'normal' || 'nowrap' => _Keeps.none,
        _ => null,
      },
      script: switch (raised) {
        'super' || 'text-top' => 1,
        'sub' || 'text-bottom' => -1,
        _ when position == 'relative' && _side(raised) == 0 => _side(of('bottom')) - _side(of('top')),
        _ => _side(raised),
      },
      breaks: switch (display) {
        'block' || 'flex' || 'grid' || 'table' || 'table-row' || 'list-item' || 'flow-root' => _Breaks.line,
        _ when isMoved => _Breaks.line,
        'inline-block' || 'inline-flex' || 'inline-grid' || 'inline-table' || 'table-cell' => _Breaks.space,
        _
            when its.entries.any(
              (it) => (it.key.startsWith('margin') || it.key.startsWith('padding')) && _notZero.hasMatch(it.value.$1),
            ) =>
          _Breaks.space,
        _ => _Breaks.no,
      },
      isOdd:
          isMoved ||
          isNone('opacity') ||
          isNone('font-size') ||
          const ['transform', 'unicode-bidi', 'order'].any(its.containsKey),
      letters: lettersOf(of('font-family') ?? _shortFont.firstMatch(of('font') ?? '')?[3]),
      marks: switch (of('list-style-type') ?? of('list-style')) {
        null => null,
        final said when said.contains('decimal') => _Marks.numbers,
        final said when said.contains('lower-alpha') || said.contains('lower-latin') => _Marks.small,
        final said when said.contains('upper-alpha') || said.contains('upper-latin') => _Marks.large,
        final said when said.contains('lower-roman') => _Marks.smallRoman,
        final said when said.contains('upper-roman') => _Marks.largeRoman,
        final said when RegExp('none|disc|circle|square').hasMatch(said) => _Marks.dots,
        _ => null, // only where the mark stands
      },
    );
  }
}
