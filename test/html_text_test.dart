import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/html_text.dart';

// Every note in here is made up.

String? said(String html) => textOfHtml(html)?.text;

void main() {
  /// Each of these is shown as its own text, with nothing to say of it or what's [also] said.
  void shows(String what, Map<String, String> all, {List<String> also = const []}) => group(what, () {
    for (final MapEntry(key: html, value: text) in all.entries) {
      test(html.length > 70 ? '${html.substring(0, 70)}…' : html, () {
        final note = textOfHtml(html);
        expect(note?.text, text);
        expect(note?.said, also);
      });
    }
  });

  shows('lines', {
    "<div style='max-width: 100%;'><span style=\"font-family: 'SEGOE UI', x\">Falls: no</span></div>\n"
            '<div><span>Sleep: <span style="font-weight: bold">good</span></span></div>':
        'Falls: no\nSleep: good',
    'One<br>two<br/>three': 'One\ntwo\nthree',
    'One<br><br><br>two': 'One\n\ntwo',
    '<div>One</div><div>&nbsp;</div><div>two</div>': 'One\n\ntwo',
    '<h2>Plan</h2><p>Rest.<p>Drink.': 'Plan\n\nRest.\n\nDrink.',
    'a <b> b</b>\n\t c': 'a b c',
    '5<span>0</span> mg': '50 mg',
    '<pre>\nA  1\nB  2</pre>': 'A  1\nB  2',
    '<div style="white-space: pre-wrap">A  1\n  B</div>': 'A  1\n  B',
    '<span style="display:block">120</span><span>80</span>': '120\n80',
    '<span>5</span><span style="display:inline-block">10</span>': '5 10',
    '<span>5</span><span style="margin-left: 20px">10</span>': '5 10',
    '<div>One</div>two': 'One\ntwo',
  });

  shows('lists', {
    '<p>Take:</p><ul><li>salt<li>water</ul>after': 'Take:\n\n• salt\n• water\n\nafter',
    '<ol start="3"><li>c</li><li><p>d</p></li><li value="9">i</ol>': '3. c\n\n4. d\n\n9. i',
    '<ol type="a"><li>x<li>y</ol>': 'a. x\nb. y',
    '<ol reversed><li>x<li>y</ol>': '• x\n• y',
    '<ul><li>a<ul><li>b</ul><li>c</ul>': '• a\n  • b\n• c',
  });

  shows('a table: a value never beside the wrong name', {
    '<table><tr><th>Test<th>Before<th>After</tr><tr><td>Iron</td><td></td><td>7</td></tr></table>':
        'Test | Before | After\nIron |  | 7',
    '<table><tr><td>Iron<td>7<td></table>': 'Iron | 7 | ',
    '<tr><td>Iron</td><td>7</td></tr>': 'Iron | 7', // without its table
    '<table><tr><td>Iron<br>Zinc</td><td><div>7</div><div>9</div></td></tr></table>': 'Iron; Zinc | 7; 9',
    '<table><tr><td rowspan=2>Iron<td>Mon<td>7<tr><td>Tue<td>8<tr><td>Zinc<td>Wed<td>9</table>':
        'Iron | Mon | 7\n(same as above) | Tue | 8\nZinc | Wed | 9',
    '<table><tr><td colspan=2>Iron</td><td>7</td></tr></table>': 'Iron |  | 7',
    '<table><tr><td colspan=3>Blood</td></tr><tr><td>Iron<td>7<td>mg</table>': 'Blood\nIron | 7 | mg',
    '<table><tr><td>One<p>two</td></tr></table>': 'One\n\ntwo', // only there for its looks
    '<table><tr><td><table><tr><td>Iron<td>7</table></td></tr></table>': 'Iron | 7',
    '<table><tr><td>Iron<td><td><table><tr><td>7<td>mg</table></table>':
        '[Column 1]\nIron\n[Column 2: empty]\n[Column 3]\n7 | mg',
    '<table>Loose<tr>words<td>Iron<td>7</table>': 'Loose\nwords\nIron | 7',
    '<div style="white-space:pre-wrap"><table>\n<tr>\n<td>Iron</td>\n<td>7</td>\n</tr>\n\n<tr><td>Zinc<td>9</table></div>':
        'Iron | 7\nZinc | 9',
    '<table><caption>Blood</caption><tr><td>Iron<td>7</table>': 'Blood\nIron | 7',
    '<table><tr><td>Iron<td style="visibility:hidden"><td>7</table>': 'Iron |  | 7',
    '<table><tr><td>א<td>5</table>': '\u2068א\u2069 | 5', // or the row would be drawn the other way round
  });

  shows('crossed out', {
    for (final tag in ['s', 'strike', 'del']) 'Take <$tag>5 mg</$tag> 10 mg': 'Take [crossed out: 5 mg] 10 mg',
    '<span style="color:red; text-decoration: underline LINE-THROUGH">5 mg</span>': '[crossed out: 5 mg]',
    '<p style="text-decoration-line:line-through">a<br>b</p>c': '[crossed out: a]\n[crossed out: b]\n\nc',
    '<table><tr style="text-decoration:line-through"><td>Iron<td>7</table>': '[crossed out: Iron] | [crossed out: 7]',
    // As a browser has it: that goes on until its own end
    '<div><s>a</div>b</s>c': '[crossed out: a]\n[crossed out: b]c',
    '<p><b style="text-decoration:line-through">a</p><p>b</b>c</p>': '[crossed out: a]\n\n[crossed out: b]c',
    '<span style="text-decoration:line-through"><p>a</span>b</p></span>c': '[crossed out: ab]\n\nc',
    '<table><tr><td><s>a<td>b</table>': '[crossed out: a] | b',
    '<s>a <s>b</s> c</s> d': '[crossed out: a b c] d',
  });

  test('crossed out, and too long for one line: each of its lines says so', () {
    final lines = said('<s>${'word ' * 1000}</s>')!.split('\n');
    expect(lines.length, greaterThan(2));
    expect(lines.every((line) => line.startsWith('[crossed out: ') && line.endsWith(']')), isTrue);
  });

  shows('above and below the line', {
    '10<sup>3</sup>/uL': '10^3/uL',
    '10 <sup>-3</sup>': '10 ^-3',
    'x<sup>2</sup>5': 'x^2 5',
    'H<sub>2</sub>O, CO<sub>2</sub>40': 'H2O, CO2 40',
    '10<sub>3</sub>': '10_3',
    '10.<sub>3</sub>': '10._3',
    '1<sup>st</sup> visit, 5<sup>a</sup>': '1st visit, 5^a',
    '10<span style="vertical-align: super">3</span>': '10^3',
    '10<sup></sup>3': '103',
  });

  shows('pictures and forms', {
    'a<img src="http://x.test/1.png" onerror="x()">b': 'a [Picture] b',
    'a <img alt="An ECG &amp; more" src=x>': 'a [Picture: An ECG & more]',
    'a <svg><title>t</title><path d="M0"/><text>V1</text></svg>': 'a [Picture] V1',
    '<input type=checkbox checked> Falls<br><input type="radio"> Smokes': '[checked] Falls\n[not checked] Smokes',
    'Weight <input value="70 kg"><input type=hidden value=x>': 'Weight 70 kg',
    '<select><option>No<option selected>Yes</select>': '[not checked] No\n[checked] Yes',
    'a<iframe src="http://x.test"></iframe>': 'a [Something that only the original shows]',
  });

  shows('left out', {
    '<html><head><title>T</title><style>p{color:red}</style><meta x></head><body>a<script>if(a<b)x("<p>")</script>b':
        'ab',
    'a<!-- b > <p>c</p> -->d<!-->e<!--->f<!DOCTYPE x><?xml a?>g': 'adefg',
    'a<div hidden></div>b': 'ab',
    'a<o:p></o:p>b': 'ab',
  });

  shows(
    'hidden, which is said once',
    {
      'a<span hidden>x</span>b<i style="display : none">y</i>': 'ab',
      '<p hidden>x<p>a': 'a',
      '<div style="visibility:hidden">x<b style="visibility:visible">a</b></div>': 'a',
      '<table><tr><td>a<td style="display:none">x<td>b</table>': 'a | b',
      '<div style="display:none">x<div>y</div></div>a<template>z</template>': 'a',
      '<div style="display:none !important;display:block">x</div>a': 'a',
    },
    also: [hiddenSaid],
  );

  test('a style of its own, which can cross out or hide, is said to be there', () {
    for (final html in ['<style>.a{text-decoration:line-through}</style>a', '<link rel="StyleSheet" href="x">a']) {
      expect(
        [said(html), textOfHtml(html)!.said],
        [
          'a',
          [mayBeCrossedOutSaid],
        ],
      );
    }
  });

  shows('signs by name or number', {
    '&lt;b&gt; &amp;lt; &deg;C &micro;g &ge;5 &frac12; &Omega; &apos;': '<b> &lt; °C µg ≥5 ½ Ω \'',
    'A&nbsp;B &nbsp5': 'A B 5',
    '&#183; &#xB7; &#x2265;5 &#8805 &#150; &#128512;': '· · ≥5 ≥ – 😀',
    'R&D &unknown; &; & &#; &#x; &ampere &copyleft': 'R&D &unknown; &; & &#; &#x; &ampere &copyleft',
    'a&lt5': 'a<5',
  });

  shows('a < that is no tag', {
    'BP <120 and >80': 'BP <120 and >80',
    'Na <k and K> 3': 'Na <k and K> 3',
    'a < b, x<=3, <>, </3': 'a < b, x<=3, <>, </3',
    '<john@clinic.test> <Name>Ben</Name>': '<john@clinic.test> <Name>Ben</Name>',
    'a <p Take 5 mg > b': 'a <p Take 5 mg > b',
    'if a<b and c>d': 'if a<b and c>d',
  });

  shows(
    'mistakes in the file: nothing goes in silence',
    {
      'a <!-- b <b>c</b> d': 'a b c d',
      'a <script>b': 'a b',
      'a <b Take 5 mg <i>daily</i>': 'a <b Take 5 mg daily',
      'Iron <LOD</p>': 'Iron <LOD',
      'a <b': 'a <b',
      'a <p Take 5 mg <i>daily</i> b': 'a <p Take 5 mg daily b',
      'a <div Take 5 mg > b': 'a\nb',
      'x <a href="y>Take 5 mg</a> now': 'x Take 5 mg now',
      'x <a href="y>Take 5 mg</a> or <a href="z">10 mg</a>': 'x Take 5 mg or 10 mg',
      'x <a href="y Take <b>5 mg</b>': 'x <a href="y Take 5 mg',
    },
    also: [mistakesSaid],
  );

  shows('mistakes a browser reads as these are read', {
    '<b><i>a</b>b</i></div></td>c': 'ab\nc',
    'a<![CDATA[ 5 < 6 ]]>': 'a 5 < 6',
    '<div title="a > b">c</div>': 'c',
  });

  test('marks that turn text round and ones nobody sees are left out; what no sign stands for is said', () {
    expect(said('5&#8238;1.2&#x202C; \u2067a\u200b\ufeff&shy;b&rlm;\u061c &#xE0041;c'), '51.2 ab c');
    final note = textOfHtml(
      'dose 1&#0;0 &#7; &#xD800; &#x110000; &#99999999999999999999; \x01 \u0085 enough words here',
    )!;
    expect(note.text, 'dose 1\uFFFD0 \uFFFD \uFFFD \uFFFD \uFFFD \uFFFD \uFFFD enough words here');
    expect(note.said, [lettersSaid]);
  });

  test('no words, no text', () {
    for (final html in [
      '',
      ' \n ',
      '<p></p>',
      '<img src=x>',
      '<p hidden>a</p>',
      '<!-- a -->',
      '<table><tr><td></table>',
    ]) {
      expect(textOfHtml(html), isNull, reason: html);
    }
  });

  group('the letters of a file', () {
    NoteText? of(List<int> bytes) => textOfNote(Uint8List.fromList(bytes));
    List<int> wide(String text, {bool isLittle = true}) => [
      for (final one in text.codeUnits) ...isLittle ? [one & 255, one >> 8] : [one >> 8, one & 255],
    ];

    test('by its first bytes', () {
      for (final bytes in [
        [0xEF, 0xBB, 0xBF, ...utf8.encode('<meta charset=windows-1252>5 µg')],
        [0xFF, 0xFE, ...wide('<p>5 µg')],
        [0xFE, 0xFF, ...wide('<p>5 µg', isLittle: false)],
        wide('<p>5 µg'), // without a mark, but nothing else begins so
      ]) {
        expect([of(bytes)!.text, of(bytes)!.said], ['5 µg', isEmpty]);
      }
    });

    test('by its own word', () {
      final words = latin1.encode('5 µg');
      for (final head in [
        '<meta charset="ISO-8859-1">',
        "<META http-equiv=Content-Type content='text/html; charset=windows-1252'>",
      ]) {
        expect(
          [
            of([...ascii.encode(head), ...words])!.text,
            of([...ascii.encode(head), ...words])!.said,
          ],
          ['5 µg', isEmpty],
        );
      }
      expect(of([...ascii.encode('<meta charset=iso-8859-15>'), 0xA4, ...words])!.text, '€5 µg');
      expect(of([...ascii.encode('<meta charset=koi8-r>'), ...utf8.encode('5 µg')])!.text, '5 µg');
    });

    test('without one: as UTF-8 if it can be, else as Windows has them', () {
      expect(of(utf8.encode('≥5 µg'))!.text, '≥5 µg');
      final old = of([0x93, 0x35, 0x20, 0xB5, 0x67, 0x94, 0x80])!;
      expect([old.text, old.said], ['“5 µg”€', isEmpty]);
    });

    test("where it can't be told that is said, and a page of nothing else isn't shown", () {
      final wrong = of([...ascii.encode('<meta charset=utf-8>Take 5 '), 0xB5, 0x67])!;
      expect(
        [wrong.text, wrong.said],
        [
          'Take 5 µg',
          [lettersSaid],
        ],
      );
      final cut = of([...utf8.encode('<meta charset=utf-8>Take ≥5 mg '), 0xE2, 0x89])!;
      expect(
        [cut.text, cut.said],
        [
          'Take ≥5 mg \uFFFD',
          [lettersSaid],
        ],
      );
      final both = of([...ascii.encode('<meta charset=latin1>'), ...utf8.encode('Take 5 µg')])!;
      expect(
        [both.text, both.said],
        [
          'Take 5 Âµg',
          [lettersSaid],
        ],
      );
      final some = of([...ascii.encode('<meta charset=windows-1251>Take 5 mg '), 0xCC])!;
      expect(
        [some.text, some.said],
        [
          'Take 5 mg \uFFFD',
          [lettersSaid],
        ],
      );
      expect(of([...ascii.encode('<meta charset=windows-1251>'), for (var i = 0; i < 40; i++) 0xC0 + i]), isNull);
      expect(of([for (var i = 0; i < 4000; i++) i * 7919 >> 3 & 255]), isNull); // no text at all
    });
  });

  test('whatever the tags do, each word is there, or what is missing is said', () {
    final chance = math.Random(7);
    String one(List<String> all) => all[chance.nextInt(all.length)];
    final tags = 'a b i s p div span td tr table tbody caption ul ol li h1 sup sub pre select option svg font th del'
        .split(' ');
    const broken = [
      '<!--',
      '-->',
      '<p class="',
      '">',
      '<a href=\'x>',
      '<td',
      '</',
      '<script>',
      '</script>',
      '<![CDATA[',
      '<x',
    ];
    for (var round = 0; round < 20000; round++) {
      final html = StringBuffer(), words = <String>[], hasBroken = round.isOdd;
      for (var i = 0; i < 3 + chance.nextInt(12); i++) {
        html.write(switch (chance.nextInt(hasBroken ? 8 : 7)) {
          0 || 1 => '<${one(tags)}>',
          2 => '<${one(tags)} title="a" rowspan=${chance.nextInt(3)} colspan=2>',
          3 || 4 => '</${one(tags)}>',
          7 => one(broken),
          _ => ' ${(words..add('w${i}w')).last} ',
        });
      }
      final note = textOfHtml('$html');
      if (note == null) continue; // it isn't shown at all
      final missing = [
        for (final word in words)
          if (!note.text.contains(word)) word,
      ];
      final isSaid = hasBroken && ('$html'.contains('<!--') || note.said.contains(mistakesSaid));
      // (between "<script>" and its end, and in a whole comment, they're left out on purpose)
      if (missing.isNotEmpty && !isSaid && !'$html'.contains('</script>')) fail('$missing of $html: ${note.text}');
    }
  });

  group('made to be too much', () {
    /// As it takes the time of its length, each is done in well under this on any computer.
    void quick(String what, String html, [Matcher? text]) => test(what, () {
      final clock = Stopwatch()..start();
      final note = textOfNote(utf8.encode(html));
      expect(clock.elapsed, lessThan(const Duration(seconds: 8)));
      if (text != null) expect(note?.text, text);
    });
    String many(String one, [String end = '']) => one * ((noteMost - end.length - 60) ~/ one.length) + end;

    test('a file above the limit', () {
      expect(textOfNote(Uint8List(noteMost + 1)..fillRange(0, noteMost + 1, 0x61)), isNull);
      expect(textOfNote(Uint8List(noteMost)..fillRange(0, noteMost, 0x61)), isNotNull);
    });
    quick('deep', many('<div>', 'a'), equals('a'));
    quick('deep, and closed by what never opened', many('<b>', '${'</i>' * 200000}a'), equals('a'));
    quick('deep tables', many('<table><tr><td>', 'a<td>b'), endsWith('a | b'));
    quick('deep tables with two in each row', many('<table><tr><td>x<td>', 'a'), endsWith('a'));
    quick('deep and crossed out', many('<s>', 'a'), equals('[crossed out: a]'));
    quick('a million tags', many('<b></b>', 'a'), equals('a'));
    quick('one large attribute', '<p title="${many('x')}">a', equals('a'));
    quick('many attributes', '<p ${many('x=1 ')}>a', equals('a'));
    quick('many quotes that never end', many('<a b="> ', 'a'), endsWith('a'));
    quick('tags that never end', many('<a '), startsWith('<a <a'));
    quick('comments that never end', many('<!--', 'a'), equals('a'));
    quick('scripts that never end', many('<script>', 'a'), equals('a'));
    quick('signs that are none', many('&#'), startsWith('&#&#'));
    quick('a sign of many letters', '&${many('a')}');
    quick('one word', many('a'));
    quick('one number', '&#${many('1')};a');
    quick('crossed out a letter at a time', many('<s>a</s>b'));
    quick('cells', '<table>${many('<td>')}a', endsWith('a'));
    quick(
      'rows under cells that go on for ever',
      '<table><tr>${'<td rowspan=0>a' * 2000}${'<tr><td>b' * 100000}',
      isNull,
    );
    quick('cells that are as wide as they can be', '<table>${many('<td colspan=1000 rowspan=9>a')}', isNull);
    for (final (what, style) in [
      ('a number', 'margin:${many('1')}x'),
      ('spaces', 'color:a${many(' ')}b'),
      ('comments that never end', many('/*')),
      ('values', many('a:b;')),
    ]) {
      quick('a style of $what', '<p style="$style">a', equals('a'));
    }
    quick('half tags', many('<'), startsWith('<<'));

    test('no line is longer than a page can draw at once, and no number is torn', () {
      final lines = said('${'1234567890 ' * 1000}${'x' * 5000}')!.split('\n');
      expect(lines.every((line) => line.length <= 1100), isTrue);
      expect(lines.join(' ').split(' ').take(1000), everyElement('1234567890'));
    });
  });
}
