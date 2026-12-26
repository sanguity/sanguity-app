import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../look.dart';
import '../../shown.dart';
import '../page.dart';

/// One of a few, by a tap. [name] is the whole row's place among what's scrolled.
class Choices<T extends Object> extends StatelessWidget {
  const Choices(this.name, {super.key, required this.of, required this.chosen, required this.choose});
  final String name;

  /// Each with what it's called.
  final Map<T, String> of;
  final T chosen;
  final void Function(T it) choose;
  static const _few = 5;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), style = Theme.of(context).textTheme.labelLarge!;
    return LayoutBuilder(
      builder: (context, space) {
        final chips = [
          for (final MapEntry(key: it, value: said) in of.entries)
            ChoiceChip(
              // No wider than the screen, with large text on more lines
              label: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: space.maxWidth - 32),
                child: Text(said, softWrap: true, maxLines: 9, overflow: TextOverflow.visible),
              ),
              selected: it == chosen,
              onSelected: (_) {
                if (it != chosen) choose(it);
              },
              showCheckmark: false,
              shape: const StadiumBorder(),
              side: BorderSide(color: it == chosen ? look.fill : look.ring),
              backgroundColor: look.surface,
              selectedColor: look.fill,
              labelStyle: style.copyWith(color: it == chosen ? look.onFill : look.ink),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            ),
        ];
        // A few are all in sight, on as many lines as they need. More would take the whole screen, so those go sideways.
        if (of.length <= _few) return Wrap(spacing: 8, runSpacing: 4, children: chips);
        return SingleChildScrollView(
          key: PageStorageKey(name),
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(spacing: 8, children: chips),
        );
      },
    );
  }
}

/// A row with a line over it, but for the first.
class Lined extends StatelessWidget {
  const Lined({super.key, required this.isFirst, required this.child});
  final bool isFirst;
  final Widget child;

  @override
  Widget build(BuildContext context) => isFirst
      ? child
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(indent: Look.edge, endIndent: Look.edge),
            child,
          ],
        );
}

/// Around what scrolls, to have what follows asked for before its place is on the screen.
class AsksAsScrolled extends StatelessWidget {
  const AsksAsScrolled(this.asks, {super.key, required this.child});
  final ShownPages<Object> asks;
  final Widget child;

  bool _look(int depth, ScrollMetrics at) {
    if (depth == 0 && at.axis == Axis.vertical && at.extentAfter < 800) {
      scheduleMicrotask(asks.more); // once what's being drawn is
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (it) => _look(it.depth, it.metrics), // it's longer than before, or another one
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (it) => _look(it.depth, it.metrics),
      child: child,
    ),
  );
}

/// At the end of a list that goes on: that the rest is on its way, or why it isn't there.
class RestOf extends StatelessWidget {
  const RestOf(this.asks, {super.key});
  final ShownPages<Object> asks;

  @override
  Widget build(BuildContext context) => switch (asks.moreBroken) {
    final broken? => Broken(broken, tryAgain: () => unawaited(asks.more(again: true))),
    _ when asks.asksMore => const Waiting(),
    _ => const SizedBox(height: 48), // nothing that turns where nobody sees it
  };
}
