import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/lucide.dart';
import 'package:sanguity_app/screens/page.dart' show Heading;
import 'package:sanguity_app/screens/whole.dart';
import 'package:sanguity_app/serif.dart';

import 'small_phone.dart';

/// Between 1 and 21, as WCAG counts it. A colour that lets something through is seen on the [ground] it's over.
double contrast(Color one, Color ground, {Color? over}) {
  final under = over == null ? ground : Color.alphaBlend(ground, over);
  final a = Color.alphaBlend(one, under).computeLuminance(), b = under.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

/// The letters a font's file has, by its own table of them (cmap, of the 4th form).
Set<int> _lettersOf(String path) {
  final file = ByteData.sublistView(File(path).readAsBytesSync());
  final tables = file.getUint16(4);
  final at = [
    for (var i = 0; i < tables; i++)
      if (file.getUint32(12 + 16 * i) == 0x636d6170) file.getUint32(12 + 16 * i + 8), // "cmap"
  ].single;
  final its = [for (var i = 0; i < file.getUint16(at + 2); i++) at + file.getUint32(at + 4 + 8 * i + 4)]
      .firstWhere((sub) => file.getUint16(sub) == 4);
  final wide = file.getUint16(its + 6), ends = its + 14, starts = ends + wide + 2, moves = starts + wide;
  return {
    for (var i = 0; i < wide; i += 2)
      for (var one = file.getUint16(starts + i); one <= file.getUint16(ends + i) && one != 0xffff; one++)
        if (switch (file.getUint16(moves + wide + i)) {
              0 => (one + file.getUint16(moves + i)) & 0xffff,
              final far => file.getUint16(moves + wide + i + far + 2 * (one - file.getUint16(starts + i))),
            } !=
            0)
          one,
  };
}

void main() {
  for (final look in [Look.light, Look.dark]) {
    final tone = look.brightness.name;
    final grounds = {'page': look.page, 'surface': look.surface, 'raised': look.raised, 'selected': look.selected};
    final text = {
      'ink': look.ink,
      'ink2': look.ink2,
      'muted': look.muted,
      'crit': look.crit,
      'good': look.good,
      'warn': look.warn,
    };
    final marks = {
      'field': look.field,
      'fill': look.fill,
      'brand': look.brand,
      'lab': look.lab,
      'visit': look.visit,
      'message': look.message,
      'document': look.document,
      'imaging': look.imaging,
    };

    test('$tone: every colour there is has its part in what is measured here', () {
      final there = [
        for (final line in RegExp(
          r'^  final Color (.+);',
          multiLine: true,
        ).allMatches(File('lib/look.dart').readAsStringSync()))
          ...line[1]!.split(', '),
      ];
      const onTheirOwn = ['onFill', 'warnGround', 'range', 'hero', 'heroDeep'],
          neverAlone = ['grid', 'ring', 'axis', 'scrim'];
      expect(there, unorderedEquals([...grounds.keys, ...text.keys, ...marks.keys, ...onTheirOwn, ...neverAlone]));
    });

    test('$tone: text is 4.5:1 or more and a mark 3:1 on every ground, but for the pairs lib/look.dart rules out', () {
      final faint = [
        for (final (all, least) in [(text, 4.5), (marks, 3.0)])
          for (final MapEntry(key: what, value: colour) in all.entries)
            for (final MapEntry(key: ground, value: under) in grounds.entries)
              if (contrast(colour, under) < least) '$what on $ground',
      ];
      expect(faint, switch (look.brightness) {
        Brightness.light => ['imaging on page', 'imaging on selected'],
        Brightness.dark => <String>[],
      });
    });

    test('$tone: what stands on a colour, or on a tint over a ground, can be read', () {
      for (final (what, colour, under) in [
        ('onFill on fill', look.onFill, look.fill),
        ('onFill on crit', look.onFill, look.crit),
        ('onHero on hero', Look.onHero, look.hero),
        ('onHero on heroDeep', Look.onHero, look.heroDeep),
        for (final (index, one) in look.people.indexed) ('onBrand on the colour $index', Look.onBrand, one),
      ]) {
        expect(contrast(colour, under), greaterThanOrEqualTo(4.5), reason: what);
      }
      final faint = [
        for (final (what, colour) in [('ink', look.ink), ('ink2', look.ink2), ('warn', look.warn)])
          for (final MapEntry(key: ground, value: under) in grounds.entries)
            if (contrast(colour, look.warnGround, over: under) < 4.5) '$what on warnGround on $ground',
      ];
      expect(faint, look.brightness == Brightness.light ? ['warn on warnGround on selected'] : isEmpty);
      expect(contrast(look.lab, look.range, over: look.surface), greaterThanOrEqualTo(3), reason: 'lab on its range');
      expect(contrast(look.ink2, look.range, over: look.surface), greaterThanOrEqualTo(4.5), reason: "a range's words");
    });

    test("$tone: so do the pairs Flutter's own parts are made of", () {
      final its = look.theme.colorScheme;
      final surfaces = [
        its.surface,
        its.surfaceDim,
        its.surfaceBright,
        its.surfaceContainerLowest,
        its.surfaceContainerLow,
        its.surfaceContainer,
        its.surfaceContainerHigh,
        its.surfaceContainerHighest,
      ];
      for (final (index, (one, under)) in [
        (its.onPrimary, its.primary),
        (its.onPrimaryContainer, its.primaryContainer),
        (its.onSecondary, its.secondary),
        (its.onSecondaryContainer, its.secondaryContainer),
        (its.onTertiary, its.tertiary),
        (its.onTertiaryContainer, its.tertiaryContainer),
        (its.onError, its.error),
        (its.onErrorContainer, its.errorContainer),
        (its.onInverseSurface, its.inverseSurface),
        for (final under in surfaces) ...[
          (its.onSurface, under),
          (its.onSurfaceVariant, under),
          (its.primary, under),
          (its.error, under),
        ],
      ].indexed) {
        expect(contrast(one, under), greaterThanOrEqualTo(4.5), reason: 'text pair $index');
      }
      for (final under in surfaces) {
        expect(contrast(its.outline, under), greaterThanOrEqualTo(3));
      }
    });

    test("$tone: Flutter's own parts get the look's colours", () {
      final colours = look.theme.colorScheme;
      expect(
        [colours.brightness, colours.primary, colours.surface, colours.onSurface, colours.error, colours.outline],
        [look.brightness, look.fill, look.page, look.ink, look.crit, look.field],
      );
      expect(look.theme.scaffoldBackgroundColor, look.page);
      final bars = look.bars, light = look.brightness == Brightness.light;
      for (final icons in [bars.statusBarIconBrightness, bars.systemNavigationBarIconBrightness]) {
        expect(icons, light ? Brightness.dark : Brightness.light);
      }
    });
  }

  test('a card has a shadow in the light, and none in the dark', () {
    expect([Look.light.shadow, Look.dark.shadow], [hasLength(2), isEmpty]);
  });

  test('no colour, size of text or corner is named anywhere else', () {
    final named = RegExp(r'\bColors?[.(]|CupertinoColors|0x[0-9A-Fa-f]{6}|fontSize|fontFamily|FontWeight|Radius\.');
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('lib/look.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (named.hasMatch(line)) '${file.path}:${index + 1}: ${line.trim()}',
    ];
    expect(found, isEmpty);
    expect(named.allMatches(File('lib/look.dart').readAsStringSync()), isNotEmpty); // (it finds them where they are)
  });

  test("no icon of Flutter's own, which are another set", () {
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      expect(file.readAsStringSync(), isNot(matches(RegExp(r'\bIcons\.'))), reason: file.path);
    }
  });

  group('the icons', () {
    test("are the ones in Lucide's file, all of them", () {
      final there = RegExp('<symbol id="([^"]+)"')
          .allMatches(File('assets/icons/lucide.svg').readAsStringSync())
          .map((it) {
            final [first, ...rest] = it[1]!.split('-');
            return first + rest.map((part) => part[0].toUpperCase() + part.substring(1)).join();
          });
      expect(Lucide.values.map((icon) => icon.name), there);
    });

    for (final icon in Lucide.values) {
      test('${icon.name} is drawn, inside its square', () {
        final drawn = pathOf(icon).getBounds();
        expect(drawn.longestSide, greaterThan(10));
        expect(const Rect.fromLTRB(1, 1, 23, 23).expandToInclude(drawn), const Rect.fromLTRB(1, 1, 23, 23));
      });
    }

    testWidgets('one has the size and the colour of the icons around it, and its own if it has one', (tester) async {
      await tester.pumpWidget(
        alone(
          const Row(
            children: [
              LucideIcon(Lucide.pill),
              LucideIcon(Lucide.pill, color: Color(0xFF123456)),
            ],
          ),
        ),
      );
      final icons = find.byType(LucideIcon);
      expect(tester.getSize(icons.first), const Size.square(Look.icon));
      expect(icons.first, paints..path(color: Look.light.ink, style: PaintingStyle.stroke));
      expect(icons.last, paints..path(color: const Color(0xFF123456)));
    });
  });

  group('the letters', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(realLetters);

    double wide(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      addTearDown(painter.dispose);
      return painter.width;
    }

    final styles = Look.light.theme.textTheme, body = styles.bodyMedium!;

    test("are Inter's, in every weight", () {
      final other = wide('Hemoglobin', const TextStyle(fontSize: 16));
      final weights = [
        for (final weight in [FontWeight.w400, FontWeight.w500, FontWeight.w600, FontWeight.w700])
          wide('Hemoglobin', body.copyWith(fontWeight: weight)),
      ];
      expect(weights, isNot(contains(other)));
      expect(weights.toSet(), hasLength(4));
      expect(weights, [...weights]..sort());
    });

    group('of a large heading', () {
      const serif = 'SourceSerif4';

      /// The heading [said], with text at [scale], on a phone of 360.
      Future<TextStyle> heading(WidgetTester tester, String said, {double scale = 1}) async {
        smallPhone(tester, text: scale);
        await tester.pumpWidget(alone(Scaffold(body: Heading(said))));
        return tester.widget<Whole>(find.byType(Whole)).style!;
      }

      testWidgets('are Source Serif, 34 high and semibold; those of a small one Inter, 19', (tester) async {
        final large = await heading(tester, 'Good morning');
        expect([large.fontFamily, large.fontSize, large.fontWeight], [serif, 34, FontWeight.w600]);
        final plain = large.copyWith(fontFamily: 'Inter', letterSpacing: 0);
        expect(wide('Good morning', large.copyWith(letterSpacing: 0)), isNot(wide('Good morning', plain)));
        final its = {
          for (final weight in [FontWeight.w400, FontWeight.w600, FontWeight.w700])
            wide('Good morning', large.copyWith(fontWeight: weight)),
        };
        expect(its, hasLength(3));

        await tester.pumpWidget(alone(const Scaffold(body: Heading('Days', small: true))));
        final small = tester.widget<Whole>(find.byType(Whole)).style!;
        expect([small.fontFamily, small.fontSize, small.fontWeight], ['Inter', 19, const FontWeight(650)]);
      });

      testWidgets('have the accents of names, one letter or two', (tester) async {
        for (final name in [
          'Zoë',
          'Łukasz',
          'Đặng Thị Huyền',
          'Ștefan',
          'Šárka',
          'José',
          'Zoe\u0308',
          'Nguye\u0302\u0303n',
        ]) {
          final style = await heading(tester, name);
          expect(style.fontFamily, serif, reason: name);
          // Nothing of it is taken from the fonts it falls back to
          expect(wide(name, style), wide(name, style.copyWith(fontFamilyFallback: const [])), reason: name);
        }
      });

      testWidgets('a name with one that Source Serif lacks is in Inter as a whole', (tester) async {
        for (final name in ['Good morning, Ŧomas', 'Əmin Ɓala', 'Иван', 'Zoë and 美咲', 'β2-Microglobulin']) {
          final style = await heading(tester, name);
          expect([style.fontFamily, style.fontWeight], ['Inter', const FontWeight(650)], reason: name);
        }
      });

      testWidgets('signs alone never take the heading out of Source Serif', (tester) async {
        expect((await heading(tester, 'Vitamin D3 → 25\u00a0mg/\u2060dL ☀')).fontFamily, serif);
      });

      test('are those the file has', () {
        final has = _lettersOf('assets/fonts/$serif.ttf');
        final said = RegExp('^[$serifLetters]\$', unicode: true);
        final wrong = [
          for (var one = 0x20; one < 0x2300; one++)
            if (said.hasMatch(String.fromCharCode(one)) != has.contains(one)) one.toRadixString(16),
        ];
        expect(wrong, isEmpty);
      });

      for (final said in ['Medications', 'Fictionalhemoglobin antibodies, total', 'Good morning, Bartholomew']) {
        testWidgets('are whole with text at 200%: $said', (tester) async {
          final style = await heading(tester, said, scale: 2);
          expect(torn(tester), isEmpty);
          final its = tester.renderObject<RenderParagraph>(find.byType(RichText));
          expect([its.didExceedMaxLines, tester.takeException()], [false, null]);
          expect(tester.getRect(find.byType(RichText)).right, lessThanOrEqualTo(360));
          expect(style.fontSize!, greaterThanOrEqualTo(19)); // never smaller than the headings below it
        });
      }
    });

    test("a value's figures are all as wide", () {
      Set<double> widths(TextStyle style) => {for (var i = 0; i < 10; i++) wide('$i' * 10, style)};
      expect(widths(Look.light.value), hasLength(1));
      expect(widths(body).length, greaterThan(1)); // not by themselves
    });

    test('the second file has the letters the first one lacks', () {
      const one = TextStyle(fontFamily: 'Inter', fontSize: 16), two = TextStyle(fontFamily: 'InterExt', fontSize: 16);
      expect(wide('őșž', body), wide('őșž', two));
      expect(wide('őșž', body), isNot(wide('őșž', one)));
    });
  });
}
