import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/icon.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/lucide.dart';

import 'small_phone.dart';

/// Between 1 and 21, as WCAG counts it. A colour that lets something through is seen on the [ground] it's over.
double contrast(Color one, Color ground, {Color? over}) {
  final under = over == null ? ground : Color.alphaBlend(ground, over);
  final a = Color.alphaBlend(one, under).computeLuminance(), b = under.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

void main() {
  for (final look in [Look.light, Look.dark]) {
    final tone = look.brightness.name;
    final grounds = {'page': look.page, 'surface': look.surface, 'raised': look.raised};

    test('$tone: text is 4.5:1 or more on all it stands on', () {
      final all = {...grounds, 'selected': look.selected};
      for (final (what, colour, on) in [
        ('ink', look.ink, all),
        ('ink2', look.ink2, all),
        ('muted', look.muted, grounds),
        ('crit', look.crit, all),
        ('good', look.good, all),
        ('warn', look.warn, all),
        ('onFill', look.onFill, {'fill': look.fill}),
        ('onFill', look.onFill, {'crit': look.crit}),
        ('onBrand', Look.onBrand, {'brand': look.brand}),
      ]) {
        for (final MapEntry(key: ground, value: under) in on.entries) {
          expect(contrast(colour, under), greaterThanOrEqualTo(4.5), reason: '$what on $ground');
        }
      }
      for (final under in grounds.values) {
        for (final colour in [look.ink, look.warn]) {
          expect(contrast(colour, look.warnGround, over: under), greaterThanOrEqualTo(4.5));
        }
      }
    });

    test('$tone: edges and marks are 3:1 or more', () {
      for (final MapEntry(key: ground, value: under) in grounds.entries) {
        for (final (what, colour) in [('field', look.field), ('fill', look.fill), ('brand', look.brand)]) {
          expect(contrast(colour, under), greaterThanOrEqualTo(3), reason: '$what on $ground');
        }
      }
      for (final (what, colour) in [
        ('lab', look.lab),
        ('visit', look.visit),
        ('message', look.message),
        ('document', look.document),
        ('imaging', look.imaging),
        ('crit', look.crit),
      ]) {
        expect(contrast(colour, look.surface), greaterThanOrEqualTo(3), reason: '$what on a card');
      }
      expect(contrast(look.lab, look.range, over: look.surface), greaterThanOrEqualTo(3), reason: 'lab on its range');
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
