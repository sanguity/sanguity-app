/// How the app looks, light and dark: the one place that names a colour, a size of text or a corner. The colours are the
/// self-hosted app's warm ones (www/css/tokens.css there). Red is only for what's out of its range, or wrong; burgundy only for
/// the medicine card, a person's first letter and the logo.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'icon.dart';
import 'lucide.dart';
import 'motion.dart';
import 'serif.dart';

class Look {
  const Look._({
    required this.brightness,
    required this.page,
    required this.surface,
    required this.raised,
    required this.selected,
    required this.ink,
    required this.ink2,
    required this.muted,
    required this.grid,
    required this.ring,
    required this.axis,
    required this.field,
    required this.fill,
    required this.onFill,
    required this.crit,
    required this.good,
    required this.warn,
    required this.warnGround,
    required this.lab,
    required this.range,
    required this.visit,
    required this.message,
    required this.document,
    required this.imaging,
    required this.brand,
    required this.people,
    required this.hero,
    required this.heroDeep,
    required this.shadow,
    required this.scrim,
  });

  final Brightness brightness;

  /// Grounds: the page, a card on it, what's over both, and what's chosen.
  final Color page, surface, raised, selected;

  /// Text.
  final Color ink, ink2, muted;

  /// Lines: between rows, around a card, a chart's axis, and the edge of a field or a button.
  final Color grid, ring, axis, field;

  /// A button that's filled, and what's on it.
  final Color fill, onFill;

  /// Out of its range or wrong; in it or done; to be seen to. [warnGround] is not for over [selected].
  final Color crit, good, warn, warnGround;

  /// The kinds of records, and a lab's range. For marks and icons on a card, never for text: [imaging] is too faint on
  /// the other grounds.
  final Color lab, range, visit, message, document, imaging;

  /// The logo's, and what's on it.
  final Color brand;
  static const onBrand = Color(0xFFFFFFFF);

  /// One for each person on the phone, the logo's first, with [onBrand] on it. None says anything of their records.
  final List<Color> people;

  /// The one coloured card, today's medicines: from [hero] at its top right corner to [heroDeep], with [onHero] on it.
  final Color hero, heroDeep;
  static const onHero = Color(0xFFFFFFFF);

  /// On that card too: smaller words, the edge of an empty tick, and lines with what's left of a ring, which say nothing alone.
  static const onHeroSoft = Color(0xD9FFFFFF), heroEdge = Color(0xB3FFFFFF), heroLine = Color(0x2EFFFFFF);

  /// Of a card, which in the dark stands out by its ground alone.
  final List<BoxShadow> shadow;

  /// Over a page that another one slides over.
  static const notDimmed = Color(0x00000000), dimmed = Color(0x14000000);

  /// A document's page, light in the dark too, and what's written in its place until it's there.
  static const paper = Color(0xFFFFFFFF), onPaper = Color(0xFF423C3E);

  /// Behind a sheet or a question.
  final Color scrim;

  static const light = Look._(
    brightness: Brightness.light,
    page: Color(0xFFF6F4F3),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFFFFFFF),
    selected: Color(0xFFEEEAE9),
    ink: Color(0xFF151213),
    ink2: Color(0xFF423C3E),
    muted: Color(0xFF6D6668),
    grid: Color(0xFFEEEAE9),
    ring: Color(0xFFE9E4E3),
    axis: Color(0xFFCDC7C6),
    field: Color(0xFF888183),
    fill: Color(0xFF241F21),
    onFill: Color(0xFFFFFFFF),
    crit: Color(0xFFB3261E),
    good: Color(0xFF1E6B34),
    warn: Color(0xFF8A5A00),
    warnGround: Color(0x148A5A00),
    lab: Color(0xFF2A78D6),
    range: Color(0x1F2A78D6),
    visit: Color(0xFF008300),
    message: Color(0xFF6250D6),
    document: Color(0xFF68686F),
    imaging: Color(0xFFEB6834),
    brand: Color(0xFF8A2438),
    people: [
      Color(0xFF8A2438),
      Color(0xFF1F5FA8),
      Color(0xFF1E6B34),
      Color(0xFF5B47B8),
      Color(0xFF9A4A0B),
      Color(0xFF0F6B73),
    ],
    hero: Color(0xFF8A2438),
    heroDeep: Color(0xFF4A1424),
    shadow: [
      BoxShadow(color: Color(0x0A241116), offset: Offset(0, 1), blurRadius: 1),
      BoxShadow(color: Color(0x12241116), offset: Offset(0, 8), blurRadius: 23),
    ],
    scrim: Color(0x73000000),
  );

  static const dark = Look._(
    brightness: Brightness.dark,
    page: Color(0xFF0D0B0C),
    surface: Color(0xFF181516),
    raised: Color(0xFF201C1D),
    selected: Color(0xFF262122),
    ink: Color(0xFFF2EEEE),
    ink2: Color(0xFFD6CFD0),
    muted: Color(0xFFA59D9F),
    grid: Color(0xFF2A2526),
    ring: Color(0xFF2A2526),
    axis: Color(0xFF3D3739),
    field: Color(0xFF767072),
    fill: Color(0xFFECE8E8),
    onFill: Color(0xFF0D0B0C),
    crit: Color(0xFFF2877C),
    good: Color(0xFF6BC08A),
    warn: Color(0xFFF0C35A),
    warnGround: Color(0x1AF0C35A),
    lab: Color(0xFF5B9BF0),
    range: Color(0x2E3987E5),
    visit: Color(0xFF2F9E44),
    message: Color(0xFF9085E9),
    document: Color(0xFF8B8B93),
    imaging: Color(0xFFD95926),
    brand: Color(0xFFB4485E),
    people: [
      Color(0xFFB4485E),
      Color(0xFF3B74BF),
      Color(0xFF2E7D46),
      Color(0xFF7664CC),
      Color(0xFFB0601F),
      Color(0xFF1F7F89),
    ],
    hero: Color(0xFF7D2236),
    heroDeep: Color(0xFF35101B),
    shadow: [],
    scrim: Color(0x99000000),
  );

  static Look of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// From the screen's edge, and from a card's; between the parts of a page; and how wide a page gets on a big screen.
  static const edge = 16.0, gap = 14.0, widest = 560.0;

  /// Of an icon, and of the round picture beside a name.
  static const icon = 22.0, avatar = 32.0;

  /// Of a card, and of the one with [hero]; of a field or a note; of an icon's ground; of a box within a card.
  static const card = BorderRadius.all(Radius.circular(24)), heroCorner = BorderRadius.all(Radius.circular(30));
  static const corner = BorderRadius.all(Radius.circular(18)), iconCorner = BorderRadius.all(Radius.circular(14));
  static const boxCorner = BorderRadius.all(Radius.circular(8));
  static const _sheetCorner = Radius.circular(32);

  /// A button is round at its ends, and keeps that corner where its words take several lines.
  static const _buttonHeight = 58.0, _buttonCorner = BorderRadius.all(Radius.circular(_buttonHeight / 2));

  /// Of a value's little bar.
  static const stripEnd = Radius.circular(3);

  /// Of the same across a page.
  static const gaugeEnd = Radius.circular(6);

  /// How round a range on a chart is where it ends in there: less where it's small.
  static double bandEnd(Rect band) => math.min(8, band.shortestSide / 4);

  /// With those corners round.
  static RRect bandOf(
    Rect band, {
    required bool topLeft,
    required bool topRight,
    required bool bottomLeft,
    required bool bottomRight,
  }) {
    final end = Radius.circular(bandEnd(band));
    return RRect.fromRectAndCorners(
      band,
      topLeft: topLeft ? end : Radius.zero,
      topRight: topRight ? end : Radius.zero,
      bottomLeft: bottomLeft ? end : Radius.zero,
      bottomRight: bottomRight ? end : Radius.zero,
    );
  }

  /// Words on [paper].
  static TextStyle onPaperOf(BuildContext context) => Theme.of(context).textTheme.bodyMedium!.copyWith(color: onPaper);

  /// How high a line of [style] is, or of a page's plain text, as large as the person has text.
  static double lineOf(BuildContext context, [TextStyle? style]) {
    final text = style ?? Theme.of(context).textTheme.bodyMedium!;
    return MediaQuery.textScalerOf(context).scale(text.fontSize!) * text.height!;
  }

  /// Whether [said] has room on one line, on a page that has [edges] beside it: two at the least, four within a card.
  static bool fits(BuildContext context, String said, TextStyle style, {required int edges}) =>
      _more(context, said, style, edges) <= 1;

  /// How many times as wide as that room it is; 0 where it's shorter by far.
  static double _more(BuildContext context, String said, TextStyle style, int edges, {double beside = 0}) {
    final scaler = MediaQuery.textScalerOf(context);
    final room = math.min(MediaQuery.sizeOf(context).width, widest) - edges * edge - beside;
    if (said.length * scaler.scale(style.fontSize!) < room) return 0; // no letter is wider than it's high
    final line = TextPainter(
      text: TextSpan(text: said, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    final its = line.width;
    line.dispose();
    return its / room;
  }

  /// A page's heading. It's smaller where a word of [said] is wider than the page, and would be torn, as "medications" is with
  /// large letters on a narrow phone; never smaller than the headings below it.
  ///
  /// It's in one font: a letter that Source Serif lacks would be drawn from another, in the middle of a name.
  ///
  /// [beside]: how much narrower than the page its place is.
  ///
  /// [leads]: on the app's first page, where it's larger, and each line of [said] stays one.
  static TextStyle headlineOf(BuildContext context, String said, {double beside = 0, bool leads = false}) {
    final look = of(context), scaler = MediaQuery.textScalerOf(context);
    final its = _lacking.hasMatch(said) ? look._plainHeadline : Theme.of(context).textTheme.headlineSmall!;
    final high = leads ? _leading : its.fontSize!;
    final size = high * _held(high, scaler), style = its.copyWith(fontSize: size);
    final parts = said.split(leads ? '\n' : _breaks);
    final most = [for (final part in parts) _more(context, part, style, 2, beside: beside)].reduce(math.max);
    final less = (size / math.max(1, most)).floorToDouble();
    return most <= 1 ? style : style.copyWith(fontSize: math.max(look.smallHeading.fontSize!, less));
  }

  static const _leading = 42.0;

  /// A letter, an accent or a figure that isn't in Source Serif's file.
  static final _lacking = RegExp('(?![$serifLetters])[\\p{L}\\p{M}\\p{N}]', unicode: true);

  /// Where a line can end: at a space, or after a hyphen or a slash.
  static final _breaks = RegExp(r'\s+|(?<=[-–/])(?=\p{L})', unicode: true);

  /// For the phone's own bars, which lie over the app's page: their icons in the other tone.
  SystemUiOverlayStyle get bars {
    final icons = brightness == Brightness.light ? Brightness.dark : Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarBrightness: brightness, // an iPhone wants to know what's behind them
      statusBarIconBrightness: icons,
      systemNavigationBarColor: surface,
      systemNavigationBarIconBrightness: icons,
    );
  }

  /// A button's words in its middle, on however many lines.
  static Widget _centred(BuildContext context, Set<WidgetState> states, Widget? child) =>
      DefaultTextStyle.merge(textAlign: TextAlign.center, child: child!);

  static TextStyle _text(double size, FontWeight weight, Color colour, {double height = 1.45, double spacing = 0}) =>
      TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: const ['InterExt'], // the same, for the letters fewer names have
        fontSize: size,
        fontWeight: weight,
        color: colour,
        height: height,
        letterSpacing: spacing * size,
        leadingDistribution: TextLeadingDistribution.even, // in the middle of its line, so of a button too
      );

  /// A record's value: its figures are all as wide, so that those below each other line up. Not for other text, whose
  /// hyphens it would set apart.
  TextStyle get value => _text(18, FontWeight.w600, ink).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// How far what's large already grows with the phone's text: at 200% it's still larger than the words under it.
  static const largest = 1.4;

  /// By how much text of [size] has to be smaller for that.
  static double _held(double size, TextScaler scaler) => math.min(1, size * largest / scaler.scale(size));

  /// A page's heading.
  TextStyle get _headline =>
      _text(34, FontWeight.w600, ink, height: 1.12, spacing: -.015).copyWith(fontFamily: 'SourceSerif4');

  /// The same in Inter, whose letters are larger for their size.
  TextStyle get _plainHeadline => _text(30, _strong, ink, height: 1.2, spacing: -.02);

  /// Of a part of a page.
  TextStyle get smallHeading => _text(19, _strong, ink, height: 1.3, spacing: -.01);
  static const _strong = FontWeight(650);

  /// The medicine card's own, in the headings' font.
  TextStyle get heroHeading =>
      _text(27, FontWeight.w600, onHero, height: 1.15, spacing: -.01).copyWith(fontFamily: _headline.fontFamily);

  /// The figures in that card's ring.
  TextStyle get heroFigures =>
      _text(18, _strong, onHero, height: 1.2).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// What's on the medicine card has its colours from this: nothing there is red.
  ThemeData heroTheme(BuildContext context) {
    final its = Theme.of(context), words = its.textTheme;
    final body = words.bodyMedium!.copyWith(color: onHero), button = words.labelLarge!.copyWith(color: onHero);
    return its.copyWith(
      colorScheme: its.colorScheme.copyWith(
        primary: onHero,
        onPrimary: hero,
        error: onHero,
        onSurface: onHero,
        onSurfaceVariant: onHeroSoft,
        outline: heroEdge,
      ),
      textTheme: words.copyWith(
        bodyLarge: body,
        bodyMedium: body,
        bodySmall: words.bodySmall!.copyWith(color: onHeroSoft),
        labelLarge: button,
      ),
      listTileTheme: its.listTileTheme.copyWith(
        titleTextStyle: its.listTileTheme.titleTextStyle!.copyWith(color: onHero, fontWeight: FontWeight.w600),
      ),
      iconTheme: its.iconTheme.copyWith(color: onHero),
      dividerTheme: its.dividerTheme.copyWith(color: heroLine),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: onHero).merge(its.textButtonTheme.style),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          foregroundColor: onHero,
          side: const BorderSide(color: heroEdge),
        ).merge(its.outlinedButtonTheme.style),
      ),
    );
  }

  /// The value that leads a lab's page: on one line of it, however small that makes a long one, down to [largeValue]'s size.
  /// What's longer still goes on more lines, none with a torn word. [beside] is how wide the unit is after it. It's in one
  /// font, as a heading is.
  static TextStyle leadingValueOf(BuildContext context, String said, {double beside = 0}) {
    const size = 64.0;
    final look = of(context), scaler = MediaQuery.textScalerOf(context), least = look.largeValue(scaler);
    final its = _text(
      size,
      FontWeight.w600,
      look.ink,
      height: 1.1,
      spacing: -.02,
    ).copyWith(fontFamily: look._headline.fontFamily);
    final isPlain = _lacking.hasMatch(said);
    TextStyle at(double high) => isPlain
        ? least.copyWith(fontSize: high)
        : its.copyWith(fontSize: high, letterSpacing: its.letterSpacing! * high / size);
    final most = size * _held(size, scaler), smallest = least.fontSize!;
    final onOne = (most / math.max(1, _more(context, said, at(most), 2, beside: beside))).floorToDouble();
    if (onOne >= smallest) return at(onOne);
    final words = said.split(_breaks);
    final wide = [
      for (final (index, word) in words.indexed)
        _more(context, word, at(smallest), 2, beside: index == words.length - 1 ? beside : 0),
    ].reduce(math.max);
    return at(wide <= 1 ? smallest : math.max(look.value.fontSize!, (smallest / wide).floorToDouble()));
  }

  /// Another one a lab's page has with that, and what a finger on its chart is at.
  TextStyle largeValue(TextScaler scaler) {
    const size = 34.0;
    return _text(
      size * _held(size, scaler),
      FontWeight.w700,
      ink,
      height: 1.2,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  }

  /// Within a chart, on [range] too.
  TextStyle get chartText => _text(12, FontWeight.w400, ink2, height: 1.2);

  ThemeData get theme {
    const regular = FontWeight.w400, medium = FontWeight.w500, semibold = FontWeight.w600;
    final body = _text(16, regular, ink), small = _text(14, regular, muted), button = _text(16, _strong, ink);
    final heading = _text(17, semibold, ink, spacing: -.01), title = _text(20, semibold, ink, spacing: -.01);
    const buttonShape = RoundedRectangleBorder(borderRadius: _buttonCorner), buttonSize = Size(64, _buttonHeight);
    OutlineInputBorder edged(Color colour, [double width = 1]) => OutlineInputBorder(
      borderRadius: corner,
      borderSide: BorderSide(color: colour, width: width),
    );
    return ThemeData(
      brightness: brightness,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: fill,
        onPrimary: onFill,
        secondary: fill,
        onSecondary: onFill,
        secondaryContainer: selected,
        onSecondaryContainer: ink,
        error: crit,
        onError: onFill,
        surface: page,
        onSurface: ink,
        onSurfaceVariant: ink2,
        surfaceContainerLowest: surface,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: raised,
        surfaceContainerHighest: selected,
        outline: field,
        outlineVariant: ring,
        scrim: scrim,
      ),
      scaffoldBackgroundColor: page,
      cardColor: surface,
      fontFamily: body.fontFamily,
      fontFamilyFallback: body.fontFamilyFallback,
      textTheme: TextTheme(
        headlineSmall: _headline,
        titleLarge: title,
        titleMedium: heading,
        bodyLarge: body,
        bodyMedium: body,
        bodySmall: small,
        labelLarge: button,
      ),
      iconTheme: IconThemeData(color: ink, size: icon),
      actionIconTheme: ActionIconThemeData(backButtonIconBuilder: (_) => const LucideIcon(Lucide.arrowLeft)),
      pageTransitionsTheme: Motion.pages,
      dividerTheme: DividerThemeData(color: grid, space: 1, thickness: 1),
      appBarTheme: AppBarThemeData(
        backgroundColor: page,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: heading,
        iconTheme: IconThemeData(color: ink, size: icon),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          shape: buttonShape,
          textStyle: button,
          foregroundBuilder: _centred,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          shape: buttonShape,
          textStyle: button,
          foregroundColor: ink,
          foregroundBuilder: _centred,
          side: BorderSide(color: field),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: buttonShape,
          textStyle: button,
          foregroundColor: ink,
          foregroundBuilder: _centred,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(iconSize: icon)),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: surface,
        border: edged(field),
        enabledBorder: edged(field),
        focusedBorder: edged(ink, 2),
        errorBorder: edged(crit),
        focusedErrorBorder: edged(crit, 2),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: ink,
        titleTextStyle: _text(16, medium, ink),
        subtitleTextStyle: small,
        contentPadding: const EdgeInsets.symmetric(horizontal: edge),
        horizontalTitleGap: 12,
        minLeadingWidth: icon,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: raised,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(_sheetCorner)),
        titleTextStyle: title,
        contentTextStyle: body,
        barrierColor: scrim,
      ),
      // The picked day fits beside the calendar's pen, with the largest letters it takes too
      datePickerTheme: DatePickerThemeData(
        headerHeadlineStyle: _text(24, FontWeight.w700, ink, height: 1.2, spacing: -.02),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: raised,
        modalBarrierColor: scrim,
        dragHandleColor: axis,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: _sheetCorner)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        elevation: 0,
        height: 68,
        indicatorColor: selected,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(color: states.contains(WidgetState.selected) ? ink : muted, size: icon),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? _text(12.5, semibold, ink, height: 1.2)
              : _text(12.5, medium, muted, height: 1.2),
        ),
      ),
    );
  }
}
