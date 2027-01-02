/// What the styles of a note are known to do to its words. They aren't worked out as a browser does: there's a list of what
/// leaves the words as they stand in the file, and a few that are followed. Of anything else it's only known that it's there.
library;

Set<String> namesIn(String all) => all.split(' ').toSet();

/// Each has lines of its own.
final blocks = namesIn(
  'address article aside blockquote body caption center dd details dialog dir div dl dt fieldset figcaption figure footer form '
  'frameset h1 h2 h3 h4 h5 h6 header hgroup html legend li listing main menu nav ol optgroup option p plaintext pre search '
  'section select summary table tbody td tfoot th thead tr ul xmp',
);

/// What's kept of spaces and line ends.
enum Keeps { none, lines, all }

/// What a font makes of the letters.
enum Letters { usual, symbol, dings }

/// How a list's items are marked.
enum Marks { dots, numbers, small, large, smallRoman, largeRoman }

enum Breaks { no, space, line, blank }

/// What's known of a style: the words read the same with it; they do, but digits on both sides of its edge may be two
/// numbers; or nothing, and they may be elsewhere, or nowhere to be seen.
enum Sure { all, notAtEdges, no }

/// What a tag's own style, or one of the whole file, says of what's looked at here.
class NoteStyle {
  const NoteStyle._({
    this.sure = Sure.all,
    this.isClipped = false,
    this.isNarrow = false,
    this.wraps,
    this.display,
    this.isUnseen,
    this.crosses,
    this.keeps,
    this.script,
    this.breaks = Breaks.no,
    this.letters,
    this.marks,
  });

  /// Of all that it says, the least.
  final Sure sure;

  /// Whether what has no room in it is cut off; whether it may have next to none; and whether its lines go on below.
  final bool isClipped, isNarrow;
  final bool? wraps;
  final String? display;
  final bool? isUnseen;

  /// null: it says nothing of it.
  final bool? crosses;
  final Keeps? keeps;

  /// 1: above the line; -1: below it; 0: neither.
  final int? script;
  final Breaks breaks;
  final Letters? letters;
  final Marks? marks;

  static NoteStyle of(String? said, {required String tag}) {
    if (said == null || said.isEmpty) return const NoteStyle._();
    final its = <String, (String, bool)>{};
    final all = _withoutComments(said.toLowerCase());
    var sure = all.contains(_comment) ? Sure.no : Sure.all, isApart = false, isNarrow = false;
    for (var (name, value, counts) in _parts(all)) {
      final one = _judge(name, value, tag);
      if (one.index > sure.index) sure = one;
      isApart |= one != Sure.all && _sets.hasMatch(name);
      isNarrow |= _leavesNoRoom(name, value);
      if (name == 'font') (name, value) = ('font-family', _shortFont.firstMatch(value)?[1] ?? 'inherit');
      if (name == 'margin') {
        final sides = value.split(' ');
        (name, value) = ('margin-left', sides.length == 4 ? sides[3] : sides[sides.length > 1 ? 1 : 0]);
      }
      if (counts || !(its[name]?.$2 ?? false)) its[name] = (value, counts);
    }
    String? of(String name) => its[name]?.$1;
    final display = of('display'), lines = [?of('text-decoration'), ?of('text-decoration-line')];
    // A first line may begin before the others, as in a list, but not before the edge
    final begins = _pixels(of('text-indent') ?? '0') ?? 0;
    if (begins < 0 && (begins < -100 || -begins > (_pixels(of('margin-left') ?? '') ?? 0))) sure = Sure.no;
    final space = of('white-space');
    return NoteStyle._(
      sure: sure,
      isClipped: of('overflow') == 'hidden',
      isNarrow: isNarrow,
      wraps: space == null ? null : space != 'nowrap' && space != 'pre',
      display: display,
      isUnseen: switch (of('visibility')) {
        'hidden' || 'collapse' => true,
        'visible' => false,
        _ => null,
      },
      crosses: lines.isEmpty ? null : lines.any((value) => value.contains('line-through')),
      keeps: switch (space) {
        'pre' || 'pre-wrap' || 'break-spaces' => Keeps.all,
        'pre-line' => Keeps.lines,
        'normal' || 'nowrap' => Keeps.none,
        _ => null,
      },
      script: const {'super': 1, 'sub': -1, 'baseline': 0}[of('vertical-align')],
      breaks: switch (display) {
        null || 'none' || 'inline' => isApart ? Breaks.space : Breaks.no,
        _ when display.startsWith('inline-') || display == 'table-cell' => Breaks.space,
        _ => Breaks.line,
      },
      letters: lettersOf(of('font-family')),
      marks: switch (_marked.firstMatch('list-style:${of('list-style-type') ?? of('list-style')}')?[1]) {
        null => null,
        'decimal' => Marks.numbers,
        'lower-alpha' || 'lower-latin' => Marks.small,
        'upper-alpha' || 'upper-latin' => Marks.large,
        'lower-roman' => Marks.smallRoman,
        'upper-roman' => Marks.largeRoman,
        _ => Marks.dots,
      },
    );
  }

  /// What a style of the whole file is known to do, whatever it's for; and whether it may leave no room for words.
  static (Sure, bool) ofFile(String said) {
    final all = _withoutComments(said.toLowerCase()).replaceAll('<!--', ' ').replaceAll('-->', ' ');
    if (all.contains(_comment)) return (Sure.no, true);
    var sure = Sure.all, isTight = false;
    for (var at = 0; at < all.length;) {
      final from = all.indexOf('{', at), rule = all.substring(at, from < 0 ? all.length : from);
      if (from < 0) return (rule.trim().isEmpty ? sure : Sure.no, isTight);
      if (!_chosen.hasMatch(rule)) return (Sure.no, true);
      final end = all.indexOf('}', from), to = end < 0 ? all.length : end;
      for (final (name, value, _) in _parts(all.substring(from + 1, to))) {
        final one = _judge(name, value, null);
        if (one == Sure.no) return (one, true);
        if (one.index > sure.index) sure = one;
        isTight |= value == 'nowrap' || _leavesNoRoom(name, value);
      }
      at = to + 1;
    }
    return (sure, isTight);
  }

  /// Whom a rule is for. With anything else in it, its "{" and the "}" before may not be what they seem.
  static final _chosen = RegExp(r"""^(?:[^"'@;{}\\]|"[^"{}\\]*"|'[^'{}\\]*')*$""");
  static final _comment = RegExp(r'/\*|\*/');

  /// About how many on a screen: a part of its width as of 500.
  static double? _pixels(String value) {
    final its = _measured.firstMatch(value), unit = _units[its?[2]];
    return unit == null ? null : double.parse(its![1]!) * unit;
  }

  static final _measured = RegExp(r'^(-?\d*\.?\d+)([a-z]*|%)$');
  static const _units = {
    ...{'': 1.0, 'px': 1.0, 'pt': 4 / 3, 'pc': 16.0, 'em': 16.0, 'rem': 16.0, 'ex': 8.0, 'ch': 8.0},
    ...{'in': 96.0, 'cm': 37.8, 'mm': 3.78, '%': 5.0},
  };

  static bool _leavesNoRoom(String name, String value) => switch (name) {
    'width' || 'max-width' => (_pixels(value) ?? 500) < 50,
    _ when _moves.hasMatch(name) => value.split(' ').any((one) => (_pixels(one) ?? 0) >= 400),
    _ => false,
  };
  static final _moves = RegExp('^(?:margin|padding|text-indent)');

  /// Each name and its value, and whether it goes before others. What isn't one is a name that nobody knows.
  static Iterable<(String, String, bool)> _parts(String said) sync* {
    for (final one in said.replaceAll(_spaces, ' ').split(';')) {
      final colon = one.indexOf(':'), value = one.substring(colon + 1).trim();
      if (value.isEmpty) continue;
      final counts = value.endsWith('important') && value.contains('!');
      final its = counts ? value.substring(0, value.lastIndexOf('!')).trim() : value;
      yield (colon < 0 ? '' : one.substring(0, colon).trim(), its, counts);
    }
  }

  /// One with a quote in it stays, and then nothing is known: it may be in the middle of words.
  static String _withoutComments(String said) {
    if (!said.contains('/*')) return said;
    final kept = StringBuffer();
    for (var at = 0; at < said.length;) {
      final from = said.indexOf('/*', at), to = from < 0 ? -1 : said.indexOf('*/', from + 2);
      kept.write(said.substring(at, from < 0 ? said.length : from));
      if (to < 0) break; // (the rest of it, as a browser has it)
      final its = said.substring(from, to);
      kept.write(its.contains(_quotes) ? its : ' ');
      at = to + 2;
    }
    return kept.toString();
  }

  // What's known to leave the words as they're read here, as "name:value". All else isn't

  static const _n = r'(?:\d+(?:\.\d+)?|\.\d+)(?:px|pt|pc|em|rem|ex|ch|in|cm|mm|%)?',
      _zero = r'0(?:\.0+)?(?:[a-z]{2,3}|%)?';
  static const _all = r'[a-z0-9 .#,%()-]*', _far = '(?:(?:max-|min-)?width|min-height|(?:margin|padding)[a-z-]*)';

  /// Letters that can be read: not tiny, nor in lines that are over each other.
  static const _em = r'(?:0?\.[5-9]|[1-9]\d?(?:\.\d)?)\d*', _percent = r'(?:[5-9]\d|\d{3})(?:\.\d+)?%';
  static const _point = r'(?:[5-9]|\d{2,3})(?:\.\d+)?(?:px|pt)';
  static const _size = '(?:$_point|$_em(?:em|rem)|$_percent|(?:xx?-)?(?:small|large)|medium|smaller|larger|inherit)';
  static const _height = '(?:$_point|$_em(?:em|rem)?|$_percent|normal|inherit)';
  static const _colour =
      r'(?:(?!transparent$)[a-z]+|#[0-9a-f]{3}|#[0-9a-f]{6}|rgb\((?:\s*[\d.]{1,9}%?\s*,?){3}\)'
      r'|rgba\((?:\s*[\d.]{1,9}%?\s*,){3}\s*(?:1|0?\.0*[1-9]\d*)\s*\))';

  static RegExp _only(List<String> all) => RegExp('^(?:${all.join('|')})\$');
  static final _same = _only([
    'color:$_colour',
    'background(?:-color)?:(?!.*(?:url|image|gradient|var))$_all',
    '(?:font-weight|font-style|text-align|widows|orphans):[a-z0-9 -]*',
    'font-size:$_size',
    'line-height:$_height',
    'white-space:(?:normal|nowrap)',
    'text-decoration(?:-line|-color|-style)?:(?!.*(?:transparent|var|line-through))$_all',
    'text-decoration-thickness:(?!$_zero\$)$_all',
    '(?:word-break|overflow-wrap|word-wrap|line-break|page-break-[a-z]+|text-transform|clear|cursor|box-sizing):[a-z -]*',
    'overflow:(?:visible|auto|scroll)',
    'direction:ltr',
    'text-indent:$_n',
    // Only what's so without them
    '(?:(?:letter|word)-spacing|float|position|font-variant[a-z-]*|-webkit-text-stroke-width):'
        '(?:normal|none|static|relative|$_zero)',
    '(?:border|outline)[a-z-]*:(?:$_zero|(?:$_zero |medium )?none)',
    // Of Word's own, which no browser knows. Its quotes and brackets have their ends, or the next ones would be in them
    r"""mso-[a-z-]*:(?:[^"'()\[\]{}\\]|"[^"{}\\]*"|'[^'{}\\]*'|\((?:[^"'()\[\]{}\\]|"[^"{}\\]*"|'[^'{}\\]*')*\))*""",
    '$_far:(?:$_zero|auto|none)(?: (?:$_zero|auto))*',
  ]);
  static final _sameInTag = _only([
    'white-space:(?:pre|pre-wrap|pre-line|break-spaces)',
    'text-decoration(?:-line)?:(?!.*(?:transparent|var))$_all',
    'vertical-align:(?:super|sub|baseline)',
    'overflow:hidden', // that what's in it has room is looked at where it's read
    'text-indent:-$_n', // as above
    '(?:${_marked.pattern})',
  ]);
  static final _marked = RegExp(
    r'list-style(?:-type|-position)?:(?:(?:inside|outside) ?)?'
    r'(decimal|(?:lower|upper)-(?:alpha|latin|roman)|none|disc|circle|square)?(?: ?(?:inside|outside|none))?',
  );
  static final _apart = _only(['$_far:(?:$_n|auto)(?: (?:$_n|auto))*']);
  static final _edges = _only(['(?:border(?![a-z-]*image)|outline)[a-z-]*:$_all']);
  static final _dots = _only(['list-style(?:-type)?:(?:(?:none|disc|circle|square|inside|outside)(?: |\$))+']);
  static final _tall = _only(['height:(?:$_n|auto)']), _tables = namesIn('table tr td th');
  static final _across = _only(['vertical-align:(?:top|middle|bottom)']);
  static final _gone = _only(['display:none', 'visibility:(?:visible|hidden|collapse)']);

  /// Those that can set words apart from what's around them.
  static final _sets = RegExp('^(?:margin|padding|border|float|position|left|right)');

  /// Each has a place of its own, which "display: block" takes from it.
  static final _placed = namesIn('table caption colgroup col tbody thead tfoot tr td th li input');

  /// What [name] with [value] is known to do to the words in [tag]; null: in any, as it's for the whole file.
  static Sure _judge(String name, String value, String? tag) {
    final said = '$name:$value', isAny = tag == null;
    if (said.length > 300) return Sure.no; // (nor is any pattern's time more than a little)
    if (name == 'font' || name == 'font-family') {
      final fonts = name == 'font' ? _shortFont.firstMatch(value)?.group(1) : value;
      return fonts != null && areUsual(fonts, isAny: isAny) ? Sure.all : Sure.no;
    }
    if (_same.hasMatch(said) || !isAny && _sameInTag.hasMatch(said)) return Sure.all;
    final isBlock = !isAny && blocks.contains(tag), isColumn = !isAny && tag.startsWith('col');
    if (isAny ? _dots.hasMatch(said) : _tables.contains(tag) && _tall.hasMatch(said)) return Sure.all;
    if (name == 'letter-spacing') return (_pixels(value)?.abs() ?? 9) <= 1 ? Sure.all : Sure.no;
    if (isBlock && name == 'vertical-align') return _across.hasMatch(said) ? Sure.all : Sure.no;
    final isKnown =
        (isAny || isBlock || isColumn || tag == 'input') && _apart.hasMatch(said) ||
        _edges.hasMatch(said) ||
        isAny && _across.hasMatch(said) ||
        !isAny && !isColumn && _gone.hasMatch(said) ||
        !isAny && said == 'display:inline' && !isBlock ||
        !isAny && said == 'display:block' && !_placed.contains(tag);
    return isKnown ? Sure.notAtEdges : Sure.no;
  }

  /// A font in short: its size, the height of its lines, and its names.
  static final _shortFont = RegExp('^(?:[a-z0-9-]+ )*?$_size(?: ?/ ?$_height)? (\\S.*)\$');

  /// The fonts of signs, by their whole names: there are others with the usual letters whose names begin so.
  static final _signs = RegExp(r'^(?:(symbol(?: ?mt)?|standard symbols(?: l| ps)?)|wingdings(?: ?[123])?|webdings)$');
  static final _quotes = RegExp('["\']'), _spaces = RegExp(r'\s+');
  static final _fonts = _only([r"""(?:"[^"(){}\\]*"|'[^'(){}\\]*'|[^"'(){}\\])*"""]);

  /// By the first font it names.
  static Letters? lettersOf(String? fonts) {
    final first = fonts?.split(',').first.toLowerCase().replaceAll(_quotes, '').replaceAll(_spaces, ' ').trim();
    if (first == null || first == 'inherit') return null;
    final its = _signs.firstMatch(first);
    return its == null ? Letters.usual : (its[1] == null ? Letters.dings : Letters.symbol);
  }

  /// Whether none of these is a font of signs but the first, which [lettersOf] knows; nor that one where it's for [isAny].
  static bool areUsual(String fonts, {bool isAny = false}) =>
      _fonts.hasMatch(fonts) &&
      fonts.split(',').skip(isAny ? 0 : 1).every((font) => (lettersOf(font) ?? Letters.usual) == Letters.usual);
}
