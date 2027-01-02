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
    '<pre>\nA 1\n  B 2  \n</pre>': 'A 1\n  B 2',
    '<div style="white-space: pre-wrap">A 1\n  B</div>': 'A 1\n  B',
    'No falls.&nbsp; Sleeps': 'No falls. Sleeps',
    '<span style="display:block">120</span><span>80</span>': '120\n80',
    '<span>1</span><span style="margin:0">0</span>': '10',
    '<div>One</div>two': 'One\ntwo',
  });

  // What doctors' programs write most: nothing in it is anything but letters, colours and edges
  shows('an ordinary note, of which nothing has to be said', {
    '<div style="max-width: 100%; line-height: normal"><span style="font-family: &quot;Segoe UI&quot;, sans-serif; '
            'font-size: 11pt; color: #000000">BP <b>12</b>0/80<br></span></div><div style="text-align:left;widows:1;orphans:1">'
            '<font size="2" color="navy" face="Arial"><span style="background-color:rgb(255, 255, 0);font-weight:700">5</span>0 mg'
            '</font></div><p class="x" id="y" style="margin:0 0 8px;white-space:normal">One<u>1</u>2</p>':
        'BP 120/80\n50 mg\n\nOne12',
    '<style>/* Ours */ body, td { font: 10pt/1.2 Arial, "Times New Roman"; color: #333 }\n'
            'table.labs td { border: 1px solid #ccc; padding: 2px 4px; vertical-align: top }</style>'
            '<table class=labs border=1 cellpadding=2 width="100%" style="border-collapse:collapse;width:100%">'
            '<colgroup><col style="width:40%"><col></colgroup><tr style="background:#eee"><th style="text-align:left">Test<th>Result'
            '<tr><td style="border-top:solid windowtext 1.0pt;padding:0in 5.4pt;width:20px" nowrap valign=top>Iron<td>70</table>':
        'Test | Result\nIron | 70',
    '<h1 style="font-size:14pt;margin-top:1em">Plan</h1><ul style="margin-left:20px"><li style="padding:2px">Rest'
            '<li><span style="text-decoration:underline">Drink</span></ul><h3>Next</h3><ol type=1><li>Iron, <i>10</i> mg</ol>':
        'Plan\n\n• Rest\n• Drink\n\nNext\n\n1. Iron, 10 mg',
    // As a browser pastes it, with what's so anyway
    '<span style="color: rgb(0, 0, 0); font-variant-ligatures: normal; letter-spacing: normal; text-indent: 0px; '
            'text-transform: none; float: none; position: relative; display: inline !important;">Falls: no</span>':
        'Falls: no',
    '<p style="margin: 0px 0px 12px; color: rgb(36, 36, 36); font-family: &quot;Segoe UI&quot;, system-ui; font-size: '
            '14.6667px; font-style: normal; font-variant-ligatures: normal; font-variant-caps: normal; font-weight: 400; '
            'letter-spacing: normal; orphans: 2; text-align: start; text-indent: 0px; text-transform: none; widows: 2; '
            'word-spacing: 0px; -webkit-text-stroke-width: 0px; white-space: normal; background-color: rgb(255, 255, 255); '
            'text-decoration-thickness: initial; text-decoration-style: initial; text-decoration-color: initial;">Iron 7</p>':
        'Iron 7',
    // As Word and Outlook write it
    '<div class=WordSection1><p class=MsoNormal style=\'margin-top:0in;margin-right:0in;margin-bottom:8.0pt;margin-left:.5in;'
            'text-indent:-.25in;line-height:107%;mso-pagination:widow-orphan;mso-margin-top-alt:auto;border:none;'
            'mso-border-top-alt:solid #E1E1E1 .5pt;padding:0in\'><span lang=EN-US style=\'font-size:11.0pt;line-height:107%;'
            'font-family:"Calibri",sans-serif;mso-fareast-font-family:"Times New Roman";mso-ascii-theme-font:minor-latin;'
            'color:#1F497D;letter-spacing:.2pt;mso-footnote-separator:url("a.htm") fs\'>Iron 7<o:p></o:p></span></p>'
            '<br clear=all style=\'mso-special-character:line-break;page-break-before:always\'></div>':
        'Iron 7',
    '<table style="height:15pt"><tr style="height:1px"><th style="height:15pt">Iron<td style="height:20%">7</table>':
        'Iron | 7',
    for (final how in [
      ...['min-width:80px;min-height:1em', 'word-break:break-word;overflow-wrap:anywhere', 'word-wrap:break-word'],
      ...['line-break:auto', 'overflow:auto', 'overflow:visible', 'overflow:scroll', 'overflow:hidden;width:100%'],
      ...['overflow:hidden;white-space:pre-wrap', 'border:1px solid #ccc;border-radius:4px', 'page-break-inside:avoid'],
      ...['text-indent:2em', 'margin:0 0 0 36pt;text-indent:-18pt', 'text-transform:uppercase;clear:both'],
      ...[
        'letter-spacing:-1px',
        'letter-spacing:.05em',
        'direction:ltr;cursor:text',
        'outline:none;box-sizing:border-box',
      ],
      ...['mso-style-name:"a (b";mso-list:l0 level1 lfo1', 'text-decoration:line-through;text-decoration-color:red'],
    ])
      '<p style="${how.replaceAll('"', '&quot;')}">7 mg</p>': how.contains('through') ? '[crossed out: 7 mg]' : '7 mg',
    '<span style="border:1px solid">Iron</span> 7': 'Iron 7',
    '<p style="white-space:nowrap"><b style="overflow:hidden;white-space:normal">7 mg</b></p>': '7 mg',
    '<div style="position:absolute;height:9px"></div>a<o:p>&nbsp;</o:p>': 'a', // no words in it
  });

  shows('lists', {
    '<p>Take:</p><ul><li>salt<li>water</ul>after': 'Take:\n\n• salt\n• water\n\nafter',
    '<ol start="3"><li>c</li><li><p>d</p></li><li value="9">i</ol>': '3. c\n\n4. d\n\n9. i',
    '<ol type="a"><li>x<li>y</ol>': 'a. x\nb. y',
    '<ol style="list-style-type: decimal"><li>x</ol>': '1. x',
    '<ol style="list-style-position:inside"><li>x</ol>': '1. x',
    '<ol style="list-style: upper-alpha"><li>x</ol>': 'A. x',
    '<ol type="i" start="4"><li>x<li>y</ol>': 'iv. x\nv. y',
    '<ol style="list-style-type:upper-roman" start=49><li>x</ol>': 'XLIX. x',
    '<ul style="list-style-type:decimal"><li>x</ul>': '1. x',
    '<ol><li style="list-style-type:lower-alpha">x</ol>': 'a. x',
    '<ol style="list-style:none"><li>x</ol>': '• x',
    '<ol><li><ol><li>x</ol><li>y</ol>': '1.\n  1. x\n2. y',
    '<ol><li><table><tr><td>Iron<td>7</table><li>y</ol>': '1.\nIron | 7\n\n2. y',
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
    '<table><tr><td>Iron<br>Zinc<br>Copper<td>7<br>&nbsp;<br>9</table>': 'Iron; Zinc; Copper | 7; (empty); 9',
    '<table><tr><td>Iron<br>Zinc<td>&nbsp;<br>9</table>': 'Iron; Zinc | (empty); 9',
    '<table><tr><td>Iron<br>Zinc<br>Lead<br>Gold<td>7<br><br><br>9</table>':
        'Iron; Zinc; Lead; Gold | 7; (empty); (empty); 9',
    '<table><tr><td>Iron<br>Zinc<br>Copper<td><div>7</div><div>&nbsp;</div><div>9</div></table>':
        'Iron; Zinc; Copper | 7; (empty); 9',
    '<table><tr><td>Dose:<br>Route:<br>Time:<td>5 mg<br>oral<br>8:00</table>':
        'Dose:; Route:; Time: | 5 mg; oral; 8:00',
    '<table><tr><td rowspan=3>Iron<td>Mon<td>7<tr><td>Tue<td>8</table>': 'Iron | Mon | 7\n(same as above) | Tue | 8',
    '<table><tr><td>Iron<br>Zinc<td>7<br>9<td></table>': 'Iron; Zinc | 7; 9 | ',
    '<table><tr><td>7<br></td><td>mg</table>': '7 | mg',
    '<table><tr><td>One<br>&nbsp;<br>two<tr><td><tr><td>three</table>': 'One\n\ntwo\n\nthree',
    // A cell over two columns and two rows keeps both free in the next row
    '<table><tr><td colspan=2 rowspan=2>Iron<td>7<tr><td>8<tr><td>Zinc<td>x<td>9</table>':
        'Iron |  | 7\n(same as above) |  | 8\nZinc | x | 9',
    '<table><tr><td>a<td colspan=3 rowspan=2>b<td>c<tr><td>d<td>e</table>':
        'a | b |  |  | c\nd | (same as above) |  |  | e',
    '<table><thead><tr><td rowspan=9>a<td>b<tbody><tr><td>c<td>d</table>': 'a | b\nc | d',
    '<table><tr><td rowspan=2>Iron<td>7<tr style="display:none"><tr><td>8</table>': 'Iron | 7\n(same as above) | 8',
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
    '<s style="text-decoration:none">a</s> <del style="text-decoration: none">b</del>': 'a b',
    '<s>a <s>b</s> c</s> d': '[crossed out: a b c] d',
  });

  shows(
    'whether it is crossed out there too is said not to be sure',
    {'<s>5 mg <span style="display:inline-block">10 mg</span></s>': '[crossed out: 5 mg 10 mg]'},
    also: [layoutSaid],
  );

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
    '10<span style="vertical-align: sub">3</span>': '10_3',
    '10<span style="vertical-align: baseline">3</span>': '103',
    '10<sup style="vertical-align: baseline">3</sup>': '103',
    '<p style="vertical-align: super">3</p>': '3',
  });

  // Only a picture of it could tell a number raised from one that's moved a little
  shows(
    'moved up or down by some other way',
    {
      for (final how in [
        ...[
          'vertical-align:top;font-size:60%',
          'vertical-align:bottom',
          'vertical-align:text-top',
          'vertical-align:5px',
        ],
        ...[
          'vertical-align:30%',
          'font-variant-position:super',
          'position:relative;top:-4px',
          'position:relative;bottom:.4em',
        ],
      ])
        '10<span style="$how">3</span>': '103',
      '10<small style="vertical-align:top">3</small>': '103',
      for (final how in ['vertical-align:-1px', 'vertical-align:1px', 'position:relative;top:1px'])
        '10<span style="$how">0</span> mg': '100 mg',
      '10<sup style="position:relative;top:1px">3</sup>': '10^3',
      '<ruby>10<rt>3</rt></ruby>': '10^3',
      '<div style="position:relative; top:4px">3</div>': '3',
    },
    also: [layoutSaid],
  );

  shows('pictures and forms', {
    'a<img src="http://x.test/1.png" onerror="x()">b': 'a [Picture] b',
    'a <img alt="An ECG &amp; more" src=x>': 'a [Picture: An ECG & more]',
    'a <svg><title>t</title><path d="M0"/></svg>': 'a [Picture]',
    '<input type=checkbox checked> Falls<br><input type="radio"> Smokes': '[checked] Falls\n[not checked] Smokes',
    'Weight <input value="70 kg"><input type=hidden value=x>': 'Weight 70 kg',
    '<select><option>No<option>Yes</select>': '[checked] No\n[not checked] Yes', // as a browser shows it
    '<select multiple><option>No</select>': '[not checked] No',
    '<select size=4><option>Falls<option>Smokes</select>': '[not checked] Falls\n[not checked] Smokes',
    '<select size=4><option>Falls<option selected>Smokes</select>': '[not checked] Falls\n[checked] Smokes',
    '<select size=1><option disabled>Choose<option>No</select>': '[not checked] Choose\n[checked] No',
    '<select><option disabled>No</select>': '[not checked] No',
    'a<object></object><div>c</div>d': 'a [Something that only the original shows]\nc\nd',
    '<select><option>No<option selected>Yes</select>': '[not checked] No\n[checked] Yes',
    'a<iframe src="http://x.test"></iframe>': 'a [Something that only the original shows]',
  });

  shows(
    'words in a tag that is none of text, lists or tables',
    {
      'a <svg><title>t</title><path d="M0"/><text>V1</text></svg>': 'a [Picture] V1',
      'Pain <meter value=7 max=10></meter> <progress value=0.5></progress>': 'Pain 7 of 10 0.5',
      '5<button>10</button>20': '5 10 20',
      'a<object>b</object><div>c</div>d': 'a [Something that only the original shows] b\nc\nd',
      '<details><summary>Falls</summary>none</details>': 'Falls\nnone',
      '5<q>0</q>': '50',
      '5<x:y></x:y>0': '50',
      '<o:p>a</o:p>': 'a',
      '<noscript>a</noscript>': 'a',
      '<bdo dir=rtl>12</bdo>': '12',
      '<p dir=RTL>5 - 10 mg</p>': '5 - 10 mg',
      '<html dir=rtl>5 - 10 mg': '5 - 10 mg',
      'a<script>if(a<b)x("<p>")</script>b': 'ab', // it can write anything
    },
    also: [layoutSaid],
  );

  shows('left out', {
    '<html><head><title>T</title><style>p{color:red}</style><meta x></head><body>ab': 'ab',
    'a<!-- b > <p>c</p> -->d<!-->e<!--->f<!DOCTYPE x><?xml a?>g': 'adefg',
    'a<div hidden></div>b': 'ab',
    'a<o:p></o:p>b': 'ab',
  });

  shows(
    'hidden, which is said once',
    {
      '<p hidden>x<p>a': 'a',
      '<div style="visibility:hidden">x<b style="visibility:visible">a</b></div>': 'a',
      '<table><tr><td>a<td style="display:none">x<td>b</table>': 'a | b',
      '<div style="display:none">x<div>y</div></div>a<template>z</template>b': 'a b',
      '<div style="display:none !important;display:block">x</div>a': 'a',
      '<select><option hidden>Choose<option>No</select>': '[not checked] No', // the one a browser has chosen
    },
    also: [hiddenSaid],
  );

  shows(
    'hidden between digits that may be one number',
    {'1<span hidden>x</span>0<i style="display : none">y</i>': '1 0'},
    also: [hiddenSaid, layoutSaid],
  );

  group('a style of the whole file that can change what the words mean is said to be there:', () {
    for (final style in [
      '.a{display:grid}',
      'div{display:flex}',
      'div{column-count:2}',
      '.a{display:table-cell}',
      'p{margin-left:-900px}',
      'p{font-size:1px}',
      'p{color:transparent}',
      'p{color:rgba(0, 0, 0, 0)}',
      'p{background:url(x.png)}',
      '.a{white-space:pre}',
      'td{height:9px}',
      'p{max-height:9px}',
      'p{overflow:hidden}',
      'p{margin-left:36pt;text-indent:-18pt}',
      '@font-face{font-family:Calibri}',
      '@page{margin:1in}',
      // What would be hidden behind such a one
      'p{mso-x:"}";color:red}',
      'p{font-family:/*"a"*/Symbol}',
      'p{mso-x:a .b{display:none}',
      'p{mso-x:/*"a"}*/;display:none} q{color:red}',
      'p{font-family:/*"a"}*/;display:none} q{color:red}',
      'p{background:(};a:b);display:none} q{color:red}',
      'p{anything:else}',
      '@import url(x);',
      '@import url(x); p{color:red}',
      '@media print{p{color:red}}',
      'p{color:red; .a{color:red;display:none}}',
      '[a="{"]{display:none}',
      '.a{font-family:"}"}.a{color:red}',
      '.a{font-family:"/*";display:none;color:"*/"}',
      '.a{d\\isplay:none}',
      'color:red',
      '.a{text-decoration:line-through}',
      '.a{display:none}',
      '.a { visibility : hidden }',
      '.a:before{content:"not "}',
      '.a{float:right}',
      '.a{position:absolute}',
      '.a{vertical-align:super}',
      '.a{opacity:0}',
      '.a{font-size:0}',
      '.a{font-family:Wingdings}',
      '.a{list-style-type:upper-roman}',
    ]) {
      test(style, () => expect(textOfHtml('<style>$style</style>a')!.said, [layoutSaid]));
    }
    test('linked', () => expect(textOfHtml('<link rel="StyleSheet" href="x">a')!.said, [layoutSaid]));
    test('one that only colours, or gives the blocks their edges, is not', () {
      const style =
          '<!-- p, .a > b {color:RED;font-size:0.9em;margin:0} td:first-child{border:1px solid;padding:4px;} --> p{}'
          'ul{list-style:none} li{list-style-type:disc;mso-style-name:"a b"} p{word-break:break-all;text-indent:1em;'
          'min-height:1em;page-break-after:auto;text-decoration:none;outline:0;overflow:auto} input[type="text"]{cursor:text}';
      expect(textOfHtml('<style>$style</style>a <b>b</b> 1<sup>2</sup>')!.said, isEmpty);
    });
  });

  shows(
    'where a value may not stand by its name',
    {
      '<table><tr><td>Iron<br>Zinc<td>7</table>': 'Iron; Zinc | 7',
      '<table><tr><td>Iron<br>Zinc<br>Copper<td>7<br>9</table>': 'Iron; Zinc; Copper | 7; 9',
      // (a browser gives the one without anything in it no height)
      '<table><tr><td>Iron<br>Zinc<br>Copper<td><div>7</div><div></div><div>9</div></table>':
          'Iron; Zinc; Copper | 7; 9',
      '<table><tr><td>Plan<td>Rest.<br>Drink<br>Sleep</table>': 'Plan | Rest.; Drink; Sleep',
      // Lines of a cell beside more than one row
      '<tr><td>Iron<td rowspan=2>7<br>9<tr><td>Zinc': 'Iron | 7; 9\nZinc | (same as above)',
      '<tr><td>Iron<td rowspan=3>7<br><br>9<tr><td>Zinc<tr><td>Lead':
          'Iron | 7; (empty); 9\nZinc | (same as above)\nLead | (same as above)',
      '<tr><td>Iron<td rowspan=2><div>7</div><div>9</div><tr><td>Zinc': 'Iron | 7; 9\nZinc | (same as above)',
      '<tr><td rowspan=2>7<br>9<tr><td>Iron': '7\n9\n(same as above) | Iron',
      '<tr><td>Iron | Zinc<td>7': 'Iron | Zinc | 7',
      '<tr><td>Iron<td>7<tr><td colspan=2>Zinc | 9': 'Iron | 7\nZinc | 9',
      '<table><tr><td>Iron<br>Zinc<br>Copper<td><table><tr><td>7<tr><td><tr><td>9</table></table>':
          '[Column 1]\nIron\nZinc\nCopper\n[Column 2]\n7\n(empty)\n9',
      '<table><tr><td>Iron<br>Zinc<br>Copper<td><table><tr><td>7<td>mg<tr><td><td><tr><td>9<td>mg</table></table>':
          '[Column 1]\nIron\nZinc\nCopper\n[Column 2]\n7 | mg\n(empty)\n9 | mg',
      '<table><tr><td>Iron<td><td><table><tr><td>7<td>mg</table></table>':
          '[Column 1]\nIron\n[Column 2: empty]\n[Column 3]\n7 | mg',
      '<table><tr><td rowspan=2>Iron<td>7<tr><td><table><tr><td>8<td>mg</table><td>x</table>':
          'Iron | 7\n[Column 1] (same as above)\n[Column 2]\n8 | mg\n[Column 3]\nx',
      '<table><tr><td>a<td rowspan=2>b<tr><td colspan=2>c<td>d</table>': 'a | b\nc |  | d',
      // Next to each other in the original
      for (final how in ['display:grid;grid-template-columns:1fr 1fr', 'display:flex', 'column-count:2'])
        '<div style="$how"><div>Iron</div><div>Zinc</div><div>7</div><div>9</div></div>': 'Iron\nZinc\n7\n9',
      '<div style="display:table-cell">Iron</div><div style="display:table-cell"></div><div style="display:table-cell">7</div>':
          'Iron\n7',
      '<div style="display:inline-block">Iron<br>Zinc</div><div style="display:inline-block">7<br>9</div>':
          'Iron\nZinc\n7\n9',
      '<table align=left><tr><td>Iron<tr><td>Zinc</table><table><tr><td>7<tr><td>9</table>': 'Iron\nZinc\n\n7\n9',
      '<table><tr><td>Iron<td style="position:absolute"><td>7</table>': 'Iron |  | 7',
      '<table><tr><td style="display:block">Iron<td>7</table>': 'Iron | 7',
      // Cut off where it doesn't fit, whichever of them says so
      for (final (around, its) in [
        ('white-space:nowrap', 'overflow:hidden'),
        ('overflow:hidden', 'white-space:nowrap'),
        ('width:2px', 'overflow:hidden'),
        ('overflow:hidden', 'margin-left:900px'),
      ])
        '<div style="$around"><p style="$its">7 mg</p></div>': '7 mg',
      '<div style="overflow:hidden"><nobr>7 mg</nobr></div>': '7 mg',
      '<pre style="overflow:hidden">7 mg</pre>': '7 mg',
      '<p style="font-family:/*&quot;a&quot;*/Symbol">7 mg</p>': '7 mg',
      '<td nowrap style="overflow:hidden">7 mg': '7 mg',
      for (final sheet in ['white-space:nowrap', 'width:1px', 'text-indent:900px'])
        '<p style="overflow:hidden">7 mg</p><style>p{$sheet}</style>': '7 mg',
      '<table><col style="visibility:collapse"><tr><td>Iron<td>7</table>': 'Iron | 7',
      '<input style="float:right" value=7>Iron': '7 Iron',
      for (final how in ['float:right', 'position:relative;left:60px']) ...{
        '<p>Falls: <span style="$how"><input type=radio checked></span>No <input type=radio> Yes</p>':
            'Falls: [checked] No [not checked] Yes',
        '<p>Falls: <input type=checkbox style="$how">No</p>': 'Falls: [not checked] No',
        '<div style="$how"><select><option></select></div>a': '[checked]\na',
      },
      '<div style="float:right">7</div>Iron': '7\nIron',
      '<div style="position:absolute;top:9px">7</div>Iron': '7\nIron',
      '<span style="opacity: 0">7</span>': '7',
      '<span style="font-size:0px">7</span>': '7',
      '<font face="Arial, Symbol">m</font>': 'm', // whichever of them is there
      for (final how in [
        ...[
          'height:15pt',
          'max-height:15pt',
          'overflow:hidden;width:0',
          'overflow:hidden;max-width:1px',
          'overflow:clip',
        ],
        ...[
          'overflow:hidden;white-space:nowrap',
          'overflow:hidden;white-space:pre',
          'overflow:hidden;text-indent:100%',
        ],
        ...['text-indent:-18pt', 'margin-left:9pt;text-indent:-18pt', 'margin-left:9in;text-indent:-9in'],
        ...['margin-left:36pt;margin:0;text-indent:-18pt', 'letter-spacing:2px', 'direction:rtl', 'cursor:url(x)'],
        ...[
          'mso-x:&quot;a',
          'mso-x:(a',
          'mso-x:a]',
          r'mso-x:\61',
          'mso-x:&quot;a;color:red&quot;;color:red',
          'tab-stops:9pt',
        ],
        ...['text-decoration-thickness:0', '-webkit-text-stroke-width:9px', 'border-image:url(x)'],
        ...['font-size:1px', 'font:1px Arial', 'line-height:0', 'color:transparent', 'opacity:.1', 'width:calc(1px)'],
        ...[
          'margin-left:-99px',
          'text-decoration:var(--x)',
          'color',
          'foo:bar',
          'letter-spacing:5px',
          'list-style:url(x)',
        ],
      ])
        '<p style="$how">7 mg</p>': '7 mg',
      'a <!x 5 mg>b': 'a b',
      'a <?x 5 mg>b': 'a b',
    },
    also: [layoutSaid],
  );

  const columns = 'Test      Mon   Tue\nIron            7';
  shows(
    'several spaces in a row, which may be columns: all of them, and that they may not stand so',
    {
      '<pre>$columns</pre>': columns,
      '<div style="white-space:pre-wrap">$columns</div>': columns,
      '<textarea>$columns</textarea>': columns,
      '<pre>Test\tMon\tTue\nIron\t\t7</pre>': 'Test    Mon    Tue\nIron        7',
      'Test&nbsp;&nbsp;Mon<br>Iron${'&nbsp;' * 50}7': 'Test  Mon\nIron${' ' * 50}7',
      'Iron<span>&nbsp; </span><b>&nbsp;</b>7': 'Iron  7',
    },
    also: [layoutSaid],
  );

  shows(
    'digits that meet where a style may hold them apart',
    {
      '<style>.v{padding:0 4px}</style>BP <span class=v>120</span><span class=v>80</span>': 'BP 12080',
      '<style>.v{margin-left:1em}</style>5<span class=v>10</span>': '510',
      '1<b>2</b>0<style>b{border-left:1px solid}</style>': '120',
      '<style>.v{padding:4px}</style>5<span class=v>.10</span>': '5.10',
      '<style>.e{vertical-align:top;font-size:60%}</style>5 x 10<span class=e>-3</span>': '5 x 10-3',
      for (final sign in ['-', '−', '–', '<', '>', '≤', '≥', '±', '+'])
        '<style>.v{padding:0 9px}</style><span class=v>140</span><span class=v>${sign == '<' ? '&lt;' : sign}5</span>':
            '140${sign}5',
      '5<span style="letter-spacing:9px">-10</span>': '5-10',
      '5<span style="border-left:1px solid">-10</span>': '5 -10',
      '<style>.v{min-width:9em}</style>5<span class=v>10</span>': '510',
      '<style>.v{padding:4px}</style><span class=v>5</span>10': '510',
      '5<img style="visibility:hidden" width=40>10': '510',
      '5<span style="visibility:hidden">&nbsp;&nbsp;</span>10': '5 10',
      '5<span style="display:none">&nbsp;</span>10': '510',
      '5<span style="letter-spacing:9px">10</span>': '510',
      '5<u hidden></u>0': '50',
      '5<span style="display:inline-block;width:9px"></span>10': '5 10',
      '5<br style="display:none">10': '5\n10',
      for (final how in ['position:relative;left:20px', 'border:1px solid', 'margin-left: 1px', 'display:inline-block'])
        '5<span style="$how">10</span>': '5 10',
      '<span style="padding:0 2px">5</span><span>10</span>': '5 10',
    },
    also: [layoutSaid],
  );

  shows('and those with a space between them', {
    '<style>.v{padding:0 4px}</style><b class=v>120</b> <b class=v>80 </b><i>5</i> a<b>b</b>': '120 80 5 ab',
    '<style>.v{padding:0 4px}</style><b class=v>120</b> -5 <b class=v>10</b><sup>-3</sup> a<b>-5</b>':
        '120 -5 10^-3 a-5',
    '5<span style="color:red">-10</span>': '5-10',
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

  shows('letters that a font draws as others', {
    '<font face="Symbol">&#179; &#163; m &#177; &#180; &#176; - a b w 12</font>': '≥ ≤ µ ± × ° − α β ω 12',
    '<span style="font-family:Symbol">&#xF0B3;</span>5': '≥5',
    '<span style="font: 10pt Symbol">m</span>g': 'µg',
    '<span style="font-family:Symbol">m<span style="font-family:Arial">m</span></span>': 'µm',
    '<p><span style="font-family:Symbol">·<span style="font:7pt Times">&nbsp; </span></span>Rest': '• Rest',
    '<span style="font-family:Symbol;font:700 10pt Arial">m</span>': 'm', // the later one counts
    '<font face=Symbol style="font-family:Arial">m</font>': 'm', // and a style before all else
    '<font face="Wingdings">&sect;</font> Rest, &#xF0B7; drink': '• Rest, • drink',
    for (final font in ['Segoe UI Symbol', 'Noto Sans Symbols', 'Wingdings Plain'])
      '<span style="font-family:\'$font\'">5 mg</span>': '5 mg',
    for (final font in ['SymbolMT', '&quot;Symbol&quot;, serif', "'standard  symbols'", 'Symbol !important'])
      '<span style="font-family:$font">m</span>g': 'µg',
    '<span style="font-family:Symbol">≥</span>5 <font face=Wingdings>→</font>': '≥5 →', // they're what they look like
    '<span style="font-family:Symbol"><b style="font-family:inherit">m</b></span>g': 'µg',
  });
  shows(
    'and those that could be anything',
    {
      '<font face=Wingdings>&#252;</font> Falls': '[sign] Falls',
      '<font face=Symbol>A</font>5': '[sign]5',
      '<font face=Symbol>5 mg</font>': '5 µγ', // words that never were meant to be signs
      '<font face=Symbol>m</font><span style="font-family:Symbol">g</span>': 'µγ',
      '<font face=Symbol>a&#173;b</font>': 'α[sign]β', // no soft hyphen there
      '<font face="Wingdings 2">&#173;</font>5': '[sign]5',
      'dose &#xF0B3;5 \uE001': 'dose [sign]5 [sign]',
    },
    also: [lettersSaid],
  );

  test('a mark that turned the text round is left out, and that it may have read otherwise is said', () {
    for (final mark in ['&#x202D;', '\u202e']) {
      expect(
        [said('a $mark 1.2'), textOfHtml('a $mark 1.2')!.said],
        [
          'a 1.2',
          [lettersSaid],
        ],
      );
    }
    expect([said('5\u200e0 &lrm;a'), textOfHtml('5\u200e0 &lrm;a')!.said], ['50 a', isEmpty]);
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
      final xml = of([...ascii.encode('<?xml version="1.0" encoding="iso-8859-15"?>'), 0xA4])!;
      expect([xml.text, xml.said], ['€', isEmpty]);
      final both = of([...ascii.encode('<meta charset=koi8-r>'), ...utf8.encode('5 µg')])!;
      expect(
        [both.text, both.said],
        [
          '5 µg',
          [lettersSaid],
        ],
      );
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
          'Take 5 µg',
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
    quick('comments that end in two ways', '${many('<!---->x')}<!-- --!>a', endsWith('a'));
    quick('quotes of two kinds', "${many('<a b="" >x')}<a b=''>a", endsWith('a'));
    quick('cells with empty lines', '<table><tr><td>a<td>${many('<br>')}a', startsWith('a | (empty); (empty)'));
    quick('a letter a picture', '<font face=Wingdings>${many('a')}</font>b');
    quick('scripts that never end', many('<script>', 'a'), equals('a'));
    quick('signs that are none', many('&#'), startsWith('&#&#'));
    quick('a sign of many letters', '&${many('a')}');
    quick('one word', many('a'));
    quick('one number', '&#${many('1')};a');
    quick('crossed out a letter at a time', many('<s>a</s>b'));
    quick('cells', '<table>${many('<td>')}a', endsWith('a'));
    quick('cells of one line, then of two', '${'<td>a' * 200000}${'<td>a<br>b' * 100000}', endsWith('| a; b'));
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
      ('a font', 'font-family:${many('a')}'),
      ('quotes', 'font-family:${many("'a'")}'),
    ]) {
      quick('a style of $what', '<p style="$style">a', equals('a'));
    }
    quick('a style of the whole file with many rules', '<style>${many('p{color:red}')}</style>a', equals('a'));
    quick('a rule for a great many', '<style>${many('"a" ')}{color:red}</style>a', equals('a'));
    quick('many styles of the whole file', many('<style>/*a*/</style>', 'a'), equals('a'));
    quick('many tags with styles', many('<i style="margin:1px 1px;font:9px x">1</i>'));
    quick('half tags', many('<'), startsWith('<<'));

    test('no line is longer than a page can draw at once, and no number is torn', () {
      final lines = said('${'1234567890 ' * 1000}${'x' * 5000}')!.split('\n');
      expect(lines.every((line) => line.length <= 1100), isTrue);
      expect(lines.join(' ').split(' ').take(1000), everyElement('1234567890'));
    });
  });
}
